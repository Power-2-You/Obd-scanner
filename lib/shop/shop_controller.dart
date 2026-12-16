import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config/app_config.dart';
import '../core/errors/app_exception.dart';
import '../core/telemetry/telemetry.dart';
import '../obd/metric_catalog.dart';
import '../vehicle/battery/battery_thresholds.dart';
import 'product.dart';
import 'shop_service.dart';

enum ShopCategory {
  all('All'),
  starters('Jump starters'),
  kits('Kits & bundles'),
  accessories('Accessories'),
  spares('Spare parts');

  const ShopCategory(this.label);
  final String label;
}

/// A product suggested because of something the car actually reported.
///
/// Two picks are equal when they suggest the same product for the same
/// reason, so a screen can watch the pick itself and rebuild only when what
/// it says changes, not on every reading.
@immutable
class ShopPick {
  const ShopPick(this.product, this.reason);
  final Product product;
  final String reason;

  @override
  bool operator ==(Object other) =>
      other is ShopPick &&
      identical(other.product, product) &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(identityHashCode(product), reason);
}

typedef UrlOpener = Future<bool> Function(Uri uri);

Future<bool> _defaultOpener(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

class ShopController extends ChangeNotifier {
  ShopController({
    required this.service,
    required this.telemetry,
    UrlOpener? opener,
    this.freshFor = const Duration(minutes: 15),
  }) : _open = opener ?? _defaultOpener;

  final ShopService service;
  final Telemetry telemetry;
  final UrlOpener _open;
  final Duration freshFor;

  List<Product> products = const [];
  bool loading = false;
  String? error;

  /// Showing the cached catalogue because the live one could not be fetched.
  bool stale = false;

  /// Showing the catalogue that ships inside the app: the store could not be
  /// reached and nothing had been saved on the phone yet. Always [stale] too.
  bool bundled = false;
  DateTime? fetchedAt;
  ShopCategory category = ShopCategory.all;
  String query = '';

  DateTime? _backoffUntil;
  bool _disposed = false;
  bool _started = false;
  bool _starting = false;

  bool get hasProducts => products.isNotEmpty;

  /// The catalogue on screen is not a recent one from the store: there is
  /// none, it is the bundled one, or it is older than [freshFor].
  bool get _worthRefreshing {
    if (!hasProducts || bundled) return true;
    final at = fetchedAt;
    return at == null || DateTime.now().difference(at) > freshFor;
  }

  /// Best-sellers first: flagship devices, then kits, then everything else.
  static const _featuredOrder = [
    'boost-n-inflate-pro',
    '4wd-bundle-kit',
    'boost-n-inflate-portable-jump-starter-tyre-inflator',
    'clean-n-go-portable-car-vacuum-blower',
    'roadside-rescue-kit-boost-n-inflate-tyre-repair-car-charger',
  ];

  List<Product> get featured {
    final out = <Product>[];
    for (final h in _featuredOrder) {
      final p = byHandle(h);
      if (p != null && p.available) out.add(p);
    }
    if (out.length < 3) {
      for (final p in products) {
        if (!out.contains(p) && p.available && !p.isSpare) out.add(p);
        if (out.length >= 5) break;
      }
    }
    return out;
  }

  Product? byHandle(String handle) {
    for (final p in products) {
      if (p.handle == handle) return p;
    }
    return null;
  }

  ShopCategory categoryOf(Product p) {
    final t = '${p.title} ${p.type}'.toLowerCase();
    if (p.isSpare) return ShopCategory.spares;
    if (t.contains('kit') || t.contains('bundle')) {
      return t.contains('tyre repair')
          ? ShopCategory.accessories
          : ShopCategory.kits;
    }
    if (t.contains('jump starter') || t.contains('boost')) {
      return ShopCategory.starters;
    }
    return ShopCategory.accessories;
  }

  List<Product> get visible {
    final q = query.trim().toLowerCase();
    return [
      for (final p in products)
        if ((category == ShopCategory.all || categoryOf(p) == category) &&
            (q.isEmpty ||
                p.title.toLowerCase().contains(q) ||
                p.type.toLowerCase().contains(q)))
          p,
    ];
  }

  void setCategory(ShopCategory c) {
    if (c == category) return;
    category = c;
    notifyListeners();
  }

  void setQuery(String q) {
    query = q;
    notifyListeners();
  }

  /// Shows the cache instantly, then refreshes in the background.
  ///
  /// Called again – each time the Shop tab opens – it tries the store again
  /// if the catalogue on screen is not a recent one from the store (none, the
  /// bundled one, or out of date). [refresh] still respects the store's
  /// rate-limit pause, so reopening the tab never hammers it.
  Future<void> start() async {
    if (_starting) return;
    if (_started) {
      if (_worthRefreshing) await refresh();
      return;
    }
    _started = true;
    _starting = true;
    try {
      final c = await service.cached();
      if (c != null && !hasProducts) {
        products = c.products;
        fetchedAt = c.fetchedAt;
        stale = true;
        _notify();
      }
      if (_worthRefreshing) await refresh();
    } finally {
      _starting = false;
    }
  }

  Future<void> refresh({bool force = false}) async {
    if (loading) return;
    final now = DateTime.now();
    if (!force && _backoffUntil != null && now.isBefore(_backoffUntil!)) return;
    loading = true;
    error = null;
    _notify();
    try {
      String? problem;
      try {
        final c = await service.fetch();
        products = c.products;
        fetchedAt = c.fetchedAt;
        stale = false;
        bundled = false;
        _backoffUntil = null;
        telemetry.count('shop.loaded', {'products': products.length});
      } on ShopException catch (e) {
        if (e.rateLimited) _backoffUntil = now.add(const Duration(minutes: 2));
        problem = e.userMessage;
        telemetry.count('shop.error', {'rate_limited': e.rateLimited});
      } on AppException catch (e) {
        problem = e.userMessage;
      }
      // Never replace a usable catalogue with an error screen. With nothing
      // saved yet (a first launch), show the one that came with the app.
      if (problem != null) {
        if (hasProducts || await _showBundled()) {
          stale = true;
        } else {
          error = problem;
        }
      }
    } finally {
      loading = false;
      _notify();
    }
  }

  /// Puts the catalogue that ships with the app on screen, when the service
  /// has one. Returns whether it did.
  Future<bool> _showBundled() async {
    if (service case final BundledCatalogueSource source) {
      final c = await source.bundled();
      if (c == null || c.products.isEmpty || hasProducts) return hasProducts;
      products = c.products;
      fetchedAt = null;
      bundled = true;
      return true;
    }
    return false;
  }

  // ------------------------------------------------------------------ links

  Uri _utm(Uri u, String placement) => u.replace(
    queryParameters: {
      ...u.queryParameters,
      'utm_source': AppConfig.utmSource,
      'utm_medium': 'app',
      'utm_campaign': placement,
    },
  );

  Uri productUri(Product p, {String placement = 'shop'}) =>
      _utm(_storePath(['products', p.handle]), placement);

  /// A link on the store, built from path segments so a value can never
  /// change the host, add a query or climb out of its path.
  static Uri _storePath(List<String> segments) {
    final base = Uri.parse(AppConfig.storeUrl);
    return base.replace(
      pathSegments: [...base.pathSegments.where((s) => s.isNotEmpty), ...segments],
    );
  }

  /// Shopify cart permalink: lands on the website cart with the item added,
  /// where the customer checks out. The app never touches payment.
  Uri buyUri(ProductVariant v, {String placement = 'shop'}) =>
      _utm(_storePath(['cart', '${v.id}:1']), placement);

  Uri get storeUri => _utm(Uri.parse(AppConfig.storeUrl), 'app_link');

  Future<bool> openProduct(Product p, {String placement = 'shop'}) {
    telemetry.count('shop.outbound', {
      'kind': 'product',
      'handle': p.handle,
      'placement': placement,
    });
    return _open(productUri(p, placement: placement));
  }

  Future<bool> buy(Product p, ProductVariant v, {String placement = 'shop'}) {
    telemetry.count('shop.outbound', {
      'kind': 'buy',
      'handle': p.handle,
      'placement': placement,
    });
    return _open(buyUri(v, placement: placement));
  }

  Future<bool> openStore() {
    telemetry.count('shop.outbound', {'kind': 'store'});
    return _open(storeUri);
  }

  // ---------------------------------------------------------- recommendations

  /// Suggests gear only when the car's own readings justify it. Never invents
  /// a problem: with no battery reading there is no suggestion.
  ///
  /// The battery is judged by the one rule the dashboard's health score and
  /// voltage readings use ([VoltageLevel]): a jump starter is suggested
  /// exactly when that calls the reading low. With the engine state unknown,
  /// only a reading that is low either way counts.
  List<ShopPick> recommend({double? batteryV, double? rpm}) {
    if (!hasProducts || batteryV == null || !batteryV.isFinite) {
      return const [];
    }
    final running = MetricCatalog.isEngineRunning(rpm);
    if (!VoltageLevel.of(batteryV, engineRunning: running).isLow) {
      return const [];
    }
    final volts = formatVolts(batteryV);
    final reason = running == true
        ? 'Charging reads $volts – a jump starter is good insurance.'
        : 'Battery reads $volts – keep a jump starter in the boot.';
    final out = <ShopPick>[];
    for (final h in const [
      'boost-n-inflate-pro',
      'boost-n-inflate-portable-jump-starter-tyre-inflator',
    ]) {
      final p = byHandle(h);
      if (p != null && p.available) out.add(ShopPick(p, reason));
    }
    return out.take(1).toList();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

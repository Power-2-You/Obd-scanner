import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../core/config/app_config.dart';
import '../core/errors/app_exception.dart';
import '../storage/document_store.dart';
import 'product.dart';

/// A catalogue plus where it came from.
class Catalogue {
  const Catalogue({
    required this.products,
    required this.fetchedAt,
    this.stale = false,
    this.bundled = false,
  });
  final List<Product> products;
  final DateTime fetchedAt;

  /// True when served from the on-phone cache because the store could not be
  /// reached.
  final bool stale;

  /// True for the catalogue that ships inside the app (see
  /// [BundledCatalogueSource]); its [fetchedAt] means nothing.
  final bool bundled;
}

abstract interface class ShopService {
  /// Cached catalogue if there is one (instant), else null.
  Future<Catalogue?> cached();

  /// Live catalogue from the website. Throws [ShopException].
  Future<Catalogue> fetch();
}

/// A catalogue that ships inside the app, for a first launch when the store
/// cannot be reached (offline, or rate-limited) and nothing has been saved on
/// the phone yet, so the Shop is never an empty error page.
abstract interface class BundledCatalogueSource {
  /// The bundled catalogue, every product marked [Product.bundled], or null
  /// when there is none. Never throws.
  Future<Catalogue?> bundled();
}

/// Reads the public Shopify storefront feed and caches it on the phone, so the
/// shop opens instantly, works offline, and survives the store's rate limit.
class StorefrontShopService implements ShopService, BundledCatalogueSource {
  StorefrontShopService({
    required this.store,
    http.Client? client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 12),
    Future<String> Function()? loadBundled,
  }) : _client = client ?? http.Client(),
       _loadBundled = loadBundled ?? _readBundledAsset,
       // On the web the browser blocks cross-origin reads of the store, so the
       // hosting layer proxies /products.json from the same origin. Native
       // apps read the store directly.
       baseUrl = baseUrl ?? (kIsWeb ? Uri.base.origin : AppConfig.storeUrl);

  final DocumentStore store;
  final http.Client _client;
  final String baseUrl;
  final Duration timeout;
  final Future<String> Function() _loadBundled;
  static const _key = 'shop_catalogue';

  /// The store's `/products.json` as it was when this version of the app was
  /// made. Refresh it before each release (docs/APP_STORE.md › Build, upload
  /// and submit).
  static const bundledAsset = 'assets/shop/catalogue.json';

  static Future<String> _readBundledAsset() =>
      rootBundle.loadString(bundledAsset);

  /// Read only when it is needed; never written to the on-phone cache, so it
  /// can never pass for a catalogue that came from the store.
  @override
  Future<Catalogue?> bundled() async {
    try {
      final body = jsonDecode(await _loadBundled());
      final list = body is Map ? body['products'] : null;
      final products = [
        for (final m in (list as List? ?? []).whereType<Map>())
          ?Product.fromShopify(Map<String, dynamic>.from(m), bundled: true),
      ];
      if (products.isEmpty) return null;
      return Catalogue(
        products: products,
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
        stale: true,
        bundled: true,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Catalogue?> cached() async {
    try {
      final j = await store.read(_key);
      if (j is! Map) return null;
      final products = _parse(j['products']);
      if (products.isEmpty) return null;
      return Catalogue(
        products: products,
        fetchedAt:
            DateTime.tryParse(j['fetchedAt'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        stale: true,
      );
    } catch (_) {
      return null;
    }
  }

  static List<Product> _parse(Object? list) => [
    for (final m in (list as List? ?? []).whereType<Map>())
      ?Product.fromShopify(Map<String, dynamic>.from(m)),
  ];

  @override
  Future<Catalogue> fetch() async {
    final uri = Uri.parse('$baseUrl/products.json?limit=250');
    http.Response res;
    try {
      res = await _client
          .get(uri, headers: {'accept': 'application/json'})
          .timeout(timeout);
    } on TimeoutException {
      throw const ShopException('The store took too long to respond.');
    } catch (e) {
      throw ShopException('Could not reach mygaragehero.com.', detail: '$e');
    }
    if (res.statusCode == 429) {
      throw const ShopException(
        'The store is busy right now.',
        rateLimited: true,
      );
    }
    if (res.statusCode != 200) {
      // The status code is for the logs, not for the customer.
      throw ShopException(
        'The store is not responding right now.',
        detail: 'HTTP ${res.statusCode}',
      );
    }
    final Object? body;
    try {
      body = jsonDecode(res.body);
    } on FormatException {
      throw const ShopException('The store sent something we could not read.');
    }
    final rawList = body is Map ? body['products'] : null;
    final products = _parse(rawList);
    if (products.isEmpty) {
      throw const ShopException('No products are available right now.');
    }
    final now = DateTime.now();
    // Cache only after a good parse; a bad response never overwrites a good one.
    unawaited(
      store
          .write(_key, {
            'fetchedAt': now.toIso8601String(),
            'products': [for (final p in products) p.raw],
          })
          .catchError((_) {}),
    );
    return Catalogue(products: products, fetchedAt: now);
  }
}

/// Used when the shop is disabled.
class UnavailableShopService implements ShopService {
  const UnavailableShopService();
  @override
  Future<Catalogue?> cached() async => null;
  @override
  Future<Catalogue> fetch() async =>
      throw const ShopException('Shop unavailable.');
}

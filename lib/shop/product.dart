import 'package:flutter/foundation.dart';

@immutable
class ShopImage {
  const ShopImage({required this.url, this.width, this.height});
  final String url;
  final int? width;
  final int? height;

  /// Shopify's CDN resizes on request – keeps phones from downloading 4000px
  /// originals.
  String sized(int px) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    return uri
        .replace(queryParameters: {...uri.queryParameters, 'width': '$px'})
        .toString();
  }

  Map<String, Object?> toJson() => {
    'src': url,
    'width': width,
    'height': height,
  };
  factory ShopImage.fromJson(Map<String, dynamic> j) => ShopImage(
    url: j['src'] as String,
    width: (j['width'] as num?)?.toInt(),
    height: (j['height'] as num?)?.toInt(),
  );
}

@immutable
class ProductVariant {
  const ProductVariant({
    required this.id,
    required this.title,
    required this.price,
    this.compareAt,
    this.available = true,
  });
  final int id;
  final String title;
  final double price;
  final double? compareAt;
  final bool available;

  bool get onSale => compareAt != null && compareAt! > price;
}

@immutable
class Product {
  const Product({
    required this.id,
    required this.handle,
    required this.title,
    required this.description,
    required this.bullets,
    required this.type,
    required this.tags,
    required this.images,
    required this.variants,
    required this.raw,
    this.bundled = false,
  });

  final int id;
  final String handle;
  final String title;

  /// From the catalogue that ships inside the app – shown only when the store
  /// could not be reached and nothing had been saved yet – not from the live
  /// store. Its price may be out of date, so screens say so; it never claims
  /// a sale or that it is sold out, because both change too often to show
  /// from an old copy (the website shows the real ones).
  final bool bundled;

  /// Plain-text body (HTML stripped).
  final String description;
  final List<String> bullets;
  final String type;
  final List<String> tags;
  final List<ShopImage> images;
  final List<ProductVariant> variants;

  /// Original JSON, kept so the catalogue can be cached verbatim.
  final Map<String, dynamic> raw;

  ShopImage? get image => images.isEmpty ? null : images.first;

  ProductVariant get firstVariant => variants.first;
  bool get hasVariants => variants.length > 1;
  double get minPrice =>
      variants.map((v) => v.price).reduce((a, b) => a < b ? a : b);
  bool get onSale => variants.any((v) => v.onSale);
  bool get available => variants.any((v) => v.available);

  /// Biggest saving on any variant, as a whole percent.
  int? get discountPercent {
    final v = variants.where((v) => v.onSale).toList();
    if (v.isEmpty) return null;
    final best = v
        .map((x) => (1 - x.price / x.compareAt!) * 100)
        .reduce((a, b) => a > b ? a : b);
    return best.round();
  }

  bool get isSpare {
    final t = '$title $type ${tags.join(' ')}'.toLowerCase();
    return t.contains('spare') || t.contains('replacement');
  }

  /// Shopify handles are lower-case slugs (same rule as the backend's
  /// `owned_products.product_handle` check).
  static final RegExp _handlePattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,99}$');

  /// Parses one entry of Shopify's `/products.json`. Returns null if the
  /// entry is unusable (so one bad product never breaks the shop). [bundled]
  /// marks an entry from the catalogue that ships inside the app.
  static Product? fromShopify(Map<String, dynamic> j, {bool bundled = false}) {
    try {
      // Only physical goods are listed: App Store guideline 3.1.1 does not
      // allow selling digital items (gift cards, downloads) outside in-app
      // purchase. Shopify marks those requires_shipping: false.
      final variants = (j['variants'] as List? ?? [])
          .whereType<Map>()
          .where((v) => v['requires_shipping'] != false)
          .map((v) {
            double? money(Object? x) =>
                x == null ? null : double.tryParse('$x');
            return ProductVariant(
              id: (v['id'] as num).toInt(),
              title: (v['title'] as String?) ?? 'Default',
              price: money(v['price']) ?? 0,
              compareAt: bundled ? null : money(v['compare_at_price']),
              available: bundled || (v['available'] as bool? ?? true),
            );
          })
          .toList();
      if (variants.isEmpty) return null;
      // The feed comes over the network: a handle is joined into a store
      // link, so it must be a plain slug (no `/`, `?`, `#`, `%`, spaces).
      final handle = j['handle'] as String;
      if (!_handlePattern.hasMatch(handle)) return null;
      final html = (j['body_html'] as String?) ?? '';
      final (text, bullets) = htmlToText(html);
      final tagsRaw = j['tags'];
      return Product(
        id: (j['id'] as num).toInt(),
        handle: handle,
        title: (j['title'] as String).trim(),
        description: text,
        bullets: bullets,
        type: (j['product_type'] as String?)?.trim() ?? '',
        tags: tagsRaw is List
            ? tagsRaw.map((e) => '$e').toList()
            : tagsRaw is String && tagsRaw.isNotEmpty
            ? tagsRaw.split(',').map((e) => e.trim()).toList()
            : const [],
        images: (j['images'] as List? ?? [])
            .whereType<Map>()
            .map((m) => ShopImage.fromJson(Map<String, dynamic>.from(m)))
            .where((i) => Uri.tryParse(i.url)?.isScheme('https') ?? false)
            .toList(),
        variants: variants,
        raw: j,
        bundled: bundled,
      );
    } catch (_) {
      return null;
    }
  }

  /// Very small HTML → text converter for Shopify descriptions. Returns the
  /// prose and any list items separately so the UI can lay them out nicely.
  @visibleForTesting
  static (String, List<String>) htmlToText(String html) {
    final bullets = <String>[];
    for (final m in RegExp(
      r'<li[^>]*>(.*?)</li>',
      dotAll: true,
    ).allMatches(html)) {
      final t = _clean(m.group(1)!);
      if (t.isNotEmpty) bullets.add(t);
    }
    final prose = html
        .replaceAll(RegExp(r'<(ul|ol)[^>]*>.*?</\1>', dotAll: true), '\n')
        .replaceAll(
          RegExp(r'<(br|/p|/div|/h[1-6])[^>]*>', caseSensitive: false),
          '\n',
        );
    final lines = _clean(
      prose,
      keepNewlines: true,
    ).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).join('\n\n');
    return (lines, bullets);
  }

  static String _clean(String s, {bool keepNewlines = false}) {
    var out = s.replaceAll(RegExp(r'<[^>]+>'), '');
    const entities = {
      '&amp;': '&',
      '&nbsp;': ' ',
      '&quot;': '"',
      '&#39;': "'",
      '&apos;': "'",
      '&lt;': '<',
      '&gt;': '>',
      '&rsquo;': '’',
      '&lsquo;': '‘',
      '&ndash;': '–',
      '&mdash;': '—',
      '&deg;': '°',
    };
    entities.forEach((k, v) => out = out.replaceAll(k, v));
    out = keepNewlines
        ? out.replaceAll(RegExp(r'[ \t]+'), ' ')
        : out.replaceAll(RegExp(r'\s+'), ' ');
    return out.trim();
  }
}

@immutable
class ShopCollection {
  const ShopCollection({required this.handle, required this.title});
  final String handle;
  final String title;
}

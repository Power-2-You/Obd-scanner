import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/config/app_config.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/shop/product.dart';
import 'package:my_garage_hero_iq/shop/shop_controller.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

Map<String, dynamic> entry({
  String handle = 'boost-n-inflate-iq',
  String imageSrc = 'https://cdn.shopify.com/s/files/iq.png',
}) => {
  'id': 1,
  'handle': handle,
  'title': 'IQ',
  'body_html': '',
  'variants': [
    {'id': 11, 'title': 'Default', 'price': '199.00', 'available': true},
  ],
  'images': [
    {'src': imageSrc, 'width': 100, 'height': 100},
  ],
};

void main() {
  group('Shop feed values are validated (the feed is fetched over the network)', () {
    test('a product with a handle that is not a plain slug is dropped', () {
      for (final bad in [
        '../cart/1:99',
        'a%zz',
        'Bad Handle',
        'x?utm_source=evil',
        'x#frag',
        '',
        'UPPER',
      ]) {
        expect(Product.fromShopify(entry(handle: bad)), isNull, reason: bad);
      }
      expect(Product.fromShopify(entry()), isNotNull);
    });

    test('digital items (no shipping, e.g. gift cards) are never listed', () {
      // App Store guideline 3.1.1: only physical goods may be sold outside
      // in-app purchase.
      final e = entry();
      (e['variants'] as List).first['requires_shipping'] = false;
      expect(Product.fromShopify(e), isNull);
      final physical = entry();
      (physical['variants'] as List).first['requires_shipping'] = true;
      expect(Product.fromShopify(physical), isNotNull);
      expect(
        Product.fromShopify(entry()),
        isNotNull,
        reason: 'a feed without the field keeps working',
      );
    });

    test('images that are not https are left out', () {
      final p = Product.fromShopify(entry(imageSrc: 'http://evil.test/x.png'));
      expect(p, isNotNull);
      expect(p!.images, isEmpty);
      final q = Product.fromShopify(entry(imageSrc: 'javascript:alert(1)'));
      expect(q!.images, isEmpty);
    });

    test(
      'product links stay on the store and keep the handle as one path segment',
      () {
        final c = ShopController(
          service: StorefrontShopService(
            store: MemoryDocumentStore(),
            loadBundled: () async => '{"products": []}',
          ),
          telemetry: Telemetry(log: DiagnosticLog()),
        );
        final p = Product.fromShopify(entry())!;
        final u = c.productUri(p);
        expect(u.scheme, 'https');
        expect(u.host, Uri.parse(AppConfig.storeUrl).host);
        expect(u.pathSegments, ['products', 'boost-n-inflate-iq']);
      },
    );
  });
}

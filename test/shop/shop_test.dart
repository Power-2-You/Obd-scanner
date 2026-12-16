import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/shop/product.dart';
import 'package:my_garage_hero_iq/shop/shop_controller.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

String fixture() =>
    File('test/fixtures/products_fixture.json').readAsStringSync();

Telemetry newTelemetry() => Telemetry(log: DiagnosticLog());

void main() {
  group('Product parsing (real storefront data)', () {
    late List<Product> products;
    setUp(() {
      final j = jsonDecode(fixture()) as Map<String, dynamic>;
      products = [
        for (final p in j['products'] as List)
          ?Product.fromShopify(Map<String, dynamic>.from(p as Map)),
      ];
    });

    test('parses every product in the feed', () {
      expect(products, hasLength(4));
      final pro = products.firstWhere((p) => p.handle == 'boost-n-inflate-pro');
      expect(pro.title, "Boost N' Inflate Pro");
      expect(pro.minPrice, 349);
      expect(pro.images, isNotEmpty);
      expect(pro.description, isNot(contains('<')));
      expect(pro.description, contains('HyperJump'));
    });

    test('detects sales and the percentage saved', () {
      final base = products.firstWhere(
        (p) =>
            p.handle == 'boost-n-inflate-portable-jump-starter-tyre-inflator',
      );
      expect(base.onSale, isTrue);
      expect(base.discountPercent, 36); // $199 vs $309
      final pro = products.firstWhere((p) => p.handle == 'boost-n-inflate-pro');
      expect(pro.onSale, isFalse);
      expect(pro.discountPercent, isNull);
    });

    test('image URLs resize via the CDN width parameter', () {
      final u = products.first.image!.sized(600);
      expect(Uri.parse(u).queryParameters['width'], '600');
    });
  });

  test('htmlToText extracts prose, bullets and entities', () {
    final (text, bullets) = Product.htmlToText(
      '<p>Hello &amp; welcome</p><ul><li>One <b>A</b></li><li>Two&nbsp;B</li></ul><p>Bye</p>',
    );
    expect(text, 'Hello & welcome\n\nBye');
    expect(bullets, ['One A', 'Two B']);
  });

  test('a malformed product is skipped, not fatal', () {
    expect(Product.fromShopify({'id': 1}), isNull);
    expect(
      Product.fromShopify({
        'id': 1,
        'handle': 'x',
        'title': 'x',
        'variants': [],
      }),
      isNull,
    );
  });

  group('StorefrontShopService', () {
    test('fetches, parses and caches on the phone', () async {
      final store = MemoryDocumentStore();
      var calls = 0;
      final svc = StorefrontShopService(
        store: store,
        baseUrl: 'https://shop.test',
        client: MockClient((req) async {
          calls++;
          expect(req.url.path, '/products.json');
          return http.Response(fixture(), 200);
        }),
      );
      expect(await svc.cached(), isNull);
      final live = await svc.fetch();
      expect(live.products, hasLength(4));
      expect(live.stale, isFalse);
      await Future<void>.delayed(Duration.zero);
      final cached = await svc.cached();
      expect(cached!.products, hasLength(4));
      expect(cached.stale, isTrue);
      expect(calls, 1);
    });

    test('429 is reported as rate-limited', () async {
      final svc = StorefrontShopService(
        store: MemoryDocumentStore(),
        client: MockClient(
          (_) async => http.Response('local_rate_limited', 429),
        ),
      );
      expect(
        svc.fetch(),
        throwsA(
          isA<ShopException>().having(
            (e) => e.rateLimited,
            'rateLimited',
            isTrue,
          ),
        ),
      );
    });

    test('garbage or empty responses never overwrite a good cache', () async {
      final store = MemoryDocumentStore();
      var good = true;
      final svc = StorefrontShopService(
        store: store,
        client: MockClient(
          (_) async => good
              ? http.Response(fixture(), 200)
              : http.Response('<html>', 200),
        ),
      );
      await svc.fetch();
      await Future<void>.delayed(Duration.zero);
      good = false;
      await expectLater(svc.fetch(), throwsA(isA<ShopException>()));
      expect((await svc.cached())!.products, hasLength(4));
    });
  });

  group('ShopController', () {
    ShopController make(ShopService s, {List<Uri>? opened}) => ShopController(
      service: s,
      telemetry: newTelemetry(),
      opener: (u) async {
        opened?.add(u);
        return true;
      },
    );

    // No catalogue ships with these services, so each test sees only the
    // store and the phone's cache (the bundled one has its own tests in
    // shop_fallback_test.dart).
    ShopService serviceWith(MockClient c, [MemoryDocumentStore? store]) =>
        StorefrontShopService(
          store: store ?? MemoryDocumentStore(),
          client: c,
          loadBundled: () async => '{"products": []}',
        );

    test('loads products and groups them into categories', () async {
      final shop = make(
        serviceWith(MockClient((_) async => http.Response(fixture(), 200))),
      );
      await shop.start();
      expect(shop.products, hasLength(4));
      expect(shop.featured.first.handle, 'boost-n-inflate-pro');
      shop.setCategory(ShopCategory.starters);
      expect(
        shop.visible.map((p) => p.handle),
        contains('boost-n-inflate-pro'),
      );
      shop.setCategory(ShopCategory.all);
      shop.setQuery('charger');
      expect(shop.visible.single.handle, 'bluetooth-car-charger');
    });

    test(
      'rate-limited with a cache keeps showing products, no error',
      () async {
        final store = MemoryDocumentStore();
        await serviceWith(
          MockClient((_) async => http.Response(fixture(), 200)),
          store,
        ).fetch();
        await Future<void>.delayed(Duration.zero);
        final shop = make(
          serviceWith(MockClient((_) async => http.Response('x', 429)), store),
        );
        await shop.start();
        await shop.refresh(force: true);
        expect(shop.products, hasLength(4));
        expect(shop.error, isNull);
        expect(shop.stale, isTrue);
      },
    );

    test('with no cache, no network and nothing bundled the user sees a calm '
        'error', () async {
      final shop = make(
        serviceWith(
          MockClient((_) async => throw const SocketException('offline')),
        ),
      );
      await shop.start();
      expect(shop.hasProducts, isFalse);
      expect(shop.error, isNotNull);
      expect(shop.loading, isFalse);
    });

    test(
      'outbound links carry attribution and a real cart permalink',
      () async {
        final opened = <Uri>[];
        final shop = make(
          serviceWith(MockClient((_) async => http.Response(fixture(), 200))),
          opened: opened,
        );
        await shop.start();
        final p = shop.byHandle('boost-n-inflate-pro')!;
        await shop.buy(p, p.firstVariant, placement: 'featured');
        final u = opened.single;
        expect(u.host, 'mygaragehero.com');
        expect(u.path, '/cart/${p.firstVariant.id}:1');
        expect(u.queryParameters['utm_source'], 'garage_hero_iq_app');
        expect(u.queryParameters['utm_campaign'], 'featured');
        await shop.openProduct(p);
        expect(opened.last.path, '/products/boost-n-inflate-pro');
      },
    );

    test(
      'recommends a jump starter only when the car reports a weak battery',
      () async {
        final shop = make(
          serviceWith(MockClient((_) async => http.Response(fixture(), 200))),
        );
        await shop.start();
        expect(
          shop.recommend(),
          isEmpty,
          reason: 'no reading => no suggestion',
        );
        expect(shop.recommend(batteryV: 14.1, rpm: 800), isEmpty);
        expect(shop.recommend(batteryV: 12.7, rpm: 0), isEmpty);
        final low = shop.recommend(batteryV: 12.0, rpm: 0);
        expect(low.single.product.handle, 'boost-n-inflate-pro');
        expect(low.single.reason, contains('12.0 V'));
        expect(shop.recommend(batteryV: 12.5, rpm: 900), isNotEmpty);
      },
    );
  });
}

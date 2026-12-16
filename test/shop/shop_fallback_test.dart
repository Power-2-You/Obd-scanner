import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/shop/product.dart';
import 'package:my_garage_hero_iq/shop/shop_controller.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

String fixture() =>
    File('test/fixtures/products_fixture.json').readAsStringSync();

/// A store whose answer the test changes as it goes, counting every request.
class _Store {
  int requests = 0;

  /// 200 with the fixture, 429 (rate-limited), or anything else.
  int status = 200;
  bool offline = false;

  MockClient get client => MockClient((_) async {
    requests++;
    if (offline) throw const SocketException('offline');
    return http.Response(status == 200 ? fixture() : 'busy', status);
  });
}

void main() {
  late _Store web;
  late MemoryDocumentStore phone;
  var bundleReads = 0;

  StorefrontShopService service({String? bundle}) => StorefrontShopService(
    store: phone,
    client: web.client,
    loadBundled: () async {
      bundleReads++;
      return bundle ?? fixture();
    },
  );

  ShopController controller(ShopService s) => ShopController(
    service: s,
    telemetry: Telemetry(log: DiagnosticLog()),
  );

  setUp(() {
    web = _Store();
    phone = MemoryDocumentStore();
    bundleReads = 0;
  });

  // The asset is refreshed from the live store before each release
  // (APP_STORE.md), so these check what it must be, not what it holds today.
  test('the asset that ships with the app is a storefront feed the Shop can '
      'show, and is declared', () async {
    final s = StorefrontShopService(
      store: phone,
      client: web.client,
      loadBundled: () async =>
          File(StorefrontShopService.bundledAsset).readAsStringSync(),
    );
    final c = await s.bundled();
    expect(c, isNotNull, reason: 'it parses');
    expect(c!.products, isNotEmpty);
    for (final p in c.products) {
      expect(p.bundled, isTrue, reason: p.handle);
      expect(p.onSale, isFalse, reason: '${p.handle}: no sale from a copy');
      expect(p.available, isTrue, reason: '${p.handle}: never "sold out"');
    }
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('- ${StorefrontShopService.bundledAsset}'),
      reason: 'declared, so it is in the app bundle',
    );
  });

  group('first launch with no saved catalogue', () {
    test(
      'offline, the Shop shows the bundled catalogue, marked as such',
      () async {
        web.offline = true;
        final shop = controller(service());
        await shop.start();

        expect(shop.hasProducts, isTrue);
        expect(shop.bundled, isTrue);
        expect(shop.stale, isTrue);
        expect(shop.error, isNull, reason: 'not an empty error page');
        expect(shop.fetchedAt, isNull, reason: 'it was never fetched');
        expect(shop.products.every((p) => p.bundled), isTrue);
        shop.dispose();
      },
    );

    test('rate-limited (429), the bundled catalogue is shown too', () async {
      web.status = 429;
      final shop = controller(service());
      await shop.start();
      expect(shop.bundled, isTrue);
      expect(shop.error, isNull);
      shop.dispose();
    });

    test(
      'an old copy never claims a sale or that something is sold out',
      () async {
        web.offline = true;
        final shop = controller(service());
        await shop.start();
        // In the recorded feed this one is on sale, $199 down from $309.
        final base = shop.byHandle(
          'boost-n-inflate-portable-jump-starter-tyre-inflator',
        )!;
        expect(base.onSale, isFalse);
        expect(base.discountPercent, isNull);
        expect(base.minPrice, 199);
        expect(shop.products.every((p) => p.available), isTrue);
        shop.dispose();
      },
    );

    test('it is never saved as the phone’s catalogue', () async {
      web.offline = true;
      final s = service();
      final shop = controller(s);
      await shop.start();
      await Future<void>.delayed(Duration.zero);
      expect(await s.cached(), isNull);
      shop.dispose();
    });

    test('with a working store it is never read', () async {
      final shop = controller(service());
      await shop.start();
      expect(shop.bundled, isFalse);
      expect(shop.stale, isFalse);
      expect(shop.products.any((p) => p.bundled), isFalse);
      expect(bundleReads, 0);
      shop.dispose();
    });

    test(
      'a catalogue saved on the phone is preferred to the bundled one',
      () async {
        await service().fetch();
        await Future<void>.delayed(Duration.zero);
        web.offline = true;
        final shop = controller(service());
        await shop.start();
        expect(shop.hasProducts, isTrue);
        expect(shop.bundled, isFalse);
        expect(shop.stale, isTrue);
        expect(bundleReads, 0);
        shop.dispose();
      },
    );

    test('with nothing bundled the calm error remains', () async {
      web.offline = true;
      final shop = controller(service(bundle: 'not json'));
      await shop.start();
      expect(shop.hasProducts, isFalse);
      expect(shop.error, isNotNull);
      expect(shop.bundled, isFalse);
      shop.dispose();
    });

    test('a service without a bundled catalogue keeps the error', () async {
      final shop = controller(const UnavailableShopService());
      await shop.start();
      expect(shop.hasProducts, isFalse);
      expect(shop.error, isNotNull);
      shop.dispose();
    });
  });

  group('opening the Shop again', () {
    test('after a failure it asks the store again, and the live catalogue '
        'replaces the bundled one', () async {
      web.offline = true;
      final shop = controller(service());
      await shop.start();
      expect(shop.bundled, isTrue);
      expect(web.requests, 1);

      web.offline = false;
      await shop.start(); // the Shop tab is opened
      expect(web.requests, 2);
      expect(shop.bundled, isFalse);
      expect(shop.stale, isFalse);
      expect(shop.products.any((p) => p.bundled), isFalse);
      // The sale is real again, from the store itself.
      expect(
        shop
            .byHandle('boost-n-inflate-portable-jump-starter-tyre-inflator')!
            .onSale,
        isTrue,
      );
      shop.dispose();
    });

    test('with no bundled catalogue an error page also recovers', () async {
      web.offline = true;
      final shop = controller(service(bundle: '{}'));
      await shop.start();
      expect(shop.error, isNotNull);

      web.offline = false;
      await shop.start();
      expect(web.requests, 2);
      expect(shop.error, isNull);
      expect(shop.hasProducts, isTrue);
      shop.dispose();
    });

    test('during the store’s rate-limit pause it does not ask again', () async {
      web.status = 429;
      final shop = controller(service());
      await shop.start();
      expect(web.requests, 1);
      await shop.start();
      await shop.start();
      expect(web.requests, 1, reason: 'the 2-minute pause is respected');
      // Pulling down to refresh is a deliberate retry.
      web.status = 200;
      await shop.refresh(force: true);
      expect(web.requests, 2);
      expect(shop.bundled, isFalse);
      shop.dispose();
    });

    test('a recent live catalogue is not fetched again', () async {
      final shop = controller(service());
      await shop.start();
      await shop.start();
      await shop.start();
      expect(web.requests, 1);
      shop.dispose();
    });

    test(
      'a call while the first is still loading starts nothing new',
      () async {
        final shop = controller(service());
        final first = shop.start();
        final second = shop.start();
        await Future.wait([first, second]);
        expect(web.requests, 1);
        expect(shop.hasProducts, isTrue);
        shop.dispose();
      },
    );
  });

  test('a suggestion equals another for the same product and reason', () {
    final p = Product.fromShopify(
      Map<String, dynamic>.from(
        (jsonDecode(fixture()) as Map)['products'][0] as Map,
      ),
    )!;
    expect(ShopPick(p, 'a'), ShopPick(p, 'a'));
    expect(ShopPick(p, 'a').hashCode, ShopPick(p, 'a').hashCode);
    expect(ShopPick(p, 'a'), isNot(ShopPick(p, 'b')));
  });

  testWidgets('in the app, the bundled asset loads from the app bundle', (
    tester,
  ) async {
    // The real loader, through the real asset bundle.
    final s = StorefrontShopService(
      store: MemoryDocumentStore(),
      client: MockClient((_) async => http.Response('', 500)),
    );
    final c = await tester.runAsync(s.bundled);
    expect(c, isNotNull);
    expect(c!.bundled, isTrue);
    expect(c.products, isNotEmpty);
  });
}

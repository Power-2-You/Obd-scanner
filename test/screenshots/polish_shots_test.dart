import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/account/auth_service.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_screen.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_profile_screen.dart';
import 'package:my_garage_hero_iq/presentation/customer/profile_nudge.dart';
import 'package:my_garage_hero_iq/presentation/customer/register_product_screen.dart';
import 'package:my_garage_hero_iq/presentation/developer/developer_screen.dart';
import 'package:my_garage_hero_iq/shop/product.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:provider/provider.dart';

import '../widget/app_flow_test.dart' show NoRadioGateway, settle, shutdown;
import '../widget/customer_ui_support.dart';
import 'screenshot_support.dart';

/// Renders onboarding, connect, shop, the customer screens and the splash to
/// build/screenshots/polish-*.png (see screenshot_support.dart). Skipped
/// unless --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  void phone(WidgetTester tester, {Size points = const Size(393, 852)}) {
    tester.view.physicalSize = points * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  void largeText(WidgetTester tester) {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<AppServices> start(
    WidgetTester tester, {
    BleGateway? gateway,
    ShopService? shop,
    bool splash = false,
  }) async {
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: gateway ?? NoRadioGateway(),
      shopService: shop ?? _FixtureShop(),
    );
    await tester.pumpWidget(MghApp(services: s, showSplash: splash));
    await tester.pump();
    return s;
  }

  // Stopping a scan finishes on the real event loop (a cancelled stream's
  // future belongs to the root zone), so give it a real moment.
  Future<void> realTick(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }

  // Photos decode on the engine, outside the test's fake clock.
  Future<void> letImagesLoad(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> walkOnboarding(WidgetTester tester, String prefix) async {
    await settle(tester, steps: 12);
    await letImagesLoad(tester);
    await captureScreen(tester, '$prefix-1');
    for (var page = 2; page <= 4; page++) {
      await tester.tap(find.text('Continue'));
      await settle(tester, steps: 12);
      await letImagesLoad(tester);
      await captureScreen(tester, '$prefix-$page');
    }
  }

  testWidgets('onboarding', (tester) async {
    phone(tester);
    final s = await start(tester);
    await walkOnboarding(tester, 'polish-onboarding');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('onboarding on a small phone at 200% text', (tester) async {
    largeText(tester);
    addTearDown(tester.view.reset);
    final s = await start(tester);
    await walkOnboarding(tester, 'polish-onboarding-200');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('onboarding on an iPhone SE', (tester) async {
    phone(tester, points: const Size(375, 667));
    final s = await start(tester);
    await walkOnboarding(tester, 'polish-onboarding-se');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('splash', (tester) async {
    phone(tester);
    final s = await start(tester, splash: true);
    await tester.pump(const Duration(milliseconds: 700));
    await captureScreen(tester, 'polish-splash-mid');
    await tester.pump(const Duration(milliseconds: 1250));
    await captureScreen(tester, 'polish-splash-end');
    await settle(tester, steps: 12);
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('connect: search, devices, progress, help', (tester) async {
    phone(tester);
    final radio = _ShotRadio();
    final s = await start(tester, gateway: radio);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    unawaited(ConnectScreen.open(tester.element(find.byType(Scaffold).first)));
    await settle(tester, steps: 12);
    await letImagesLoad(tester);
    await captureScreen(tester, 'polish-connect-idle');

    await tester.tap(find.text('Search for scanners'));
    await tester.pump(const Duration(milliseconds: 600));
    await captureScreen(tester, 'polish-connect-scanning');
    radio.announce();
    await settle(tester, steps: 6);
    await captureScreen(tester, 'polish-connect-devices');

    // A scanner that never answers: the first step stays in progress.
    radio.gate = Completer<void>();
    await tester.tap(find.text('OBDII').first);
    await realTick(tester);
    await settle(tester, steps: 8);
    await captureScreen(tester, 'polish-connect-progress');

    s.connection.disconnect();
    radio.gate!.complete();
    await settle(tester, steps: 8);
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('connect: failed with help open', (tester) async {
    phone(tester);
    final radio = _ShotRadio()..fail = true;
    final s = await start(tester, gateway: radio);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    unawaited(ConnectScreen.open(tester.element(find.byType(Scaffold).first)));
    await settle(tester, steps: 12);
    await tester.tap(find.text('Search for scanners'));
    await tester.pump(const Duration(milliseconds: 600));
    radio.announce();
    await settle(tester, steps: 6);
    await tester.tap(find.text('OBDII').first);
    await realTick(tester);
    await settle(tester, steps: 20);
    await captureScreen(tester, 'polish-connect-failed');
    final help = find.text('Can\'t connect?');
    if (help.evaluate().isNotEmpty) {
      await tester.ensureVisible(help);
      await tester.tap(help);
      await settle(tester, steps: 8);
      await captureScreen(tester, 'polish-connect-help');
    }
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('connect: no radio, then the demo', (tester) async {
    phone(tester);
    final s = await start(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    unawaited(ConnectScreen.open(tester.element(find.byType(Scaffold).first)));
    await settle(tester, steps: 12);
    await captureScreen(tester, 'polish-connect-demo-hero');
    await tester.tap(find.text('Try the demo IQ'));
    await settle(tester, steps: 8);
    await captureScreen(tester, 'polish-connect-demo-sheet');
    await tester.tap(find.text('Healthy car – short drive'));
    await settle(tester, steps: 30);
    await captureScreen(tester, 'polish-connect-ready');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('connect at 200% text', (tester) async {
    largeText(tester);
    addTearDown(tester.view.reset);
    final radio = _ShotRadio();
    final s = await start(tester, gateway: radio);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    unawaited(ConnectScreen.open(tester.element(find.byType(Scaffold).first)));
    await settle(tester, steps: 12);
    await captureScreen(tester, 'polish-connect-idle-200');
    await tester.ensureVisible(find.text('Search for scanners'));
    await tester.pump();
    await tester.tap(find.text('Search for scanners'));
    await tester.pump(const Duration(milliseconds: 600));
    radio.announce();
    await settle(tester, steps: 6);
    await tester.ensureVisible(find.text('OBDII'));
    await settle(tester, steps: 6);
    await captureScreen(tester, 'polish-connect-devices-200');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('shop and product detail', (tester) async {
    phone(tester);
    debugNetworkImageHttpClientProvider = _PictureClient.new;
    final s = await start(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    await tester.tap(find.text('Shop').last);
    await settle(tester, steps: 16);
    await letImagesLoad(tester);
    await captureScreen(tester, 'polish-shop');
    await tester.drag(find.byType(Scrollable).at(1), const Offset(0, -640));
    await settle(tester, steps: 10);
    await letImagesLoad(tester);
    await captureScreen(tester, 'polish-shop-grid');
    await tester.tap(find.text("Boost N' Inflate Pro").last);
    await settle(tester, steps: 16);
    await letImagesLoad(tester);
    await captureScreen(tester, 'polish-product');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await settle(tester, steps: 10);
    await captureScreen(tester, 'polish-product-scrolled');
    await shutdown(tester, s);
    debugNetworkImageHttpClientProvider = null;
  }, skip: skipScreenshots);

  testWidgets('shop at 200% text', (tester) async {
    largeText(tester);
    addTearDown(tester.view.reset);
    debugNetworkImageHttpClientProvider = _PictureClient.new;
    final s = await start(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    await tester.tap(find.text('Shop').last);
    await settle(tester, steps: 16);
    await letImagesLoad(tester);
    await captureScreen(tester, 'polish-shop-200');
    await shutdown(tester, s);
    debugNetworkImageHttpClientProvider = null;
  }, skip: skipScreenshots);

  testWidgets('profile and register product', (tester) async {
    phone(tester);
    debugNetworkImageHttpClientProvider = _PictureClient.new;
    final kit = await UiKit.create();
    await kit.repo.registerProduct(
      productName: "Boost N' Inflate IQ",
      purchaseDate: DateTime(2026, 9, 12),
    );
    await kit.mount(tester, const CustomerProfileScreen());
    await settle(tester, steps: 12);
    await captureScreen(tester, 'polish-profile');
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await settle(tester, steps: 8);
    await captureScreen(tester, 'polish-profile-scrolled');
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await settle(tester, steps: 8);
    await captureScreen(tester, 'polish-profile-bottom');

    await kit.mount(tester, const RegisterProductScreen());
    await settle(tester, steps: 16);
    await letImagesLoad(tester);
    await captureScreen(tester, 'polish-register');
    await kit.finish(tester);
    debugNetworkImageHttpClientProvider = null;
  }, skip: skipScreenshots);

  testWidgets('profile without accounts, and the profile nudge', (
    tester,
  ) async {
    // The build has no cloud backend: no accounts, so no email or text
    // choices to offer.
    final offline = AccountController(const OfflineAuthService());
    Widget withoutAccounts(Widget child) =>
        ChangeNotifierProvider<AccountController>.value(
          value: offline,
          child: child,
        );
    for (final (big, suffix) in [(false, ''), (true, '-200')]) {
      if (big) {
        largeText(tester);
      } else {
        phone(tester);
      }
      final kit = await UiKit.create();
      final textScale = big ? 2.0 : 1.0;
      await kit.mount(
        tester,
        withoutAccounts(const CustomerProfileScreen()),
        textScale: textScale,
      );
      await settle(tester, steps: 12);
      await tester.scrollUntilVisible(
        find.text('Communication preferences'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -160));
      await settle(tester, steps: 8);
      await captureScreen(tester, 'polish-profile-offline$suffix');

      // "Register your IQ" with its two equal choices.
      await kit.mount(
        tester,
        listPage(const ProfileNudgeCard()),
        textScale: textScale,
      );
      await settle(tester, steps: 12);
      await captureScreen(tester, 'polish-nudge$suffix');
      await kit.finish(tester);
    }
    offline.dispose();
  }, skip: skipScreenshots);

  testWidgets('developer', (tester) async {
    phone(tester);
    final s = await start(tester);
    await s.settings.completeOnboarding();
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 30);
    unawaited(
      DeveloperScreen.open(tester.element(find.byType(Scaffold).first)),
    );
    await settle(tester, steps: 12);
    await captureScreen(tester, 'polish-developer');
    await shutdown(tester, s);
  }, skip: skipScreenshots);
}

/// The recorded storefront feed.
class _FixtureShop implements ShopService {
  @override
  Future<Catalogue?> cached() async => null;

  @override
  Future<Catalogue> fetch() async {
    final j = jsonDecode(
      File('test/fixtures/products_fixture.json').readAsStringSync(),
    ) as Map;
    return Catalogue(
      products: [
        for (final p in j['products'] as List)
          ?Product.fromShopify(Map<String, dynamic>.from(p as Map)),
      ],
      fetchedAt: DateTime.now(),
    );
  }
}

/// A radio that finds three nearby devices when asked, and whose connections
/// can be held open ([gate]) or refused ([fail]).
class _ShotRadio extends NoRadioGateway {
  final _hits = StreamController<BleScanHit>.broadcast();
  Completer<void>? gate;
  bool fail = false;

  void announce() {
    for (final h in const [
      BleScanHit(
        deviceId: 'C1D2E3F4-0001',
        name: 'OBDII',
        rssi: -58,
        serviceUuids: ['0000fff0-0000-1000-8000-00805f9b34fb'],
        manufacturerIds: [],
      ),
      BleScanHit(
        deviceId: 'C1D2E3F4-0002',
        name: 'Vgate iCar Pro',
        rssi: -76,
        serviceUuids: [],
        manufacturerIds: [],
      ),
      BleScanHit(
        deviceId: 'C1D2E3F4-0003',
        name: 'JBL Flip 5',
        rssi: -84,
        serviceUuids: [],
        manufacturerIds: [],
      ),
    ]) {
      _hits.add(h);
    }
  }

  @override
  Future<BleAvailability> availability() async => BleAvailability.poweredOn;

  @override
  Stream<BleScanHit> get scanResults => _hits.stream;

  @override
  Future<void> connect(
    String deviceId, {
    Duration timeout = Duration.zero,
  }) async {
    final g = gate;
    if (g != null) await g.future;
    if (fail) {
      throw const TransportException(
        TransportFailure.timeout,
        'The scanner did not answer. Make sure it is plugged in and the '
        'ignition is on.',
      );
    }
    throw UnsupportedError('no radio');
  }
}

/// Serves the app icon for every product photo, so the shop's layout can be
/// judged without the network.
class _PictureClient implements HttpClient {
  static final Uint8List _bytes = File('assets/brand/app_icon_1024.png')
      .readAsBytesSync();

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _PictureRequest(_bytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PictureRequest implements HttpClientRequest {
  _PictureRequest(this.bytes);
  final Uint8List bytes;

  @override
  final HttpHeaders headers = _NoHeaders();

  @override
  Future<HttpClientResponse> close() async => _PictureResponse(bytes);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PictureResponse extends Stream<List<int>> implements HttpClientResponse {
  _PictureResponse(this.bytes);
  final Uint8List bytes;

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_screen.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_profile_screen.dart';
import 'package:my_garage_hero_iq/presentation/customer/profile_nudge.dart';
import 'package:my_garage_hero_iq/presentation/customer/register_product_screen.dart';
import 'package:my_garage_hero_iq/presentation/developer/developer_screen.dart';
import 'package:my_garage_hero_iq/presentation/shop/shop_screen.dart';
import 'package:my_garage_hero_iq/shop/product.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/ble/ble_gateway.dart';
import 'package:my_garage_hero_iq/transport/obd_transport.dart';

import '../support/simulator/simulated_transport.dart';

import 'package:provider/provider.dart';

import '../transport/fake_ble.dart';
import '../widget/app_flow_test.dart' show NoRadioGateway, settle, shutdown;
import '../widget/customer_ui_support.dart';
import 'screenshot_support.dart';

/// Renders onboarding, connect, shop, and the customer screens to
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
  }) async {
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: gateway ?? NoRadioGateway(),
      shopService: shop ?? _FixtureShop(),
    );
    await tester.pumpWidget(MghApp(services: s));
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
    await tester.tap(find.text('Continue'));
    await settle(tester, steps: 12);
    await captureScreen(tester, '$prefix-2');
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
    await settle(tester, steps: 6);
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
    final help = find.text('Can’t connect?');
    if (help.evaluate().isNotEmpty) {
      await tester.ensureVisible(help);
      await tester.tap(help);
      await settle(tester, steps: 8);
      await captureScreen(tester, 'polish-connect-help');
    }
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('connect: nothing found, Bluetooth off, a known scanner', (
    tester,
  ) async {
    phone(tester);
    final radio = _ShotRadio();
    final s = await start(tester, gateway: radio);
    await s.settings.completeOnboarding();
    await s.settings.rememberDevice(
      const SavedDevice(
        kind: TransportKind.bleElm327,
        id: 'C1D2E3F4-0001',
        name: 'OBDII',
      ),
    );
    await settle(tester, steps: 6);
    unawaited(ConnectScreen.open(tester.element(find.byType(Scaffold).first)));
    await settle(tester, steps: 12);
    await captureScreen(tester, 'polish-connect-known');
    await tester.tap(find.text('Search for scanners'));
    await settle(tester, steps: 6);
    await tester.tap(find.text('Stop searching'));
    await realTick(tester);
    await settle(tester, steps: 8);
    await captureScreen(tester, 'polish-connect-nothing-found');
    radio.state = BleAvailability.poweredOff;
    await tester.tap(find.text('Search again'));
    await realTick(tester);
    await settle(tester, steps: 8);
    await captureScreen(tester, 'polish-connect-bluetooth-off');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('connect: checking the scanner, then ignition off', (
    tester,
  ) async {
    phone(tester);
    // Connects, but never answers: held at the second step.
    final radio = FakeBleGateway(services: elmProfileServices());
    final s = await start(tester, gateway: radio);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    unawaited(ConnectScreen.open(tester.element(find.byType(Scaffold).first)));
    await settle(tester, steps: 12);
    unawaited(
      s.connection.connectSavedBle(
        const SavedDevice(
          kind: TransportKind.bleElm327,
          id: 'C1D2E3F4-0001',
          name: 'OBDII',
        ),
      ),
    );
    await realTick(tester);
    await settle(tester, steps: 5);
    await captureScreen(tester, 'polish-connect-checking');
    await shutdown(tester, s);

    // The state a car with its ignition off leaves the connection in.
    s.connection
      ..phase = ConnectionPhase.noVehicle
      ..steps = [
        for (final (i, step) in s.connection.steps.indexed)
          ConnectionStep(step.title)
            ..state = i < 3 ? ProgressState.done : ProgressState.failed,
      ];
    s.connection.notifyListeners();
    await settle(tester, steps: 8);
    await captureScreen(tester, 'polish-connect-ignition-off');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('connect: no radio, then connected', (tester) async {
    phone(tester);
    final s = await start(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    unawaited(ConnectScreen.open(tester.element(find.byType(Scaffold).first)));
    await settle(tester, steps: 12);
    await captureScreen(tester, 'polish-connect-no-radio');
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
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
    unawaited(s.shop.refresh(force: true));
    await settle(tester, steps: 6);
    unawaited(
      Navigator.of(tester.element(find.byType(Scaffold).first)).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: ShopScreen()),
        ),
      ),
    );
    await settle(tester, steps: 16);
    await letImagesLoad(tester);
    await captureScreen(tester, 'polish-shop');
    await tester.drag(
      find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
      const Offset(0, -640),
    );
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
    unawaited(s.shop.refresh(force: true));
    await settle(tester, steps: 6);
    unawaited(
      Navigator.of(tester.element(find.byType(Scaffold).first)).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: ShopScreen()),
        ),
      ),
    );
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
  BleAvailability state = BleAvailability.poweredOn;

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
  Future<BleAvailability> availability() async => state;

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

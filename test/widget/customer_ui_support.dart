import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/cloud/sync_controller.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/customer/customer_repository.dart';
import 'package:my_garage_hero_iq/customer/customer_sync.dart';
import 'package:my_garage_hero_iq/customer/lead_service.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/shop/product.dart';
import 'package:my_garage_hero_iq/shop/shop_controller.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';

import '../cloud/fakes.dart' show FakeCloud;
import '../customer/support.dart';
import 'app_flow_test.dart' show NoRadioGateway;

/// The shop catalogue from the recorded storefront feed, or a failure.
class FixtureShop implements ShopService {
  FixtureShop({this.fail = false});
  final bool fail;

  @override
  Future<Catalogue?> cached() async => null;

  @override
  Future<Catalogue> fetch() async {
    if (fail) throw const ShopException('Could not reach mygaragehero.com.');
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

/// A scanner link the test can switch on and off.
class FakeConnection extends ConnectionController {
  FakeConnection(SettingsRepository settings)
    : super(
        gateway: NoRadioGateway(),
        settings: settings,
        log: DiagnosticLog(),
        telemetry: Telemetry(log: DiagnosticLog()),
      );

  bool _ready = false;

  @override
  bool get isReady => _ready;

  void update({bool? ready}) {
    _ready = ready ?? _ready;
    notifyListeners();
  }
}

/// Phone-sized view, animations off (as the other widget tests do).
void useView(WidgetTester tester, {double width = 390, double height = 844}) {
  tester.view.physicalSize = Size(width * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// Everything the customer screens read, wired the way the app wires it.
class UiKit {
  UiKit._({
    required this.h,
    required this.remote,
    required this.lead,
    required this.shop,
    required this.settings,
    required this.connection,
    required this.sync,
  });

  final Harness h;
  final FakeLeadRemote remote;
  final LeadService lead;
  final ShopController shop;
  final SettingsRepository settings;
  final FakeConnection connection;

  /// The garage backup, as Settings shows it.
  final SyncController sync;

  CustomerRepository get repo => h.customer;
  List<String> get events => h.sink.names.toList();

  static Future<UiKit> create({
    bool catalogue = true,
    bool onboarded = true,
  }) async {
    final store = MemoryDocumentStore();
    final h = await Harness.create(
      store: store,
      clock: TestClock(DateTime.now()),
    );
    final remote = FakeLeadRemote();
    final settings = SettingsRepository(MemoryDocumentStore());
    if (onboarded) await settings.completeOnboarding();
    return UiKit._(
      h: h,
      remote: remote,
      lead: LeadService(remote: remote, customer: h.customer),
      shop: ShopController(
        service: FixtureShop(fail: !catalogue),
        telemetry: Telemetry(log: DiagnosticLog()),
      ),
      settings: settings,
      connection: FakeConnection(settings),
      sync: SyncController(
        account: h.account,
        consent: h.consent,
        vehicles: VehicleRepository(store),
        history: HistoryRepository(store),
        gateway: FakeCloud(),
        store: store,
        debounce: const Duration(hours: 1),
      ),
    );
  }

  /// Signs in and lets the account link settle.
  Future<void> signIn(
    WidgetTester tester, [
    String email = 'tom@example.com',
  ]) async {
    await h.account.signIn(email, 'correct-horse');
    await tester.pump();
    await tester.pump();
  }

  /// The providers the real app puts above everything, around [home].
  Widget app(Widget home, {double textScale = 1}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<CustomerRepository>.value(value: h.customer),
        ChangeNotifierProvider<CustomerSync>.value(value: h.sync),
        ChangeNotifierProvider<ConsentRepository>.value(value: h.consent),
        ChangeNotifierProvider<AccountController>.value(value: h.account),
        ChangeNotifierProvider<ShopController>.value(value: shop),
        ChangeNotifierProvider<SettingsRepository>.value(value: settings),
        ChangeNotifierProvider<ConnectionController>.value(value: connection),
        ChangeNotifierProvider<SyncController>.value(value: sync),
        Provider<LeadService>.value(value: lead),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    );
  }

  Future<void> mount(
    WidgetTester tester,
    Widget home, {
    double textScale = 1,
  }) async {
    await tester.pumpWidget(app(home, textScale: textScale));
    await tester.pump();
  }

  /// Timers are checked before tear-downs run, so everything is stopped inside
  /// the test body.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    sync.dispose();
    lead.dispose();
    shop.dispose();
    connection.dispose();
    h.account.dispose();
    h.dispose();
  }
}

/// A page with [child] in a scrolling list, like the screens that host the
/// cards.
Widget listPage(Widget child) => Scaffold(
  body: ListView(padding: const EdgeInsets.all(20), children: [child]),
);

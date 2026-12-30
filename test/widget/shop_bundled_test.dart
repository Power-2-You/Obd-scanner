import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/account/auth_service.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/presentation/shop/shop_screen.dart';
import 'package:my_garage_hero_iq/shop/shop_controller.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:provider/provider.dart';

import 'customer_ui_support.dart' show FakeConnection, useView;

String _fixture() =>
    File('test/fixtures/products_fixture.json').readAsStringSync();

/// Live data the test sets by hand, and announces like a polling cycle does.
class _HandLive extends LiveDataController {
  _HandLive(ConnectionController connection)
    : super(
        connection: connection,
        settings: SettingsRepository(MemoryDocumentStore()),
        log: DiagnosticLog(),
      );

  double? volts;
  double? rpm;

  @override
  double? freshValue(int pid) => switch (pid) {
    Pids.moduleVoltage => volts,
    Pids.rpm => rpm,
    _ => null,
  };

  @override
  double? get freshAdapterVoltage => null;

  /// One reading arrives (the poller notifies twice per cycle).
  void reading() => notifyListeners();
}

/// The Shop with everything it reads, the way the app provides it.
class _Kit {
  _Kit({required bool storeUp}) {
    settings = SettingsRepository(MemoryDocumentStore());
    connection = FakeConnection(settings);
    live = _HandLive(connection);
    account = AccountController(const OfflineAuthService());
    shop = ShopController(
      service: StorefrontShopService(
        store: MemoryDocumentStore(),
        client: MockClient(
          (_) async => storeUp
              ? http.Response(_fixture(), 200)
              : throw const SocketException('offline'),
        ),
        loadBundled: () async => _fixture(),
      ),
      telemetry: Telemetry(log: DiagnosticLog()),
      opener: (uri) async {
        opened.add(uri);
        return true;
      },
    );
  }

  late final SettingsRepository settings;
  late final FakeConnection connection;
  late final _HandLive live;
  late final AccountController account;
  late final ShopController shop;
  final opened = <Uri>[];

  Widget app() => MultiProvider(
    providers: [
      ChangeNotifierProvider<ShopController>.value(value: shop),
      ChangeNotifierProvider<ConnectionController>.value(value: connection),
      ChangeNotifierProvider<LiveDataController>.value(value: live),
      ChangeNotifierProvider<AccountController>.value(value: account),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: const Scaffold(body: ShopScreen()),
    ),
  );

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    shop.dispose();
    live.dispose();
    connection.dispose();
    account.dispose();
  }
}

void main() {
  testWidgets('offline on first launch: the products that came with the app, '
      'clearly marked, and buying goes to the product page', (tester) async {
    useView(tester, height: 1600);
    final kit = _Kit(storeUp: false);
    await kit.shop.start();
    await tester.pumpWidget(kit.app());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('The shop is taking a breather'), findsNothing);
    final note = find.textContaining('these are the products that came with');
    expect(note, findsOneWidget);
    expect(find.textContaining('Prices may have changed'), findsOneWidget);
    // Read before any price: the note sits above the featured products.
    expect(
      tester.getTopLeft(note).dy,
      lessThan(tester.getTopLeft(find.text("Boost N' Inflate Pro").first).dy),
    );
    // No sale claims from an old copy.
    expect(find.textContaining('Save '), findsNothing);

    await tester.tap(find.text("Boost N' Inflate Pro").first);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.textContaining('This price is from when the app was made'),
      findsOneWidget,
    );
    // The button does not state a price that may be wrong.
    expect(find.text('Buy on our website'), findsOneWidget);
    expect(find.textContaining('Buy on mygaragehero.com ·'), findsNothing);

    await tester.tap(find.text('Buy on our website'));
    await tester.pump();
    expect(kit.opened.single.path, '/products/boost-n-inflate-pro');
    await kit.finish(tester);
  });

  testWidgets('with the store up, prices are the store’s and buying goes to '
      'the cart', (tester) async {
    useView(tester, height: 1600);
    final kit = _Kit(storeUp: true);
    await kit.shop.start();
    await tester.pumpWidget(kit.app());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('came with the app'), findsNothing);
    await tester.tap(find.text("Boost N' Inflate Pro").first);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('from when the app was made'), findsNothing);
    await tester.tap(find.textContaining('Buy on mygaragehero.com ·'));
    await tester.pump();
    expect(kit.opened.single.path, startsWith('/cart/'));
    await kit.finish(tester);
  });

  testWidgets('the hidden Shop tab rebuilds only when its suggestion changes, '
      'not for every reading', (tester) async {
    useView(tester, height: 1600);
    final kit = _Kit(storeUp: true);
    await kit.shop.start();
    kit.connection.update(ready: true);
    kit.live
      ..volts = 12.8
      ..rpm = 0;
    await tester.pumpWidget(kit.app());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('For your car'), findsNothing);

    var rebuilds = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is ShopScreen) rebuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    Future<void> cycles(int n) async {
      for (var i = 0; i < n; i++) {
        kit.live.reading();
        kit.live.reading();
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    await cycles(6);
    expect(rebuilds, 0, reason: 'a healthy battery suggests nothing');

    kit.live.volts = 12.0;
    await cycles(1);
    expect(rebuilds, 1);
    expect(find.text('For your car'), findsOneWidget);
    expect(find.textContaining('12.0 V'), findsOneWidget);

    // The same suggestion, worded the same: nothing to redraw.
    rebuilds = 0;
    kit.live.volts = 12.04;
    await cycles(6);
    expect(rebuilds, 0);

    // With no car connected there is nothing to base one on.
    kit.connection.update(ready: false);
    await tester.pump();
    expect(find.text('For your car'), findsNothing);
    debugOnRebuildDirtyWidget = null;
    await kit.finish(tester);
  });
}

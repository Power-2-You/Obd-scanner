import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/account/auth_service.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/cloud/sync_controller.dart';
import 'package:my_garage_hero_iq/core/config/app_config.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/account/legal_links.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_parts.dart';
import 'package:my_garage_hero_iq/presentation/developer/developer_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';

import '../cloud/fakes.dart';
import '../screenshots/screenshot_support.dart' show loadScreenshotFonts;
import '../widget/app_flow_test.dart' show NoRadioGateway;
import '../widget/customer_ui_support.dart' show useView;
import '../widget/shop_ui_test.dart' show FakeShop;

void main() {
  late List<Uri> opened;
  late LinkOpener before;

  setUp(() {
    opened = [];
    before = LegalLinks.opener;
    LegalLinks.opener = (uri) async {
      opened.add(uri);
      return true;
    };
  });
  tearDown(() => LegalLinks.opener = before);

  test('the support link is our contact page, tagged as coming from the '
      'app', () {
    expect(AppConfig.supportUrl, 'https://mygaragehero.com/pages/contact');
    final u = LegalLinks.support;
    expect(u.scheme, 'https');
    expect(u.host, 'mygaragehero.com');
    expect(u.path, '/pages/contact');
    expect(u.queryParameters, {
      'utm_source': 'garage_hero_iq_app',
      'utm_medium': 'app',
      'utm_campaign': 'support',
    });
  });

  testWidgets('a build without accounts still offers Help & support', (
    tester,
  ) async {
    useView(tester, height: 2000);
    final store = MemoryDocumentStore();
    final account = AccountController(const OfflineAuthService());
    final consent = ConsentRepository(store);
    final vehicles = VehicleRepository(store);
    final history = HistoryRepository(store);
    await Future.wait([consent.load(), vehicles.load(), history.load()]);
    final sync = SyncController(
      account: account,
      consent: consent,
      vehicles: vehicles,
      history: history,
      gateway: FakeCloud(),
      store: store,
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AccountController>.value(value: account),
          ChangeNotifierProvider<ConsentRepository>.value(value: consent),
          ChangeNotifierProvider<SyncController>.value(value: sync),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AccountScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Help & support'), findsOneWidget);
    expect(find.text('Opens our contact page in your browser'), findsOneWidget);
    expect(find.text('Connection log'), findsOneWidget);
    final row = find.ancestor(
      of: find.text('Help & support'),
      matching: find.byType(ListTile),
    );
    expect(tester.getSize(row).height, greaterThanOrEqualTo(44));
    // It says it leaves the app.
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.north_east_rounded)),
      findsOneWidget,
    );

    await tester.tap(find.text('Help & support'));
    await tester.pump();
    expect(opened.single, LegalLinks.support);

    await tester.pumpWidget(const SizedBox());
    sync.dispose();
    account.dispose();
  });

  testWidgets('at 200% text on a 320-point phone no row title breaks inside '
      'a word', (tester) async {
    // Measured with a real typeface: the blocky test font draws every letter
    // a full square wide, so no word longer than a few letters would fit.
    await tester.runAsync(loadScreenshotFonts);
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final store = MemoryDocumentStore();
    final account = AccountController(const OfflineAuthService());
    final consent = ConsentRepository(store);
    final vehicles = VehicleRepository(store);
    final history = HistoryRepository(store);
    await Future.wait([consent.load(), vehicles.load(), history.load()]);
    final sync = SyncController(
      account: account,
      consent: consent,
      vehicles: vehicles,
      history: history,
      gateway: FakeCloud(),
      store: store,
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AccountController>.value(value: account),
          ChangeNotifierProvider<ConsentRepository>.value(value: consent),
          ChangeNotifierProvider<SyncController>.value(value: sync),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AccountScreen(),
        ),
      ),
    );
    await tester.pump();

    for (final title in [
      'Your details',
      'Scanner warranty details',
      'Data & privacy',
      'Help & support',
      'Connection log',
      'Shop',
    ]) {
      final row = find.text(title);
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final text = tester.renderObject<RenderParagraph>(row);
      var start = 0;
      for (final word in title.split(' ')) {
        final lines = text
            .getBoxesForSelection(
              TextSelection(
                baseOffset: start,
                extentOffset: start + word.length,
              ),
            )
            .map((box) => box.top)
            .toSet();
        expect(lines, hasLength(1), reason: '"$word" of "$title"');
        start += word.length + 1;
      }
    }
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    sync.dispose();
    account.dispose();
  });

  testWidgets('Settings › Connection log opens the connection log', (
    tester,
  ) async {
    useView(tester, height: 2000);
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: NoRadioGateway(),
      shopService: FakeShop(),
    );
    await s.settings.completeOnboarding();
    await tester.pumpWidget(MghApp(services: s));
    await tester.pump(const Duration(milliseconds: 300));

    AccountScreen.open(tester.element(find.byType(Scaffold).first));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Connection log'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(DeveloperScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('the tips for a scanner that will not connect end with a way '
      'to reach us', (tester) async {
    useView(tester);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: ListView(children: const [ConnectTips()])),
      ),
    );
    await tester.pump();

    final row = find.text('Still stuck? Contact us');
    expect(row, findsOneWidget);
    expect(
      tester.getSemantics(row),
      isSemantics(isLink: true, hint: 'Opens in your browser'),
    );
    final tappable = find.ancestor(of: row, matching: find.byType(InkWell));
    expect(tester.getSize(tappable).height, greaterThanOrEqualTo(44));

    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    expect(opened.single, LegalLinks.support);
    handle.dispose();
  });

  testWidgets('the Bluetooth tip names the app as iOS Settings lists it', (
    tester,
  ) async {
    useView(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: ListView(children: const [ConnectTips()])),
      ),
    );
    await tester.pump();
    // CFBundleDisplayName in ios/Runner/Info.plist.
    expect(
      find.textContaining('Settings › Garage Hero IQ › Bluetooth'),
      findsOneWidget,
    );
    expect(find.textContaining('My Garage Hero IQ ›'), findsNothing);
  });
}

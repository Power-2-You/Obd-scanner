import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/account/privacy_screen.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_parts.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_screen.dart';
import 'package:my_garage_hero_iq/presentation/customer/profile_nudge.dart';
import 'package:my_garage_hero_iq/presentation/customer/register_product_screen.dart';
import 'package:my_garage_hero_iq/presentation/shop/product_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/shop/shop_screen.dart';
import 'package:my_garage_hero_iq/presentation/widgets/common.dart';
import 'package:my_garage_hero_iq/shop/shop_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/wifi/wifi_elm_transport.dart';

import '../cloud/fakes.dart';
import '../widget/app_flow_test.dart' show NoRadioGateway, settle, shutdown;
import '../widget/customer_ui_support.dart';
import '../widget/shop_ui_test.dart' show FakeShop;
import 'screenshot_support.dart';

/// Renders the Account rows for help and diagnostics, Data & privacy, the
/// Shop's bundled catalogue, the "saved on this phone" product wording and
/// the Connect screen's help to build/screenshots/support-*.png, at a
/// standard phone and at 200% text on a 320-point phone. Skipped unless
/// --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  // On an iPhone the theme asks for Apple's system font, which the test
  // engine does not have: draw it with Roboto too, so iPhone-only text can be
  // read in the render.
  setUpAll(() async {
    Directory? fonts;
    var dir = File(Platform.resolvedExecutable).parent;
    for (var i = 0; i < 6 && fonts == null; i++) {
      for (final c in [
        '${dir.path}/artifacts/material_fonts',
        '${dir.path}/material_fonts',
      ]) {
        if (Directory(c).existsSync()) fonts = Directory(c);
      }
      dir = dir.parent;
    }
    if (fonts == null) return;
    for (final family in ['CupertinoSystemDisplay', 'CupertinoSystemText']) {
      final loader = FontLoader(family);
      for (final f in [
        'Roboto-Regular.ttf',
        'Roboto-Medium.ttf',
        'Roboto-Bold.ttf',
      ]) {
        final bytes = File('${fonts.path}/$f').readAsBytesSync();
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
      await loader.load();
    }
  });

  /// (suffix, set up the view) for the two sizes every screen is shot at.
  final sizes = <(String, void Function(WidgetTester))>[
    (
      '',
      (tester) {
        tester.view.physicalSize = const Size(393, 852) * 3;
        tester.view.devicePixelRatio = 3;
      },
    ),
    (
      '-200',
      (tester) {
        tester.view.physicalSize = const Size(640, 1136);
        tester.view.devicePixelRatio = 2;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
      },
    ),
  ];

  void reset(WidgetTester tester) {
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  }

  Future<AppServices> app(
    WidgetTester tester, {
    bool cloud = false,
    ShopService? shop,
  }) async {
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: NoRadioGateway(),
      shopService: shop ?? FakeShop(),
      authService: cloud ? FakeAuth() : null,
      cloudGateway: cloud ? FakeCloud() : null,
    );
    await s.settings.completeOnboarding();
    await tester.pumpWidget(MghApp(services: s, showSplash: false));
    await settle(tester, steps: 6);
    return s;
  }

  /// Unmounts everything (so no route is left for the next size) and stops
  /// the services' timers.
  Future<void> close(WidgetTester tester, AppServices s) async {
    await shutdown(tester, s);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  }

  BuildContext shell(WidgetTester tester) =>
      tester.element(find.byType(Scaffold).first);

  /// The outermost list of [screen] (the tab shell keeps the other tabs'
  /// lists in the tree too).
  Finder listOf(Type screen) => find
      .descendant(of: find.byType(screen), matching: find.byType(Scrollable))
      .first;

  /// Scrolls [screen]'s own list by [dy] and lets it settle.
  Future<void> scroll(WidgetTester tester, double dy, Type screen) async {
    await tester.drag(listOf(screen), Offset(0, -dy));
    await settle(tester, steps: 6);
  }

  testWidgets('account: help and scanner diagnostics', (tester) async {
    addTearDown(() => reset(tester));
    for (final (suffix, size) in sizes) {
      size(tester);
      final s = await app(tester);
      unawaited(AccountScreen.open(shell(tester)));
      await settle(tester, steps: 10);
      await tester.scrollUntilVisible(
        find.text('Help & support'),
        200,
        scrollable: listOf(AccountScreen),
      );
      await settle(tester, steps: 4);
      await captureScreen(tester, 'support-account-help$suffix');
      await tester.scrollUntilVisible(
        find.text('Shop My Garage Hero'),
        200,
        scrollable: listOf(AccountScreen),
      );
      await settle(tester, steps: 4);
      await captureScreen(tester, 'support-account$suffix');
      await close(tester, s);
      reset(tester);
    }
  }, skip: skipScreenshots);

  testWidgets('data & privacy, offline and with a backend', (tester) async {
    addTearDown(() => reset(tester));
    for (final cloud in [false, true]) {
      for (final (suffix, size) in sizes) {
        size(tester);
        final s = await app(tester, cloud: cloud);
        unawaited(PrivacyScreen.open(shell(tester)));
        await settle(tester, steps: 10);
        final name = 'support-privacy${cloud ? '-cloud' : ''}$suffix';
        // The whole page, top to bottom, a little under a screen at a time.
        final position = tester
            .state<ScrollableState>(listOf(PrivacyScreen))
            .position;
        final step = position.viewportDimension - 120;
        for (var i = 1; i <= 24; i++) {
          await captureScreen(tester, '$name-$i');
          if (position.pixels >= position.maxScrollExtent) break;
          await scroll(tester, step, PrivacyScreen);
        }
        await close(tester, s);
        reset(tester);
      }
    }
  }, skip: skipScreenshots);

  testWidgets('shop: the catalogue that came with the app', (tester) async {
    addTearDown(() => reset(tester));
    String fixture() =>
        File('test/fixtures/products_fixture.json').readAsStringSync();
    for (final (suffix, size) in sizes) {
      size(tester);
      final s = await app(
        tester,
        shop: StorefrontShopService(
          store: MemoryDocumentStore(),
          client: MockClient((_) async => http.Response('busy', 429)),
          loadBundled: () async => fixture(),
        ),
      );
      await tester.tap(find.text('Shop').last);
      await settle(tester, steps: 12);
      await captureScreen(tester, 'support-shop-bundled$suffix');
      // At 200% the note fills the first screen: scroll to the products.
      if (suffix.isNotEmpty) await scroll(tester, 400, ShopScreen);
      final pro = find.text("Boost N' Inflate Pro").first;
      await tester.ensureVisible(pro);
      await settle(tester, steps: 2);
      await tester.tap(pro);
      await settle(tester, steps: 12);
      await captureScreen(tester, 'support-shop-bundled-detail$suffix');
      await scroll(tester, suffix.isEmpty ? 420 : 520, ProductDetailScreen);
      await captureScreen(tester, 'support-shop-bundled-detail-2$suffix');
      await close(tester, s);
      reset(tester);
    }
  }, skip: skipScreenshots);

  testWidgets('products saved on this phone', (tester) async {
    addTearDown(() => reset(tester));
    for (final (suffix, size) in sizes) {
      size(tester);
      final scale = suffix.isEmpty ? 1.0 : 2.0;
      // The view's text scale is replaced by the kit's own MediaQuery.
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      // The offer after a real connection, with a kit of its own: once shown
      // it starts the quiet period between prompts, which would hide the
      // nudge below.
      final first = await UiKit.create();
      await first.mount(
        tester,
        const CustomerMoments(child: Scaffold(body: SizedBox.expand())),
        textScale: scale,
      );
      first.connection.update(ready: true, demo: false);
      await settle(tester, steps: 16);
      await captureScreen(tester, 'support-moment$suffix');
      await first.finish(tester);

      final kit = await UiKit.create();
      await kit.mount(
        tester,
        listPage(const ProfileNudgeCard()),
        textScale: scale,
      );
      await settle(tester, steps: 8);
      await captureScreen(tester, 'support-nudge$suffix');

      await kit.mount(tester, const RegisterProductScreen(), textScale: scale);
      await settle(tester, steps: 8);
      await captureScreen(tester, 'support-add-product$suffix');
      await tester.tap(find.text("Boost N' Inflate IQ").first);
      await tester.pump();
      final save = find.widgetWithText(FilledButton, 'Save product');
      await tester.scrollUntilVisible(
        save,
        200,
        scrollable: listOf(RegisterProductScreen),
      );
      await tester.ensureVisible(save);
      await settle(tester, steps: 2);
      await captureScreen(tester, 'support-add-product-button$suffix');
      await tester.tap(save);
      await settle(tester, steps: 8);
      await captureScreen(tester, 'support-add-product-saved$suffix');
      await kit.finish(tester);
      reset(tester);
    }
  }, skip: skipScreenshots);

  testWidgets('connect: tips end with a way to reach us', (tester) async {
    addTearDown(() => reset(tester));
    for (final (suffix, size) in sizes) {
      size(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            appBar: AppBar(title: const Text('Connect')),
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: const [
                Disclosure(
                  title: 'Can\'t connect?',
                  icon: Icons.help_outline_rounded,
                  children: [ConnectTips()],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('Can\'t connect?'));
      await settle(tester, steps: 6);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -4000));
      await settle(tester, steps: 6);
      await captureScreen(tester, 'support-connect-tips$suffix');
      await tester.pumpWidget(const SizedBox());
      reset(tester);
    }
  }, skip: skipScreenshots);

  testWidgets(
    'connect: the Wi-Fi sheet on an iPhone',
    (tester) async {
      addTearDown(() => reset(tester));
      for (final (suffix, size) in sizes) {
        size(tester);
        final s = await app(tester);
        unawaited(ConnectScreen.open(shell(tester)));
        await settle(tester, steps: 10);
        final wifi = find.text('Wi-Fi scanner (advanced)');
        await tester.scrollUntilVisible(
          wifi,
          300,
          scrollable: listOf(ConnectScreen),
        );
        await tester.ensureVisible(wifi);
        await settle(tester, steps: 2);
        await tester.tap(wifi);
        await settle(tester, steps: 10);
        await captureScreen(tester, 'support-wifi-sheet$suffix');
        await close(tester, s);
        reset(tester);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    skip: skipScreenshots,
  );

  // A real connection attempt would open a socket, so this draws the Connect
  // screen's own progress card in the state a refused connection leaves it,
  // with the transport's own message.
  testWidgets(
    'connect: a Wi-Fi scanner that cannot be reached, on an iPhone',
    (tester) async {
      addTearDown(() => reset(tester));
      for (final (suffix, size) in sizes) {
        size(tester);
        final steps = [
          ConnectionStep('Connect to scanner')..state = ProgressState.failed,
          ConnectionStep('Identify scanner'),
          ConnectionStep('Initialise diagnostic session'),
          ConnectionStep('Detect vehicle protocol'),
        ];
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              appBar: AppBar(title: const Text('Connect your IQ')),
              body: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  ConnectionProgress(
                    deviceName: 'Wi-Fi scanner',
                    status: 'Connection failed',
                    steps: steps,
                    footer: InfoNote(
                      live: true,
                      text: WifiElmTransport.unreachableMessage(
                        WifiElmTransport.defaultHost,
                        WifiElmTransport.defaultPort,
                      ),
                      icon: Icons.error_outline,
                      color: BrandColors.danger,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await settle(tester, steps: 6);
        final help = find.textContaining('Local Network');
        expect(help, findsOneWidget);
        await captureScreen(tester, 'support-wifi-failed$suffix');
        // At 200% the message is below the steps.
        await tester.ensureVisible(help);
        await settle(tester, steps: 2);
        await captureScreen(tester, 'support-wifi-failed-message$suffix');
        await tester.pumpWidget(const SizedBox());
        reset(tester);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    skip: skipScreenshots,
  );
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_screen.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_moments.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_profile_screen.dart';
import 'package:my_garage_hero_iq/presentation/customer/register_product_screen.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/cockpit_card.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/presentation/shop/product_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/shop/shop_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../support/simulator/simulated_transport.dart';
import '../screenshots/screenshot_support.dart' show loadScreenshotFonts;
import 'app_flow_test.dart' show NoRadioGateway, settle, shutdown;
import 'shop_ui_test.dart' show FakeShop;

/// People who set iOS "Larger Text" to its maximum must still be able to use
/// every screen. A layout overflow is reported as an exception, so walking the
/// app at 200% on a small phone fails here rather than on someone's iPhone SE.
///
/// Text is measured with a real typeface (Roboto, close to the iPhone's San
/// Francisco). The blocky test font draws every letter a full square wide –
/// about twice real width – so at 200% it would test a size no phone shows.
/// The 320-point screen is narrower than any current iPhone.
void main() {
  setUpAll(loadScreenshotFonts);

  for (final scale in [1.3, 2.0]) {
    testWidgets('onboarding and every tab fit at ${(scale * 100).round()}% '
        'text on a 320-point phone', (tester) async {
      tester.view.physicalSize = const Size(640, 1136);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final s = await AppServices.create(
        store: MemoryDocumentStore(),
        gateway: NoRadioGateway(),
        shopService: FakeShop(),
      );
      await s.customer.markMomentSeen(CustomerMoments.momentId);
      await tester.pumpWidget(MghApp(services: s));
      await tester.pump();

      // tester.takeException() only returns the one-line summary; the
      // framework's full report is what names the widget that overflowed.
      final reports = <FlutterErrorDetails>[];
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        reports.add(details);
        original?.call(details);
      };

      Future<void> step(String where) async {
        await settle(tester, steps: 6);
        final error = tester.takeException();
        if (error != null) {
          FlutterError.onError = original;
          fail(
            'Layout problem at $where: $error\n'
            '${reports.map((d) => d.toDiagnosticsNode().toStringDeep()).join('\n')}',
          );
        }
      }

      // Large text pushes things below the fold, so scroll to each target
      // the way a person would before tapping it.
      Future<void> scrollToAndTap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pump();
        await tester.tap(target);
      }

      // A screen's own (outermost) scroll view.
      Finder scrollOf(Type screen) => find
          .descendant(
            of: find.byType(screen),
            matching: find.byType(Scrollable),
          )
          .first;

      Future<void> back() async {
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await settle(tester, steps: 10);
      }

      // Every onboarding page, scrolled to its end.
      await step('onboarding page 1');
      for (var page = 2; page <= 4; page++) {
        await tester.tap(find.text('Continue'));
        await step('onboarding page $page');
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -900));
        await step('onboarding page $page, scrolled');
      }
      await tester.tap(find.text('Explore the app first'));
      await settle(tester, steps: 10);
      await step('home');

      for (final tab in HomeTabs.labels) {
        await tester.tap(find.text(tab).last);
        await step('$tab tab');
      }
      final shell = tester.element(find.byType(HomeShell));

      // Settings, then the shop's catalogue down to its footer, one product,
      // and back.
      unawaited(AccountScreen.open(shell));
      await step('settings');
      await tester.drag(scrollOf(AccountScreen), const Offset(0, -2400));
      await step('settings, scrolled');
      await back();
      unawaited(ShopScreen.open(shell));
      await settle(tester, steps: 10);
      await step('shop with products');
      final shopList = scrollOf(ShopScreen);
      await tester.drag(shopList, const Offset(0, -900));
      await step('shop, scrolled');
      await tester.drag(shopList, const Offset(0, -6000));
      await step('shop, footer');
      await tester.drag(shopList, const Offset(0, 9000));
      await settle(tester, steps: 6);
      await scrollToAndTap(find.text("Boost N' Inflate Pro").first);
      await settle(tester, steps: 10);
      await step('product detail');
      await tester.drag(scrollOf(ProductDetailScreen), const Offset(0, -2000));
      await step('product detail, scrolled');
      await back();
      await back();

      // Your details and registering a product.
      unawaited(CustomerProfileScreen.open(shell));
      await step('profile');
      await tester.drag(
        scrollOf(CustomerProfileScreen),
        const Offset(0, -2400),
      );
      await step('profile, scrolled');
      await back();
      unawaited(RegisterProductScreen.open(shell));
      await step('register a product');
      await back();

      // Connect: no radio here; then connected.
      unawaited(ConnectScreen.open(shell));
      await step('connect');
      unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
      await settle(tester, steps: 30);
      await step('connected');
      await scrollToAndTap(find.text('Done'));
      await settle(tester, steps: 10);
      await step('scan tab, connected');
      await tester.tap(find.text(HomeTabs.labels[HomeTabs.live]).last);
      await step('live data');

      // The live-data line keeps every word: where the update rate cannot
      // share its row, it moves under the status.
      final bar = find.byType(PollingBar);
      await tester.scrollUntilVisible(
        bar,
        200,
        scrollable: scrollOf(DashboardScreen),
      );
      await step('dashboard live-data controls');
      final status = find.descendant(
        of: bar,
        matching: find.textContaining(
          RegExp(r'^(Live · updated|Waiting|Paused)'),
        ),
      );
      expect(
        tester.renderObject<RenderParagraph>(status).didExceedMaxLines,
        isFalse,
      );
      if (scale == 2.0) {
        final rate = find.descendant(
          of: bar,
          matching: find.textContaining('Every '),
        );
        expect(
          tester.getTopLeft(rate).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(status).dy),
        );
      }

      await tester.tap(find.text(HomeTabs.labels[HomeTabs.codes]).last);
      await settle(tester, steps: 4);
      await scrollToAndTap(find.text('Scan for codes'));
      await settle(tester, steps: 30);
      await step('fault list');

      await scrollToAndTap(find.text('P0301'));
      await step('fault detail');

      FlutterError.onError = original;
      await shutdown(tester, s);
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    });
  }
}

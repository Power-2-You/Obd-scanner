import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/cockpit_card.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_screen.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/trip_card.dart';
import 'package:my_garage_hero_iq/presentation/developer/developer_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';

import '../support/simulator/simulated_transport.dart';

import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import '../widget/live_tab_support.dart';
import 'screenshot_support.dart';

/// Renders the live dashboard's "only when parked" notices and the scanner
/// diagnostics as an App Store build shows them, to
/// build/screenshots/safety-*.png and support-*.png (see
/// screenshot_support.dart). Skipped unless --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  Future<AppServices> start(
    WidgetTester tester, {
    Size points = const Size(393, 852),
    double text = 1,
    SimulationScenario scenario = SimulationScenario.healthyDriving,
  }) async {
    final s = await boot(tester);
    tester.view.physicalSize = points * 3;
    tester.view.devicePixelRatio = 3;
    if (text != 1) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    await s.settings.completeOnboarding();
    await s.vehicles.add(make: 'Toyota', model: 'Corolla', year: 2015);
    await settle(tester, steps: 4);
    unawaited(s.connection.connectSimulated(scenario));
    await openLiveData(tester);
    await settle(tester, steps: 30);
    return s;
  }

  ScrollPosition dashboardScroll(WidgetTester tester) => tester
      .stateList<ScrollableState>(
        find.descendant(
          of: find.byType(DashboardScreen),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        ),
      )
      .first
      .position;

  Future<void> shootDashboard(
    WidgetTester tester,
    String suffix, {
    Size points = const Size(393, 852),
    double text = 1,
  }) async {
    final s = await start(tester, points: points, text: text);
    await captureScreen(tester, 'safety-first$suffix');
    // The notice at 200 % text runs past the first screen.
    dashboardScroll(tester).jumpTo(points.height * 0.6);
    await settle(tester, steps: 6);
    await captureScreen(tester, 'safety-first-scrolled$suffix');
    dashboardScroll(tester).jumpTo(0);
    await settle(tester, steps: 4);
    await tester.ensureVisible(find.text('Got it'));
    await settle(tester, steps: 2);
    await tester.tap(find.text('Got it'));
    await settle(tester, steps: 8);
    dashboardScroll(tester).jumpTo(0);
    await settle(tester, steps: 6);
    await captureScreen(tester, 'safety-after$suffix');
    final scrollable = find
        .descendant(
          of: find.byType(DashboardScreen),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    // The standing reminder under the dials.
    final note = find.text(CockpitCard.parkedNote);
    await tester.scrollUntilVisible(note, 150, scrollable: scrollable);
    await settle(tester, steps: 2);
    unawaited(Scrollable.ensureVisible(tester.element(note), alignment: 0.6));
    await settle(tester, steps: 6);
    await captureScreen(tester, 'safety-reminder$suffix');
    // The trip card's closing line.
    final addsUp = find.textContaining(TripCard.addsUp);
    await tester.scrollUntilVisible(addsUp, 400, scrollable: scrollable);
    await settle(tester, steps: 2);
    unawaited(Scrollable.ensureVisible(tester.element(addsUp), alignment: 0.6));
    await settle(tester, steps: 6);
    await captureScreen(tester, 'safety-trip$suffix');
    await shutdown(tester, s);
  }

  testWidgets('dashboard: first live data, then the reminder', (tester) async {
    await shootDashboard(tester, '');
  }, skip: skipScreenshots);

  testWidgets('dashboard at 200% text on a 320-point phone', (tester) async {
    await shootDashboard(tester, '-200', points: const Size(320, 568), text: 2);
  }, skip: skipScreenshots);

  Future<void> shootSupport(
    WidgetTester tester,
    String suffix, {
    Size points = const Size(393, 852),
    double text = 1,
  }) async {
    final s = await start(
      tester,
      points: points,
      text: text,
      scenario: SimulationScenario.checkEngine,
    );
    unawaited(
      Navigator.of(
        tester.element(find.byType(HomeShell)),
      ).push(MaterialPageRoute<void>(builder: (_) => const DeveloperScreen())),
    );
    await settle(tester, steps: 10);
    await captureScreen(tester, 'support-status$suffix');
    final list = tester
        .stateList<ScrollableState>(
          find.descendant(
            of: find.byType(TabBarView),
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            ),
          ),
        )
        .first
        .position;
    list.jumpTo(list.maxScrollExtent);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'support-status-end$suffix');
    await tester.tap(find.widgetWithText(Tab, 'Log'));
    await settle(tester, steps: 8);
    await captureScreen(tester, 'support-log$suffix');
    await shutdown(tester, s);
  }

  testWidgets('scanner diagnostics in an App Store build', (tester) async {
    await shootSupport(tester, '');
  }, skip: skipScreenshots);

  testWidgets('scanner diagnostics at 200% text on a 320-point phone', (
    tester,
  ) async {
    await shootSupport(tester, '-200', points: const Size(320, 568), text: 2);
  }, skip: skipScreenshots);
}

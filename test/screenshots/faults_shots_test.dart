import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';

import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';

import '../support/simulator/simulated_transport.dart';

import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders the Codes tab, a code and the scan's extra checks to build/screenshots/faults-*.png
/// (see screenshot_support.dart). Skipped unless
/// --dart-define=SCREENSHOTS=true.
///
/// Each screen is captured twice: at phone size (393 x 852 points) and as a
/// tall "-full" image that shows the whole page without scrolling.
void main() {
  setUpAll(loadScreenshotFonts);

  const phone = Size(393, 852);

  void size(WidgetTester tester, Size points, {double ratio = 3}) {
    tester.view.physicalSize = points * ratio;
    tester.view.devicePixelRatio = ratio;
  }

  Future<AppServices> scanned(
    WidgetTester tester,
    SimulationScenario scenario,
  ) async {
    final s = await boot(tester);
    size(tester, phone);
    await s.settings.completeOnboarding();
    unawaited(s.connection.connectSimulated(scenario));
    await settle(tester, steps: 40);
    await tester.tap(find.text(HomeTabs.labels[HomeTabs.codes]).last);
    await settle(tester, steps: 12);
    final scan = find.text('Scan for codes');
    await tester.ensureVisible(scan);
    await tester.tap(scan);
    await settle(tester, steps: 40);
    return s;
  }

  /// The viewport, then the whole page in one tall image.
  Future<void> both(
    WidgetTester tester,
    String name, {
    double tall = 3000,
  }) async {
    // Start from the top of the page, as someone arriving would see it.
    final scroll = find.byType(Scrollable).first;
    tester.state<ScrollableState>(scroll).position.jumpTo(0);
    await settle(tester, steps: 4);
    await captureScreen(tester, name);
    final ratio = tester.view.devicePixelRatio;
    final before = tester.view.physicalSize / ratio;
    size(tester, Size(before.width, tall), ratio: ratio);
    await settle(tester, steps: 6);
    await captureScreen(tester, '$name-full');
    size(tester, before, ratio: ratio);
    await settle(tester, steps: 6);
  }

  /// The foot of the page at phone size: where its last action sits.
  Future<void> end(WidgetTester tester, String name) async {
    final scroll = find.byType(Scrollable).first;
    final position = tester.state<ScrollableState>(scroll).position;
    position.jumpTo(position.maxScrollExtent);
    await settle(tester, steps: 4);
    await captureScreen(tester, '$name-end');
  }

  testWidgets('before a scan', (tester) async {
    final s = await boot(tester);
    size(tester, phone);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 12);
    await tester.tap(find.text(HomeTabs.labels[HomeTabs.codes]).last);
    await settle(tester, steps: 12);
    await captureScreen(tester, 'faults-not-connected');
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 40);
    await captureScreen(tester, 'faults-before-scan');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('check-engine car and its fault detail', (tester) async {
    final s = await scanned(tester, SimulationScenario.checkEngine);
    await both(tester, 'faults-check-engine', tall: 3600);

    final code = find.text('P0301');
    await tester.ensureVisible(code.first);
    await tester.tap(code.first);
    await settle(tester, steps: 20);
    await both(tester, 'faults-detail-p0301', tall: 2800);
    await end(tester, 'faults-detail-p0301');
    await tester.pageBack();
    await settle(tester, steps: 12);

    final other = find.text('P0420');
    await tester.ensureVisible(other.first);
    await tester.tap(other.first);
    await settle(tester, steps: 20);
    await both(tester, 'faults-detail-p0420', tall: 2800);
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('recently cleared car', (tester) async {
    final s = await scanned(tester, SimulationScenario.recentlyCleared);
    await both(tester, 'faults-recently-cleared');

    final readiness = find.text('Emissions readiness');
    await tester.ensureVisible(readiness);
    await tester.tap(readiness);
    await settle(tester, steps: 12);
    await captureScreen(tester, 'faults-readiness');
    final unfitted = find.text('Not fitted to this car (3)');
    await tester.ensureVisible(unfitted);
    await tester.tap(unfitted);
    await settle(tester, steps: 6);
    await captureScreen(tester, 'faults-readiness-unfitted');

    final evap = find.text('Evaporative system');
    await tester.ensureVisible(evap);
    await tester.tap(evap);
    await settle(tester, steps: 8);
    await captureScreen(tester, 'faults-monitor-sheet');
    tester.state<NavigatorState>(find.byType(Navigator).first)
      ..pop()
      ..pop();
    await settle(tester, steps: 12);
    for (final (title, name) in [
      ('Used-car check', 'used-car'),
      ('Since codes were cleared', 'since-cleared'),
    ]) {
      await tester.ensureVisible(find.text(title));
      await tester.tap(find.text(title));
      await settle(tester, steps: 12);
      await captureScreen(tester, 'faults-$name');
      await tester.pageBack();
      await settle(tester, steps: 12);
    }
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('turbo-diesel ute', (tester) async {
    final s = await scanned(tester, SimulationScenario.turboDiesel);
    await both(tester, 'faults-turbo-diesel');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('older car that reports little', (tester) async {
    final s = await scanned(tester, SimulationScenario.legacyIso9141);
    await both(tester, 'faults-legacy');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('200% text on a 320-point phone', (tester) async {
    final s = await boot(tester);
    size(tester, const Size(320, 568), ratio: 2);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await s.settings.completeOnboarding();
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 40);
    await tester.tap(find.text(HomeTabs.labels[HomeTabs.codes]).last);
    await settle(tester, steps: 12);
    await captureScreen(tester, 'faults-200-before-scan');
    final scan = find.text('Scan for codes');
    await tester.ensureVisible(scan);
    await tester.tap(scan);
    await settle(tester, steps: 40);
    await both(tester, 'faults-200', tall: 7000);

    final code = find.text('P0301');
    await tester.ensureVisible(code.first);
    await tester.tap(code.first);
    await settle(tester, steps: 20);
    await both(tester, 'faults-200-detail', tall: 6000);
    await end(tester, 'faults-200-detail');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('a small phone at standard text', (tester) async {
    final s = await boot(tester);
    size(tester, const Size(320, 568), ratio: 2);
    await s.settings.completeOnboarding();
    unawaited(
      s.connection.connectSimulated(SimulationScenario.recentlyCleared),
    );
    await settle(tester, steps: 40);
    await tester.tap(find.text(HomeTabs.labels[HomeTabs.codes]).last);
    await settle(tester, steps: 12);
    final scan = find.text('Scan for codes');
    await tester.ensureVisible(scan);
    await tester.tap(scan);
    await settle(tester, steps: 40);
    await both(tester, 'faults-small', tall: 4000);
    await shutdown(tester, s);
  }, skip: skipScreenshots);
}

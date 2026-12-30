import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/account/privacy_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/presentation/mechanic/mechanic_screen.dart';

import '../support/simulator/simulated_transport.dart';

import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders the Diagnose screen and the
/// Account area to build/screenshots/*.png. Skipped unless
/// --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  /// iPhone 15/16/17-sized (393 x 852 points).
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
  }

  /// The same width, tall enough to show a whole page at once for review.
  void tall(WidgetTester tester, [double points = 2600]) {
    tester.view.physicalSize = Size(1179, points * 3);
    tester.view.devicePixelRatio = 3;
  }

  Future<AppServices> start(WidgetTester tester) async {
    final s = await boot(tester);
    phone(tester);
    await s.settings.completeOnboarding();
    await s.vehicles.add(
      make: 'Toyota',
      model: 'Corolla Ascent',
      year: 2016,
      engine: '1.8L petrol',
    );
    await settle(tester, steps: 8);
    return s;
  }

  Future<void> diagnose(WidgetTester tester) async {
    unawaited(MechanicScreen.open(tester.element(find.byType(HomeShell))));
    await settle(tester, steps: 12);
  }

  Future<void> openQuestion(WidgetTester tester, String q) async {
    await tester.ensureVisible(find.text(q));
    await tester.pump();
    await tester.tap(find.text(q));
    await settle(tester, steps: 6);
  }

  testWidgets('Diagnose before a scan', (tester) async {
    final s = await start(tester);
    await diagnose(tester);
    await captureScreen(tester, 'b5-mechanic-guide-before-scan');
    tall(tester, 1700);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'b5-mechanic-guide-before-scan-full');
    await openQuestion(tester, 'Is it safe to drive?');
    await captureScreen(tester, 'b5-mechanic-guide-before-scan-safety');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('Diagnose with a check-engine scan', (tester) async {
    final s = await start(tester);
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 40);
    unawaited(s.faults.scan());
    await settle(tester, steps: 30);
    await diagnose(tester);
    await captureScreen(tester, 'b5-mechanic-guide-check-engine');

    tall(tester, 2400);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'b5-mechanic-guide-check-engine-full');

    // Open from the start: close it, then open each on its own.
    await openQuestion(tester, 'What should I check first?');
    for (final (q, name) in [
      ('What do my codes mean?', 'codes'),
      ('What should I check first?', 'check-first'),
      ('Is it safe to drive?', 'safety'),
      ('What will it cost to fix?', 'cost'),
      ('Is it ready for an inspection?', 'readiness'),
      ('Are the live readings normal?', 'readings'),
    ]) {
      tall(tester, 3600);
      await settle(tester, steps: 2);
      await openQuestion(tester, q);
      await captureScreen(tester, 'b5-mechanic-answer-$name');
      await tester.tap(find.text(q));
      await settle(tester, steps: 6);
    }

    // The safety answer at phone size, opened.
    phone(tester);
    await settle(tester, steps: 4);
    await openQuestion(tester, 'Is it safe to drive?');
    await tester.ensureVisible(find.text('Is it safe to drive?'));
    await settle(tester, steps: 4);
    await captureScreen(tester, 'b5-mechanic-guide-safety-open');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('Diagnose with a healthy car', (tester) async {
    final s = await start(tester);
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await settle(tester, steps: 40);
    unawaited(s.faults.scan());
    await settle(tester, steps: 30);
    await diagnose(tester);
    tall(tester, 2200);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'b5-mechanic-guide-healthy-full');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('Diagnose on a small phone at 200% text', (tester) async {
    final s = await start(tester);
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 40);
    unawaited(s.faults.scan());
    await settle(tester, steps: 30);
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await diagnose(tester);
    await captureScreen(tester, 'b5-mechanic-guide-small-200');
    await openQuestion(tester, 'What do my codes mean?');
    await captureScreen(tester, 'b5-mechanic-guide-small-200-codes');
    tester.view.physicalSize = const Size(640, 9000);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'b5-mechanic-guide-small-200-full');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('Account area without a cloud backend', (tester) async {
    final s = await start(tester);
    final home = tester.element(find.byType(HomeShell));
    unawaited(AccountScreen.open(home));
    await settle(tester, steps: 10);
    await captureScreen(tester, 'b5-account-offline');
    unawaited(PrivacyScreen.open(home));
    await settle(tester, steps: 10);
    await captureScreen(tester, 'b5-privacy-offline');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('Account area on a small phone at 200% text', (tester) async {
    final s = await start(tester);
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final home = tester.element(find.byType(HomeShell));
    unawaited(AccountScreen.open(home));
    await settle(tester, steps: 10);
    await captureScreen(tester, 'b5-account-offline-small-200');
    tester.view.physicalSize = const Size(640, 5000);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'b5-account-offline-small-200-full');
    await shutdown(tester, s);
  }, skip: skipScreenshots);
}

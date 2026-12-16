import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/account/privacy_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders the Mechanic tab (the built-in guide) and the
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
    // Decode the brand marks up front, so captures show them (image decoding
    // needs real time, which pumping a fake clock does not give it).
    final context = tester.element(find.byType(HomeShell));
    await tester.runAsync(() async {
      for (final tone in ['white', 'gold']) {
        await precacheImage(
          AssetImage('assets/brand/mgh_icon_$tone.png'),
          context,
        );
      }
    });
    await settle(tester, steps: 2);
    return s;
  }

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await settle(tester, steps: 8);
  }

  Future<void> openQuestion(WidgetTester tester, String q) async {
    await tester.ensureVisible(find.text(q));
    await tester.pump();
    await tester.tap(find.text(q));
    await settle(tester, steps: 6);
  }

  testWidgets('Mechanic tab before a scan', (tester) async {
    final s = await start(tester);
    await tab(tester, HomeTabs.mechanicLabel);
    await captureScreen(tester, 'b5-mechanic-guide-before-scan');
    tall(tester, 1700);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'b5-mechanic-guide-before-scan-full');
    await openQuestion(tester, 'Is my car ready for an inspection?');
    await captureScreen(tester, 'b5-mechanic-guide-before-scan-readiness');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('Mechanic tab with a check-engine scan', (tester) async {
    final s = await start(tester);
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 40);
    unawaited(s.faults.scan());
    await settle(tester, steps: 30);
    await tab(tester, HomeTabs.mechanicLabel);
    await captureScreen(tester, 'b5-mechanic-guide-check-engine');

    tall(tester, 2400);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'b5-mechanic-guide-check-engine-full');

    for (final (q, name) in [
      ('What do my codes mean?', 'codes'),
      ('What should I check first?', 'check-first'),
      ('Is it safe to keep driving?', 'safety'),
      ('Could this be expensive?', 'cost'),
      ('Is my car ready for an inspection?', 'readiness'),
      ('What do these readings mean?', 'readings'),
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
    await openQuestion(tester, 'Is it safe to keep driving?');
    await tester.ensureVisible(find.text('Is it safe to keep driving?'));
    await settle(tester, steps: 4);
    await captureScreen(tester, 'b5-mechanic-guide-safety-open');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('Mechanic tab with a healthy car', (tester) async {
    final s = await start(tester);
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await settle(tester, steps: 40);
    unawaited(s.faults.scan());
    await settle(tester, steps: 30);
    await tab(tester, HomeTabs.mechanicLabel);
    tall(tester, 2200);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'b5-mechanic-guide-healthy-full');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('Mechanic tab on a small phone at 200% text', (tester) async {
    final s = await start(tester);
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 40);
    unawaited(s.faults.scan());
    await settle(tester, steps: 30);
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tab(tester, HomeTabs.mechanicLabel);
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

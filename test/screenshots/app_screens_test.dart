import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders the main screens to build/screenshots/*.png (see
/// screenshot_support.dart). Skipped unless --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await settle(tester, steps: 12);
  }

  testWidgets('main screens', (tester) async {
    final s = await boot(tester);
    // iPhone 15/16/17-sized (393 x 852 points).
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    await settle(tester, steps: 10);
    await captureScreen(tester, 'onboarding');

    await s.settings.completeOnboarding();
    // Steady-state shots: the one-time "For your safety" card has been
    // read (safety_support_shots_test.dart shoots it).
    await s.settings.acknowledgeLiveDataSafety();
    await s.vehicles.add(
      make: 'Toyota',
      model: 'HiLux SR5',
      year: 2019,
      engine: '2.8L turbo diesel',
      nickname: 'Work ute',
    );
    await settle(tester, steps: 12);
    await captureScreen(tester, 'dashboard-disconnected');

    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await settle(tester, steps: 40);
    await captureScreen(tester, 'dashboard-healthy');

    await tab(tester, 'Garage');
    await captureScreen(tester, 'garage');
    await tab(tester, 'Shop');
    await captureScreen(tester, 'shop');
    await tab(tester, HomeTabs.mechanicLabel);
    await captureScreen(tester, 'ai-mechanic');
    await tab(tester, 'Faults');
    await captureScreen(tester, 'faults-before-scan');
    await tab(tester, 'Dashboard');

    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('check-engine screens', (tester) async {
    final s = await boot(tester);
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    await s.settings.completeOnboarding();
    // Steady-state shots: the one-time "For your safety" card has been
    // read (safety_support_shots_test.dart shoots it).
    await s.settings.acknowledgeLiveDataSafety();
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 40);
    await captureScreen(tester, 'dashboard-check-engine');

    await tab(tester, 'Faults');
    final scan = find.text('Scan for codes');
    if (scan.evaluate().isNotEmpty) {
      await tester.ensureVisible(scan);
      await tester.tap(scan);
    }
    await settle(tester, steps: 40);
    await captureScreen(tester, 'faults-check-engine');

    final code = find.text('P0301');
    if (code.evaluate().isNotEmpty) {
      await tester.ensureVisible(code.first);
      await tester.tap(code.first);
      await settle(tester, steps: 20);
      await captureScreen(tester, 'fault-detail');
    }
    await shutdown(tester, s);
  }, skip: skipScreenshots);
}

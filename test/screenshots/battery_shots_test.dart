import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/battery/battery_test_screen.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_result.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_store.dart';

import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders the battery and charging test to build/screenshots/battery-*.png
/// (see screenshot_support.dart). Skipped unless
/// --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  Future<AppServices> phone(
    WidgetTester tester, {
    Size points = const Size(393, 852),
    double text = 1,
  }) async {
    final s = await boot(tester);
    tester.view.physicalSize = points * 3;
    tester.view.devicePixelRatio = 3;
    if (text != 1) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    await s.settings.completeOnboarding();
    await s.vehicles.add(
      make: 'Toyota',
      model: 'HiLux SR5',
      year: 2019,
      engine: '2.8L turbo diesel',
      nickname: 'Work ute',
    );
    await settle(tester, steps: 8);
    return s;
  }

  Future<void> openTest(WidgetTester tester) async {
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              BatteryTestScreen(clock: () => tester.binding.clock.now()),
        ),
      ),
    );
    await settle(tester, steps: 8);
  }

  Future<void> connect(
    WidgetTester tester,
    AppServices s,
    SimulationScenario scenario,
  ) async {
    unawaited(s.connection.connectSimulated(scenario));
    await settle(tester, steps: 40);
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final f = find.text(label);
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await tester.pump();
  }

  /// Lets [seconds] of test time pass in small steps, as the screen would.
  Future<void> run(WidgetTester tester, double seconds) async {
    for (var i = 0; i < (seconds * 10).round(); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> scroll(WidgetTester tester, double by) async {
    await tester.drag(find.byType(Scrollable).last, Offset(0, -by));
    await settle(tester, steps: 6);
  }

  testWidgets('battery test: a healthy car, step by step', (tester) async {
    final s = await phone(tester);
    // An earlier demo test, so the history shows.
    await BatteryTestStore(s.store).save(
      BatteryTestResult(
        id: 'earlier',
        testedAt: DateTime.now().subtract(const Duration(days: 23)),
        simulated: true,
        vehicleId: s.vehicles.active!.id,
        vehicleName: 'Work ute',
        resting: const RestingReading(
          volts: 12.5,
          source: VoltageSource.port,
          samples: 11,
        ),
        crank: const CrankReading(
          lowest: 10.1,
          dipSeen: true,
          started: true,
          samples: 58,
        ),
        charging: const ChargingReading(
          volts: 12.9,
          source: VoltageSource.port,
          samples: 36,
          idleRpm: 780,
        ),
      ),
    );
    await openTest(tester);
    await captureScreen(tester, 'battery-not-connected');

    await connect(tester, s, SimulationScenario.healthyDriving);
    await captureScreen(tester, 'battery-intro');

    await tap(tester, 'Start test');
    await settle(tester, steps: 6);
    await captureScreen(tester, 'battery-resting-ready');
    await tap(tester, 'Engine’s off – measure');
    await run(tester, 1.6);
    await captureScreen(tester, 'battery-resting-measuring');
    await run(tester, 2.5);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'battery-resting-done');

    await tap(tester, 'Next: start the engine');
    await settle(tester, steps: 6);
    await captureScreen(tester, 'battery-crank-ready');
    await tap(tester, 'I’m starting the engine now');
    await run(tester, 2.3);
    await captureScreen(tester, 'battery-cranking');
    await run(tester, 4);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'battery-crank-done');

    await tap(tester, 'Next: check charging');
    await settle(tester, steps: 4);
    await tap(tester, 'Measure charging');
    await run(tester, 5);
    await captureScreen(tester, 'battery-charging-measuring');
    await run(tester, 6);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'battery-charging-done');

    await tap(tester, 'Next: under load');
    await settle(tester, steps: 4);
    await tap(tester, 'They’re on – measure');
    await run(tester, 11);
    await settle(tester, steps: 4);
    await tap(tester, 'See results');
    await settle(tester, steps: 12);
    await captureScreen(tester, 'battery-results-good');
    await scroll(tester, 600);
    await captureScreen(tester, 'battery-results-good-2');
    await scroll(tester, 900);
    await captureScreen(tester, 'battery-results-good-3');

    await tap(tester, 'Done');
    await settle(tester, steps: 8);
    await scroll(tester, 380);
    await captureScreen(tester, 'battery-intro-history');

    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('battery test: a tired battery', (tester) async {
    final s = await phone(tester);
    await connect(tester, s, SimulationScenario.checkEngine);
    await openTest(tester);
    await tap(tester, 'Start test');
    await settle(tester, steps: 4);
    await tap(tester, 'Engine’s off – measure');
    await run(tester, 4);
    await tap(tester, 'Next: start the engine');
    await settle(tester, steps: 4);
    await tap(tester, 'I’m starting the engine now');
    await run(tester, 2.6);
    await captureScreen(tester, 'battery-cranking-weak');
    await run(tester, 5);
    await settle(tester, steps: 4);
    await captureScreen(tester, 'battery-crank-done-weak');
    await tap(tester, 'Next: check charging');
    await settle(tester, steps: 4);
    await tap(tester, 'Measure charging');
    await run(tester, 11);
    await tap(tester, 'See results now');
    await settle(tester, steps: 12);
    await captureScreen(tester, 'battery-results-weak');
    await scroll(tester, 600);
    await captureScreen(tester, 'battery-results-weak-2');
    await scroll(tester, 900);
    await captureScreen(tester, 'battery-results-weak-3');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('battery test: the scanner drops while starting', (tester) async {
    final s = await phone(tester);
    await connect(tester, s, SimulationScenario.healthyDriving);
    await openTest(tester);
    await tap(tester, 'Start test');
    await settle(tester, steps: 4);
    await tap(tester, 'Engine’s off – measure');
    await run(tester, 4);
    await tap(tester, 'Next: start the engine');
    await settle(tester, steps: 4);
    await tap(tester, 'I’m starting the engine now');
    await run(tester, 1.8);
    unawaited(s.connection.transport!.close());
    await settle(tester, steps: 8);
    await captureScreen(tester, 'battery-lost');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('battery test: 200% text on a 320-point phone', (tester) async {
    final s = await phone(tester, points: const Size(320, 568), text: 2);
    await openTest(tester);
    await captureScreen(tester, 'battery-200-not-connected');
    await connect(tester, s, SimulationScenario.healthyDriving);
    await captureScreen(tester, 'battery-200-intro');
    await tap(tester, 'Start test');
    await settle(tester, steps: 4);
    await captureScreen(tester, 'battery-200-resting-ready');
    await tap(tester, 'Engine’s off – measure');
    await run(tester, 4);
    await captureScreen(tester, 'battery-200-resting-done');
    await tap(tester, 'Next: start the engine');
    await settle(tester, steps: 4);
    await tap(tester, 'I’m starting the engine now');
    await run(tester, 2.3);
    await captureScreen(tester, 'battery-200-cranking');
    await run(tester, 4);
    await tap(tester, 'Next: check charging');
    await settle(tester, steps: 4);
    await tap(tester, 'Skip this step');
    await settle(tester, steps: 4);
    await tap(tester, 'Skip and see results');
    await settle(tester, steps: 12);
    await captureScreen(tester, 'battery-200-results');
    await scroll(tester, 500);
    await captureScreen(tester, 'battery-200-results-2');
    await shutdown(tester, s);
  }, skip: skipScreenshots);
}

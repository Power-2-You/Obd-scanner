import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/battery/battery_test_screen.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders what the battery test says when it can't see something – a start
/// it couldn't confirm, charging it never saw the engine for – and while it
/// waits for a fault scan, to build/screenshots/battery-*.png (see
/// screenshot_support.dart). Skipped unless --dart-define=SCREENSHOTS=true.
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

  Future<void> run(WidgetTester tester, double seconds) async {
    for (var i = 0; i < (seconds * 10).round(); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> scroll(WidgetTester tester, double by) async {
    await tester.drag(find.byType(Scrollable).last, Offset(0, -by));
    await settle(tester, steps: 6);
  }

  /// A battery whose alternator stays under 13 V, in the demo car, with the
  /// test playing the driver.
  SimulatedBatteryTest underThirteen(WidgetTester tester, AppServices s) {
    final car = (s.connection.transport! as SimulatedTransport).device.vehicle
      ..endBatteryTest();
    final battery = SimulatedBatteryTest(
      profile: const SimulatedBatteryProfile(
        restingVolts: 12.62,
        crankVolts: 10.3,
        chargingVolts: 12.4,
      ),
      clock: () => tester.binding.clock.now(),
      engineRunning: false,
    );
    car.batteryTest = battery;
    return battery;
  }

  for (final (suffix, points, text) in const [
    ('', Size(393, 852), 1.0),
    ('-200', Size(320, 568), 2.0),
  ]) {
    testWidgets('battery test: ignition off, a start it couldn’t confirm'
        '$suffix', (tester) async {
      final s = await phone(tester, points: points, text: text);
      await connect(tester, s, SimulationScenario.ignitionOff);
      await openTest(tester);
      await tap(tester, 'Start test');
      await settle(tester, steps: 4);
      final car = underThirteen(tester, s);
      await tap(tester, 'Engine’s off – measure');
      await run(tester, 4);
      await settle(tester, steps: 4);
      await captureScreen(tester, 'battery-honest-resting-done$suffix');
      await tap(tester, 'Next: start the engine');
      await settle(tester, steps: 4);
      car.startEngine();
      await tap(tester, 'I’m starting the engine now');
      // The 15-second window, then the car is asked; the demo scanner's
      // protocol search takes a moment.
      await run(tester, 15.4);
      await captureScreen(tester, 'battery-honest-confirming$suffix');
      await run(tester, 2);
      await settle(tester, steps: 4);
      await captureScreen(tester, 'battery-honest-crank-done$suffix');
      await tap(tester, 'Next: check charging');
      await settle(tester, steps: 4);
      await tap(tester, 'Measure charging');
      await run(tester, 11);
      await settle(tester, steps: 4);
      await tap(tester, 'See results now');
      await settle(tester, steps: 12);
      await captureScreen(tester, 'battery-honest-results$suffix');
      await scroll(tester, 600);
      await captureScreen(tester, 'battery-honest-results-2$suffix');
      await scroll(tester, 900);
      await captureScreen(tester, 'battery-honest-results-3$suffix');
      await shutdown(tester, s);
    }, skip: skipScreenshots);

    testWidgets('battery test: waiting for a fault scan$suffix', (
      tester,
    ) async {
      final s = await phone(tester, points: points, text: text);
      await connect(tester, s, SimulationScenario.checkEngine);
      await openTest(tester);
      unawaited(s.faults.scan());
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Finishing the fault scan…'), findsOneWidget);
      await captureScreen(tester, 'battery-honest-scan-waiting$suffix');
      await settle(tester, steps: 30);
      expect(find.text('Start test'), findsOneWidget);
      await shutdown(tester, s);
    }, skip: skipScreenshots);
  }
}

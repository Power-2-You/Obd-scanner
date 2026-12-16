import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/battery/battery_test_screen.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_store.dart';

import 'app_flow_test.dart' show boot, settle, shutdown;

void main() {
  Future<AppServices> start(
    WidgetTester tester, {
    SimulationScenario? scenario = SimulationScenario.healthyDriving,
  }) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await s.vehicles.add(make: 'Toyota', model: 'HiLux', nickname: 'Work ute');
    await settle(tester, steps: 6);
    if (scenario != null) {
      unawaited(s.connection.connectSimulated(scenario));
      await settle(tester, steps: 40);
    }
    return s;
  }

  /// Opens the screen timed by the test's own clock, so the measuring
  /// windows and the demo car's timeline move as the test pumps.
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
    await settle(tester, steps: 6);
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

  SimulatedVehicle car(AppServices s) =>
      (s.connection.transport! as SimulatedTransport).device.vehicle;

  testWidgets('the whole test in demo mode: guided, labelled, saved and '
      'removable', (tester) async {
    final semantics = tester.ensureSemantics();
    final s = await start(tester);
    expect(s.live.polling, isTrue);
    await openTest(tester);

    expect(find.text('Test your battery and charging'), findsOneWidget);
    expect(find.textContaining('Simulated data'), findsOneWidget);
    expect(find.text('Before you start'), findsOneWidget);
    await tap(tester, 'Start test');
    expect(s.live.polling, isFalse, reason: 'paused while the test runs');
    await settle(tester, steps: 4);
    expect(find.bySemanticsLabel('Step 1 of 4, Resting voltage'), findsOne);

    // 1. Resting.
    await tap(tester, 'Engine’s off – measure');
    await run(tester, 1);
    // The live dial speaks its reading.
    expect(find.bySemanticsLabel(RegExp(r'^Battery 12\.\d V$')), findsOne);
    await run(tester, 3);
    expect(find.text('Fully charged'), findsOneWidget);
    expect(find.text('12.6 V'), findsOneWidget);
    semantics.dispose();

    // 2. Starting.
    await tap(tester, 'Next: start the engine');
    expect(find.textContaining('foot on the brake'), findsOneWidget);
    await tap(tester, 'I’m starting the engine now');
    await run(tester, 2.2);
    expect(find.text('Start the engine now'), findsOneWidget);
    expect(find.text('Lowest so far'), findsOneWidget);
    await run(tester, 4);
    expect(find.text('Strong start'), findsOneWidget);
    expect(find.text('Time to start'), findsOneWidget);

    // 3. Charging at idle.
    await tap(tester, 'Next: check charging');
    await tap(tester, 'Measure charging');
    await run(tester, 11);
    expect(find.text('Charging normally'), findsOneWidget);
    expect(find.text('Engine computer'), findsOneWidget);

    // 4. Under load.
    await tap(tester, 'Next: under load');
    await tap(tester, 'They’re on – measure');
    await run(tester, 11);
    expect(find.text('Holding up well'), findsOneWidget);
    expect(find.textContaining('switch the lights'), findsOneWidget);

    await tap(tester, 'See results');
    await settle(tester, steps: 8);
    expect(find.text('Battery and charging look healthy'), findsOneWidget);
    expect(find.text('Simulated'), findsOneWidget);
    expect(find.textContaining('Simulated data'), findsOneWidget);
    expect(find.text('Share result'), findsOneWidget);
    expect(s.live.polling, isTrue, reason: 'live data handed back');
    expect(car(s).batteryTest, isNull);
    for (final below in [
      find.text('Starting dip'),
      find.textContaining('Nothing to do now'),
      find.textContaining('not a load test'),
    ]) {
      await tester.scrollUntilVisible(
        below,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(below, findsOneWidget);
    }
    expect(car(s).batteryTest, isNull);

    // Kept on the phone, for this vehicle.
    final kept = BatteryTestStore(s.store);
    await kept.load();
    final saved = kept.latest(s.vehicles.active!.id)!;
    expect(saved.simulated, isTrue);
    expect(saved.resting!.volts, 12.6);
    expect(saved.load, isNotNull);

    // History, and removing a result.
    await tap(tester, 'Done');
    await settle(tester, steps: 6);
    await tester.scrollUntilVisible(
      find.text('Last test'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Lowest starting'), findsOneWidget);
    expect(find.text('Earlier tests'), findsNothing, reason: 'only one');
    await tap(tester, 'Battery and charging look healthy');
    await settle(tester, steps: 8);
    expect(find.text('Battery test'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete'));
    await settle(tester, steps: 4);
    await tester.tap(find.text('Delete'));
    await settle(tester, steps: 8);
    expect(find.text('Battery test'), findsNothing);
    expect(find.text('Last test'), findsNothing);
    expect(find.text('Battery and charging look healthy'), findsNothing);
    await kept.load();
    expect(kept.all, isEmpty);

    await shutdown(tester, s);
  });

  testWidgets('not connected: explains and offers Connect or the demo', (
    tester,
  ) async {
    final s = await start(tester, scenario: null);
    await openTest(tester);
    expect(find.text('Start test'), findsNothing);
    expect(find.text('Connect My IQ'), findsOneWidget);
    expect(find.text('Try the demo IQ'), findsOneWidget);
    expect(find.textContaining('Connect your IQ to run the test'), findsOne);
    expect(find.textContaining('Simulated data'), findsNothing);

    await tap(tester, 'Try the demo IQ');
    await settle(tester, steps: 8);
    expect(find.text('Connect your IQ'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('stopping mid-measurement or leaving the screen hands live '
      'data back', (tester) async {
    final s = await start(tester);
    await openTest(tester);
    await tap(tester, 'Start test');
    await tap(tester, 'Engine’s off – measure');
    await run(tester, 1);
    expect(s.live.polling, isFalse);

    await tester.tap(find.byTooltip('Stop the test'));
    await settle(tester, steps: 4);
    expect(find.text('Start test'), findsOneWidget);
    expect(s.live.polling, isTrue);
    expect(car(s).batteryTest, isNull);

    // Again, then leave the screen altogether.
    await tap(tester, 'Start test');
    await tap(tester, 'Engine’s off – measure');
    await run(tester, 1);
    expect(s.live.polling, isFalse);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle(tester, steps: 6);
    expect(find.text('Battery & charging'), findsNothing);
    expect(s.live.polling, isTrue);
    expect(car(s).batteryTest, isNull);
    await shutdown(tester, s);
  });

  testWidgets('the scanner dropping mid-test is explained, and what was '
      'measured can still be seen', (tester) async {
    final s = await start(tester);
    await openTest(tester);
    await tap(tester, 'Start test');
    await tap(tester, 'Engine’s off – measure');
    await run(tester, 4);
    await tap(tester, 'Next: start the engine');
    await tap(tester, 'I’m starting the engine now');
    await run(tester, 0.6);

    unawaited(s.connection.transport!.close()); // the link drops
    await settle(tester, steps: 4);
    expect(find.text('The scanner disconnected'), findsOneWidget);
    expect(find.textContaining('while the engine was starting'), findsOne);
    await tap(tester, 'See results so far');
    await settle(tester, steps: 8);
    expect(find.text('Fully charged'), findsOneWidget);
    expect(find.text('Strong start'), findsNothing);
    await shutdown(tester, s);
  });

  testWidgets('ignition off: the resting check still runs at the port', (
    tester,
  ) async {
    final s = await start(tester, scenario: SimulationScenario.ignitionOff);
    await openTest(tester);
    expect(find.textContaining('isn’t answering'), findsOneWidget);
    await tap(tester, 'Start test');
    await tap(tester, 'Engine’s off – measure');
    await run(tester, 4);
    expect(find.text('Fully charged'), findsOneWidget);
    await tester.tap(find.byTooltip('Stop the test'));
    await settle(tester, steps: 4);
    await shutdown(tester, s);
  });

  testWidgets('fits at 200% text on a 320-point phone', (tester) async {
    final s = await start(tester);
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openTest(tester);
    await tap(tester, 'Start test');
    await tap(tester, 'Engine’s off – measure');
    await run(tester, 1);
    await run(tester, 3);
    await tap(tester, 'Next: start the engine');
    await tap(tester, 'I’m starting the engine now');
    await run(tester, 2.2);
    await run(tester, 4);
    await tap(tester, 'Next: check charging');
    await tap(tester, 'Measure charging');
    await run(tester, 11);
    await tap(tester, 'See results now');
    await settle(tester, steps: 8);
    expect(find.text('Battery and charging look healthy'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -2000));
    await settle(tester, steps: 6);
    await tap(tester, 'Done');
    await settle(tester, steps: 6);
    await shutdown(tester, s);
  });
}

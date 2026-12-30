import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_moments.dart';
import 'package:my_garage_hero_iq/presentation/faults/clear_codes_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';

import '../support/simulator/simulated_transport.dart';
import 'app_flow_test.dart' show boot, settle, shutdown;

/// Clearing codes: nothing is sent without a scan and a confirmation, and
/// what happened is said as it is.
void main() {
  SimulatedVehicle car(AppServices s) =>
      (s.connection.transport! as SimulatedTransport).device.vehicle;

  Future<AppServices> start(
    WidgetTester tester, {
    SimulationScenario? scenario,
    bool scan = false,
    bool engineOff = true,
  }) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await s.customer.markMomentSeen(CustomerMoments.momentId);
    await settle(tester, steps: 4);
    if (scenario != null) {
      unawaited(s.connection.connectSimulated(scenario));
      await settle(tester, steps: 40);
      car(s).engineOff = engineOff;
    }
    if (scan) {
      unawaited(s.faults.scan());
      await settle(tester, steps: 30);
    }
    unawaited(ClearCodesScreen.open(tester.element(find.byType(HomeShell))));
    await settle(tester, steps: 12);
    return s;
  }

  Future<void> clear(WidgetTester tester, {bool confirm = true}) async {
    await tester.tap(find.text('Clear 4 codes'));
    await settle(tester, steps: 6);
    expect(find.text('Clear 4 codes?'), findsOneWidget);
    expect(find.textContaining('can’t be undone'), findsOneWidget);
    await tester.tap(find.text(confirm ? 'Clear codes' : 'Cancel').last);
    await settle(tester, steps: 60);
  }

  testWidgets('not connected: connect first, nothing to clear', (tester) async {
    final s = await start(tester);
    expect(find.text('Connect your scanner first'), findsOneWidget);
    expect(find.text('Connect scanner'), findsWidgets);
    expect(find.textContaining(RegExp(r'^Clear \d')), findsNothing);
    await shutdown(tester, s);
  });

  testWidgets('not scanned: reads the codes first, then offers to clear', (
    tester,
  ) async {
    final s = await start(tester, scenario: SimulationScenario.checkEngine);
    expect(find.text('Read the codes first'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Clear \d')), findsNothing);
    await tester.tap(find.text('Scan for codes').last);
    await settle(tester, steps: 30);
    expect(find.text('Clear 4 codes'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('says what goes, what stays and how to set the car', (
    tester,
  ) async {
    final s = await start(
      tester,
      scenario: SimulationScenario.checkEngine,
      scan: true,
    );
    for (final code in ['P0301', 'P0420', 'P0171', 'P0302']) {
      expect(find.text(code), findsOneWidget, reason: code);
    }
    expect(find.text('Fix the fault first'), findsOneWidget);
    expect(find.textContaining('1 permanent code will stay'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Save a report first'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('leave the ignition on'), findsOneWidget);
    expect(find.textContaining('just before an inspection'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('cancelling clears nothing', (tester) async {
    final s = await start(
      tester,
      scenario: SimulationScenario.checkEngine,
      scan: true,
    );
    final before = s.faults.scannedAt;
    await clear(tester, confirm: false);
    expect(s.faults.allCodes, hasLength(4));
    expect(s.faults.scannedAt, before);
    expect(find.text('Clear 4 codes'), findsOneWidget);
    expect(find.text('Codes cleared'), findsNothing);
    await shutdown(tester, s);
  });

  testWidgets('cleared: says so, says the permanent code stays, then Done', (
    tester,
  ) async {
    final s = await start(
      tester,
      scenario: SimulationScenario.checkEngine,
      scan: true,
    );
    await clear(tester);
    expect(find.text('Codes cleared'), findsOneWidget);
    expect(find.textContaining('1 code will stay until'), findsOneWidget);
    expect(find.textContaining('the code comes back'), findsOneWidget);
    expect(s.faults.allCodes.map((c) => c.code), ['P0420']);
    await tester.tap(find.text('Done'));
    await settle(tester, steps: 10);
    expect(find.byType(ClearCodesScreen), findsNothing);
    await shutdown(tester, s);
  });

  testWidgets('engine running: nothing is cleared, and what to do', (
    tester,
  ) async {
    final s = await start(
      tester,
      scenario: SimulationScenario.checkEngine,
      scan: true,
      engineOff: false,
    );
    await clear(tester);
    expect(find.text('Engine is running'), findsOneWidget);
    expect(find.textContaining('Turn the engine off'), findsWidgets);
    expect(find.text('Codes cleared'), findsNothing);
    expect(s.faults.allCodes, hasLength(4));
    // Ready to try again once it's off.
    expect(find.text('Clear 4 codes'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('the car refuses: said plainly, codes still listed', (
    tester,
  ) async {
    final s = await start(
      tester,
      scenario: SimulationScenario.checkEngine,
      scan: true,
    );
    car(s).refusesClear = true;
    await clear(tester);
    expect(find.text('Codes not cleared'), findsOneWidget);
    expect(find.text('Codes cleared'), findsNothing);
    expect(s.faults.allCodes, hasLength(4));
    await shutdown(tester, s);
  });

  testWidgets('only permanent codes: nothing a scanner can clear', (
    tester,
  ) async {
    final s = await start(
      tester,
      scenario: SimulationScenario.recentlyCleared,
      scan: true,
    );
    expect(find.text('Nothing to clear'), findsOneWidget);
    expect(find.textContaining('No scanner can clear those'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Clear \d')), findsNothing);
    await shutdown(tester, s);
  });

  testWidgets('fits at 200% text on a 320-point phone', (tester) async {
    final s = await start(
      tester,
      scenario: SimulationScenario.checkEngine,
      scan: true,
    );
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await settle(tester, steps: 4);
    final list = find.byType(Scrollable).last;
    for (var i = 0; i < 12; i++) {
      expect(tester.takeException(), isNull);
      await tester.drag(list, const Offset(0, -200));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Clear 4 codes'), findsOneWidget);
    await shutdown(tester, s);
  });
}

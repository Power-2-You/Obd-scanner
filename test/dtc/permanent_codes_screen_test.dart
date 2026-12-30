import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/presentation/faults/fault_code_tile.dart';
import 'package:my_garage_hero_iq/presentation/faults/faults_screen.dart';
import 'package:my_garage_hero_iq/presentation/faults/scan_check_screen.dart';

import '../support/simulator/simulated_vehicle.dart';

import 'package:provider/provider.dart';

import '../obd/simulator_data_test.dart' show ready;
import '../obd/test_support.dart';

/// Permanent codes on the Codes tab: grouped, never doubled up, never an
/// all-clear, and the used-car check's signal.
void main() {
  Future<FaultScanController> scanned(
    WidgetTester tester,
    SimulationScenario scenario,
  ) async {
    final session = await tester.runAsync(() => ready(scenario));
    final faults = FaultScanController(
      connection: readyConnection(session!),
      telemetry: Telemetry(log: DiagnosticLog()),
    );
    await tester.runAsync(faults.scan);
    return faults;
  }

  Future<FaultScanController> scripted(
    WidgetTester tester,
    Map<String, List<String?>> vehicle,
  ) async {
    final session = await tester.runAsync(
      () => readySession(ScriptedElm({...handshake(), ...vehicle})),
    );
    final faults = FaultScanController(
      connection: readyConnection(session!),
      telemetry: Telemetry(log: DiagnosticLog()),
    );
    await tester.runAsync(faults.scan);
    return faults;
  }

  Future<void> show(
    WidgetTester tester,
    FaultScanController f, {
    Size size = const Size(393, 852),
    double text = 1,
    Widget page = const Scaffold(body: FaultsScreen()),
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    if (text != 1) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ConnectionController>.value(
            value: f.connection,
          ),
          ChangeNotifierProvider<FaultScanController>.value(value: f),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: page),
      ),
    );
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The used-car check's own page.
  Future<void> showUsedCar(WidgetTester tester, FaultScanController f) =>
      show(tester, f, page: const ScanCheckScreen(ScanCheck.usedCar));

  /// A code's tile in the grouped list.
  Finder tile(String code) =>
      find.ancestor(of: find.text(code), matching: find.byType(FaultCodeTile));

  /// The value on the used-car card's permanent-code row.
  Finder permanentRow(String value) => find.descendant(
    of: find.ancestor(
      of: find.text('Permanent codes'),
      matching: find.byType(Row),
    ),
    matching: find.text(value),
  );

  testWidgets('recently cleared car: a permanent code, never “No fault '
      'codes”', (tester) async {
    final f = await scanned(tester, SimulationScenario.recentlyCleared);
    await show(tester, f);

    expect(find.text('1 permanent code'), findsOneWidget);
    // No scanner can clear it, so clearing isn't offered.
    expect(find.text('Diagnose'), findsOneWidget);
    expect(find.text('Clear codes'), findsNothing);
    expect(find.text('No codes found'), findsNothing);
    expect(
      find.textContaining('didn’t report any stored or pending codes'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'it still keeps a permanent code, P0420. That’s a fault its own '
        'self-tests haven’t confirmed is fixed yet.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('may not have shown up yet'), findsOneWidget);

    // The Faults UI groups it under its own heading.
    expect(find.text('Permanent codes'), findsOneWidget);
    expect(find.text('Stored codes'), findsNothing);
    expect(tile('P0420'), findsOneWidget);
    expect(find.textContaining('A scanner can’t clear them'), findsOne);

    await showUsedCar(tester, f);
    // The used-car check: the signal, hedged, and a question for the seller.
    expect(find.text('Codes may have been cleared recently'), findsOneWidget);
    expect(permanentRow('P0420'), findsOneWidget);
    expect(
      find.textContaining(
        'so it shows a recent fault even though the codes '
        'were cleared',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('doesn’t prove the fault is still there'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Was the fault behind P0420 repaired, and has the car been driven '
        'enough since for its self-tests to confirm it?',
      ),
      findsOneWidget,
    );
  });

  testWidgets('check-engine car: P0420 is listed once, as stored, and says '
      'it is also permanent', (tester) async {
    final f = await scanned(tester, SimulationScenario.checkEngine);
    await show(tester, f);

    expect(find.text('4 codes found'), findsOneWidget);
    expect(find.text('Stored codes'), findsOneWidget);
    expect(find.text('Permanent codes'), findsNothing, reason: 'not doubled');
    expect(tile('P0420'), findsOneWidget);
    expect(
      find.descendant(
        of: tile('P0420'),
        matching: find.textContaining('Also a permanent code'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: tile('P0301'),
        matching: find.textContaining('Also a permanent code'),
      ),
      findsNothing,
    );
    expect(find.textContaining('Also a permanent code'), findsOneWidget);

    await showUsedCar(tester, f);
    expect(find.text('No sign of recent clearing'), findsOneWidget);
    expect(permanentRow('P0420'), findsOneWidget);
    expect(
      find.textContaining('P0420 is also kept as a permanent code'),
      findsOneWidget,
    );
    expect(find.textContaining('Was the fault behind'), findsNothing);
  });

  testWidgets('healthy car: none, said plainly', (tester) async {
    final f = await scanned(tester, SimulationScenario.healthyDriving);
    await show(tester, f);
    expect(find.text('No codes found'), findsOneWidget);
    expect(find.text('Permanent codes'), findsNothing);
    await showUsedCar(tester, f);
    expect(permanentRow('None'), findsOneWidget);
  });

  testWidgets('older car: not reported, never “none”', (tester) async {
    final f = await scanned(tester, SimulationScenario.legacyIso9141);
    await show(tester, f);
    expect(find.text('Permanent codes'), findsNothing);
    await showUsedCar(tester, f);
    expect(permanentRow('Not reported by this car'), findsOneWidget);
    expect(permanentRow('None'), findsNothing);
  });

  testWidgets('stored codes that could not be read stay unknown, even with '
      'a permanent code', (tester) async {
    final f = await scripted(tester, {
      '03': ['NO DATA\r\r>'],
      '07': ['NO DATA\r\r>'],
      '0101': ['7E80641010007650000\r\r>'],
      '0A': ['7E8044A010420000000\r\r>'], // P0420
    });
    await show(tester, f);
    expect(find.text('Couldn’t read the codes'), findsOneWidget);
    expect(find.textContaining('not an all-clear'), findsOneWidget);
    expect(find.text('1 permanent code'), findsNothing);
    expect(find.text('Permanent codes'), findsOneWidget);
    expect(tile('P0420'), findsOneWidget);
  });

  for (final scenario in [
    SimulationScenario.recentlyCleared,
    SimulationScenario.checkEngine,
  ]) {
    testWidgets('fits at 200% text on a 320-point phone: ${scenario.name}', (
      tester,
    ) async {
      final f = await scanned(tester, scenario);
      await show(tester, f, size: const Size(320, 568), text: 2);
      final scroll = find.byType(Scrollable).first;
      for (var i = 0; i < 80; i++) {
        expect(tester.takeException(), isNull);
        final pos = tester.state<ScrollableState>(scroll).position;
        if (pos.pixels >= pos.maxScrollExtent) break;
        await tester.drag(scroll, const Offset(0, -300));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      // The code's tile is still a comfortable target.
      final box = tester.getSize(tile('P0420'));
      expect(box.height, greaterThanOrEqualTo(44));
    });
  }
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_screen.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import 'app_flow_test.dart' show boot, settle, shutdown;

/// The dashboard's fault-code chip and health card say only what was read:
/// before a scan, the light and the stored-code count the car reports
/// (never "no stored or pending codes"); after one, every code the Faults
/// tab lists – pending and permanent ones too.
void main() {
  Future<AppServices> connect(
    WidgetTester tester,
    SimulationScenario scenario,
  ) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await s.settings.acknowledgeLiveDataSafety();
    await settle(tester, steps: 4);
    unawaited(s.connection.connectSimulated(scenario));
    await settle(tester, steps: 40);
    expect(s.connection.isReady, isTrue, reason: '$scenario should connect');
    return s;
  }

  Future<void> scan(WidgetTester tester, AppServices s) async {
    s.live.stop();
    await settle(tester, steps: 6);
    unawaited(s.faults.scan());
    await settle(tester, steps: 30);
    expect(s.faults.hasResult, isTrue);
  }

  StatChip codesChip(WidgetTester tester) => tester.widget<StatChip>(
    find.descendant(
      of: find.byType(DashboardScreen),
      matching: find.byWidgetPredicate(
        (w) => w is StatChip && w.label == 'Fault codes',
      ),
    ),
  );

  testWidgets('healthy car before a scan: codes nobody read are not an '
      'all-clear', (tester) async {
    final handle = tester.ensureSemantics();
    final s = await connect(tester, SimulationScenario.healthyDriving);
    expect(codesChip(tester).value, '0');
    expect(
      find.bySemanticsLabel('Fault codes, 0 stored, as reported by your car'),
      findsOne,
    );
    expect(find.text('No stored or pending codes'), findsNothing);
    expect(find.textContaining('scan to read'), findsOneWidget);
    await shutdown(tester, s);
    handle.dispose();
  });

  testWidgets('check-engine car: before a scan the light and the reported '
      'codes are scored; after it the chip counts pending codes too', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final s = await connect(tester, SimulationScenario.checkEngine);
    expect(codesChip(tester).value, '3');
    expect(find.text('Needs attention'), findsOneWidget);

    await scan(tester, s);
    final listed = s.faults.allCodes.length;
    expect((s.faults.storedCount, s.faults.pendingCount, listed), (3, 1, 4));
    final chip = codesChip(tester);
    expect(chip.value, '4', reason: 'as the Faults tab and its badge count');
    expect(chip.status, BrandColors.danger);
    expect(
      find.bySemanticsLabel(
        'Fault codes, 4: 3 stored, 1 pending, check-engine light on',
      ),
      findsOne,
    );
    expect(find.text('Needs attention'), findsOneWidget);
    await shutdown(tester, s);
    handle.dispose();
  });

  testWidgets('codes recently cleared: after a scan the permanent code is '
      'counted, never shown as zero', (tester) async {
    final handle = tester.ensureSemantics();
    final s = await connect(tester, SimulationScenario.recentlyCleared);
    await scan(tester, s);
    expect(s.faults.permanentCount, 1);
    final chip = codesChip(tester);
    expect(chip.value, '1');
    expect(chip.status, BrandColors.caution);
    expect(find.bySemanticsLabel('Fault codes, 1 permanent'), findsOne);
    await shutdown(tester, s);
    handle.dispose();
  });

  testWidgets('not connected: a saved scan that found only a permanent code '
      'never reads "No codes"', (tester) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await s.vehicles.add(make: 'Toyota', model: 'Corolla', year: 2015);
    final car = s.vehicles.active!;
    await s.history.save(
      DiagnosticReport(
        id: 'cleared-1',
        createdAt: DateTime(2026, 10, 12, 15, 41),
        dataOrigin: 'simulated',
        scannerName: 'Demo IQ (simulated)',
        vehicleId: car.id,
        vehicle: car.toJson(includeVin: false),
        faultScan: FaultScanState.complete,
        milOn: false,
        permanentCodes: const [
          DiagnosticTroubleCode(code: 'P0420', status: DtcStatus.permanent),
        ],
        permanentAnswered: true,
      ),
    );
    await settle(tester, steps: 10);
    final card = find.textContaining('1 permanent code');
    await tester.scrollUntilVisible(card, 300);
    expect(card, findsOneWidget);
    expect(find.textContaining('No codes'), findsNothing);
  });
}

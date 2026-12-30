import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/presentation/mechanic/mechanic_guide_view.dart';
import 'package:my_garage_hero_iq/presentation/faults/fault_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/faults/faults_screen.dart';
import 'package:my_garage_hero_iq/presentation/report/report_parts.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../support/simulator/simulated_vehicle.dart';

import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';

import '../obd/simulator_data_test.dart' show ready;
import '../obd/test_support.dart';

const _clean = {
  '03': ['7E80243000000000000\r\r>'],
  '07': ['7E80247000000000000\r\r>'],
  '0101': ['7E80641010007650000\r\r>'], // light off, no codes
};

/// A connected car scanned clean 20 minutes ago, and live data that has
/// read the car's status since: [liveStatus] (null for none).
Future<(FaultScanController, LiveDataController)> scannedThenLive(
  WidgetTester tester, {
  MonitorStatus? liveStatus,
}) async {
  final session = await tester.runAsync(
    () => readySession(ScriptedElm({...handshake(), ..._clean})),
  );
  final c = readyConnection(session!);
  final faults = FaultScanController(
    connection: c,
    telemetry: Telemetry(log: DiagnosticLog()),
  );
  await tester.runAsync(faults.scan);
  final now = DateTime.now();
  faults.scannedAt = now.subtract(const Duration(minutes: 20));
  final live = LiveDataController(
    connection: c,
    settings: SettingsRepository(MemoryDocumentStore()),
    log: DiagnosticLog(),
  );
  if (liveStatus != null) {
    live
      ..monitorStatus = liveStatus
      ..slowValuesAt = now;
  }
  return (faults, live);
}

Future<void> pump(
  WidgetTester tester,
  FaultScanController faults,
  Widget page, {
  LiveDataController? live,
}) async {
  tester.view.physicalSize = const Size(1179, 2556);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ConnectionController>.value(
          value: faults.connection,
        ),
        ChangeNotifierProvider<FaultScanController>.value(value: faults),
        if (live != null)
          ChangeNotifierProvider<LiveDataController>.value(value: live),
        ChangeNotifierProvider<VehicleRepository>(
          create: (_) => VehicleRepository(MemoryDocumentStore()),
        ),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: page),
    ),
  );
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('codes found: diagnose, clear and scan again are all offered', (
    tester,
  ) async {
    final session = await tester.runAsync(
      () => ready(SimulationScenario.checkEngine),
    );
    final faults = FaultScanController(
      connection: readyConnection(session!),
      telemetry: Telemetry(log: DiagnosticLog()),
    );
    await tester.runAsync(faults.scan);
    await pump(tester, faults, const Scaffold(body: FaultsScreen()));
    expect(find.text('Diagnose'), findsOneWidget);
    expect(find.text('Clear codes'), findsOneWidget);
    expect(find.text('Scan again'), findsOneWidget);
    expect(find.textContaining('never clears'), findsNothing);
    // The first code is on screen without scrolling.
    expect(tester.getBottomLeft(find.text('P0301')).dy, lessThan(500));
    await tester.ensureVisible(find.text('Clear codes'));
    await tester.tap(find.text('Clear codes'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Clear 4 codes'), findsOneWidget);
  });

  testWidgets('a light that came on after a clean scan is shown on, and the '
      'scan out of date', (tester) async {
    final (faults, live) = await scannedThenLive(
      tester,
      liveStatus: const MonitorStatus(milOn: true, dtcCount: 1),
    );
    await pump(
      tester,
      faults,
      const Scaffold(body: FaultsScreen()),
      live: live,
    );

    expect(find.text('Check-engine light on'), findsOneWidget);
    expect(find.text('Check-engine light off'), findsNothing);
    expect(find.text('Scan out of date'), findsOneWidget);
    expect(find.text('No codes found'), findsNothing);
    expect(
      find.textContaining('came on after the last scan at'),
      findsOneWidget,
    );
    // Not the mismatch note about a scan that "only" read some codes.
    expect(find.textContaining('could be read'), findsNothing);
  });

  testWidgets('a live reading that agrees with the scan keeps it clean', (
    tester,
  ) async {
    final (faults, live) = await scannedThenLive(
      tester,
      liveStatus: const MonitorStatus(milOn: false, dtcCount: 0),
    );
    await pump(
      tester,
      faults,
      const Scaffold(body: FaultsScreen()),
      live: live,
    );
    expect(find.text('No codes found'), findsOneWidget);
    expect(find.text('Check-engine light off'), findsOneWidget);
  });

  testWidgets('Diagnose says the scan is out of date', (tester) async {
    final (faults, live) = await scannedThenLive(
      tester,
      liveStatus: const MonitorStatus(milOn: true, dtcCount: 1),
    );
    await pump(
      tester,
      faults,
      Scaffold(
        body: SingleChildScrollView(
          child: MechanicGuideView(open: const {}, onToggle: (_) {}),
        ),
      ),
      live: live,
    );
    expect(find.textContaining('came on after the last scan at'), findsWidgets);
    expect(find.text('Scan again'), findsOneWidget);
    expect(find.text('No codes found'), findsNothing);
    expect(find.text('Treat it as a fault'), findsOneWidget);
  });

  testWidgets('a stored code that is also permanent says so on its detail', (
    tester,
  ) async {
    final session = await tester.runAsync(
      () => ready(SimulationScenario.checkEngine),
    );
    final faults = FaultScanController(
      connection: readyConnection(session!),
      telemetry: Telemetry(log: DiagnosticLog()),
    );
    await tester.runAsync(faults.scan);
    final p0420 = faults.stored!.codes.firstWhere((c) => c.code == 'P0420');
    final p0301 = faults.stored!.codes.firstWhere((c) => c.code == 'P0301');
    expect(faults.isAlsoPermanent(p0420), isTrue);

    const line =
        'Also a permanent code: it stays until the car’s self-tests confirm '
        'the fix.';
    await pump(tester, faults, FaultDetailScreen(dtc: p0420));
    expect(find.text(line), findsOneWidget);

    await pump(tester, faults, FaultDetailScreen(dtc: p0301));
    expect(find.text(line), findsNothing);
  });

  testWidgets('the report’s code card lists the permanent codes', (
    tester,
  ) async {
    final (faults, _) = await scannedThenLive(tester);
    DiagnosticReport report(bool? answered, List<String> codes) =>
        DiagnosticReport(
          id: 'r',
          createdAt: DateTime(2026, 10, 27, 9),
          scannerName: 'IQ',
          faultScan: FaultScanState.complete,
          scannedAt: DateTime(2026, 10, 27, 9),
          milOn: false,
          reportedDtcCount: 0,
          permanentAnswered: answered,
          permanentCodes: [
            for (final c in codes)
              DiagnosticTroubleCode(code: c, status: DtcStatus.permanent),
          ],
        );
    Future<void> show(DiagnosticReport r) =>
        pump(tester, faults, Scaffold(body: FaultCodesCard(report: r)));

    await show(report(true, ['P0420']));
    expect(find.text('Permanent codes'), findsOneWidget);
    expect(find.text('P0420'), findsOneWidget);
    expect(find.textContaining('self-tests confirm the fault'), findsOneWidget);

    await show(report(false, []));
    expect(find.text('Not reported by the vehicle'), findsOneWidget);

    await show(report(null, []));
    expect(find.text('Permanent codes'), findsNothing);
  });
}

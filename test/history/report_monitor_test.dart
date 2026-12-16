import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/cloud/sync_controller.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/report_builder.dart';
import 'package:my_garage_hero_iq/history/report_content.dart';
import 'package:my_garage_hero_iq/history/report_pdf.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/obd/trip_computer.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/health_score.dart';

import '../obd/test_support.dart';
import 'report_pdf_test.dart' show pdfText;
import 'report_rig.dart';

/// Reports tell the same story as the Faults tab and the guide: the light as
/// it is when the report is made (and when it changed after the scan), the
/// permanent codes the car keeps, and where the trip's fuel figures came
/// from – even once the engine is off.
void main() {
  final brand = ReportPdfBrand(
    mark: File('assets/brand/mgh_icon_gold.png').readAsBytesSync(),
    wordmark: File('assets/brand/mgh_wordmark_white.png').readAsBytesSync(),
  );

  group('The light comes on after a clean scan', () {
    /// A complete, clean scan 20 minutes ago with the light off; live data
    /// now reads the light on with one stored code.
    Future<ScenarioRig> lightOnAfterScan() async {
      final rig = await ScenarioRig.start(SimulationScenario.healthyDriving);
      expect(rig.faults.state, FaultScanState.complete);
      expect(rig.faults.monitor?.milOn, isFalse);
      final now = DateTime.now();
      rig.faults.scannedAt = now.subtract(const Duration(minutes: 20));
      rig.live
        ..monitorStatus = MonitorStatus(
          milOn: true,
          dtcCount: 1,
          monitors: rig.faults.monitor!.monitors,
        )
        ..slowValuesAt = now;
      return rig;
    }

    test('the report shows the light on and the scan out of date', () async {
      final rig = await lightOnAfterScan();
      final report = rig.snapshot();

      // As the dashboard shows it.
      expect(report.milOn, rig.live.freshMonitorStatus!.milOn);
      expect(report.milOn, isTrue);
      expect(report.reportedDtcCount, 1);
      // What the scan saw is kept, because it differs.
      expect(report.scanMilOn, isFalse);
      expect(report.scanReportedDtcCount, 0);
      expect(report.changedSinceScan, isTrue);
      expect(
        report.crossChecks.single,
        startsWith('The check-engine light came on after the last scan at '),
      );
      expect(report.crossChecks.single, endsWith('to read the new code.'));
      // Never the health score's green "no codes": the out-of-date scan's
      // zero is not scored, the car's own count is, as on the dashboard.
      final codes = report.health!.factors.firstWhere(
        (f) => f.label == 'Fault codes',
      );
      expect(codes.detail, contains('Check-engine light on'));
      expect(codes.detail, contains('1 stored code reported'));
      expect(codes.status, FactorStatus.bad);
      // The next steps start from scanning again.
      expect(
        ReportBuilder.nextSteps(report),
        contains(report.crossChecks.single),
      );
      // The freeze frame wasn't missed: the light was off at the scan.
      expect(
        ReportContent(report).freezeFrameMissing,
        startsWith('None stored.'),
      );
    });

    test('text, PDF and a saved copy all say so', () async {
      final rig = await lightOnAfterScan();
      final report = rig.snapshot();
      final note = report.crossChecks.single;

      final text = ReportBuilder.toText(report);
      expect(text, contains('Check-engine light: ON'));
      expect(text, contains('Note: $note'));

      final pdf = pdfText(
        await ReportPdf.build(report, brand: brand, compress: false),
      );
      expect(pdf, contains('came on after the last scan at'));

      final back = DiagnosticReport.fromJson(report.toJson());
      expect(back.milOn, isTrue);
      expect(back.scanMilOn, isFalse);
      expect(back.crossChecks, [note]);
      expect(back.copyWith(notes: 'n').crossChecks, [note]);

      // The backup row keeps its shape; the light is the current one.
      final row = SyncController.reportRow(report);
      expect(row['mil_on'], isTrue);
      expect(row['code_count'], 0);
    });

    test('a live reading that agrees adds nothing to the report', () async {
      final rig = await ScenarioRig.start(SimulationScenario.healthyDriving);
      rig.live.slowValuesAt = DateTime.now();
      final report = rig.snapshot();
      expect(report.milOn, isFalse);
      expect(report.changedSinceScan, isFalse);
      expect(report.crossChecks, isEmpty);
      final json = report.toJson();
      expect(json.containsKey('scanMilOn'), isFalse);
      expect(json.containsKey('scanReportedDtcCount'), isFalse);
    });

    test('reports saved before this still read the same', () {
      final legacy = DiagnosticReport.fromJson(legacyJson());
      expect(legacy.changedSinceScan, isFalse);
      expect(legacy.scanMilOn, isNull);
      expect(legacy.crossChecks, isEmpty);
      // A hand-built report with the light on and no codes: the scan's own
      // cross-check, as before.
      final r = DiagnosticReport(
        id: 'r',
        createdAt: DateTime(2026, 1, 1, 9),
        dataOrigin: 'live',
        scannerName: 'IQ',
        faultScan: FaultScanState.complete,
        scannedAt: DateTime(2026, 1, 1, 8, 59),
        reportedDtcCount: 0,
        milOn: true,
      );
      expect(r.crossChecks.single, contains('no stored or pending codes'));
    });
  });

  group('Permanent codes', () {
    test('kept apart from the code count, said in every form', () async {
      final rig = await ScenarioRig.start(SimulationScenario.recentlyCleared);
      final report = rig.snapshot();
      expect(report.permanentAnswered, isTrue);
      expect(report.permanentCodes.map((c) => c.code), ['P0420']);
      // Stored and pending only, as before: nothing new in the cloud row.
      expect(report.codeCount, 0);
      expect(SyncController.reportRow(report)['code_count'], 0);

      final c = ReportContent(report);
      expect(c.permanentSummary, 'P0420');
      final text = ReportBuilder.toText(report);
      expect(text, contains('Permanent codes: P0420'));
      expect(text, contains(ReportContent.permanentNote));
      final pdf = pdfText(
        await ReportPdf.build(report, brand: brand, compress: false),
      );
      expect(pdf, contains('Permanent codes: P0420'));

      // Never "no trouble codes" while one is kept.
      final steps = ReportBuilder.nextSteps(report);
      expect(steps.join(), isNot(contains('No trouble codes were reported')));
      expect(
        steps,
        contains(startsWith('The vehicle still keeps P0420 as a permanent')),
      );

      final back = DiagnosticReport.fromJson(report.toJson());
      expect(back.permanentKnown, isTrue);
      expect(back.permanentCodes.single.code, 'P0420');
      expect(back.permanentCodes.single.status, DtcStatus.permanent);
    });

    test('a stored code that is also permanent is not repeated', () async {
      final rig = await ScenarioRig.start(SimulationScenario.checkEngine);
      final report = rig.snapshot();
      expect(ReportContent(report).permanentSummary, 'P0420');
      expect(
        ReportBuilder.nextSteps(report).join(),
        isNot(contains('still keeps')),
      );
    });

    test('none, not reported, or not read', () async {
      final healthy = (await ScenarioRig.start(
        SimulationScenario.healthyDriving,
      )).snapshot();
      expect(ReportContent(healthy).permanentSummary, 'None');
      expect(ReportBuilder.toText(healthy), contains('Permanent codes: None'));

      final older = (await ScenarioRig.start(SimulationScenario.legacyIso9141))
          .snapshot();
      expect(older.permanentAnswered, isFalse);
      expect(
        ReportContent(older).permanentSummary,
        'Not reported by the vehicle',
      );
      expect(
        DiagnosticReport.fromJson(older.toJson()).permanentAnswered,
        isFalse,
      );

      final unscanned = (await ScenarioRig.start(
        SimulationScenario.healthyDriving,
        scan: false,
      )).snapshot();
      expect(unscanned.permanentAnswered, isNull);
      expect(ReportContent(unscanned).permanentSummary, isNull);
      expect(ReportBuilder.toText(unscanned), isNot(contains('Permanent')));
      // Reports from before this was kept say nothing about them.
      expect(
        ReportContent(DiagnosticReport.fromJson(legacyJson())).permanentSummary,
        isNull,
      );
    });
  });

  group('Where the trip’s fuel figures came from', () {
    final now = DateTime(2026, 10, 26, 14, 40);

    /// A report made after the drive, with the engine off so no fuel flow is
    /// current: [trip] is what the trip computer recorded. With [connected]
    /// false the scanner has gone as well.
    Future<DiagnosticReport> after(
      TripSnapshot trip, {
      bool connected = true,
    }) async {
      final session = await readySession(ScriptedElm(handshake()));
      final c = readyConnection(session)
        ..connectedAt = connected
            ? now.subtract(const Duration(hours: 1))
            : null;
      final report = ReportBuilder.snapshot(
        connection: c,
        faults: FaultScanController(
          connection: c,
          telemetry: Telemetry(log: DiagnosticLog()),
        ),
        live: LiveDataController(
          connection: c,
          settings: SettingsRepository(MemoryDocumentStore()),
          log: DiagnosticLog(),
          clock: () => now,
        ),
        trip: trip,
      );
      expect(
        report.calculated.where((x) => x.key == 'fuel_flow'),
        isEmpty,
        reason: 'no fuel flow is current at report time',
      );
      return report;
    }

    TripSnapshot drive({required bool estimated}) => sampleTrip(
      end: now.subtract(const Duration(minutes: 5)),
      fuelEstimated: estimated,
    );

    ReportFact fact(DiagnosticReport r, String label) =>
        ReportContent(r).tripFacts.firstWhere((f) => f.label == label);

    test('fuel added up from airflow: badged as an estimate', () async {
      final report = await after(drive(estimated: true));
      expect(report.trip!.fuelEstimated, isTrue);
      expect(fact(report, 'Fuel used').badge, 'Estimate');
      expect(
        fact(report, 'Fuel used').detail,
        contains('Estimated from airflow'),
      );
      expect(fact(report, 'Average fuel economy').badge, 'Estimate');
      // And when the saved report is opened again.
      final back = DiagnosticReport.fromJson(report.toJson());
      expect(back.trip!.fuelEstimated, isTrue);
      expect(fact(back, 'Fuel used').badge, 'Estimate');
    });

    test('the engine’s own fuel rate: no badge, and says so', () async {
      final report = await after(drive(estimated: false));
      expect(report.trip!.fuelEstimated, isFalse);
      expect(fact(report, 'Fuel used').badge, isNull);
      expect(
        fact(report, 'Fuel used').detail,
        contains('Added up from the engine’s fuel-rate reading.'),
      );
    });

    test(
      'once the scanner has gone the trip still says which it was',
      () async {
        final gone = await after(drive(estimated: true), connected: false);
        expect(gone.trip!.fuelEstimated, isTrue);
        expect(fact(gone, 'Fuel used').badge, 'Estimate');
      },
    );

    test('a trip without a fuel figure claims nothing about it', () async {
      final start = now.subtract(const Duration(minutes: 20));
      final report = await after(
        TripSnapshot(
          startedAt: start,
          lastSampleAt: start.add(const Duration(minutes: 10)),
          duration: const Duration(minutes: 10),
          distanceKm: 6,
        ),
      );
      expect(report.trip!.fuelUsedL, isNull);
      expect(report.trip!.fuelEstimated, isNull);
    });

    test('the trip computer’s own record reaches the report', () async {
      // A petrol car whose engine never reports its fuel rate: every litre
      // comes from airflow.
      final source = _Readings();
      final readings = <String, double>{'speed': 50, 'rpm': 1800, 'maf': 9};
      var clock = now.subtract(const Duration(minutes: 3));
      final computer = TripComputer(
        source: source,
        read: (key) => readings[key],
        sessionKey: () => 'connection',
        fuelTypeCode: () => 1,
        clock: () => clock,
      );
      addTearDown(computer.dispose);
      for (var i = 0; i < 30; i++) {
        clock = clock.add(const Duration(seconds: 1));
        source.ping();
      }
      expect(computer.trip.fuelEstimated, isTrue);
      final report = await after(computer.trip);
      expect(report.trip!.fuelEstimated, isTrue);
      expect(fact(report, 'Fuel used').badge, 'Estimate');
    });

    test('what the trip recorded wins over the fuel flow at report time', () {
      final rich = richReport(); // fuel flow at report time: an estimate
      expect(fact(rich, 'Fuel used').badge, 'Estimate', reason: 'fallback');
      final exact = richReport(
        trip: TripSummary.of(sampleTrip(), fuelEstimated: false),
      );
      expect(fact(exact, 'Fuel used').badge, isNull);
      expect(fact(exact, 'Average fuel economy').badge, isNull);
    });

    test('older saved trips have no record, not a guess', () {
      final json = TripSummary.of(sampleTrip())!.toJson();
      expect(json.containsKey('fuelEstimated'), isFalse);
      expect(TripSummary.fromJson(json).fuelEstimated, isNull);
      expect(
        TripSummary.fromJson({...json, 'fuelEstimated': 'yes'}).fuelEstimated,
        isNull,
      );
    });
  });
}

/// Stands in for live data: tells the trip computer new readings are in.
class _Readings extends ChangeNotifier {
  void ping() => notifyListeners();
}

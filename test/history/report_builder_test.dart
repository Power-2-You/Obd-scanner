import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/report_builder.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../obd/test_support.dart';

const _noData = 'NO DATA\r\r>';
const _monitorMilOn3 = '7E80641018307650000\r\r>'; // MIL on, 3 DTCs
const _twoStored = '7E80643020301042000\r\r>'; // 43 02 P0301 P0420
const _nonePending = '7E80247000000000000\r\r>'; // 47 00

class Rig {
  Rig(this.faults, this.live, this.connection);
  final FaultScanController faults;
  final LiveDataController live;
  final ConnectionController connection;

  DiagnosticReport snapshot() => ReportBuilder.snapshot(
    connection: connection,
    faults: faults,
    live: live,
  );
}

Future<Rig> rig(
  Map<String, List<String?>> vehicle, {
  DateTime Function()? clock,
}) async {
  final session = await readySession(ScriptedElm({...handshake(), ...vehicle}));
  final c = readyConnection(session);
  final faults = FaultScanController(
    connection: c,
    telemetry: Telemetry(log: DiagnosticLog()),
  );
  final live = LiveDataController(
    connection: c,
    settings: SettingsRepository(MemoryDocumentStore()),
    log: DiagnosticLog(),
    clock: clock,
  );
  return Rig(faults, live, c);
}

void main() {
  group('A fault scan that never happened is not "zero codes"', () {
    test('snapshot, text and next steps all say so', () async {
      final r = await rig({});
      final report = r.snapshot();

      expect(report.faultScan, FaultScanState.notScanned);
      expect(report.storedCodes, isEmpty);
      expect(report.scannedAt, isNull);
      expect(report.reportedDtcCount, isNull);
      expect(report.knownCodeCount, isNull);

      final json = report.toJson();
      expect(json['faultScan'], 'notScanned');
      expect(json['scannedAt'], isNull, reason: 'not "now"');
      expect(json['reportedDtcCount'], isNull, reason: 'not 0');

      final text = ReportBuilder.toText(report);
      expect(text, contains('Not scanned'));
      expect(text, contains('Fault scan: not scanned'));
      expect(
        text,
        isNot(contains('No stored or pending emission-related codes reported')),
      );
      expect(ReportBuilder.nextSteps(report).first, contains('not been read'));
    });
  });

  group('A scan nobody answered is "unknown", not "none"', () {
    test('the monitor count is kept and the gap is stated', () async {
      final r = await rig({
        '03': [_noData],
        '07': [_noData],
        '0101': [_monitorMilOn3],
      });
      await r.faults.scan();
      final report = r.snapshot();

      expect(report.faultScan, FaultScanState.unreadable);
      expect(report.storedCodes, isEmpty);
      expect(report.reportedDtcCount, 3, reason: 'from the vehicle monitor');
      expect(report.milOn, isTrue);
      expect(report.scannedAt, isNotNull);
      expect(report.knownCodeCount, isNull);

      final text = ReportBuilder.toText(report);
      expect(text, contains('Result unknown'));
      expect(text, contains('This is not an all-clear'));
      expect(text, contains('reports 3 stored codes'));
      expect(
        text,
        isNot(contains('No stored or pending emission-related codes reported')),
      );
      final steps = ReportBuilder.nextSteps(report);
      expect(steps.first, contains('did not answer'));
      expect(steps.any((s) => s.contains('reports 3 stored codes')), isTrue);
    });
  });

  group('A real scan reads as before', () {
    test('codes, scan time and consistent count', () async {
      final r = await rig({
        '03': [_twoStored],
        '07': [_nonePending],
        '0101': ['7E80641018207650000\r\r>'], // MIL on, 2 DTCs
      });
      await r.faults.scan();
      final report = r.snapshot();
      expect(report.faultScan, FaultScanState.complete);
      expect(report.storedCodes.map((c) => c.code), ['P0301', 'P0420']);
      expect(report.reportedDtcCount, 2);
      expect(report.crossChecks, isEmpty);
      expect(report.knownCodeCount, 2);

      expect(ReportBuilder.toText(report), isNot(contains('Result unknown')));
    });

    test(
      'a complete scan with no codes keeps the plain all-clear text',
      () async {
        final r = await rig({
          '03': ['7E80243000000000000\r\r>'],
          '07': [_nonePending],
          '0101': ['7E80641010007650000\r\r>'], // MIL off, 0 DTCs
        });
        await r.faults.scan();
        final text = ReportBuilder.toText(r.snapshot());
        expect(text, contains('No stored or pending emission-related codes'));
      },
    );
  });

  group('Old readings are not reported as current', () {
    test('a reading older than ~10 s is left out of the snapshot', () async {
      var now = DateTime(2026, 1, 1, 9);
      final r = await rig({}, clock: () => now);
      r.live.readings[Pids.rpm] = PidReading(
        pid: Pids.rpm,
        status: ReadingStatus.live,
        time: now,
        value: 820,
      );
      r.live.readings[Pids.speed] = PidReading(
        pid: Pids.speed,
        status: ReadingStatus.live,
        time: now,
        value: 50,
      );

      var report = r.snapshot();
      expect(report.readings.firstWhere((x) => x.key == 'rpm').value, 820);

      now = now.add(const Duration(seconds: 30));
      // Speed is refreshed, RPM is not.
      r.live.readings[Pids.speed] = PidReading(
        pid: Pids.speed,
        status: ReadingStatus.live,
        time: now,
        value: 52,
      );
      report = r.snapshot();
      final rpm = report.readings.firstWhere((x) => x.key == 'rpm');
      expect(rpm.value, isNull);
      expect(rpm.status, 'stale');
      expect(rpm.display, 'Out of date');
      expect(report.readings.firstWhere((x) => x.key == 'speed').value, 52);
    });

    test(
      'a reading flagged stale after a failed refresh is excluded at once',
      () async {
        final now = DateTime(2026, 1, 1, 9);
        final r = await rig({}, clock: () => now);
        r.live.readings[Pids.rpm] = PidReading(
          pid: Pids.rpm,
          status: ReadingStatus.live,
          time: now,
          value: 820,
        ).asStale();
        final rpm = r.snapshot().readings.firstWhere((x) => x.key == 'rpm');
        expect(rpm.value, isNull);
        expect(rpm.status, 'stale');
      },
    );

    test('adapter voltage and MIL from the live monitor age out too', () async {
      var now = DateTime(2026, 1, 1, 9);
      final r = await rig({}, clock: () => now);
      r.live
        ..adapterVoltage = 12.4
        ..monitorStatus = const MonitorStatus(milOn: true, dtcCount: 1)
        ..slowValuesAt = now;
      var report = r.snapshot();
      expect(report.milOn, isTrue);
      expect(report.reportedDtcCount, 1);
      expect(report.readings.any((x) => x.key == 'adapter_voltage'), isTrue);

      now = now.add(const Duration(minutes: 5));
      report = r.snapshot();
      expect(report.milOn, isNull);
      expect(report.reportedDtcCount, isNull);
      expect(report.readings.any((x) => x.key == 'adapter_voltage'), isFalse);
    });
  });

  group('Saved reports', () {
    DiagnosticReport sample({FaultScanState s = FaultScanState.unreadable}) =>
        DiagnosticReport(
          id: 'r1',
          createdAt: DateTime(2026, 1, 1, 9),
          dataOrigin: 'live',
          scannerName: 'IQ',
          faultScan: s,
          scannedAt: DateTime(2026, 1, 1, 8, 59),
          reportedDtcCount: 3,
          milOn: true,
        );

    test('scan state, scan time and reported count survive a round trip', () {
      final back = DiagnosticReport.fromJson(sample().toJson());
      expect(back.faultScan, FaultScanState.unreadable);
      expect(back.scannedAt, DateTime(2026, 1, 1, 8, 59));
      expect(back.reportedDtcCount, 3);
      expect(back.copyWith(notes: 'n').faultScan, FaultScanState.unreadable);
    });

    test('reports saved before scan state existed still load, honestly', () {
      final legacyEmpty = sample().toJson()
        ..remove('faultScan')
        ..remove('scannedAt')
        ..remove('reportedDtcCount');
      // An empty list proves nothing about a scan, so it is not "complete".
      expect(
        DiagnosticReport.fromJson(legacyEmpty).faultScan,
        FaultScanState.notScanned,
      );

      final legacyCodes = {
        ...legacyEmpty,
        'storedCodes': [
          {'code': 'P0301', 'status': 'stored', 'ecu': 2024, 'ecuLabel': 'ECU'},
        ],
      };
      final r = DiagnosticReport.fromJson(legacyCodes);
      expect(r.faultScan, FaultScanState.complete);
      expect(r.storedCodes.single.code, 'P0301');
    });

    test('reports saved by builds that had an AI explanation still load; '
        'the old AI fields are dropped', () {
      final old = {
        ...sample().toJson(),
        'aiQuestion': 'Is it safe to keep driving?',
        'aiAnswer': {
          'summary': 'Likely a misfire on cylinder 1.',
          'possibleCauses': [
            {'cause': 'Spark plug', 'likelihood': 'common', 'reasoning': 'x'},
          ],
          'nextChecks': [
            {'step': 'Check the plug', 'who': 'owner', 'why': 'cheap'},
          ],
          'safetyLevel': 'driveWithCaution',
          'safetyNotes': ['Avoid long trips'],
          'costOutlook': 'Low',
          'unknowns': <String>[],
          'disclaimer': 'Not a diagnosis.',
          'generatedAt': '2026-01-01T09:00:00.000',
        },
      };
      final r = DiagnosticReport.fromJson(old);
      expect(r.id, 'r1');
      expect(r.faultScan, FaultScanState.unreadable);
      expect(r.reportedDtcCount, 3);

      final saved = r.toJson();
      expect(saved.containsKey('aiQuestion'), isFalse);
      expect(saved.containsKey('aiAnswer'), isFalse);
      final text = ReportBuilder.toText(r);
      expect(text, isNot(contains('Spark plug')));
      expect(text, isNot(contains('Likely a misfire')));
      expect(
        ReportBuilder.nextSteps(r).any((s) => s.contains('Check the plug')),
        isFalse,
      );
    });

    test('the default for a hand-built report is "not scanned"', () {
      final r = DiagnosticReport(
        id: 'x',
        createdAt: DateTime(2026),
        dataOrigin: 'live',
        scannerName: 'IQ',
      );
      expect(r.faultScan, FaultScanState.notScanned);
    });
  });
}

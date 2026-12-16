import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/cloud/sync_controller.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/history/report_builder.dart';
import 'package:my_garage_hero_iq/history/report_content.dart';
import 'package:my_garage_hero_iq/obd/derived_metrics.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/health_score.dart';

import 'report_rig.dart';

void main() {
  group('Each new part is in the report only when the car gave it', () {
    test('a check-engine car: freeze frame, readiness, counters, all '
        'readings, calculated values and health', () async {
      final rig = await ScenarioRig.start(SimulationScenario.checkEngine);
      final r = rig.snapshot(trip: sampleTrip());

      expect(r.schema, DiagnosticReport.currentSchema);
      expect(r.recordsDetails, isTrue);
      expect(r.isSimulated, isTrue);

      // Freeze frame: the frame the engine module stored with P0301.
      expect(r.freezeFrame!.triggerCode, 'P0301');
      expect(r.freezeFrame!.value(Pids.rpm), 2140);

      // Readiness: every test the engine has, from the scan.
      expect(r.readiness, isNotNull);
      expect(r.readiness!.ignition, IgnitionType.spark);
      expect(r.readiness!.fitted, isNotEmpty);

      // The car's own counters since the codes were cleared.
      expect(r.sinceCleared!.warmUps, 41);
      expect(r.sinceCleared!.distanceKm, greaterThanOrEqualTo(1204));
      expect(r.sinceCleared!.milDistanceKm, greaterThanOrEqualTo(148));

      // Far more than the original handful of readings, with text for codes.
      final live = r.readings.where((x) => x.value != null).toList();
      expect(live.length, greaterThan(25));
      final fuelSystem = r.reading('fuel_system_status')!;
      expect(fuelSystem.text, isNotEmpty);
      expect(fuelSystem.display, fuelSystem.text);
      expect(r.reading('fuel_type')!.text, 'Petrol');
      expect(r.reading('odometer')!.value, greaterThan(132000));

      // Calculated values only where they could be worked out, honestly
      // marked.
      expect(r.calculated, isNotEmpty);
      for (final c in r.calculated) {
        expect(DerivedMetrics.keys, contains(c.key));
        expect(c.source, isNotEmpty);
      }

      // Trip and health.
      expect(r.trip!.distanceKm, 18.42);
      expect(r.health, isNotNull);
      expect(r.health!.factors.map((f) => f.label), contains('Fault codes'));
    });

    test('a turbo-diesel: compression-ignition self-tests and the fuel '
        'rate the engine reports (not an estimate)', () async {
      final rig = await ScenarioRig.start(SimulationScenario.turboDiesel);
      final r = rig.snapshot();

      expect(r.readiness!.ignition, IgnitionType.compression);
      expect(
        r.readiness!.fitted.map((m) => m.monitor.key),
        contains('pm_filter'),
      );
      expect(r.reading('fuel_type')!.text, 'Diesel');
      // The engine reports its own fuel rate: a reading, not something the
      // app worked out, so it isn't listed again under calculated values.
      expect(r.reading('fuel_rate')!.value, isNotNull);
      expect(r.calculated.where((c) => c.key == 'fuel_flow'), isEmpty);
      final economy = r.calculated.firstWhere((c) => c.key == 'fuel_economy');
      expect(economy.estimated, isFalse, reason: 'from the fuel-rate reading');
      expect(r.freezeFrame, isNull, reason: 'no code, so no frame');
      expect(r.trip, isNull, reason: 'no trip was given');
    });

    test('a car whose codes were just cleared: low counters and unfinished '
        'self-tests are reported as facts, with a calm next step', () async {
      final rig = await ScenarioRig.start(SimulationScenario.recentlyCleared);
      final r = rig.snapshot();
      expect(r.sinceCleared!.warmUps, 2);
      expect(r.readiness!.notReadyCount, greaterThan(0));
      expect(r.readiness!.allReady, isFalse);

      final steps = ReportBuilder.nextSteps(r);
      expect(steps.any((s) => s.contains('have not finished yet')), isTrue);
      expect(steps.any((s) => s.contains('not a fault')), isTrue);

      // Facts only: no wording that reads as an accusation.
      final text = ReportBuilder.toText(r).toLowerCase();
      for (final verdict in [
        'suspicious',
        'tamper',
        'hiding',
        'hidden',
        'wiped',
        'fraud',
        'warning sign',
        'red flag',
      ]) {
        expect(text, isNot(contains(verdict)), reason: verdict);
      }
    });

    test('an older car with few parameters: nothing is filled in', () async {
      final rig = await ScenarioRig.start(SimulationScenario.legacyIso9141);
      final r = rig.snapshot();
      expect(r.reading('odometer')?.value, isNull);
      expect(r.reading('fuel_rate'), isNull, reason: 'never asked, not 0');
      expect(r.calculated.where((c) => c.key == 'fuel_flow'), isEmpty);
      expect(r.sinceCleared, isNull);
      expect(r.freezeFrame, isNull);
    });

    test('ignition off: every new part is absent and the report says '
        '"not reported" or "not read" instead of all clear', () async {
      final rig = await ScenarioRig.start(SimulationScenario.ignitionOff);
      final r = rig.snapshot();
      expect(r.readiness, isNull);
      expect(r.sinceCleared, isNull);
      expect(r.freezeFrame, isNull);
      expect(r.trip, isNull);
      expect(r.calculated, isEmpty);
      // Only the scanner's own measurement of the port: the car is off.
      expect(r.readings.where((x) => x.value != null).map((x) => x.key), [
        'adapter_voltage',
      ]);
      expect(r.health!.score, isNull, reason: 'one check is not a score');

      final c = ReportContent(r);
      expect(c.readinessMissing, isNotNull);
      expect(c.sinceClearedMissing, isNotNull);
      expect(c.freezeFrameMissing, contains('Not read'));
      expect(c.tripMissing, contains('No trip'));
      expect(c.readinessSummary, isNull);

      final text = ReportBuilder.toText(r);
      expect(text, contains('READINESS MONITORS (SELF-TESTS)'));
      expect(text, contains('Not read for this report'));
      expect(text, contains('Engine speed: Unavailable'));
      expect(text, isNot(contains('of 0 ready')));
      expect(text, isNot(contains('All ready')));
    });

    test('a scan without readiness bytes says the vehicle did not report '
        'them; one never run says they were not read', () {
      final asked = DiagnosticReport(
        id: 'a',
        createdAt: DateTime(2026),
        dataOrigin: 'live',
        scannerName: 'IQ',
        milOn: false,
        faultScan: FaultScanState.complete,
      );
      expect(
        ReportContent(asked).readinessMissing,
        'Not reported by the vehicle.',
      );
      expect(
        ReportContent(asked).sinceClearedMissing,
        'Not reported by the vehicle.',
      );
      expect(ReportContent(asked).freezeFrameMissing, contains('None stored'));

      final never = DiagnosticReport(
        id: 'b',
        createdAt: DateTime(2026),
        dataOrigin: 'live',
        scannerName: 'IQ',
      );
      expect(
        ReportContent(never).readinessMissing,
        'Not read for this report.',
      );
      expect(ReportContent(never).sinceClearedMissing, contains('Not read'));
    });

    test('live readiness is used when no scan carried it', () async {
      final rig = await ScenarioRig.start(
        SimulationScenario.recentlyCleared,
        scan: false,
      );
      final r = rig.snapshot();
      expect(r.faultScan, FaultScanState.notScanned);
      expect(r.readiness, isNotNull, reason: 'from the live monitor status');
      expect(r.sinceCleared, isNotNull, reason: 'from live readings');
      expect(r.freezeFrame, isNull);
    });

    test('a reading that went out of date is reported as such', () async {
      var now = DateTime(2026, 1, 1, 9);
      final rig = await ScenarioRig.start(SimulationScenario.healthyDriving);
      final live = LiveDataController(
        connection: rig.connection,
        settings: rig.live.settings,
        log: rig.live.log,
        clock: () => now,
      );
      live.debugIngest(
        PidReading(
          pid: Pids.fuelPressure,
          status: ReadingStatus.live,
          time: now,
          value: 380,
        ),
      );
      now = now.add(const Duration(minutes: 5));
      final r = ReportBuilder.snapshot(
        connection: rig.connection,
        faults: rig.faults,
        live: live,
      );
      final fp = r.reading('fuel_pressure')!;
      expect(fp.value, isNull);
      expect(fp.status, 'stale');
      expect(ReportContent(r).readingFact(fp).value, 'Out of date');
    });
  });

  group('Shared wording', () {
    test('readings are grouped by category in display order, with flags '
        'only where the catalogue has limits', () {
      final c = ReportContent(richReport());
      final titles = c.readingGroups.map((g) => g.title).toList();
      expect(titles, [
        'Driving',
        'Engine',
        'Temperatures',
        'Fuel',
        'Air & throttle',
        'Battery & electrical',
      ]);
      final temps = c.readingGroups.firstWhere(
        (g) => g.title == 'Temperatures',
      );
      final coolant = temps.facts.firstWhere(
        (f) => f.label == 'Engine coolant temperature',
      );
      expect(coolant.value, '112 °C · high');
      expect(coolant.tone, FactTone.caution);
      final oil = temps.facts.firstWhere((f) => f.label.contains('oil'));
      expect(oil.value, 'Not supported by vehicle');
      final engine = c.readingGroups.firstWhere((g) => g.title == 'Engine');
      expect(
        engine.facts.firstWhere((f) => f.label.startsWith('Run time')).value,
        '12 min 34 s',
      );
      // Facts shown with the vehicle are not repeated as readings.
      final all = [for (final g in c.readingGroups) ...g.facts];
      expect(all.any((f) => f.label.startsWith('Odometer')), isFalse);
      expect(all.any((f) => f.label == 'Fuel type'), isFalse);
    });

    test('vehicle facts come from the car and say so', () {
      final c = ReportContent(richReport());
      final facts = {for (final f in c.vehicleFacts) f.label: f.value};
      expect(facts['Odometer (from the car)'], '87,412 km');
      expect(facts['Fuel type (from the car)'], 'Diesel');
      expect(facts['Vehicle protocol'], startsWith('ISO 15765-4'));
    });

    test('the used-car facts are counters and readiness, capped honestly', () {
      final c = ReportContent(
        DiagnosticReport(
          id: 'x',
          createdAt: DateTime(2026),
          dataOrigin: 'live',
          scannerName: 'IQ',
          sinceCleared: const ClearedHistory(
            warmUps: 255,
            distanceKm: 65535,
            minutes: 45,
          ),
        ),
      );
      final facts = {for (final f in c.sinceClearedFacts()) f.label: f.value};
      expect(facts['Distance driven'], '65,535 km or more');
      expect(facts['Engine warm-ups'], '255 or more');
      expect(facts['Engine running time'], '45 min');
      expect(c.distanceSinceCleared, '65,535 km or more');
    });

    test('calculated values carry their source and estimate flag', () {
      final facts = ReportContent(richReport()).calculatedFacts;
      final flow = facts.firstWhere((f) => f.label == 'Fuel flow');
      expect(flow.badge, 'Estimate');
      expect(flow.detail, contains('Estimated from airflow'));
      final torque = facts.firstWhere((f) => f.label == 'Engine torque');
      expect(torque.badge, 'Calculated');
    });

    test('a trip under a minute is not dressed up as a summary', () {
      final short = richReport(
        trip: TripSummary(
          startedAt: DateTime(2026),
          duration: const Duration(seconds: 12),
        ),
      );
      final c = ReportContent(short);
      expect(c.tripShown, isFalse);
      expect(c.tripFacts, isEmpty);
      expect(c.tripMissing, contains('too short'));
      expect(ReportContent(richReport()).tripShown, isTrue);
    });

    test('formatting', () {
      expect(ReportContent.duration(const Duration(seconds: 45)), '45 s');
      expect(ReportContent.duration(const Duration(minutes: 18)), '18 min');
      expect(
        ReportContent.duration(const Duration(hours: 1, minutes: 5)),
        '1 h 5 min',
      );
      expect(ReportContent.minutes(312), '5 h 12 min');
      expect(ReportContent.minutes(18240), '304 h');
      expect(ReportContent.minutes(65535, cap: 65535), '1,092 h or more');
      expect(ReportContent.measure(-0.04, 1, '%'), '0.0 %');
      expect(ReportContent.measure(12, 0, '°'), '12°');
      expect(ReportContent.measure(5, 0, ''), '5');
    });
  });

  group('Saved reports load from any version', () {
    test('everything survives a JSON round trip', () async {
      final rig = await ScenarioRig.start(SimulationScenario.checkEngine);
      final r = rig.snapshot(vehicle: sampleVehicle(), trip: sampleTrip());
      final json = jsonEncode(r.toJson());
      final back = DiagnosticReport.fromJson(
        jsonDecode(json) as Map<String, dynamic>,
      );
      expect(jsonEncode(back.toJson()), json);
      expect(back.schema, DiagnosticReport.currentSchema);
      expect(back.readiness!.fitted.length, r.readiness!.fitted.length);
      expect(back.readiness!.ignition, r.readiness!.ignition);
      expect(back.freezeFrame!.values, r.freezeFrame!.values);
      expect(back.sinceCleared!.warmUps, r.sinceCleared!.warmUps);
      expect(back.trip!.movingTime, const Duration(minutes: 14, seconds: 5));
      expect(back.health!.score, r.health!.score);
      expect(back.health!.factors.length, r.health!.factors.length);
      expect(back.calculated.length, r.calculated.length);
      expect(
        back.reading('fuel_system_status')!.text,
        r.reading('fuel_system_status')!.text,
      );
      expect(ReportBuilder.toText(back), ReportBuilder.toText(r));
    });

    test('a report from the previous version loads, honestly', () {
      final r = DiagnosticReport.fromJson(legacyJson());
      expect(r.schema, 1);
      expect(r.recordsDetails, isFalse);
      expect(r.readiness, isNull);
      expect(r.freezeFrame, isNull);
      expect(r.trip, isNull);
      expect(r.health, isNull);
      expect(r.calculated, isEmpty);
      expect(r.storedCodes.single.code, 'P0301');
      expect(r.reading('rpm')!.display, '820 rpm');
      expect(r.notes, 'Rough idle when cold');

      // Parts it never recorded are not called "not reported".
      final c = ReportContent(r);
      expect(c.readinessMissing, isNull);
      expect(c.freezeFrameMissing, isNull);
      expect(c.tripMissing, isNull);
      final text = ReportBuilder.toText(r);
      expect(text, isNot(contains('READINESS MONITORS')));
      expect(text, isNot(contains('FREEZE FRAME')));
      expect(text, contains(ReportContent.earlierVersionNote));
      expect(text, contains('P0301'));
    });

    test('one unreadable part is dropped, not the whole report', () async {
      final json = {
        ...legacyJson(),
        'schema': 2,
        'readiness': 'garbage',
        'trip': {'startedAt': 'not a date'},
        'health': {'level': 'astonishing', 'score': 'high'},
        'calculated': [
          {'key': 'fuel_flow'}, // no value
          {
            'key': 'boost_pressure',
            'value': 41,
            'unit': 'kPa',
            'source': 'Intake pressure minus barometric pressure',
          },
        ],
        'freezeFrame': {
          'triggerCode': 'P0301',
          'values': {'rpm': 2140, 'mystery': 3},
        },
        'readings': [
          {'key': 'rpm', 'name': 'Engine speed', 'status': 'live', 'value': 1},
          {'surprise': true},
        ],
      };
      final r = DiagnosticReport.fromJson(json);
      expect(r.readiness, isNull);
      expect(r.trip, isNull);
      expect(r.health, isNull);
      expect(r.calculated.single.key, 'boost_pressure');
      expect(
        r.calculated.single.estimated,
        isTrue,
        reason: 'an entry that does not say is the cautious kind',
      );
      expect(r.freezeFrame!.values, {Pids.rpm: 2140.0});
      expect(r.readings.single.key, 'rpm');

      // And the history keeps it rather than quarantining it.
      final store = MemoryDocumentStore();
      await store.write('reports', [json]);
      final history = HistoryRepository(store);
      await history.load();
      expect(history.reports.single.id, 'legacy-1');
      expect(history.quarantinedCount, 0);
    });

    test('a calculated value that does not say is treated as an estimate', () {
      final c = CalculatedSnapshot.fromJson({
        'key': 'fuel_flow',
        'value': 2,
        'unit': 'L/h',
      });
      expect(c.estimated, isTrue);
    });

    test('readiness without an engine type takes it from the tests', () {
      final diesel = ReadinessSnapshot.fromJson({
        'monitors': [
          {'key': 'misfire', 'available': true, 'complete': true},
          {'key': 'pm_filter', 'available': true, 'complete': false},
          {'key': 'unknown_test', 'available': true, 'complete': true},
        ],
      })!;
      expect(diesel.ignition, IgnitionType.compression);
      expect(diesel.fitted.length, 2);
      expect(diesel.notReadyCount, 1);
      expect(ReadinessSnapshot.fromJson({'monitors': []}), isNull);
    });

    test('a health level is never claimed without a score', () {
      final h = HealthSnapshot.fromJson({
        'score': null,
        'level': 'good',
        'checks': 1,
      });
      expect(h.level, HealthLevel.unknown);
    });
  });

  group('Privacy', () {
    test('the VIN is never in a report, its text or its JSON', () async {
      final rig = await ScenarioRig.start(SimulationScenario.checkEngine);
      final r = rig.snapshot(vehicle: sampleVehicle());
      expect(r.vehicle!.containsKey('vin'), isFalse);
      expect(jsonEncode(r.toJson()), isNot(contains('JTFST22P800012345')));
      expect(ReportBuilder.toText(r), isNot(contains('JTFST22P800012345')));
      expect(r.vehicleName, 'Work ute');
    });

    test('the AI mechanic is sent the same readings as before, not the '
        'whole report', () async {
      final rig = await ScenarioRig.start(SimulationScenario.checkEngine);
      final r = rig.snapshot();
      final ctx = ReportBuilder.contextFor(r);
      final allowed = {
        for (final pid in [...Pids.dashboard, ...Pids.extras])
          Pids.all[pid]!.name,
        'Battery voltage at OBD port (measured by scanner)',
      };
      expect(ctx.readings, isNotEmpty);
      for (final x in ctx.readings) {
        expect(allowed, contains(x['name']));
      }
      for (final u in ctx.unsupported) {
        expect(
          allowed.any(u.startsWith) || u.contains('codes'),
          isTrue,
          reason: u,
        );
      }
      final json = jsonEncode(ctx.toJson());
      expect(json, isNot(contains('Fuel system status')));
      expect(json, isNot(contains('Odometer')));
      expect(json, isNot(contains('readiness')));
    });
  });

  group('Plain-text share', () {
    test('includes every section in a readable order', () {
      final text = ReportBuilder.toText(richReport(withAi: true));
      final order = [
        'MY GARAGE HERO IQ – DIAGNOSTIC REPORT',
        '*** SIMULATED DATA',
        'VEHICLE',
        'Odometer (from the car): 87,412 km',
        'SUMMARY',
        'Health score: ',
        'Fault codes: 3 (2 stored, 1 pending)',
        'Self-tests: 5 of 7 ready',
        'Distance since codes were cleared: 1,204 km',
        'DIAGNOSTIC SESSION',
        'FAULT CODES',
        'P0301',
        'FREEZE FRAME (P0301)',
        'Engine speed: 2140 rpm',
        'Run time since engine start: 12 min 34 s',
        'READINESS MONITORS (SELF-TESTS)',
        'Catalytic converter: Not ready',
        'SINCE CODES WERE LAST CLEARED',
        'Distance driven: 1,204 km',
        'Running time with the check-engine light on: 5 h 12 min',
        'LIVE READINGS',
        'Engine coolant temperature: 112 °C · high',
        'Engine oil temperature: Not supported by vehicle',
        'Throttle position: Out of date',
        'CALCULATED BY THE APP',
        'Fuel flow: 1.6 L/h (estimate)',
        'Estimated from airflow',
        'Engine torque: 55 Nm (calculated)',
        'TRIP SINCE CONNECTING',
        'Distance: 18.4 km',
        'Average fuel economy: 7.7 L/100 km',
        'HEALTH SCORE',
        'AI MECHANIC EXPLANATION',
        'RECOMMENDED NEXT STEPS',
        'not a substitute for inspection',
      ];
      var at = 0;
      for (final part in order) {
        final i = text.indexOf(part, at);
        expect(i, isNonNegative, reason: 'missing or out of order: $part');
        at = i;
      }
      // The why-not-ready help stays on screen; the shared list is short.
      expect(text, isNot(contains('Needs steady driving')));
    });

    test('a live report has no simulated banner', () {
      final text = ReportBuilder.toText(richReport(dataOrigin: 'live'));
      expect(text, isNot(contains('SIMULATED')));
    });
  });

  group('Cloud backup', () {
    test('the row keeps its shape and carries the new parts inside data', () {
      final r = richReport(withAi: true);
      final row = SyncController.reportRow(r);
      expect(row.keys.toSet(), {
        'id',
        'created_at',
        'is_simulated',
        'code_count',
        'mil_on',
        'data',
      });
      expect(row['code_count'], 3);
      expect(row['is_simulated'], isTrue);
      final data = jsonEncode(row['data']);
      expect(data, contains('"readiness"'));
      expect(data, contains('"freezeFrame"'));
      expect(data, contains('"schema":2'));
      // Far inside the backend's 256 KB limit on the data column.
      expect(utf8.encode(data).length, lessThan(64 * 1024));
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/report_builder.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/health_score.dart';

import '../history/report_rig.dart';

/// A car whose codes were cleared still keeps its permanent codes, and its
/// self-tests start again: the health score says so instead of calling it
/// healthy, and the dashboard, a report made at the same moment and that
/// report opened later all score it the same way.
void main() {
  HealthFactor? factor(HealthScore s, String label) {
    for (final f in s.factors) {
      if (f.label == label) return f;
    }
    return null;
  }

  // A clean, scanned car with every other check normal.
  const clean = HealthInputs(
    milOn: false,
    storedCodes: 0,
    pendingCodes: 0,
    permanentOnly: [],
    coolantC: 90,
    rpm: 800,
    batteryV: 14.1,
  );

  HealthInputs withPermanent(List<String> codes) => HealthInputs(
    milOn: false,
    storedCodes: 0,
    pendingCodes: 0,
    permanentOnly: codes,
    coolantC: 90,
    rpm: 800,
    batteryV: 14.1,
  );

  group('Permanent codes', () {
    test('one kept code is cleared, not proven fixed – never healthy', () {
      final s = HealthScore.compute(withPermanent(['P0420']));
      final kept = factor(s, 'Permanent codes')!;
      expect(
        kept.detail,
        '1 permanent code (P0420) – cleared, but not yet proven fixed',
      );
      expect(kept.status, FactorStatus.warn);
      // The scan's own result is still true: nothing stored or pending.
      expect(factor(s, 'Fault codes')!.detail, 'No stored or pending codes');
      expect(s.score, 100 - HealthScore.permanentPenalty);
      expect(s.level, isNot(HealthLevel.good));
      expect(s.headline, 'Worth a closer look');
      expect(s.checks, 3, reason: 'part of the scan’s check, not another');
    });

    test('more codes cost a little more, up to a limit', () {
      final two = HealthScore.compute(withPermanent(['P0420', 'P0171']));
      expect(
        factor(two, 'Permanent codes')!.detail,
        '2 permanent codes (P0420, P0171) – cleared, but not yet proven fixed',
      );
      expect(two.score, 80);
      final many = HealthScore.compute(
        withPermanent(['P0420', 'P0171', 'P0300', 'P0442', 'P0455']),
      );
      expect(many.score, 76);
    });

    test('none kept, or not read: nothing is said about them', () {
      expect(factor(HealthScore.compute(clean), 'Permanent codes'), isNull);
      expect(HealthScore.compute(clean).score, 100);
      const unread = HealthInputs(
        milOn: false,
        storedCodes: 0,
        pendingCodes: 0,
        coolantC: 90,
        rpm: 800,
        batteryV: 14.1,
      );
      expect(factor(HealthScore.compute(unread), 'Permanent codes'), isNull);
    });
  });

  group('Self-tests still to finish', () {
    HealthScore score({int? tests, int? waiting, double? km}) =>
        HealthScore.compute(
          HealthInputs(
            milOn: false,
            storedCodes: 0,
            pendingCodes: 0,
            selfTests: tests,
            selfTestsUnfinished: waiting,
            clearedKm: km,
            coolantC: 90,
            rpm: 800,
            batteryV: 14.1,
          ),
        );

    test('after a recent clear: how recent, and how many are left', () {
      final s = score(tests: 8, waiting: 4, km: 12.6);
      final f = factor(s, 'Self-tests')!;
      expect(
        f.detail,
        'Codes cleared 12 km ago · 4 of 8 self-tests unfinished',
      );
      expect(f.status, FactorStatus.info);
      expect(s.score, 100, reason: 'an unfinished test is not a fault');
      expect(
        factor(score(tests: 8, waiting: 4, km: 0.4), 'Self-tests')!.detail,
        startsWith('Codes cleared less than 1 km ago · '),
      );
    });

    test('long after a clear, or with no distance: just how many are left', () {
      for (final km in [8431.0, null]) {
        expect(
          factor(score(tests: 6, waiting: 1, km: km), 'Self-tests')!.detail,
          '1 of 6 self-tests unfinished – they finish as you drive',
          reason: '$km',
        );
      }
    });

    test('all finished, or readiness not read: nothing is said', () {
      expect(factor(score(tests: 8, waiting: 0, km: 12), 'Self-tests'), isNull);
      expect(factor(score(km: 12), 'Self-tests'), isNull);
      expect(factor(score(tests: 0, waiting: 0), 'Self-tests'), isNull);
    });
  });

  test('pending codes that were not read are never a tick', () {
    final s = HealthScore.compute(
      const HealthInputs(milOn: false, storedCodes: 0, coolantC: 90, rpm: 800),
    );
    final codes = factor(s, 'Fault codes')!;
    expect(codes.detail, 'No stored codes – pending codes not read');
    expect(codes.status, FactorStatus.info);
  });

  test('inputs with the same values are equal, so screens can compare '
      'them', () {
    expect(withPermanent(['P0420']), withPermanent(['P0420']));
    expect(
      withPermanent(['P0420']).hashCode,
      withPermanent(['P0420']).hashCode,
    );
    expect(withPermanent(['P0420']), isNot(withPermanent(['P0171'])));
    expect(withPermanent([]), isNot(const HealthInputs()));
  });

  group('The dashboard, a report and the saved report agree', () {
    /// What the dashboard scores now, the report made now, and that report
    /// read back from its JSON.
    Future<(HealthInputs, DiagnosticReport, HealthInputs)> moment(
      SimulationScenario scenario, {
      bool scan = true,
    }) async {
      final rig = await ScenarioRig.start(scenario, scan: scan);
      final live = ReportBuilder.healthInputs(
        faults: rig.faults,
        live: rig.live,
      );
      final report = rig.snapshot();
      final saved = ReportBuilder.savedHealthInputs(
        DiagnosticReport.fromJson(report.toJson()),
      );
      return (live, report, saved);
    }

    void sameScore(HealthInputs inputs, DiagnosticReport report) {
      final h = HealthScore.compute(inputs);
      expect(report.health!.score, h.score);
      expect(report.health!.level, h.level);
      expect(
        report.health!.factors.map((f) => '${f.label}: ${f.detail}'),
        h.factors.map((f) => '${f.label}: ${f.detail}'),
      );
    }

    test('codes recently cleared: the kept P0420 and the unfinished '
        'self-tests, never "Looking healthy"', () async {
      final (live, report, saved) = await moment(
        SimulationScenario.recentlyCleared,
      );
      expect(live.storedCodes, 0);
      expect(live.permanentOnly, ['P0420']);
      expect(live.selfTests, 8);
      expect(live.selfTestsUnfinished, 4);
      expect(live.clearedKm, closeTo(12, 1));
      final h = HealthScore.compute(live);
      expect(h.headline, isNot('Looking healthy'));
      expect(
        factor(h, 'Permanent codes')!.detail,
        '1 permanent code (P0420) – cleared, but not yet proven fixed',
      );
      expect(
        factor(h, 'Self-tests')!.detail,
        'Codes cleared 12 km ago · 4 of 8 self-tests unfinished',
      );
      sameScore(live, report);
      expect(saved, live);
    });

    test('check-engine light before a scan: the car’s own count is '
        'scored, so it needs attention', () async {
      final (live, report, saved) = await moment(
        SimulationScenario.checkEngine,
        scan: false,
      );
      expect(live.storedCodes, isNull, reason: 'not read yet');
      expect(live.milOn, isTrue);
      expect(live.reportedCodes, greaterThan(0));
      expect(live.permanentOnly, isNull, reason: 'not read yet');
      final h = HealthScore.compute(live);
      expect(h.level, HealthLevel.attention);
      expect(factor(h, 'Fault codes')!.detail, endsWith('scan to read them'));
      sameScore(live, report);
      expect(saved, live);
    });

    test('check-engine light after a scan: P0420 is stored as well as '
        'permanent, so it is counted once', () async {
      final (live, report, saved) = await moment(
        SimulationScenario.checkEngine,
      );
      expect(live.storedCodes, greaterThan(0));
      expect(live.permanentOnly, isEmpty);
      final h = HealthScore.compute(live);
      expect(factor(h, 'Permanent codes'), isNull);
      sameScore(live, report);
      expect(saved, live);
    });

    test('a healthy car before a scan is never "no codes"', () async {
      final (live, report, saved) = await moment(
        SimulationScenario.healthyDriving,
        scan: false,
      );
      final h = HealthScore.compute(live);
      for (final f in h.factors) {
        expect(f.detail, isNot(contains('No stored')), reason: f.label);
      }
      expect(factor(h, 'Fault codes')!.status, FactorStatus.info);
      sameScore(live, report);
      expect(saved, live);
    });

    test('a report made before permanent codes were kept says nothing '
        'about them', () {
      final old = DiagnosticReport.fromJson(legacyJson());
      final inputs = ReportBuilder.savedHealthInputs(old);
      expect(inputs.permanentOnly, isNull);
      expect(inputs.selfTests, isNull);
      expect(inputs.storedCodes, 1);
      expect(factor(HealthScore.compute(inputs), 'Permanent codes'), isNull);
    });

    test('a permanent code is never "cleared" while the stored codes are '
        'unknown', () {
      final r = DiagnosticReport(
        id: 'r',
        createdAt: DateTime(2026, 10, 27),
        dataOrigin: 'live',
        scannerName: 'IQ',
        faultScan: FaultScanState.unreadable,
        permanentAnswered: true,
        permanentCodes: const [
          DiagnosticTroubleCode(code: 'P0420', status: DtcStatus.permanent),
        ],
      );
      expect(ReportBuilder.savedHealthInputs(r).permanentOnly, isNull);
    });
  });
}

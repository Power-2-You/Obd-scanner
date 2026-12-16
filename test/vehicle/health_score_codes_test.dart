import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/history/report_builder.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/health_score.dart';

import '../history/report_rig.dart';

/// Fault codes are only known once a scan has read them. Before that the
/// health score says what it knows – the check-engine light and the count
/// the car reports – and never that there are none.
void main() {
  HealthFactor codes(HealthScore s) =>
      s.factors.singleWhere((f) => f.label == 'Fault codes');

  test('before a scan, the light being off is never "no codes"', () {
    final s = HealthScore.compute(
      const HealthInputs(milOn: false, coolantC: 90, rpm: 800, batteryV: 14.1),
    );
    expect(
      codes(s).detail,
      'Light off – scan to read stored and pending codes',
    );
    expect(codes(s).status, FactorStatus.info);
    for (final f in s.factors) {
      expect(f.detail, isNot(contains('No stored')), reason: f.label);
    }
    // The light is a real reading, so it still counts as a check.
    expect(s.checks, 3);
  });

  test('a light that wasn’t read is never said to be off', () {
    final s = HealthScore.compute(
      const HealthInputs(reportedCodes: 0, coolantC: 90, batteryV: 12.6),
    );
    expect(
      codes(s).detail,
      '0 stored codes reported – scan to read stored and pending codes',
    );
    expect(codes(s).status, FactorStatus.info);
  });

  test('codes the car reports without a scan count against the score', () {
    final s = HealthScore.compute(
      const HealthInputs(
        milOn: false,
        reportedCodes: 2,
        coolantC: 90,
        rpm: 800,
        batteryV: 14.1,
      ),
    );
    expect(codes(s).detail, '2 stored codes reported – scan to read them');
    expect(codes(s).status, FactorStatus.bad);
    expect(s.score, 80);
    expect(s.level, isNot(HealthLevel.good));
  });

  test('the light on before a scan: the codes are not read yet', () {
    final lightOnly = HealthScore.compute(
      const HealthInputs(milOn: true, reportedCodes: 0, coolantC: 90),
    );
    expect(
      codes(lightOnly).detail,
      'Check-engine light on – codes not read yet',
    );
    expect(lightOnly.score, 75);
    final both = HealthScore.compute(
      const HealthInputs(milOn: true, reportedCodes: 1, coolantC: 90),
    );
    expect(
      codes(both).detail,
      'Check-engine light on · 1 stored code reported – scan to read them',
    );
    expect(both.score, 65);
  });

  test('once scanned, the scan decides – the reported count is not used', () {
    final s = HealthScore.compute(
      const HealthInputs(
        milOn: false,
        storedCodes: 0,
        pendingCodes: 0,
        reportedCodes: 3,
        coolantC: 90,
      ),
    );
    expect(codes(s).detail, 'No stored or pending codes');
    expect(codes(s).status, FactorStatus.ok);
    expect(s.score, 100);
  });

  test('pending codes that could not be read are not reported as none', () {
    final s = HealthScore.compute(
      const HealthInputs(milOn: false, storedCodes: 0, coolantC: 90),
    );
    expect(codes(s).detail, 'No stored codes – pending codes not read');
  });

  test('with nothing read at all, codes are not a check', () {
    final s = HealthScore.compute(const HealthInputs(coolantC: 90));
    expect(
      codes(s).detail,
      'Not scanned yet – run a scan for a fuller picture',
    );
    expect(s.checks, 1);
    expect(s.score, isNull);
  });

  test('a report made without a scan has a health block that agrees with '
      'its fault-codes note', () async {
    final rig = await ScenarioRig.start(
      SimulationScenario.healthyDriving,
      scan: false,
    );
    final r = rig.snapshot();
    expect(ReportBuilder.faultCodesNote(r), startsWith('Not scanned'));
    final f = r.health!.factors.singleWhere((f) => f.label == 'Fault codes');
    expect(f.status, isNot(FactorStatus.ok));
    expect(f.detail, isNot(contains('No stored')));
    final text = ReportBuilder.toText(r);
    expect(text, isNot(contains('No stored or pending codes')));
    expect(text, contains('scan to read stored and pending codes'));
  });

  test(
    'a scanned report still says there are none when there are none',
    () async {
      final rig = await ScenarioRig.start(SimulationScenario.healthyDriving);
      final r = rig.snapshot();
      final f = r.health!.factors.singleWhere((f) => f.label == 'Fault codes');
      expect(f.status, FactorStatus.ok);
      expect(f.detail, 'No stored or pending codes');
    },
  );
}

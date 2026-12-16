import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/vehicle/health_score.dart';

void main() {
  test('healthy running car scores 100', () {
    final s = HealthScore.compute(
      const HealthInputs(
        milOn: false,
        storedCodes: 0,
        pendingCodes: 0,
        coolantC: 90,
        rpm: 800,
        batteryV: 14.1,
      ),
    );
    expect(s.score, 100);
    expect(s.level, HealthLevel.good);
    expect(s.checks, 3);
  });

  test('check-engine light and codes pull the score down with reasons', () {
    final s = HealthScore.compute(
      const HealthInputs(
        milOn: true,
        storedCodes: 1,
        pendingCodes: 1,
        coolantC: 92,
        rpm: 900,
        batteryV: 14.0,
      ),
    );
    expect(s.score, 100 - 25 - 10 - 4);
    expect(s.level, HealthLevel.attention);
    expect(
      s.factors.firstWhere((f) => f.label == 'Fault codes').status,
      FactorStatus.bad,
    );
  });

  test('a single pending code is only a nudge', () {
    final s = HealthScore.compute(
      const HealthInputs(
        milOn: false,
        storedCodes: 0,
        pendingCodes: 1,
        coolantC: 90,
        rpm: 800,
        batteryV: 14.1,
      ),
    );
    expect(s.score, 96);
    expect(s.level, HealthLevel.good);
  });

  test('overheating is flagged and can drop to needs-attention', () {
    final s = HealthScore.compute(
      const HealthInputs(
        milOn: true,
        storedCodes: 2,
        coolantC: 120,
        rpm: 2000,
        batteryV: 14.2,
      ),
    );
    expect(s.level, HealthLevel.attention);
  });

  test('never scores from missing data', () {
    final s = HealthScore.compute(const HealthInputs(coolantC: 90));
    expect(s.score, isNull);
    expect(s.level, HealthLevel.unknown);
  });

  test('engine-off battery uses resting thresholds, not charging ones', () {
    final ok = HealthScore.compute(
      const HealthInputs(milOn: false, storedCodes: 0, rpm: 0, batteryV: 12.6),
    );
    expect(ok.score, 100);
    final low = HealthScore.compute(
      const HealthInputs(milOn: false, storedCodes: 0, rpm: 0, batteryV: 12.0),
    );
    expect(low.score, 92);
  });

  test('cold engine while running is informational, not a penalty', () {
    final s = HealthScore.compute(
      const HealthInputs(
        milOn: false,
        storedCodes: 0,
        coolantC: 35,
        rpm: 900,
        batteryV: 14.0,
      ),
    );
    expect(s.score, 100);
  });
}

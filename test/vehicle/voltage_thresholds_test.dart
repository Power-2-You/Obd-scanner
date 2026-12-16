import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_thresholds.dart';
import 'package:my_garage_hero_iq/vehicle/health_score.dart';

/// Every screen judges a battery voltage by the battery test's lines: the
/// dashboard's health score and voltage readings through [VoltageLevel], and
/// the battery test's own bands. None of them may point the other way.
void main() {
  // 10.00–16.00 V in 0.05 V steps, built from whole hundredths so every step
  // lands on a rounding edge exactly as a real reading can.
  final volts = [for (var c = 1000; c <= 1600; c += 5) c / 100];

  HealthFactor battery(double v, double? rpm) =>
      HealthScore.compute(HealthInputs(batteryV: v, rpm: rpm)).factors
          .singleWhere((f) => f.label == 'Battery' || f.label == 'Charging');

  const states = [
    ('running', 800.0, true),
    ('engine off', 0.0, false),
    ('engine state unknown', null, null),
  ];

  for (final (name, rpm, running) in states) {
    test('$name: the health score and the voltage readings agree with the '
        'shared rule at every 0.05 V', () {
      expect(MetricCatalog.isEngineRunning(rpm), running);
      for (final v in volts) {
        final level = VoltageLevel.of(v, engineRunning: running);
        expect(battery(v, rpm).status, switch (level) {
          VoltageLevel.veryLow || VoltageLevel.high => FactorStatus.bad,
          VoltageLevel.low => FactorStatus.warn,
          VoltageLevel.normal => FactorStatus.ok,
        }, reason: 'health score at $v V');
        for (final key in const ['module_voltage', 'adapter_voltage']) {
          expect(
            MetricCatalog.statusOf(key, v, engineRunning: running),
            switch (level) {
              VoltageLevel.veryLow || VoltageLevel.high => MetricStatus.alert,
              VoltageLevel.low => MetricStatus.unusual,
              VoltageLevel.normal => MetricStatus.typical,
            },
            reason: '$key at $v V',
          );
        }
      }
    });
  }

  test('engine off: the battery test’s charge bands agree at every 0.05 V', () {
    for (final v in volts) {
      final band = ChargeBand.of(v);
      expect(band, switch (VoltageLevel.of(v, engineRunning: false)) {
        VoltageLevel.veryLow => ChargeBand.flat,
        VoltageLevel.low => anyOf(ChargeBand.half, ChargeBand.quarter),
        // Over 13 V the test can't judge a battery at rest (surface
        // charge) – it never calls it low.
        VoltageLevel.normal => anyOf(
          ChargeBand.full,
          ChargeBand.threeQuarters,
          ChargeBand.surfaceCharge,
        ),
        VoltageLevel.high => ChargeBand.surfaceCharge,
      }, reason: '$v V');
    }
  });

  test('running: the battery test’s charging bands never point the other '
      'way', () {
    for (final v in volts) {
      expect(ChargingBand.of(v), switch (VoltageLevel.of(
        v,
        engineRunning: true,
      )) {
        VoltageLevel.veryLow => ChargingBand.notCharging,
        VoltageLevel.low => ChargingBand.notChargingNow,
        // Parked at idle the test is more particular at the edges ("on the
        // low side", "a little high"), but never calls these a fault.
        VoltageLevel.normal => anyOf(
          ChargingBand.low,
          ChargingBand.normal,
          ChargingBand.high,
        ),
        VoltageLevel.high => ChargingBand.overCharging,
      }, reason: '$v V');
    }
  });

  test('engine off at 11.8 V is flat on every screen', () {
    expect(battery(11.8, 0).detail, '11.8 V – flat');
    expect(battery(11.8, 0).status, FactorStatus.bad);
    expect(
      MetricCatalog.statusOf('module_voltage', 11.8, engineRunning: false),
      MetricStatus.alert,
    );
    expect(ChargeBand.of(11.8), ChargeBand.flat);
  });

  test('engine off at 12.35 V reads 12.4 V – about 75 % – on every screen', () {
    expect(battery(12.35, 0).detail, '12.4 V – good');
    expect(
      MetricCatalog.statusOf('adapter_voltage', 12.35, engineRunning: false),
      MetricStatus.typical,
    );
    expect(ChargeBand.of(12.35), ChargeBand.threeQuarters);
    expect(VoltageLevel.of(12.35, engineRunning: false).isLow, isFalse);
    expect(VoltageLevel.of(12.34, engineRunning: false).isLow, isTrue);
  });

  test('a running engine is judged by the charging lines', () {
    expect(battery(12.5, 800).detail, '12.5 V – not charging');
    expect(battery(12.8, 800).detail, '12.8 V – low for a running engine');
    expect(battery(13.2, 800).detail, '13.2 V – healthy');
    expect(battery(15.3, 800).detail, '15.3 V – unusually high');
    expect(battery(15.3, 800).label, 'Charging');
  });

  test('an unknown engine state flags only what is abnormal either way', () {
    // 12.6 V: a healthy battery at rest, or a running engine not charging.
    expect(battery(12.6, null).status, FactorStatus.ok);
    expect(battery(12.6, null).detail, '12.6 V – normal');
    expect(battery(12.6, null).label, 'Battery');
    // Low whether resting or running.
    expect(battery(12.2, null).status, FactorStatus.warn);
    expect(battery(11.5, null).detail, '11.5 V – very low');
    // A battery over 15 V is too high with the engine off as well.
    expect(battery(15.5, 0).status, FactorStatus.bad);
  });
}

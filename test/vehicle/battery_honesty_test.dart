import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_assessment.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_result.dart';

/// What the battery test says when it couldn't see something: a start it
/// couldn't confirm, an engine it never saw running, a resting reading taken
/// with the ignition on. Unknown is never all clear – and never a fault.
void main() {
  CrankReading crank(double lowest, {bool? started = true}) => CrankReading(
    lowest: lowest,
    dipSeen: true,
    started: started,
    samples: 60,
  );

  BatteryTestResult result({
    double? rest,
    bool ignitionOn = false,
    CrankReading? start,
    double? idle,
    double? idleRpm = 760,
    double? loaded,
  }) => BatteryTestResult(
    id: 'r',
    testedAt: DateTime(2026, 10, 27, 8, 15),
    simulated: false,
    resting: rest == null
        ? null
        : RestingReading(
            volts: rest,
            source: VoltageSource.port,
            samples: 12,
            ignitionOn: ignitionOn,
          ),
    crank: start,
    charging: idle == null
        ? null
        : ChargingReading(
            volts: idle,
            source: VoltageSource.port,
            samples: 40,
            idleRpm: idleRpm,
          ),
    load: loaded == null
        ? null
        : LoadReading(volts: loaded, source: VoltageSource.port, samples: 40),
  );

  group('A start that couldn’t be confirmed', () {
    test('is said plainly, and a good dip is not called a strong start', () {
      final v = BatteryAssessment.crank(crank(10.3, started: null));
      expect(v.status, BatteryStatus.unknown);
      expect(v.title, 'Couldn’t confirm the start');
      expect(v.detail, contains('dipped to 10.3 V'));
      expect(v.detail, contains('couldn’t tell whether it started'));
      expect(
        BatteryAssessment.crank(crank(9.8, started: null)).status,
        BatteryStatus.unknown,
      );
    });

    test('a weak dip is still weak – without saying the engine didn’t '
        'start', () {
      final v = BatteryAssessment.crank(crank(9.2, started: null));
      expect(v.status, BatteryStatus.alert);
      expect(v.title, 'Weak');
      expect(v.detail, contains('couldn’t tell whether the engine started'));
      expect(v.title, isNot(contains('start')));
    });

    test('the summary never says the battery couldn’t start the engine, nor '
        'asks for a jump-start', () {
      for (final lowest in [10.3, 9.8, 9.2]) {
        final s = BatteryAssessment.summarise(
          result(rest: 12.6, start: crank(lowest, started: null), idle: 14.1),
        );
        expect(
          s.headline,
          isNot(contains('couldn’t start')),
          reason: '$lowest',
        );
        expect(s.headline, isNot(contains('didn’t start')), reason: '$lowest');
        for (final step in s.nextSteps) {
          expect(step, isNot(startsWith('Jump-start')), reason: '$lowest');
          expect(step, isNot(contains('didn’t start')), reason: '$lowest');
        }
      }
      final weak = BatteryAssessment.summarise(
        result(rest: 12.6, start: crank(9.2, started: null)),
      );
      expect(weak.headline, 'Your battery looks weak');
      expect(
        weak.nextSteps.single,
        'Have the battery load-tested at a battery or auto shop.',
      );
      // The tip follows the weak battery, not a failed start.
      expect(weak.suggestJumpStarter, isTrue);
      final fine = BatteryAssessment.summarise(
        result(rest: 12.6, start: crank(10.3, started: null), idle: 14.1),
      );
      expect(fine.suggestJumpStarter, isFalse);
    });

    test('a start the car itself denied is still reported', () {
      final s = BatteryAssessment.summarise(
        result(rest: 11.8, start: crank(8.9, started: false)),
      );
      expect(s.headline, 'Your battery couldn’t start the engine');
      expect(s.nextSteps.first, startsWith('Jump-start the car'));
    });
  });

  group('Charging when the engine was never seen running', () {
    test('a dead alternator is still reported, as an if', () {
      final s = BatteryAssessment.summarise(
        result(start: crank(10.3, started: null), idle: 12.3, idleRpm: null),
      );
      expect(s.charging, BatteryStatus.alert);
      expect(s.headline, 'Your car may not be charging the battery');
      expect(
        s.nextSteps,
        contains(
          'If the engine was running for the charging check, have the '
          'alternator and its drive belt checked by a mechanic soon.',
        ),
      );
      expect(
        BatteryAssessment.charging(
          ChargingReading(volts: 12.3, source: VoltageSource.port, samples: 40),
        ).detail,
        contains('If the engine wasn’t running'),
      );
    });

    test('with the engine known to be running it is said outright', () {
      for (final r in [
        result(start: crank(10.3, started: null), idle: 12.3),
        result(start: crank(10.3), idle: 12.3, idleRpm: null),
      ]) {
        final s = BatteryAssessment.summarise(r);
        expect(s.headline, 'Your car isn’t charging the battery');
        expect(
          s.nextSteps,
          contains(
            'Have the alternator and its drive belt checked by a mechanic '
            'soon.',
          ),
        );
      }
    });

    test('under load too', () {
      final unsure = BatteryAssessment.summarise(
        result(start: crank(10.3, started: null), loaded: 12.3, idleRpm: null),
      );
      expect(unsure.headline, 'Charging may not be keeping up');
      expect(unsure.nextSteps.single, startsWith('If the engine was running'));
      final sure = BatteryAssessment.summarise(
        result(start: crank(10.3), loaded: 12.3),
      );
      expect(sure.headline, 'Charging isn’t keeping up');
    });
  });

  group('A resting reading taken with the ignition on', () {
    StepVerdict rest(double v, {bool on = true}) => BatteryAssessment.resting(
      RestingReading(
        volts: v,
        source: VoltageSource.port,
        samples: 10,
        ignitionOn: on,
      ),
    );

    test('says it may read low', () {
      expect(rest(12.6).detail, endsWith(BatteryAssessment.ignitionOnNote));
      expect(rest(12.4).status, BatteryStatus.good);
      expect(rest(12.0).detail, contains('ignition on'));
      expect(rest(11.7).detail, contains('ignition on'));
      expect(rest(12.6, on: false).detail, isNot(contains('ignition')));
    });

    test('a one-band drop doesn’t raise a caution on its own', () {
      final half = rest(12.2);
      expect(half.status, BatteryStatus.unknown);
      expect(half.title, 'Half charged or more');
      expect(half.detail, contains('switch the ignition fully off'));
      expect(rest(12.2, on: false).status, BatteryStatus.caution);
      // Lower than that is low whichever way it is read.
      expect(rest(12.0).status, BatteryStatus.caution);
      expect(rest(11.7).status, BatteryStatus.alert);

      final s = BatteryAssessment.summarise(
        result(rest: 12.2, ignitionOn: true, start: crank(10.3), idle: 14.1),
      );
      expect(s.headline, isNot('Your battery is low on charge'));
      expect(s.suggestJumpStarter, isFalse);
      expect(s.nextSteps.single, contains('switch the ignition fully off'));
    });
  });

  group('Saved results', () {
    test('an unconfirmed start round-trips, and older results keep their '
        'yes or no', () {
      final unsure = CrankReading.fromJson(
        crank(10.3, started: null).toJson(),
      )!;
      expect(unsure.started, isNull);
      expect(
        crank(10.3, started: null).toJson().containsKey('started'),
        isFalse,
      );
      Map<String, Object?> old(Object? started) => {
        'lowest': 10.3,
        'dipSeen': true,
        'started': started,
        'samples': 60,
      };
      expect(CrankReading.fromJson(old(true))!.started, isTrue);
      expect(CrankReading.fromJson(old(false))!.started, isFalse);
      expect(
        CrankReading.fromJson({'lowest': 10.3, 'dipSeen': true})!.started,
        isNull,
      );
    });

    test('the ignition-on note round-trips, and is off for older results', () {
      const on = RestingReading(
        volts: 12.4,
        source: VoltageSource.port,
        samples: 9,
        ignitionOn: true,
      );
      expect(RestingReading.fromJson(on.toJson())!.ignitionOn, isTrue);
      expect(
        RestingReading.fromJson({'volts': 12.4, 'source': 'port'})!.ignitionOn,
        isFalse,
      );
    });
  });
}

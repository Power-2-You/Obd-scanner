import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/obd/commands/elm_channel.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_transport.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

/// A session on the simulated scanner (real channel, framer and parser),
/// identified, initialised and with supported PIDs read. [clock] drives the
/// simulated vehicle.
Future<Elm327Session> ready(
  SimulationScenario scenario, {
  DateTime Function()? clock,
}) async {
  final log = DiagnosticLog();
  final t = SimulatedTransport(
    scenario: scenario,
    latency: Duration.zero,
    searchDelay: Duration.zero,
    clock: clock ?? () => DateTime(2026, 1, 1, 9),
  );
  await t.open();
  final s = Elm327Session(
    channel: ElmChannel(transport: t, log: log),
    log: log,
  );
  await s.identify();
  await s.initialise();
  await s.discoverSupportedPids();
  return s;
}

/// A clock the test moves by hand, starting at 9 am.
class TestClock {
  DateTime now = DateTime(2026, 1, 1, 9);
  DateTime call() => now;
  void at(double seconds) => now = DateTime(
    2026,
    1,
    1,
    9,
  ).add(Duration(microseconds: (seconds * 1e6).round()));
}

Future<double> value(Elm327Session s, int pid) async {
  final r = await s.readPid(pid);
  expect(r.status, ReadingStatus.live, reason: Pids.hex(pid));
  return r.value!;
}

void main() {
  test('new scenarios are added after the existing ones', () {
    expect(SimulationScenario.values.map((v) => v.name), [
      'healthyDriving',
      'checkEngine',
      'multiModule',
      'legacyIso9141',
      'ignitionOff',
      'recentlyCleared',
      'turboDiesel',
    ]);
    expect(SimulationScenario.recentlyCleared.title, 'Codes recently cleared');
    expect(SimulationScenario.turboDiesel.title, 'Turbo-diesel ute – highway');
  });

  group('Discovery reaches every range', () {
    test('a modern car advertises up to the odometer', () async {
      final s = await ready(SimulationScenario.healthyDriving);
      expect(s.supported.queriedRanges, SupportedPids.rangeBases.toSet());
      expect(s.supported.supports(Pids.odometer), isTrue);
      expect(s.supported.supports(Pids.fuelRate), isTrue);
      expect(s.supported.supports(Pids.stftB2), isFalse, reason: 'one bank');
    });

    test(
      'an older car: everything past its last range is unsupported',
      () async {
        final s = await ready(SimulationScenario.legacyIso9141);
        expect(s.supported.knows(Pids.odometer), isTrue);
        expect(s.supported.supports(Pids.odometer), isFalse);
        expect(s.supported.stateOf(Pids.fuelRate), SupportState.unsupported);
      },
    );
  });

  for (final scenario in [
    SimulationScenario.healthyDriving,
    SimulationScenario.checkEngine,
    SimulationScenario.recentlyCleared,
    SimulationScenario.turboDiesel,
  ]) {
    test(
      '${scenario.name}: every supported parameter decodes in range',
      () async {
        final clock = TestClock();
        final s = await ready(scenario, clock: clock.call);
        for (final t in [0.0, 47.3, 151.9]) {
          clock.at(t);
          var count = 0;
          for (final pid in Pids.allLive.where(s.supported.supports)) {
            final def = Pids.all[pid]!;
            final r = await s.readPid(pid);
            expect(r.status, ReadingStatus.live, reason: def.key);
            expect(
              r.value,
              inInclusiveRange(def.min, def.max),
              reason: '${def.key} at $t s',
            );
            expect(r.text != null, def.isText, reason: def.key);
            count++;
          }
          expect(count, greaterThan(30), reason: 'nearly everything');
        }
      },
    );
  }

  group('Healthy petrol car', () {
    test('fuel rate follows airflow and mixture', () async {
      final clock = TestClock();
      final s = await ready(
        SimulationScenario.healthyDriving,
        clock: clock.call,
      );
      for (final t in [0.0, 30.0, 120.0, 200.0]) {
        clock.at(t);
        final maf = await value(s, Pids.maf);
        final lambda = await value(s, Pids.commandedLambda);
        final rate = await value(s, Pids.fuelRate);
        expect(rate, closeTo(maf / (14.7 * lambda) / 745 * 3600, 0.06));
      }
    });

    test('warms up into closed loop with switching oxygen sensors', () async {
      final clock = TestClock();
      final s = await ready(
        SimulationScenario.healthyDriving,
        clock: clock.call,
      );
      Future<String?> fuelSystem() async =>
          (await s.readPid(Pids.fuelSystemStatus)).text;
      expect(await fuelSystem(), 'Open loop – engine still warming up');
      expect(await value(s, Pids.commandedLambda), closeTo(0.95, 0.001));
      clock.at(120.25);
      expect(await fuelSystem(), 'Closed loop (using oxygen sensor)');
      expect(await value(s, Pids.o2B1S1Voltage), closeTo(0.85, 0.006));
      final rear = await value(s, Pids.o2B1S2Voltage);
      clock.at(120.75);
      expect(await value(s, Pids.o2B1S1Voltage), closeTo(0.10, 0.006));
      expect(rear, inInclusiveRange(0.6, 0.7));
      expect(await value(s, Pids.o2B1S2Voltage), inInclusiveRange(0.6, 0.7));
      expect(await value(s, Pids.timingAdvance), inInclusiveRange(8, 30));
    });

    test('the catalyst warms to about 600 °C', () async {
      final clock = TestClock();
      final s = await ready(
        SimulationScenario.healthyDriving,
        clock: clock.call,
      );
      expect(await value(s, Pids.catalystTempB1S1), closeTo(21, 1));
      clock.at(900);
      expect(await value(s, Pids.catalystTempB1S1), inInclusiveRange(560, 650));
    });

    test('odometer and counters grow with the distance driven', () async {
      final clock = TestClock();
      final s = await ready(
        SimulationScenario.healthyDriving,
        clock: clock.call,
      );
      expect(await value(s, Pids.odometer), 48213);
      expect(await value(s, Pids.distanceSinceClear), 8431);
      expect(await value(s, Pids.timeSinceClear), 18240);
      expect(await value(s, Pids.warmupsSinceClear), 212);
      clock.at(1800); // half an hour of stop-start driving
      final odometer = await value(s, Pids.odometer);
      expect(odometer, closeTo(48213 + 15.5, 0.3));
      expect(await value(s, Pids.distanceSinceClear), 8431 + 15);
      expect(await value(s, Pids.timeSinceClear), 18270);
      expect(await value(s, Pids.distanceWithMil), 0);
    });

    test('facts about the car', () async {
      final s = await ready(SimulationScenario.healthyDriving);
      expect((await s.readPid(Pids.fuelType)).text, 'Petrol');
      expect((await s.readPid(Pids.obdStandard)).text, 'EOBD and OBD-II');
      expect(await value(s, Pids.referenceTorque), 250);
      final m = (await s.readMonitorStatus())!;
      expect(m.ignition, IgnitionType.spark);
      expect(m.allReady, isTrue);
      expect(m.readyCount, 7);
      expect(await s.readFreezeFrame(), isNull, reason: 'no frame stored');
    });
  });

  group('Check-engine car', () {
    test('lean trims match its P0171 code', () async {
      final clock = TestClock();
      final s = await ready(SimulationScenario.checkEngine, clock: clock.call);
      clock.at(120);
      expect(await value(s, Pids.ltftB1), closeTo(14, 0.2));
      expect(await value(s, Pids.stftB1), greaterThan(0));
      // Direct injection: a high-pressure rail.
      expect(
        await value(s, Pids.fuelRailGaugePressure),
        inInclusiveRange(4, 20),
      );
      expect(s.supported.supports(Pids.fuelRailPressureRel), isFalse);
    });

    test('since-cleared and check-engine-light counters', () async {
      final s = await ready(SimulationScenario.checkEngine);
      expect(await value(s, Pids.warmupsSinceClear), 41);
      expect(await value(s, Pids.distanceSinceClear), 1204);
      expect(await value(s, Pids.timeSinceClear), 1860);
      expect(await value(s, Pids.distanceWithMil), 148);
      expect(await value(s, Pids.timeWithMil), 312);
      expect(await value(s, Pids.odometer), 132878);
    });

    test('freeze frame for P0301', () async {
      final s = await ready(SimulationScenario.checkEngine);
      final f = (await s.readFreezeFrame())!;
      expect(f.triggerCode, 'P0301');
      expect(f.ecu, contains('7E8'));
      expect(f.values, hasLength(14));
      expect(f.value(Pids.rpm), 2140);
      expect(f.value(Pids.speed), 62);
      expect(f.value(Pids.coolantTemp), 88);
      expect(f.value(Pids.engineLoad), closeTo(41, 0.5));
      expect(f.value(Pids.stftB1), closeTo(4.7, 0.05));
      expect(f.value(Pids.ltftB1), closeTo(7.8, 0.05));
      expect(f.value(Pids.intakeMap), 58);
      expect(f.value(Pids.intakeAirTemp), 28);
      expect(f.value(Pids.throttle), closeTo(18, 0.5));
      expect(f.value(Pids.timingAdvance), 12);
      expect(f.value(Pids.moduleVoltage), closeTo(14.2, 0.001));
      expect(
        Pids.all[Pids.fuelSystemStatus]!.describeValue(
          f.value(Pids.fuelSystemStatus)!,
        ),
        'Closed loop (using oxygen sensor)',
      );
    });
  });

  group('Codes recently cleared', () {
    test('no codes, but several self-tests have not finished', () async {
      final s = await ready(SimulationScenario.recentlyCleared);
      final m = (await s.readMonitorStatus())!;
      expect(m.milOn, isFalse);
      expect(m.dtcCount, 0);
      expect(m.allReady, isFalse);
      expect(
        [for (final x in m.monitors.where((x) => x.notReady)) x.monitor.key],
        ['catalyst', 'evap_system', 'o2_sensor', 'egr_vvt'],
      );
      expect(m.stateOf(ReadinessMonitor.o2SensorHeater)!.complete, isTrue);
      final stored = await s.readDtcs(DtcStatus.stored);
      expect(stored.answered, isTrue);
      expect(stored.codes, isEmpty);
      expect(await value(s, Pids.warmupsSinceClear), 2);
      expect(await value(s, Pids.distanceSinceClear), 12);
      expect(await value(s, Pids.timeSinceClear), 25);
      expect(await value(s, Pids.ltftB1), closeTo(0.8, 0.4), reason: 'reset');
      expect(await s.readFreezeFrame(), isNull);
    });
  });

  group('Turbo-diesel ute', () {
    test('compression ignition with the diesel self-tests', () async {
      final s = await ready(SimulationScenario.turboDiesel);
      final m = (await s.readMonitorStatus())!;
      expect(m.ignition, IgnitionType.compression);
      expect(
        [for (final x in m.supportedMonitors) x.monitor.key],
        [
          'misfire',
          'fuel_system',
          'components',
          'nmhc_catalyst',
          'nox_scr',
          'boost_pressure',
          'exhaust_gas_sensor',
          'pm_filter',
          'egr_vvt',
        ],
      );
      expect(m.allReady, isTrue);
    });

    test('boost, rail pressure, mixture and fuel agree', () async {
      final clock = TestClock();
      final s = await ready(SimulationScenario.turboDiesel, clock: clock.call);
      final baro = await value(s, Pids.baroPressure);
      expect(baro, 101);
      var maxMap = 0.0;
      for (var t = 0.0; t < 200; t += 13.7) {
        clock.at(t);
        final map = await value(s, Pids.intakeMap);
        maxMap = map > maxMap ? map : maxMap;
        expect(map, inInclusiveRange(baro, 192));
        expect(
          await value(s, Pids.fuelRailGaugePressure),
          inInclusiveRange(35, 160),
        );
        expect(
          await value(s, Pids.fuelRailAbsPressure),
          inInclusiveRange(35, 160.2),
        );
        final rate = await value(s, Pids.fuelRate);
        // A 2.8-litre ute at 100 km/h: downhill to the steepest climb.
        expect(rate, inInclusiveRange(5, 19));
        final lambda = await value(s, Pids.commandedLambda);
        // Within the 2/65536 resolution of PID 44.
        expect(lambda, inInclusiveRange(1.3999, 1.9501));
        final maf = await value(s, Pids.maf);
        expect(rate, closeTo(maf / (14.5 * lambda) / 832 * 3600, 0.06));
        expect(await value(s, Pids.speed), inInclusiveRange(90, 110));
      }
      expect(maxMap, greaterThan(160), reason: 'boost under load');
    });

    test('no spark-only parameters; facts about the engine', () async {
      final s = await ready(SimulationScenario.turboDiesel);
      for (final pid in [
        Pids.timingAdvance,
        Pids.o2B1S1Voltage,
        Pids.o2B1S2Voltage,
        Pids.stftB1,
        Pids.evapPurge,
      ]) {
        final r = await s.readPid(pid);
        expect(r.status, ReadingStatus.unsupported, reason: Pids.hex(pid));
      }
      expect((await s.readPid(Pids.fuelType)).text, 'Diesel');
      expect(await value(s, Pids.referenceTorque), 500);
      expect(await value(s, Pids.odometer), 87412);
      expect(await value(s, Pids.injectionTiming), inInclusiveRange(-5, 15));
    });
  });

  group('Limited vehicles report less', () {
    test('two modules: readiness merged, no freeze frames', () async {
      final s = await ready(SimulationScenario.multiModule);
      final m = (await s.readMonitorStatus())!;
      expect(m.dtcCount, 2);
      expect(m.ignition, IgnitionType.spark);
      expect(m.allReady, isTrue);
      expect(await s.readFreezeFrame(), isNull);
      expect(s.supported.stateOf(Pids.odometer), SupportState.unsupported);
    });

    test('older ISO 9141 car: no freeze frames', () async {
      final s = await ready(SimulationScenario.legacyIso9141);
      expect(await s.readFreezeFrame(), isNull);
      final r = await s.readPid(Pids.fuelRate);
      expect(r.status, ReadingStatus.unsupported);
    });
  });
}

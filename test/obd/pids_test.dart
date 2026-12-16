import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';

double d(int pid, List<int> bytes) => Pids.all[pid]!.decode(bytes);

void main() {
  group('Original parameters are unchanged', () {
    test('keys, units and tiers of the 13 existing definitions', () {
      final expected = <int, (String, String, PidTier)>{
        0x04: ('engine_load', '%', PidTier.realtime),
        0x05: ('coolant_temp', '°C', PidTier.realtime),
        0x0B: ('intake_map', 'kPa', PidTier.realtime),
        0x0C: ('rpm', 'rpm', PidTier.realtime),
        0x0D: ('speed', 'km/h', PidTier.realtime),
        0x0F: ('intake_air_temp', '°C', PidTier.normal),
        0x10: ('maf', 'g/s', PidTier.realtime),
        0x11: ('throttle', '%', PidTier.realtime),
        0x1F: ('run_time', 's', PidTier.normal),
        0x2F: ('fuel_level', '%', PidTier.slow),
        0x42: ('module_voltage', 'V', PidTier.realtime),
        0x46: ('ambient_temp', '°C', PidTier.slow),
        0x5C: ('oil_temp', '°C', PidTier.normal),
      };
      for (final e in expected.entries) {
        final def = Pids.all[e.key]!;
        expect((def.key, def.unit, def.tier), e.value, reason: def.name);
      }
    });

    test('dashboard and extras lists keep their order', () {
      expect(Pids.dashboard, [0x0C, 0x0D, 0x05, 0x42, 0x04, 0x11]);
      expect(Pids.extras, [0x0F, 0x0B, 0x10, 0x2F, 0x46, 0x5C, 0x1F]);
    });
  });

  group('New SAE J1979 formulas', () {
    test('fuel system status decodes system 1 and describes it', () {
      expect(d(Pids.fuelSystemStatus, [0x02, 0x00]), 2);
      final def = Pids.all[Pids.fuelSystemStatus]!;
      expect(def.isText, isTrue);
      expect(def.describe!([0x02, 0x00]), 'Closed loop (using oxygen sensor)');
      expect(
        def.describe!([0x01, 0x02]),
        'Open loop – engine still warming up',
      );
      expect(def.describe!([0x04, 0x00]), 'Open loop – heavy load or coasting');
      expect(def.describe!([0x08, 0x00]), 'Open loop – system fault');
      expect(
        def.describe!([0x10, 0x00]),
        'Closed loop – oxygen sensor feedback fault',
      );
      expect(def.describe!([0x00, 0x00]), 'Engine off');
      expect(def.describe!([0x03, 0x00]), 'Other (code 3)');
    });

    test('fuel trims (both banks)', () {
      for (final pid in [Pids.stftB1, Pids.ltftB1, Pids.stftB2, Pids.ltftB2]) {
        expect(d(pid, [0x80]), 0);
        expect(d(pid, [0x00]), -100);
        expect(d(pid, [0xFF]), 99.21875);
        expect(d(pid, [134]), closeTo(4.69, 0.01));
      }
    });

    test('pressures', () {
      expect(d(Pids.fuelPressure, [100]), 300);
      expect(d(Pids.fuelPressure, [0xFF]), 765);
      expect(d(Pids.fuelRailPressureRel, [0x0E, 0xD5]), closeTo(299.96, 0.01));
      expect(
        d(Pids.fuelRailPressureRel, [0xFF, 0xFF]),
        closeTo(5177.265, 1e-6),
      );
      // 10 kPa per bit, shown in MPa.
      expect(d(Pids.fuelRailGaugePressure, [0x0F, 0xA0]), 40);
      expect(d(Pids.fuelRailGaugePressure, [0xFF, 0xFF]), 655.35);
      expect(d(Pids.fuelRailAbsPressure, [0x3E, 0x80]), 160);
      expect(d(Pids.baroPressure, [101]), 101);
    });

    test('evap vapour pressure is signed', () {
      expect(d(Pids.evapVaporPressure, [0x80, 0x00]), -8192);
      expect(d(Pids.evapVaporPressure, [0x7F, 0xFF]), 8191.75);
      expect(d(Pids.evapVaporPressure, [0xFE, 0x20]), -120);
      expect(d(Pids.evapVaporPressure, [0xFF, 0xFC]), -1);
      expect(d(Pids.evapVaporPressure, [0x00, 0x04]), 1);
    });

    test('odometer uses all four bytes', () {
      expect(d(Pids.odometer, [0x00, 0x07, 0x5B, 0x52]), 48213);
      expect(d(Pids.odometer, [0x01, 0x00, 0x00, 0x00]), 1677721.6);
      expect(d(Pids.odometer, [0xFF, 0xFF, 0xFF, 0xFF]), 429496729.5);
      expect(Pids.all[Pids.odometer]!.dataBytes, 4);
    });

    test('timing, oxygen sensors and catalyst temperature', () {
      expect(d(Pids.timingAdvance, [152]), 12);
      expect(d(Pids.timingAdvance, [0x00]), -64);
      expect(d(Pids.timingAdvance, [0xFF]), 63.5);
      // Byte B (the sensor's trim) does not affect the voltage.
      expect(d(Pids.o2B1S1Voltage, [170, 0x80]), 0.85);
      expect(d(Pids.o2B1S2Voltage, [0xFF, 0x00]), 1.275);
      expect(d(Pids.catalystTempB1S1, [0x18, 0x9C]), 590);
      expect(d(Pids.catalystTempB2S1, [0x00, 0x00]), -40);
      expect(d(Pids.catalystTempB1S1, [0xFF, 0xFF]), 6513.5);
    });

    test('percentages', () {
      for (final pid in [
        Pids.commandedEgr,
        Pids.evapPurge,
        Pids.relativeThrottle,
        Pids.throttleB,
        Pids.pedalD,
        Pids.pedalE,
        Pids.commandedThrottle,
        Pids.ethanolPercent,
        Pids.relativePedal,
        Pids.hybridBatteryLife,
      ]) {
        expect(d(pid, [0xFF]), 100, reason: Pids.hex(pid));
        expect(d(pid, [0x00]), 0, reason: Pids.hex(pid));
        expect(d(pid, [51]), 20, reason: Pids.hex(pid));
      }
      expect(d(Pids.egrError, [0x80]), 0);
      expect(d(Pids.egrError, [0x00]), -100);
      expect(d(Pids.absoluteLoad, [0x00, 0xFF]), 100);
      expect(d(Pids.absoluteLoad, [0xFF, 0xFF]), 25700);
    });

    test('lambda, injection timing and fuel rate', () {
      expect(d(Pids.commandedLambda, [0x80, 0x00]), 1);
      expect(d(Pids.commandedLambda, [0xFF, 0xFF]), closeTo(1.99997, 1e-5));
      expect(d(Pids.injectionTiming, [0x69, 0x00]), 0);
      expect(d(Pids.injectionTiming, [0x00, 0x00]), -210);
      expect(d(Pids.injectionTiming, [0xFF, 0xFF]), closeTo(301.99, 0.01));
      expect(d(Pids.fuelRate, [0x00, 0x14]), 1);
      expect(d(Pids.fuelRate, [0xFF, 0xFF]), 3276.75);
    });

    test('torque', () {
      expect(d(Pids.demandTorque, [125]), 0);
      expect(d(Pids.actualTorque, [0x00]), -125);
      expect(d(Pids.actualTorque, [0xFF]), 130);
      expect(d(Pids.referenceTorque, [0x01, 0xF4]), 500);
    });

    test('since-cleared and check-engine-light counters', () {
      expect(d(Pids.warmupsSinceClear, [212]), 212);
      expect(d(Pids.distanceSinceClear, [0x20, 0xEF]), 8431);
      expect(d(Pids.timeSinceClear, [0x07, 0x44]), 1860);
      expect(d(Pids.distanceWithMil, [0x00, 0x94]), 148);
      expect(d(Pids.timeWithMil, [0x01, 0x38]), 312);
      expect(d(Pids.distanceWithMil, [0xFF, 0xFF]), 65535);
    });

    test('OBD standard and fuel type are described in plain English', () {
      final std = Pids.all[Pids.obdStandard]!;
      expect(d(Pids.obdStandard, [7]), 7);
      expect(std.describe!([7]), 'EOBD and OBD-II');
      expect(std.describe!([1]), 'OBD-II (California ARB)');
      expect(std.describe!([6]), 'EOBD (Europe)');
      expect(std.describe!([10]), 'JOBD (Japan)');
      expect(std.describe!([33]), 'HD EOBD-IV');
      expect(std.describe!([99]), 'Other (code 99)');
      final fuel = Pids.all[Pids.fuelType]!;
      expect(fuel.describe!([1]), 'Petrol');
      expect(fuel.describe!([4]), 'Diesel');
      expect(fuel.describe!([17]), 'Hybrid petrol');
      expect(fuel.describe!([23]), 'Bi-fuel diesel');
      expect(fuel.describe!([0]), 'Not available');
      expect(fuel.describe!([200]), 'Other (code 200)');
    });

    test('every new decoder stays inside its SAE J1979 range', () {
      // The original 13 keep their gauge ranges (e.g. coolant up to 130 °C),
      // which are narrower than what the bytes can carry.
      const original = {
        0x04, 0x05, 0x0B, 0x0C, 0x0D, 0x0F, 0x10, 0x11, 0x1F, 0x2F, 0x42, //
        0x46, 0x5C,
      };
      for (final def in Pids.all.values) {
        if (original.contains(def.pid)) continue;
        for (final fill in [0x00, 0x7F, 0x80, 0xFF]) {
          final v = def.decode(List.filled(def.dataBytes, fill));
          expect(
            v,
            inInclusiveRange(def.min, def.max + 0.01),
            reason: '${def.key} with $fill',
          );
        }
      }
    });
  });

  group('Definitions', () {
    test('tiers', () {
      for (final pid in [...Pids.dashboard, Pids.maf, Pids.intakeMap]) {
        expect(Pids.all[pid]!.tier, PidTier.realtime);
      }
      expect(Pids.all[Pids.fuelRate]!.tier, PidTier.realtime);
      expect(Pids.all[Pids.stftB1]!.tier, PidTier.normal);
      expect(Pids.all[Pids.odometer]!.tier, PidTier.slow);
      // Open loop lasts seconds (hard acceleration, coasting): read it as
      // often as the trims, never as a minutes-old "current" status.
      expect(Pids.all[Pids.fuelSystemStatus]!.tier, PidTier.normal);
      for (final pid in [
        Pids.obdStandard,
        Pids.fuelType,
        Pids.referenceTorque,
      ]) {
        expect(Pids.all[pid]!.tier, PidTier.once);
      }
      expect(PidTier.normal.periodCycles, 3);
      expect(PidTier.slow.periodCycles, 15);
    });

    test('keys are unique and resolve both ways', () {
      final keys = Pids.all.values.map((x) => x.key).toList();
      expect(keys.toSet(), hasLength(keys.length));
      for (final e in Pids.all.entries) {
        expect(e.value.pid, e.key);
        expect(Pids.byKey(e.value.key), same(e.value));
        expect(Pids.pidForKey(e.value.key), e.key);
      }
      expect(Pids.byKey('nope'), isNull);
      expect(Pids.pidForKey('nope'), isNull);
      expect(Pids.pidForKey('fuel_rate'), 0x5E);
      expect(Pids.pidForKey('odometer'), 0xA6);
    });

    test('allLive lists every decoded parameter once, dashboard first', () {
      final all = Pids.allLive;
      expect(all.toSet(), Pids.all.keys.toSet());
      expect(all, hasLength(all.toSet().length));
      expect(all, isNot(contains(Pids.monitorStatus)));
      expect(all.take(6), Pids.dashboard);
      expect(all.skip(6).take(7), Pids.extras);
    });

    test('formatValue shows codes as text and numbers with units', () {
      expect(Pids.all[Pids.rpm]!.formatValue(820), '820 rpm');
      expect(Pids.all[Pids.timingAdvance]!.formatValue(12.5), '12.5°');
      expect(Pids.all[Pids.stftB1]!.formatValue(-0.04), '0.0 %');
      expect(Pids.all[Pids.stftB1]!.formatValue(-4.7), '-4.7 %');
      expect(Pids.all[Pids.warmupsSinceClear]!.formatValue(212), '212');
      expect(Pids.all[Pids.rpm]!.formatValue(820, withUnit: false), '820');
      expect(
        Pids.all[Pids.fuelSystemStatus]!.formatValue(2),
        'Closed loop (using oxygen sensor)',
      );
      expect(Pids.all[Pids.fuelType]!.describeValue(4), 'Diesel');
      expect(Pids.all[Pids.rpm]!.describeValue(820), isNull);
    });

    test('command and hex id', () {
      expect(Pids.all[Pids.odometer]!.command, '01A6');
      expect(Pids.all[Pids.stftB1]!.hexId, '06');
      expect(Pids.hex(0x5E), '5E');
    });
  });

  group('Readiness monitors (PID 01 bytes B–D)', () {
    List<String> keys(Iterable<MonitorState> ms) => [
      for (final m in ms) m.monitor.key,
    ];

    test('keys are the agreed strings', () {
      expect(
        [for (final m in ReadinessMonitor.values) m.key],
        [
          'misfire',
          'fuel_system',
          'components',
          'catalyst',
          'heated_catalyst',
          'evap_system',
          'secondary_air',
          'ac_refrigerant',
          'o2_sensor',
          'o2_sensor_heater',
          'egr_vvt',
          'nmhc_catalyst',
          'nox_scr',
          'boost_pressure',
          'exhaust_gas_sensor',
          'pm_filter',
        ],
      );
      expect(
        ReadinessMonitor.byKey('evap_system'),
        ReadinessMonitor.evapSystem,
      );
      expect(ReadinessMonitor.byKey('nope'), isNull);
    });

    test('spark ignition, every fitted test complete', () {
      final s = MonitorStatus.decode([0x00, 0x07, 0x65, 0x00]);
      expect(s.ignition, IgnitionType.spark);
      expect(s.hasReadiness, isTrue);
      expect(s.monitors, hasLength(11));
      expect(keys(s.supportedMonitors), [
        'misfire',
        'fuel_system',
        'components',
        'catalyst',
        'evap_system',
        'o2_sensor',
        'o2_sensor_heater',
      ]);
      expect(s.readyCount, 7);
      expect(s.notReadyCount, 0);
      expect(s.allReady, isTrue);
      expect(
        s.stateOf(ReadinessMonitor.secondaryAir),
        const MonitorState(
          monitor: ReadinessMonitor.secondaryAir,
          available: false,
          complete: false,
        ),
      );
    });

    test('codes recently cleared: some tests have not finished', () {
      final s = MonitorStatus.decode([0x00, 0x07, 0xE5, 0xA5]);
      expect(keys(s.monitors.where((m) => m.notReady)), [
        'catalyst',
        'evap_system',
        'o2_sensor',
        'egr_vvt',
      ]);
      expect(s.stateOf(ReadinessMonitor.o2SensorHeater)!.complete, isTrue);
      expect(s.readyCount, 4);
      expect(s.notReadyCount, 4);
      expect(s.allReady, isFalse);
    });

    test('incomplete common tests come from byte B bits 4–6', () {
      final s = MonitorStatus.decode([0x00, 0x77, 0x00, 0x00]);
      expect(keys(s.monitors.where((m) => m.notReady)), [
        'misfire',
        'fuel_system',
        'components',
      ]);
    });

    test('compression ignition uses the diesel test set', () {
      final s = MonitorStatus.decode([0x00, 0x0F, 0xEB, 0x41]);
      expect(s.ignition, IgnitionType.compression);
      expect(s.monitors, hasLength(9));
      expect(keys(s.supportedMonitors), [
        'misfire',
        'fuel_system',
        'components',
        'nmhc_catalyst',
        'nox_scr',
        'boost_pressure',
        'exhaust_gas_sensor',
        'pm_filter',
        'egr_vvt',
      ]);
      expect(keys(s.monitors.where((m) => m.notReady)), [
        'nmhc_catalyst',
        'pm_filter',
      ]);
      expect(s.stateOf(ReadinessMonitor.catalyst), isNull);
    });

    test('reserved diesel bits are ignored', () {
      final s = MonitorStatus.decode([0x00, 0x08, 0x14, 0x14]);
      expect(s.supportedMonitors, isEmpty);
      expect(s.allReady, isFalse, reason: 'nothing fitted is not "ready"');
    });

    test('byte A only: codes known, readiness unknown', () {
      final s = MonitorStatus.decode([0x83]);
      expect(s.milOn, isTrue);
      expect(s.dtcCount, 3);
      expect(s.hasReadiness, isFalse);
      expect(s.monitors, isEmpty);
      expect(s.supportedMonitors, isEmpty);
      expect(s.allReady, isFalse);
      // The old constructor still works.
      const old = MonitorStatus(milOn: false, dtcCount: 0);
      expect(old.monitors, isEmpty);
    });

    test('monitor lists per engine type', () {
      expect(ReadinessMonitor.forIgnition(IgnitionType.spark), hasLength(11));
      expect(
        ReadinessMonitor.forIgnition(IgnitionType.compression),
        hasLength(9),
      );
    });
  });

  group('Supported PID ranges', () {
    test('knows() answers for every queried range', () {
      var s = SupportedPids.none;
      for (final base in SupportedPids.rangeBases) {
        s = s.merge(base, {base + 1});
      }
      for (final pid in [0x01, 0x20, 0x21, 0x40, 0x5C, 0x61, 0x80, 0xA6]) {
        expect(s.knows(pid), isTrue, reason: Pids.hex(pid));
      }
      expect(s.knows(0xC1), isFalse);
      expect(s.supports(0xA1), isTrue);
      expect(s.supports(0xA6), isFalse);
    });

    test('rangeOf maps each PID to the bitmap that advertises it', () {
      expect(SupportedPids.rangeOf(0x01), 0x00);
      expect(SupportedPids.rangeOf(0x20), 0x00);
      expect(SupportedPids.rangeOf(0x21), 0x20);
      expect(SupportedPids.rangeOf(0x63), 0x60);
      expect(SupportedPids.rangeOf(0xA6), 0xA0);
    });

    test('stateOf distinguishes unsupported from unknown', () {
      final s = SupportedPids.none.merge(0x00, {0x0C}).merge(0xA0, {0xA6});
      expect(s.stateOf(0x0C), SupportState.supported);
      expect(s.stateOf(0x0D), SupportState.unsupported);
      expect(s.stateOf(0x5E), SupportState.unknown);
      expect(s.stateOf(0xA6), SupportState.supported);
    });

    test('bitmaps decode in any range', () {
      expect(SupportedPids.decodeBitmap(0xA0, [0x04, 0x00, 0x00, 0x00]), {
        0xA6,
      });
      expect(SupportedPids.decodeBitmap(0x80, [0x00, 0x00, 0x00, 0x01]), {
        0xA0,
      });
    });
  });
}

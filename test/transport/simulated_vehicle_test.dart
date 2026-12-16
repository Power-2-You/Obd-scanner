import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

/// A vehicle whose clock the test sets in seconds from the start.
(SimulatedVehicle, void Function(double)) vehicleAt(SimulationScenario s) {
  final start = DateTime(2026, 1, 1, 9);
  var now = start;
  final v = SimulatedVehicle.forScenario(s, clock: () => now);
  return (
    v,
    (seconds) =>
        now = start.add(Duration(microseconds: (seconds * 1e6).round())),
  );
}

void main() {
  group('Supported-PID bitmaps chain through every range', () {
    test('a modern engine module points on to the odometer', () {
      final (v, _) = vehicleAt(SimulationScenario.healthyDriving);
      final ecu = v.ecus.single;
      Set<int> range(int base) =>
          SupportedPids.decodeBitmap(base, v.mode01(ecu, base)!);
      expect(range(0x00), contains(0x20));
      expect(range(0x60), contains(0x80));
      expect(range(0x80), {0xA0}, reason: 'nothing there but the link');
      expect(range(0xA0), {0xA6});
      expect(v.mode01(ecu, 0xC0), isNull, reason: 'not advertised');
    });

    test('a module only answers ranges it advertised', () {
      final (v, _) = vehicleAt(SimulationScenario.multiModule);
      final gearbox = v.ecus.last;
      expect(SupportedPids.decodeBitmap(0, v.mode01(gearbox, 0x00)!), {
        0x01,
        0x0D,
      });
      expect(v.mode01(gearbox, 0x20), isNull);
    });
  });

  group('Values stay realistic and consistent over a drive', () {
    test('petrol: fuel rate from airflow, trims, oxygen sensors', () {
      final (v, at) = vehicleAt(SimulationScenario.healthyDriving);
      var lowO2 = 1.0;
      var highO2 = 0.0;
      for (var t = 0.0; t < 400; t += 0.37) {
        at(t);
        expect(
          v.fuelRate,
          closeTo(v.maf / (14.7 * v.lambda) / 745 * 3600, 1e-9),
        );
        expect(v.timingAdvance, inInclusiveRange(8, 30), reason: 't=$t');
        expect(v.stft.abs(), lessThan(3));
        if (t > 120) {
          expect(v.lambda, 1);
          lowO2 = v.o2Upstream < lowO2 ? v.o2Upstream : lowO2;
          highO2 = v.o2Upstream > highO2 ? v.o2Upstream : highO2;
          expect(v.o2Downstream, inInclusiveRange(0.6, 0.7));
        }
      }
      expect(lowO2, closeTo(0.1, 0.02));
      expect(highO2, closeTo(0.85, 0.02));
    });

    test('odometer follows the distance actually driven', () {
      final (v, at) = vehicleAt(SimulationScenario.healthyDriving);
      // Integrate speed numerically and compare.
      var km = 0.0;
      const step = 0.05;
      for (var t = 0.0; t < 600; t += step) {
        at(t);
        km += v.speed * step / 3600;
      }
      at(600);
      expect(v.distanceKm, closeTo(km, 0.01));
      expect(v.odometerKm, closeTo(48213 + km, 0.01));
      expect(v.kmSinceClear, closeTo(8431 + km, 0.01));
      expect(v.minutesSinceClear, 18250);
    });

    test('diesel: boost, rail, mixture and fuel agree', () {
      final (v, at) = vehicleAt(SimulationScenario.turboDiesel);
      var peakMap = 0.0;
      for (var t = 0.0; t < 600; t += 1.3) {
        at(t);
        expect(v.map, inInclusiveRange(101, 191.01));
        peakMap = v.map > peakMap ? v.map : peakMap;
        expect(v.railMpa, inInclusiveRange(35, 160));
        // A 2.8-litre ute at 100 km/h: downhill to the steepest climb.
        expect(v.fuelRate, inInclusiveRange(5, 19));
        expect(v.lambda, inInclusiveRange(1.4, 1.95));
        expect(v.maf, closeTo(v.lambda * 14.5 * v.fuelRate * 832 / 3600, 1e-9));
        expect(v.rpm, inInclusiveRange(1500, 2100));
      }
      expect(peakMap, greaterThan(180));
      at(0);
      final start = v.odometerKm;
      at(3600);
      expect(v.odometerKm - start, closeTo(100, 2), reason: 'an hour at 100');
    });

    test('the check-engine car is lean, misfiring and on its light', () {
      final (v, at) = vehicleAt(SimulationScenario.checkEngine);
      at(300);
      expect(v.ltft, closeTo(14, 0.5));
      expect(v.kmWithMil, 148, reason: 'idling adds no distance');
      expect(v.minutesWithMil, 312 + 5);
    });
  });

  group('Readiness and freeze frames', () {
    List<int> monitorBytes(SimulationScenario s) {
      final (v, _) = vehicleAt(s);
      return v.mode01(v.ecus.first, 0x01)!;
    }

    test('monitor status bytes per scenario', () {
      expect(monitorBytes(SimulationScenario.healthyDriving), [0, 7, 0x65, 0]);
      expect(monitorBytes(SimulationScenario.checkEngine), [0x83, 7, 0x65, 0]);
      expect(monitorBytes(SimulationScenario.recentlyCleared), [
        0,
        7,
        0xE5,
        0xA5,
      ]);
      expect(monitorBytes(SimulationScenario.turboDiesel), [0, 0x0F, 0xEB, 0]);
    });

    test('freeze frame 0 answers; other frames and modules do not', () {
      final (v, _) = vehicleAt(SimulationScenario.checkEngine);
      final ecu = v.ecus.single;
      expect(v.mode02(ecu, 0x02, 0), SimulatedVehicle.encodeDtc('P0301'));
      expect(v.mode02(ecu, 0x0C, 0), [0x21, 0x70]);
      expect(v.mode02(ecu, 0x0C, 1), isNull);
      final holds = SupportedPids.decodeBitmap(0, v.mode02(ecu, 0x00, 0)!);
      expect(holds, containsAll([0x02, 0x03, 0x0C, 0x1F, 0x20]));
      expect(holds, isNot(contains(0x08)));
      final (healthy, _) = vehicleAt(SimulationScenario.healthyDriving);
      expect(healthy.mode02(healthy.ecus.single, 0x02, 0), [0, 0]);
      expect(healthy.mode02(healthy.ecus.single, 0x0C, 0), isNull);
      final (legacy, _) = vehicleAt(SimulationScenario.legacyIso9141);
      expect(legacy.mode02(legacy.ecus.single, 0x02, 0), isNull);
    });
  });
}

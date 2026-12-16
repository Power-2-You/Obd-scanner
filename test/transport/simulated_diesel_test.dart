import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import 'simulated_vehicle_test.dart' show vehicleAt;

/// Grams of air a second that [litres] of engine breathe at [map] kPa,
/// [airC] °C and [rpm] (speed-density, four-stroke).
double breathed(
  double litres, {
  required double map,
  required double airC,
  required double rpm,
  double efficiency = 0.9,
}) =>
    map *
    1000 /
    (287 * (airC + 273.15)) *
    litres /
    1000 *
    rpm /
    120 *
    efficiency *
    1000;

/// The demo data feeds the trip card, the economy tile and the store
/// screenshots, so it should look like a real car to someone who knows.
void main() {
  test('the ute uses what a 2.8-litre turbo-diesel does at 100 km/h', () {
    final (v, at) = vehicleAt(SimulationScenario.turboDiesel);
    var litres = 0.0;
    var km = 0.0;
    const step = 0.5;
    for (var t = 0.0; t < 1800; t += step) {
      at(t);
      litres += v.fuelRate * step / 3600;
      km += v.speed * step / 3600;
      // Its airflow is what it breathes at this boost and engine speed.
      final air = breathed(2.8, map: v.map, airC: v.intakeAir, rpm: v.rpm);
      expect(v.maf / air, inInclusiveRange(0.8, 1.2), reason: 't=$t s');
      expect(v.lambda, lessThan(2), reason: 'PID 44 cannot carry 2');
      expect(v.lambda, greaterThan(1.3), reason: 'no smoke');
    }
    expect(km / 0.5, closeTo(100, 3), reason: 'half an hour at about 100');
    expect(litres / km * 100, inInclusiveRange(8.5, 10.5), reason: 'L/100 km');
  });

  test('the check-engine freeze frame\'s airflow matches its load', () {
    final (v, _) = vehicleAt(SimulationScenario.checkEngine);
    final data = v.ecus.single.freezeFrame!.data;
    double read(int pid) => Pids.all[pid]!.decode(data[pid]!);
    final maf = read(Pids.maf);
    expect(maf, 16);
    // Calculated load is the airflow against the most the engine could
    // draw at that speed – wide open, at sea level (about 2 litres here).
    final most = breathed(
      2.0,
      map: 101,
      airC: read(Pids.intakeAirTemp),
      rpm: read(Pids.rpm),
      efficiency: 0.95,
    );
    expect(maf / most * 100, closeTo(read(Pids.engineLoad), 10));
  });
}

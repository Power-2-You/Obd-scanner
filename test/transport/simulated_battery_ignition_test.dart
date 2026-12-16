import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_thresholds.dart';

/// A demo car that answers the scanner has its ignition on, so with the
/// engine off its battery reads a little under its resting voltage – what
/// the battery test's "measured with the ignition on" note describes. A car
/// that is switched off reads its true resting voltage.
void main() {
  final now = DateTime(2026, 10, 27, 9);

  double restingOf(SimulationScenario s) {
    final car = SimulatedVehicle.forScenario(s, clock: () => now);
    car.beginBatteryTest(clock: () => now).switchEngineOff();
    return car.batteryVoltage;
  }

  test('answering the scanner, the ignition draws on the battery', () {
    for (final s in [
      SimulationScenario.healthyDriving,
      SimulationScenario.checkEngine,
      SimulationScenario.turboDiesel,
    ]) {
      final car = SimulatedVehicle.forScenario(s, clock: () => now);
      expect(car.reachable, isTrue);
      final p = car.batteryProfile;
      expect(
        restingOf(s),
        closeTo(p.restingVolts - p.ignitionDrop, 0.005),
        reason: s.name,
      );
      expect(p.ignitionDrop, inInclusiveRange(0.1, 0.3), reason: s.name);
    }
  });

  test('each demo still shows its usual resting reading', () {
    expect(roundVolts(restingOf(SimulationScenario.healthyDriving)), 12.6);
    expect(
      ChargeBand.of(restingOf(SimulationScenario.healthyDriving)),
      ChargeBand.full,
    );
    expect(roundVolts(restingOf(SimulationScenario.checkEngine)), 12.2);
    expect(roundVolts(restingOf(SimulationScenario.turboDiesel)), 12.7);
  });

  test('a car that is switched off reads its true resting voltage', () {
    final car = SimulatedVehicle.forScenario(
      SimulationScenario.ignitionOff,
      clock: () => now,
    );
    expect(car.reachable, isFalse);
    expect(
      restingOf(SimulationScenario.ignitionOff),
      closeTo(car.batteryProfile.restingVolts, 0.005),
    );
  });

  test('turning the key draws the same current on a car that was off', () {
    var t = now;
    final battery = SimulatedBatteryTest(
      profile: SimulatedBatteryProfile.healthy,
      clock: () => t,
      engineRunning: false,
    );
    final rest = battery.terminalVolts;
    battery.startEngine();
    t = t.add(const Duration(milliseconds: 500));
    expect(
      rest - battery.terminalVolts,
      closeTo(SimulatedBatteryProfile.healthy.ignitionDrop, 0.01),
    );
  });
}

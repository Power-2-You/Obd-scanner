import 'dart:math' as math;

import 'package:my_garage_hero_iq/obd/obd_protocol.dart';

import 'simulated_battery.dart';

export 'simulated_battery.dart';

/// A module (ECU) inside the simulated vehicle.
class SimulatedEcu {
  SimulatedEcu({
    required this.canHeader,
    required this.legacyAddress,
    required this.supportedPids,
    this.storedDtcs = const [],
    this.pendingDtcs = const [],
    this.permanentDtcs = const [],
    this.readiness = const [0x07, 0x65, 0x00],
    this.answersFreezeFrames = false,
    this.freezeFrame,
  });

  /// 11-bit response header, e.g. 0x7E8.
  final int canHeader;

  /// Source byte for 29-bit / legacy headers, e.g. 0x10.
  final int legacyAddress;
  final Set<int> supportedPids;
  List<String> storedDtcs;
  List<String> pendingDtcs;

  /// Mode 0A: codes the module keeps until its own self-tests show the
  /// fault is fixed. Clearing the codes leaves them in place.
  final List<String> permanentDtcs;

  /// Mode 01 PID 01 bytes B, C and D: engine type and the readiness tests
  /// fitted (C) and not yet finished (D).
  List<int> readiness;

  /// Whether the module answers mode 02 at all.
  final bool answersFreezeFrames;

  /// Freeze frame 0, or null when the module has none stored.
  SimulatedFreezeFrame? freezeFrame;

  /// Mode 04: forgets the codes and the freeze frame, and marks every fitted
  /// self-test as not finished. Permanent codes stay.
  void clearCodes() {
    storedDtcs = const [];
    pendingDtcs = const [];
    freezeFrame = null;
    final [b, c, _] = readiness;
    readiness = [b | (b & 0x07) << 4, c, c];
  }
}

/// Freeze frame 0 as a module keeps it: the code that stored it and each
/// parameter's raw mode 01 data bytes at that moment.
class SimulatedFreezeFrame {
  const SimulatedFreezeFrame({required this.trigger, required this.data});

  final String trigger;
  final Map<int, List<int>> data;
}

/// How the simulated engine is built. It decides which parameters exist and
/// how they relate to each other.
enum SimulatedEngine {
  /// Port-injected petrol: fuel pressure is reported against manifold vacuum.
  petrolPort,

  /// Direct-injected petrol: a high-pressure fuel rail.
  petrolDirect,

  /// Common-rail turbo-diesel.
  turboDiesel;

  bool get isDiesel => this == turboDiesel;
}

/// Counters the engine module keeps, as they stood when the simulated drive
/// began. Distances and times grow as the drive goes on.
class SimulatedCounters {
  const SimulatedCounters({
    this.odometerKm = 0,
    this.warmUpsSinceClear = 0,
    this.kmSinceClear = 0,
    this.minutesSinceClear = 0,
    this.kmWithMil = 0,
    this.minutesWithMil = 0,
  });

  final double odometerKm;
  final int warmUpsSinceClear;
  final double kmSinceClear;
  final int minutesSinceClear;
  final double kmWithMil;
  final int minutesWithMil;
}

enum SimulationScenario {
  healthyDriving(
    'Healthy car – short drive',
    'Engine warming up, gentle driving, no fault codes.',
  ),
  checkEngine(
    'Check-engine light on',
    'Idling with a cylinder 1 misfire and catalyst code stored.',
  ),
  multiModule(
    'Engine and gearbox computers',
    'Both answer the scanner. This car doesn’t share its battery voltage.',
  ),
  legacyIso9141(
    'Older car (ISO 9141-2)',
    'An older car that shares only a few readings.',
  ),
  ignitionOff(
    'Ignition off',
    'The scanner is plugged in but the car is switched off.',
  ),
  recentlyCleared(
    'Codes recently cleared',
    'Cleared 12 km ago: no stored codes, but a permanent code remains and '
        'the self-tests have not finished.',
  ),
  turboDiesel(
    'Turbo-diesel ute – highway',
    'A 2.8-litre turbo-diesel cruising, with boost and common-rail pressure.',
  );

  const SimulationScenario(this.title, this.description);
  final String title;
  final String description;
}

/// Synthetic vehicle used by the simulated scanner. All values are generated
/// from smooth functions of time, and related values are computed from each
/// other (fuel rate from airflow, odometer from speed …), so the dashboard
/// looks alive and stays self-consistent. Every screen that shows simulated
/// data is clearly labelled as simulated.
class SimulatedVehicle {
  SimulatedVehicle({
    required this.scenario,
    required this.protocol,
    required this.ecus,
    required this.vin,
    required this.reachable,
    this.engine = SimulatedEngine.petrolPort,
    this.counters = const SimulatedCounters(),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _start = (clock ?? DateTime.now)();

  factory SimulatedVehicle.forScenario(
    SimulationScenario s, {
    DateTime Function()? clock,
  }) {
    const allBasic = {
      0x01,
      0x04,
      0x05,
      0x0B,
      0x0C,
      0x0D,
      0x0F,
      0x10,
      0x11,
      0x1F,
      0x2F,
      0x42,
      0x46,
    };
    // A modern single-bank petrol engine reports nearly everything.
    const petrol = {
      ...allBasic,
      0x03, 0x06, 0x07, 0x0E, 0x14, 0x15, 0x1C, 0x21, 0x2E, 0x30, 0x31, //
      0x32, 0x33, 0x3C, 0x43, 0x44, 0x45, 0x47, 0x49, 0x4A, 0x4C, 0x4D, //
      0x4E, 0x51, 0x5A, 0x5C, 0x5E, 0x61, 0x62, 0x63, 0xA6,
    };
    const portInjection = {0x0A, 0x22};
    const directInjection = {0x23, 0x59};
    // No spark timing, narrowband oxygen sensors, fuel trims or vapour
    // system on a diesel; boost, rail pressure and injection timing instead.
    const diesel = {
      ...allBasic,
      0x1C, 0x21, 0x23, 0x2C, 0x2D, 0x30, 0x31, 0x33, 0x3C, 0x43, 0x44, //
      0x49, 0x4A, 0x4C, 0x4D, 0x4E, 0x51, 0x59, 0x5A, 0x5C, 0x5D, 0x5E, //
      0x61, 0x62, 0x63, 0xA6,
    };
    switch (s) {
      case SimulationScenario.healthyDriving:
        return SimulatedVehicle(
          scenario: s,
          protocol: ObdProtocol.can11x500,
          vin: 'MGHDEM00000000001',
          reachable: true,
          clock: clock,
          counters: const SimulatedCounters(
            odometerKm: 48213,
            warmUpsSinceClear: 212,
            kmSinceClear: 8431,
            minutesSinceClear: 18240,
          ),
          ecus: [
            SimulatedEcu(
              canHeader: 0x7E8,
              legacyAddress: 0x10,
              supportedPids: {...petrol, ...portInjection, 0x52},
              answersFreezeFrames: true,
            ),
          ],
        );
      case SimulationScenario.checkEngine:
        return SimulatedVehicle(
          scenario: s,
          protocol: ObdProtocol.can11x500,
          vin: 'MGHDEM00000000002',
          reachable: true,
          clock: clock,
          engine: SimulatedEngine.petrolDirect,
          counters: const SimulatedCounters(
            odometerKm: 132878,
            warmUpsSinceClear: 41,
            kmSinceClear: 1204,
            minutesSinceClear: 1860,
            kmWithMil: 148,
            minutesWithMil: 312,
          ),
          ecus: [
            SimulatedEcu(
              canHeader: 0x7E8,
              legacyAddress: 0x10,
              supportedPids: {...petrol, ...directInjection},
              storedDtcs: const ['P0301', 'P0420', 'P0171'],
              pendingDtcs: const ['P0302'],
              permanentDtcs: const ['P0420'],
              answersFreezeFrames: true,
              freezeFrame: const SimulatedFreezeFrame(
                trigger: 'P0301',
                data: {
                  0x03: [0x02, 0x00], // closed loop
                  0x04: [105], // load 41 %
                  0x05: [128], // coolant 88 °C
                  0x06: [134], // short-term trim +4.7 %
                  0x07: [138], // long-term trim +7.8 %
                  0x0B: [58], // MAP 58 kPa
                  0x0C: [0x21, 0x70], // 2140 rpm
                  0x0D: [62], // 62 km/h
                  0x0E: [152], // timing 12°
                  0x0F: [68], // intake air 28 °C
                  0x10: [0x06, 0x40], // MAF 16.0 g/s, as 41 % load needs
                  0x11: [46], // throttle 18 %
                  0x1F: [0x02, 0xF2], // 754 s since start
                  0x42: [0x37, 0x78], // 14.2 V
                },
              ),
            ),
          ],
        );
      case SimulationScenario.multiModule:
        return SimulatedVehicle(
          scenario: s,
          protocol: ObdProtocol.can11x500,
          vin: 'MGHDEM00000000003',
          reachable: true,
          clock: clock,
          ecus: [
            SimulatedEcu(
              canHeader: 0x7E8,
              legacyAddress: 0x10,
              supportedPids: {...allBasic}..remove(0x42),
              storedDtcs: const ['P0128'],
            ),
            SimulatedEcu(
              canHeader: 0x7E9,
              legacyAddress: 0x18,
              supportedPids: const {0x01, 0x0D},
              storedDtcs: const ['P0715'],
              // A transmission module only runs the component checks.
              readiness: const [0x04, 0x00, 0x00],
            ),
          ],
        );
      case SimulationScenario.legacyIso9141:
        return SimulatedVehicle(
          scenario: s,
          protocol: ObdProtocol.iso9141,
          vin: 'MGHDEM00000000004',
          reachable: true,
          clock: clock,
          ecus: [
            SimulatedEcu(
              canHeader: 0x7E8,
              legacyAddress: 0x10,
              supportedPids: const {0x01, 0x04, 0x05, 0x0C, 0x0D, 0x11},
              storedDtcs: const ['P0442'],
            ),
          ],
        );
      case SimulationScenario.ignitionOff:
        return SimulatedVehicle(
          scenario: s,
          protocol: ObdProtocol.can11x500,
          vin: 'MGHDEM00000000005',
          reachable: false,
          clock: clock,
          ecus: [
            SimulatedEcu(
              canHeader: 0x7E8,
              legacyAddress: 0x10,
              supportedPids: allBasic,
            ),
          ],
        );
      case SimulationScenario.recentlyCleared:
        return SimulatedVehicle(
          scenario: s,
          protocol: ObdProtocol.can11x500,
          vin: 'MGHDEM00000000006',
          reachable: true,
          clock: clock,
          counters: const SimulatedCounters(
            odometerKm: 76540,
            warmUpsSinceClear: 2,
            kmSinceClear: 12,
            minutesSinceClear: 25,
          ),
          ecus: [
            SimulatedEcu(
              canHeader: 0x7E8,
              legacyAddress: 0x10,
              supportedPids: {...petrol, ...portInjection, 0x2C, 0x2D},
              // Catalyst, vapour system, oxygen sensor and EGR tests have not
              // finished; the oxygen sensor heater test has.
              readiness: const [0x07, 0xE5, 0xA5],
              // The catalyst fault was cleared, not yet proven fixed: the
              // module keeps it until the catalyst test passes.
              permanentDtcs: const ['P0420'],
              answersFreezeFrames: true,
            ),
          ],
        );
      case SimulationScenario.turboDiesel:
        return SimulatedVehicle(
          scenario: s,
          protocol: ObdProtocol.can11x500,
          vin: 'MGHDEM00000000007',
          reachable: true,
          clock: clock,
          engine: SimulatedEngine.turboDiesel,
          counters: const SimulatedCounters(
            odometerKm: 87412,
            warmUpsSinceClear: 167,
            kmSinceClear: 6118,
            minutesSinceClear: 9650,
          ),
          ecus: [
            SimulatedEcu(
              canHeader: 0x7E8,
              legacyAddress: 0x10,
              supportedPids: diesel,
              // Compression ignition (bit 3) with the diesel test set.
              readiness: const [0x0F, 0xEB, 0x00],
              answersFreezeFrames: true,
            ),
          ],
        );
    }
  }

  final SimulationScenario scenario;
  final ObdProtocol protocol;
  final List<SimulatedEcu> ecus;
  final String vin;

  /// False simulates ignition off: the adapter cannot reach the bus.
  final bool reachable;
  final SimulatedEngine engine;
  SimulatedCounters counters;

  /// Ignition on, engine off: the car answers with 0 rpm, standing still.
  bool engineOff = false;

  /// Makes the car turn down a request to clear its codes.
  bool refusesClear = false;

  /// Answers mode 04 for every module: true when the codes were cleared.
  /// Like many real cars, it refuses while the engine is running.
  bool clearCodes() {
    if (refusesClear || rpm > 0) return false;
    for (final ecu in ecus) {
      ecu.clearCodes();
    }
    // The getters add what has gone by since the start; begin again at 0.
    counters = SimulatedCounters(
      odometerKm: counters.odometerKm,
      kmSinceClear: -distanceKm,
      minutesSinceClear: -(_t ~/ 60),
    );
    return true;
  }

  final DateTime Function() _clock;
  final DateTime _start;

  /// The app's guided battery test while it is driving this car, or null:
  /// then the car simply follows its scenario.
  SimulatedBatteryTest? batteryTest;

  /// How this car's battery and alternator behave in a battery test.
  SimulatedBatteryProfile get batteryProfile => switch (scenario) {
    SimulationScenario.checkEngine => SimulatedBatteryProfile.tired,
    SimulationScenario.turboDiesel => SimulatedBatteryProfile.diesel,
    _ => SimulatedBatteryProfile.healthy,
  };

  /// Hands the car to a battery test, timed by [clock] (the test's own).
  /// The car stays parked until [endBatteryTest]. A car that answers the
  /// scanner has its ignition on, so its battery reads a little under its
  /// resting voltage with the engine off.
  SimulatedBatteryTest beginBatteryTest({DateTime Function()? clock}) =>
      batteryTest = SimulatedBatteryTest(
        profile: batteryProfile,
        clock: clock ?? _clock,
        engineRunning: reachable,
        ignitionOn: reachable,
        onEnd: (t) {
          if (identical(batteryTest, t)) endBatteryTest();
        },
      );

  void endBatteryTest() => batteryTest = null;

  double get _t => _clock().difference(_start).inMilliseconds / 1000.0;

  bool get _driving =>
      scenario == SimulationScenario.healthyDriving ||
      scenario == SimulationScenario.multiModule ||
      scenario == SimulationScenario.recentlyCleared;

  bool get _highway => scenario == SimulationScenario.turboDiesel;
  bool get _diesel => engine.isDiesel;
  bool get _milOn => ecus.any((e) => e.storedDtcs.isNotEmpty);

  // ---------------------------------------------------------- motion --

  double get speed {
    if (engineOff || batteryTest != null) return 0; // parked
    if (_highway) return 100 + 6 * math.sin(_t / 23) + 3 * math.sin(_t / 7.1);
    if (!_driving) return 0;
    // Gentle stop-start urban drive, 90 s cycle.
    final phase = (_t % 90) / 90;
    final v = 62 * math.pow(math.sin(phase * math.pi), 2);
    return v.clamp(0, 140).toDouble();
  }

  /// Distance covered since the simulation started: the integral of
  /// [speed], so the odometer and distance counters move with the drive.
  double get distanceKm {
    final t = _t;
    if (_highway) {
      return (100 * t +
              6 * 23 * (1 - math.cos(t / 23)) +
              3 * 7.1 * (1 - math.cos(t / 7.1))) /
          3600;
    }
    if (!_driving) return 0;
    // ∫ 62·sin²(πt/90) dt = 62·(t/2 − 90/(4π)·sin(2πt/90))
    return 62 *
        (t / 2 - 90 / (4 * math.pi) * math.sin(2 * math.pi * t / 90)) /
        3600;
  }

  double get rpm {
    final test = batteryTest;
    if (test != null) return test.rpm;
    if (engineOff) return 0;
    // Sixth gear: about 1800 rpm at 100 km/h.
    if (_highway) return speed * 18 + 25 * math.sin(_t * 0.9);
    final misfire = scenario == SimulationScenario.checkEngine
        ? 60 * math.sin(_t * 7.3)
        : 0;
    if (!_driving) return 760 + 18 * math.sin(_t * 1.7) + misfire;
    final v = speed;
    // Rough gear model: rpm rises with speed, drops at shifts.
    final gearSpeed = v < 18
        ? 18
        : v < 35
        ? 35
        : v < 55
        ? 55
        : 80;
    final ratio = (v / gearSpeed).clamp(0.0, 1.0);
    return 820 + 1900 * ratio + 40 * math.sin(_t * 2.1);
  }

  double get load {
    if (_highway) {
      // Rolling hills.
      final l = 50 + 30 * math.sin(_t / 31) + 6 * math.sin(_t / 5.3);
      return l.clamp(15, 85).toDouble();
    }
    return _driving ? 22 + speed * 0.45 : 24 + 3 * math.sin(_t * 0.7);
  }

  /// 0 at the lightest diesel load, 1 at the heaviest.
  double get _effort => ((load - 15) / 70).clamp(0.0, 1.0);

  // ----------------------------------------------------- temperatures --

  double get coolant => _highway
      ? 86 + 2 * math.sin(_t / 50)
      : 38 + 52 * (1 - math.exp(-_t / 140));
  double get oilTemp => _highway
      ? 96 + 2 * math.sin(_t / 70)
      : 30 + 62 * (1 - math.exp(-_t / 260));
  double get intakeAir =>
      (_highway ? 36 : 24) + 3 * math.sin(_t / 40); // intercooled on a diesel
  double get ambient => _highway ? 24 : 21;

  /// Warms from air temperature to ~600 °C on a petrol engine.
  double get catalystTemp {
    if (_diesel) return 280 + 2.5 * load;
    final target = 520 + 2.5 * load;
    return ambient + (target - ambient) * (1 - math.exp(-_t / 150));
  }

  // ------------------------------------------------------ air and fuel --

  double get baro => 101;

  /// The diesel's boost builds as it works harder: none at the lightest
  /// load, about 0.9 bar on the steepest climb.
  double get map => _highway ? baro + 90 * _effort * _effort : 32 + load * 0.6;

  /// Grams of air a second. The diesel has no throttle, so it takes in what
  /// its 2.8 litres breathe at this speed and boost (speed-density), its
  /// volumetric efficiency rising from 0.8 – exhaust gas recirculated at
  /// light load takes the rest – to 0.9 under full load. Its fuel follows
  /// from this airflow and the mixture, so all three agree.
  double get maf {
    if (!_diesel) return 2.4 + rpm / 900 + load / 25;
    final density = map * 1000 / (287 * (intakeAir + 273.15)); // kg/m³
    final efficiency = 0.8 + 0.1 * _effort;
    return density * 0.0028 * rpm / 120 * efficiency * 1000;
  }

  /// The petrol engine runs closed loop once it has warmed a little.
  bool get _closedLoop => !_diesel && coolant >= 50;

  /// Commanded air–fuel equivalence ratio. PID 44 cannot carry λ ≥ 2, so the
  /// diesel's light-load mixture stops just short of it; it richens as the
  /// load builds, most on the steepest climbs.
  double get lambda {
    if (_diesel) return 1.95 - 0.55 * _effort * _effort;
    return _closedLoop ? 1.0 : 0.95;
  }

  /// Litres per hour, from airflow and mixture: air ÷ 14.7·λ at 745 g/L on
  /// petrol, air ÷ 14.5·λ at 832 g/L on the diesel – about 9.5 L/100 km for
  /// the ute at 100 km/h over the hills.
  double get fuelRate {
    if (_diesel) return maf / (14.5 * lambda) / 832 * 3600;
    return maf / (14.7 * lambda) / 745 * 3600;
  }

  double get stft {
    if (!_closedLoop) return 0;
    return scenario == SimulationScenario.checkEngine
        ? 4.7 + 3 * math.sin(_t * 1.1)
        : 1.5 * math.sin(_t * 1.3);
  }

  /// The check-engine car runs lean (P0171), so it has learnt to add fuel.
  /// Clearing codes also resets the learnt trim.
  double get ltft => switch (scenario) {
    SimulationScenario.checkEngine => 14.1,
    SimulationScenario.recentlyCleared => 0.8,
    _ => 2.3,
  };

  /// Switches 0.1–0.85 V about once a second in closed loop.
  double get o2Upstream =>
      _closedLoop ? 0.475 + 0.375 * math.sin(2 * math.pi * _t) : 0.45;

  /// Steady behind a healthy catalyst; it follows the front sensor behind a
  /// tired one (P0420).
  double get o2Downstream {
    if (!_closedLoop) return 0.45;
    return scenario == SimulationScenario.checkEngine
        ? 0.45 + 0.25 * math.sin(2 * math.pi * 0.8 * _t)
        : 0.65 + 0.04 * math.sin(_t / 7);
  }

  double get timingAdvance {
    if (!_driving) return 12 + 2 * math.sin(_t * 0.6);
    final rise = ((rpm - 800) / 1900).clamp(0.0, 1.0);
    return 10 + 16 * rise - 0.08 * (load - 22);
  }

  /// Gauge pressure in the port-injection fuel rail, kPa.
  double get fuelPressure => 350 + 5 * math.sin(_t / 3);

  /// Port-injection rail pressure above manifold vacuum, kPa.
  double get railRelativeKpa => 300 + 4 * math.sin(_t / 5);

  /// High-pressure rail, MPa: direct-injection petrol or common-rail diesel.
  double get railMpa =>
      _diesel ? 35 + 125 * _effort : 4 + 0.08 * load + 0.0015 * (rpm - 760);

  double get injectionTiming => 2 + 6 * _effort + math.sin(_t / 9);

  double get egrCommanded =>
      _diesel ? 35 * (1 - _effort) : 8 + 6 * math.sin(_t / 13);
  double get egrError => 1.5 * math.sin(_t / 4);
  double get evapPurge => _closedLoop ? 12 + 8 * math.sin(_t / 9) : 0;

  /// Slight vacuum in the tank while it is purged, Pa.
  double get evapPressure => -120 + 70 * math.sin(_t / 30);

  // ------------------------------------------------ throttle and torque --

  double get throttle {
    if (_diesel) return 80 + 0.12 * load; // the intake throttle stays open
    return _driving ? 15 + speed * 0.35 + 6 * math.sin(_t * 0.9).abs() : 14.5;
  }

  double get relativeThrottle => (throttle - 11.8).clamp(0, 100).toDouble();
  double get throttleB => (throttle + 16).clamp(0, 100).toDouble();
  double get commandedThrottle => _diesel ? throttle : throttle - 0.6;

  double get pedalD => _diesel
      ? 14 + 0.6 * load
      : (14.9 + (throttle - 14.5) * 1.4).clamp(14.9, 100).toDouble();

  /// The second pedal sensor reads half of the first.
  double get pedalE => pedalD / 2;
  double get relativePedal => ((pedalD - 14.9) / 0.85).clamp(0, 100).toDouble();

  double get absoluteLoad => _diesel ? load * 1.15 : load * 0.85 + 4;
  double get demandTorque => _diesel ? load * 0.95 : 3 + load * 0.75;
  double get actualTorque => demandTorque - 1.2;
  int get referenceTorque => _diesel ? 500 : 250;

  // -------------------------------------------------- vehicle and trip --

  double get fuel => _highway
      ? 71
      : scenario == SimulationScenario.recentlyCleared
      ? 48
      : 63;
  double get ethanol => 10; // E10 at the bowser
  double get hybridBatteryLife => 87;
  double get moduleVoltage {
    final test = batteryTest;
    if (test != null) return test.terminalVolts + 0.1;
    return _highway
        ? 14.3 + 0.06 * math.sin(_t * 0.5)
        : 14.1 + 0.08 * math.sin(_t * 0.5);
  }

  double get batteryVoltage =>
      batteryTest?.terminalVolts ?? (reachable ? moduleVoltage - 0.1 : 12.5);

  /// Seconds since the engine started; the diesel was already 21 minutes
  /// into its trip.
  int get runTime => _t.round() + (_highway ? 1260 : 0);
  int get fuelTypeCode => _diesel ? 4 : 1;
  int get obdStandardCode => _diesel ? 6 : 7;
  double get odometerKm => counters.odometerKm + distanceKm;
  double get kmSinceClear => counters.kmSinceClear + distanceKm;
  int get minutesSinceClear => counters.minutesSinceClear + _t ~/ 60;
  double get kmWithMil => counters.kmWithMil + (_milOn ? distanceKm : 0);
  int get minutesWithMil => counters.minutesWithMil + (_milOn ? _t ~/ 60 : 0);

  /// Raw data bytes for a mode 01 PID, or null if [ecu] does not support it.
  List<int>? mode01(SimulatedEcu ecu, int pid) {
    if (pid % 0x20 == 0) return _supportBitmap(ecu.supportedPids, pid);
    if (!ecu.supportedPids.contains(pid)) return null;
    int b(double v) => v.round().clamp(0, 255);
    int pct(double v) => (v * 255 / 100).round().clamp(0, 255);
    int trim(double v) => (v * 128 / 100 + 128).round().clamp(0, 255);
    return switch (pid) {
      0x01 => [
        (ecu.storedDtcs.isNotEmpty ? 0x80 : 0) | ecu.storedDtcs.length,
        ...ecu.readiness,
      ],
      0x03 => [_closedLoop ? 0x02 : 0x01, 0x00],
      0x04 => [pct(load)],
      0x05 => [b(coolant + 40)],
      0x06 => [trim(stft)],
      0x07 => [trim(ltft)],
      0x08 => [trim(stft * 0.8)],
      0x09 => [trim(ltft * 0.9)],
      0x0A => [b(fuelPressure / 3)],
      0x0B => [b(map)],
      0x0C => _u16((rpm * 4).round()),
      0x0D => [b(speed)],
      0x0E => [b((timingAdvance + 64) * 2)],
      0x0F => [b(intakeAir + 40)],
      0x10 => _u16((maf * 100).round()),
      0x11 => [pct(throttle)],
      0x14 => [b(o2Upstream * 200), trim(stft)],
      0x15 => [b(o2Downstream * 200), 0xFF],
      0x1C => [obdStandardCode],
      0x1F => _u16(runTime),
      0x21 => _u16(kmWithMil.floor()),
      0x22 => _u16((railRelativeKpa / 0.079).round()),
      0x23 => _u16((railMpa * 100).round()),
      0x2C => [pct(egrCommanded)],
      0x2D => [trim(egrError)],
      0x2E => [pct(evapPurge)],
      0x2F => [pct(fuel)],
      0x30 => [counters.warmUpsSinceClear.clamp(0, 255)],
      0x31 => _u16(kmSinceClear.floor()),
      0x32 => _u16((evapPressure * 4).round() & 0xFFFF),
      0x33 => [b(baro)],
      0x3C => _u16(((catalystTemp + 40) * 10).round()),
      0x3D => _u16(((catalystTemp + 25) * 10).round()),
      0x42 => _u16((moduleVoltage * 1000).round()),
      0x43 => _u16((absoluteLoad * 255 / 100).round()),
      0x44 => _u16((lambda * 32768).round()),
      0x45 => [pct(relativeThrottle)],
      0x46 => [b(ambient + 40)],
      0x47 => [pct(throttleB)],
      0x49 => [pct(pedalD)],
      0x4A => [pct(pedalE)],
      0x4C => [pct(commandedThrottle)],
      0x4D => _u16(minutesWithMil),
      0x4E => _u16(minutesSinceClear),
      0x51 => [fuelTypeCode],
      0x52 => [pct(ethanol)],
      0x59 => _u16(((railMpa + baro / 1000) * 100).round()),
      0x5A => [pct(relativePedal)],
      0x5B => [pct(hybridBatteryLife)],
      0x5C => [b(oilTemp + 40)],
      0x5D => _u16(((injectionTiming + 210) * 128).round()),
      0x5E => _u16((fuelRate * 20).round()),
      0x61 => [b(demandTorque + 125)],
      0x62 => [b(actualTorque + 125)],
      0x63 => _u16(referenceTorque),
      0xA6 => _u32((odometerKm * 10).round()),
      _ => null,
    };
  }

  /// Raw data bytes after `42 <pid> <frame>` for a mode 02 request, or null
  /// when [ecu] does not answer it.
  List<int>? mode02(SimulatedEcu ecu, int pid, int frame) {
    if (!ecu.answersFreezeFrames || frame != 0) return null;
    final stored = ecu.freezeFrame;
    // 0000 means "no freeze frame stored".
    if (pid == 0x02) return stored == null ? [0, 0] : encodeDtc(stored.trigger);
    if (stored == null) return null;
    if (pid % 0x20 == 0) {
      return _supportBitmap({0x02, ...stored.data.keys}, pid);
    }
    return stored.data[pid];
  }

  /// A module answers a supported-PID request only for ranges it advertised
  /// (always for 00). The last bit points on to the next bitmap.
  static List<int>? _supportBitmap(Set<int> supported, int base) {
    if (base != 0 && !supported.any((p) => p > base)) return null;
    return _bitmap(base, {
      ...supported.where((p) => p > base && p < base + 0x20),
      if (supported.any((p) => p >= base + 0x20)) base + 0x20,
    });
  }

  static List<int> _u16(int v) {
    final c = v.clamp(0, 0xFFFF);
    return [(c >> 8) & 0xFF, c & 0xFF];
  }

  static List<int> _u32(int v) {
    final c = v.clamp(0, 0xFFFFFFFF);
    return [(c >> 24) & 0xFF, (c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF];
  }

  static List<int> _bitmap(int base, Set<int> pids) {
    final out = [0, 0, 0, 0];
    for (final p in pids) {
      final idx = p - base - 1;
      if (idx < 0 || idx >= 32) continue;
      out[idx ~/ 8] |= 0x80 >> (idx % 8);
    }
    return out;
  }

  static List<int> encodeDtc(String code) {
    const letters = {'P': 0, 'C': 1, 'B': 2, 'U': 3};
    final a =
        (letters[code[0]]! << 6) |
        (int.parse(code[1]) << 4) |
        int.parse(code[2], radix: 16);
    final b = int.parse(code.substring(3), radix: 16);
    return [a, b];
  }
}

import 'package:flutter/foundation.dart';

export 'readiness.dart';

/// How quickly a parameter changes, and so how often it is worth asking for
/// over a slow Bluetooth link (each request costs about 50–150 ms).
enum PidTier {
  /// Changes second to second (engine speed, road speed): every cycle.
  realtime(1),

  /// Changes over a few seconds (temperatures, trims): about every 3rd cycle.
  normal(3),

  /// Changes over minutes (fuel level, distances): about every 15th cycle.
  slow(15),

  /// Fixed for the vehicle (fuel type, OBD standard): once per connection.
  once(0);

  const PidTier(this.periodCycles);

  /// Polling cycles between reads of one parameter; 0 for [once].
  final int periodCycles;
}

/// Mode 01 parameter definitions with SAE J1979 decoding formulas.
/// Only parameters the app actually displays are defined; anything else is
/// treated as unsupported rather than guessed.
@immutable
class PidDefinition {
  const PidDefinition({
    required this.pid,
    required this.key,
    required this.name,
    required this.shortName,
    required this.unit,
    required this.dataBytes,
    required this.min,
    required this.max,
    required this.decimals,
    required this.decode,
    this.tier = PidTier.normal,
    this.describe,
  });

  final int pid;

  /// Stable identifier used in reports and saved data, e.g. `coolant_temp`.
  final String key;
  final String name;
  final String shortName;

  /// Display unit; empty for counts and for enumerated parameters.
  final String unit;

  /// Data bytes after `41 <pid>` that [decode] needs.
  final int dataBytes;
  final double min;
  final double max;
  final int decimals;

  /// Turns the data bytes into the value. For enumerated parameters (see
  /// [describe]) this is the raw code, not a measurement.
  final double Function(List<int> d) decode;

  /// How often the live data screen asks for this parameter.
  final PidTier tier;

  /// Plain-English meaning of an enumerated parameter (fuel system status,
  /// OBD standard, fuel type). Null for measurements.
  final String Function(List<int> d)? describe;

  /// True for enumerated parameters whose value is a code, not a quantity.
  bool get isText => describe != null;

  String get command =>
      '01${pid.toRadixString(16).padLeft(2, '0').toUpperCase()}';
  String get hexId => pid.toRadixString(16).padLeft(2, '0').toUpperCase();

  /// The plain-English meaning of a decoded code ([decode]'s result), or
  /// null when this parameter is a measurement.
  String? describeValue(double value) {
    final d = describe;
    if (d == null) return null;
    final bytes = List<int>.filled(dataBytes, 0);
    bytes[0] = value.round().clamp(0, 255);
    return d(bytes);
  }

  /// [value] as it should be shown: the meaning of an enumerated code, or
  /// the number to [decimals] places followed by [unit].
  String formatValue(double value, {bool withUnit = true}) {
    final text = describeValue(value);
    if (text != null) return text;
    var n = value.toStringAsFixed(decimals);
    // Rounding a small negative number must not show "-0".
    if (RegExp(r'^-0(\.0+)?$').hasMatch(n)) n = n.substring(1);
    if (!withUnit || unit.isEmpty) return n;
    return unit == '°' ? '$n°' : '$n $unit';
  }
}

// Shared SAE J1979 formulas. `d` is the data after `41 <pid>`.
double _byte(List<int> d) => d[0].toDouble();
double _percent(List<int> d) => d[0] * 100 / 255;
double _trim(List<int> d) => (d[0] - 128) * 100 / 128;
double _word(List<int> d) => (d[0] * 256 + d[1]).toDouble();
double _hundredths(List<int> d) => (d[0] * 256 + d[1]) / 100;
double _temperature16(List<int> d) => (d[0] * 256 + d[1]) / 10 - 40;
double _torque(List<int> d) => d[0] - 125.0;

class Pids {
  const Pids._();

  static const monitorStatus = 0x01;
  static const fuelSystemStatus = 0x03;
  static const engineLoad = 0x04;
  static const coolantTemp = 0x05;
  static const stftB1 = 0x06;
  static const ltftB1 = 0x07;
  static const stftB2 = 0x08;
  static const ltftB2 = 0x09;
  static const fuelPressure = 0x0A;
  static const intakeMap = 0x0B;
  static const rpm = 0x0C;
  static const speed = 0x0D;
  static const timingAdvance = 0x0E;
  static const intakeAirTemp = 0x0F;
  static const maf = 0x10;
  static const throttle = 0x11;
  static const o2B1S1Voltage = 0x14;
  static const o2B1S2Voltage = 0x15;
  static const obdStandard = 0x1C;
  static const runTime = 0x1F;
  static const distanceWithMil = 0x21;
  static const fuelRailPressureRel = 0x22;
  static const fuelRailGaugePressure = 0x23;
  static const commandedEgr = 0x2C;
  static const egrError = 0x2D;
  static const evapPurge = 0x2E;
  static const fuelLevel = 0x2F;
  static const warmupsSinceClear = 0x30;
  static const distanceSinceClear = 0x31;
  static const evapVaporPressure = 0x32;
  static const baroPressure = 0x33;
  static const catalystTempB1S1 = 0x3C;
  static const catalystTempB2S1 = 0x3D;
  static const moduleVoltage = 0x42;
  static const absoluteLoad = 0x43;
  static const commandedLambda = 0x44;
  static const relativeThrottle = 0x45;
  static const ambientTemp = 0x46;
  static const throttleB = 0x47;
  static const pedalD = 0x49;
  static const pedalE = 0x4A;
  static const commandedThrottle = 0x4C;
  static const timeWithMil = 0x4D;
  static const timeSinceClear = 0x4E;
  static const fuelType = 0x51;
  static const ethanolPercent = 0x52;
  static const fuelRailAbsPressure = 0x59;
  static const relativePedal = 0x5A;
  static const hybridBatteryLife = 0x5B;
  static const oilTemp = 0x5C;
  static const injectionTiming = 0x5D;
  static const fuelRate = 0x5E;
  static const demandTorque = 0x61;
  static const actualTorque = 0x62;
  static const referenceTorque = 0x63;
  static const odometer = 0xA6;

  static final Map<int, PidDefinition> all = {
    engineLoad: PidDefinition(
      pid: engineLoad,
      key: 'engine_load',
      name: 'Calculated engine load',
      shortName: 'Engine load',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: (d) => d[0] * 100 / 255,
      tier: PidTier.realtime,
    ),
    coolantTemp: PidDefinition(
      pid: coolantTemp,
      key: 'coolant_temp',
      name: 'Engine coolant temperature',
      shortName: 'Coolant',
      unit: '°C',
      dataBytes: 1,
      min: -40,
      max: 130,
      decimals: 0,
      decode: (d) => d[0] - 40.0,
      tier: PidTier.realtime,
    ),
    intakeMap: PidDefinition(
      pid: intakeMap,
      key: 'intake_map',
      name: 'Intake manifold absolute pressure',
      shortName: 'MAP',
      unit: 'kPa',
      dataBytes: 1,
      min: 0,
      max: 255,
      decimals: 0,
      decode: (d) => d[0].toDouble(),
      tier: PidTier.realtime,
    ),
    rpm: PidDefinition(
      pid: rpm,
      key: 'rpm',
      name: 'Engine speed',
      shortName: 'RPM',
      unit: 'rpm',
      dataBytes: 2,
      min: 0,
      max: 8000,
      decimals: 0,
      decode: (d) => (d[0] * 256 + d[1]) / 4,
      tier: PidTier.realtime,
    ),
    speed: PidDefinition(
      pid: speed,
      key: 'speed',
      name: 'Vehicle speed',
      shortName: 'Speed',
      unit: 'km/h',
      dataBytes: 1,
      min: 0,
      max: 240,
      decimals: 0,
      decode: (d) => d[0].toDouble(),
      tier: PidTier.realtime,
    ),
    intakeAirTemp: PidDefinition(
      pid: intakeAirTemp,
      key: 'intake_air_temp',
      name: 'Intake air temperature',
      shortName: 'Intake air',
      unit: '°C',
      dataBytes: 1,
      min: -40,
      max: 100,
      decimals: 0,
      decode: (d) => d[0] - 40.0,
      tier: PidTier.normal,
    ),
    maf: PidDefinition(
      pid: maf,
      key: 'maf',
      name: 'Mass air flow rate',
      shortName: 'MAF',
      unit: 'g/s',
      dataBytes: 2,
      min: 0,
      max: 655.35,
      decimals: 1,
      decode: (d) => (d[0] * 256 + d[1]) / 100,
      tier: PidTier.realtime,
    ),
    throttle: PidDefinition(
      pid: throttle,
      key: 'throttle',
      name: 'Throttle position',
      shortName: 'Throttle',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: (d) => d[0] * 100 / 255,
      tier: PidTier.realtime,
    ),
    runTime: PidDefinition(
      pid: runTime,
      key: 'run_time',
      name: 'Run time since engine start',
      shortName: 'Run time',
      unit: 's',
      dataBytes: 2,
      min: 0,
      max: 65535,
      decimals: 0,
      decode: (d) => (d[0] * 256 + d[1]).toDouble(),
      tier: PidTier.normal,
    ),
    fuelLevel: PidDefinition(
      pid: fuelLevel,
      key: 'fuel_level',
      name: 'Fuel tank level',
      shortName: 'Fuel',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: (d) => d[0] * 100 / 255,
      tier: PidTier.slow,
    ),
    moduleVoltage: PidDefinition(
      pid: moduleVoltage,
      key: 'module_voltage',
      name: 'Control module voltage',
      shortName: 'Voltage',
      unit: 'V',
      dataBytes: 2,
      min: 0,
      max: 18,
      decimals: 1,
      decode: (d) => (d[0] * 256 + d[1]) / 1000,
      tier: PidTier.realtime,
    ),
    ambientTemp: PidDefinition(
      pid: ambientTemp,
      key: 'ambient_temp',
      name: 'Ambient air temperature',
      shortName: 'Ambient',
      unit: '°C',
      dataBytes: 1,
      min: -40,
      max: 60,
      decimals: 0,
      decode: (d) => d[0] - 40.0,
      tier: PidTier.slow,
    ),
    oilTemp: PidDefinition(
      pid: oilTemp,
      key: 'oil_temp',
      name: 'Engine oil temperature',
      shortName: 'Oil temp',
      unit: '°C',
      dataBytes: 1,
      min: -40,
      max: 160,
      decimals: 0,
      decode: (d) => d[0] - 40.0,
      tier: PidTier.normal,
    ),

    // ------------------------------------------------- fuel and mixture --
    fuelSystemStatus: PidDefinition(
      pid: fuelSystemStatus,
      key: 'fuel_system_status',
      name: 'Fuel system status',
      shortName: 'Fuel system',
      unit: '',
      dataBytes: 2,
      min: 0,
      max: 255,
      decimals: 0,
      // Byte A is fuel system 1; byte B (a second system) is not shown.
      decode: _byte,
      describe: (d) => fuelSystemText(d[0]),
      // Switches to open loop for a few seconds when accelerating hard or
      // coasting, so it is read as often as the trims it explains.
      tier: PidTier.normal,
    ),
    stftB1: PidDefinition(
      pid: stftB1,
      key: 'stft_b1',
      name: 'Short-term fuel trim, bank 1',
      shortName: 'Short trim B1',
      unit: '%',
      dataBytes: 1,
      min: -100,
      max: 99.21875,
      decimals: 1,
      decode: _trim,
      tier: PidTier.normal,
    ),
    ltftB1: PidDefinition(
      pid: ltftB1,
      key: 'ltft_b1',
      name: 'Long-term fuel trim, bank 1',
      shortName: 'Long trim B1',
      unit: '%',
      dataBytes: 1,
      min: -100,
      max: 99.21875,
      decimals: 1,
      decode: _trim,
      tier: PidTier.normal,
    ),
    stftB2: PidDefinition(
      pid: stftB2,
      key: 'stft_b2',
      name: 'Short-term fuel trim, bank 2',
      shortName: 'Short trim B2',
      unit: '%',
      dataBytes: 1,
      min: -100,
      max: 99.21875,
      decimals: 1,
      decode: _trim,
      tier: PidTier.normal,
    ),
    ltftB2: PidDefinition(
      pid: ltftB2,
      key: 'ltft_b2',
      name: 'Long-term fuel trim, bank 2',
      shortName: 'Long trim B2',
      unit: '%',
      dataBytes: 1,
      min: -100,
      max: 99.21875,
      decimals: 1,
      decode: _trim,
      tier: PidTier.normal,
    ),
    fuelPressure: PidDefinition(
      pid: fuelPressure,
      key: 'fuel_pressure',
      name: 'Fuel pressure (gauge)',
      shortName: 'Fuel pressure',
      unit: 'kPa',
      dataBytes: 1,
      min: 0,
      max: 765,
      decimals: 0,
      decode: (d) => d[0] * 3.0,
      tier: PidTier.normal,
    ),
    fuelRailPressureRel: PidDefinition(
      pid: fuelRailPressureRel,
      key: 'fuel_rail_pressure_rel',
      name: 'Fuel rail pressure (relative to manifold vacuum)',
      shortName: 'Rail pressure',
      unit: 'kPa',
      dataBytes: 2,
      min: 0,
      max: 5177.265,
      decimals: 0,
      decode: (d) => (d[0] * 256 + d[1]) * 0.079,
      tier: PidTier.normal,
    ),
    fuelRailGaugePressure: PidDefinition(
      pid: fuelRailGaugePressure,
      key: 'fuel_rail_gauge_pressure',
      name: 'Fuel rail gauge pressure (diesel / direct injection)',
      shortName: 'Rail pressure',
      unit: 'MPa',
      dataBytes: 2,
      min: 0,
      max: 655.35,
      decimals: 1,
      // SAE J1979: 10 kPa per bit, shown in MPa.
      decode: _hundredths,
      tier: PidTier.normal,
    ),
    fuelRailAbsPressure: PidDefinition(
      pid: fuelRailAbsPressure,
      key: 'fuel_rail_abs_pressure',
      name: 'Fuel rail absolute pressure',
      shortName: 'Rail pressure (abs)',
      unit: 'MPa',
      dataBytes: 2,
      min: 0,
      max: 655.35,
      decimals: 1,
      decode: _hundredths,
      tier: PidTier.normal,
    ),
    commandedLambda: PidDefinition(
      pid: commandedLambda,
      key: 'commanded_lambda',
      name: 'Commanded air–fuel equivalence ratio',
      shortName: 'Lambda',
      unit: 'λ',
      dataBytes: 2,
      min: 0,
      max: 2,
      decimals: 2,
      decode: (d) => (d[0] * 256 + d[1]) * 2 / 65536,
      tier: PidTier.normal,
    ),
    injectionTiming: PidDefinition(
      pid: injectionTiming,
      key: 'injection_timing',
      name: 'Fuel injection timing',
      shortName: 'Injection timing',
      unit: '°',
      dataBytes: 2,
      min: -210,
      max: 301.99,
      decimals: 1,
      decode: (d) => (d[0] * 256 + d[1]) / 128 - 210,
      tier: PidTier.normal,
    ),
    fuelRate: PidDefinition(
      pid: fuelRate,
      key: 'fuel_rate',
      name: 'Engine fuel rate',
      shortName: 'Fuel rate',
      unit: 'L/h',
      dataBytes: 2,
      min: 0,
      max: 3276.75,
      decimals: 1,
      decode: (d) => (d[0] * 256 + d[1]) / 20,
      tier: PidTier.realtime,
    ),
    ethanolPercent: PidDefinition(
      pid: ethanolPercent,
      key: 'ethanol_percent',
      name: 'Ethanol fuel content',
      shortName: 'Ethanol',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: _percent,
      tier: PidTier.slow,
    ),

    // ------------------------------------------- air, throttle and torque --
    timingAdvance: PidDefinition(
      pid: timingAdvance,
      key: 'timing_advance',
      name: 'Ignition timing advance',
      shortName: 'Timing',
      unit: '°',
      dataBytes: 1,
      min: -64,
      max: 63.5,
      decimals: 1,
      decode: (d) => d[0] / 2 - 64,
      tier: PidTier.normal,
    ),
    baroPressure: PidDefinition(
      pid: baroPressure,
      key: 'baro_pressure',
      name: 'Barometric pressure',
      shortName: 'Barometric',
      unit: 'kPa',
      dataBytes: 1,
      min: 0,
      max: 255,
      decimals: 0,
      decode: _byte,
      tier: PidTier.slow,
    ),
    absoluteLoad: PidDefinition(
      pid: absoluteLoad,
      key: 'absolute_load',
      name: 'Absolute load value',
      shortName: 'Absolute load',
      unit: '%',
      dataBytes: 2,
      min: 0,
      max: 25700,
      decimals: 0,
      decode: (d) => (d[0] * 256 + d[1]) * 100 / 255,
      tier: PidTier.normal,
    ),
    relativeThrottle: PidDefinition(
      pid: relativeThrottle,
      key: 'relative_throttle',
      name: 'Relative throttle position',
      shortName: 'Relative throttle',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: _percent,
      tier: PidTier.normal,
    ),
    throttleB: PidDefinition(
      pid: throttleB,
      key: 'throttle_b',
      name: 'Absolute throttle position B',
      shortName: 'Throttle B',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: _percent,
      tier: PidTier.normal,
    ),
    commandedThrottle: PidDefinition(
      pid: commandedThrottle,
      key: 'commanded_throttle',
      name: 'Commanded throttle actuator',
      shortName: 'Throttle target',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: _percent,
      tier: PidTier.normal,
    ),
    pedalD: PidDefinition(
      pid: pedalD,
      key: 'pedal_d',
      name: 'Accelerator pedal position D',
      shortName: 'Pedal D',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: _percent,
      tier: PidTier.normal,
    ),
    pedalE: PidDefinition(
      pid: pedalE,
      key: 'pedal_e',
      name: 'Accelerator pedal position E',
      shortName: 'Pedal E',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: _percent,
      tier: PidTier.normal,
    ),
    relativePedal: PidDefinition(
      pid: relativePedal,
      key: 'relative_pedal',
      name: 'Relative accelerator pedal position',
      shortName: 'Pedal',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: _percent,
      tier: PidTier.normal,
    ),
    demandTorque: PidDefinition(
      pid: demandTorque,
      key: 'demand_torque',
      name: 'Driver\'s demand engine torque',
      shortName: 'Demand torque',
      unit: '%',
      dataBytes: 1,
      min: -125,
      max: 130,
      decimals: 0,
      decode: _torque,
      tier: PidTier.normal,
    ),
    actualTorque: PidDefinition(
      pid: actualTorque,
      key: 'actual_torque',
      name: 'Actual engine torque',
      shortName: 'Actual torque',
      unit: '%',
      dataBytes: 1,
      min: -125,
      max: 130,
      decimals: 0,
      decode: _torque,
      tier: PidTier.normal,
    ),
    referenceTorque: PidDefinition(
      pid: referenceTorque,
      key: 'reference_torque',
      name: 'Engine reference torque',
      shortName: 'Reference torque',
      unit: 'Nm',
      dataBytes: 2,
      min: 0,
      max: 65535,
      decimals: 0,
      decode: _word,
      tier: PidTier.once,
    ),

    // ------------------------------------------------------- emissions --
    o2B1S1Voltage: PidDefinition(
      pid: o2B1S1Voltage,
      key: 'o2_b1s1_voltage',
      name: 'Oxygen sensor 1 voltage, bank 1',
      shortName: 'O2 sensor 1',
      unit: 'V',
      dataBytes: 2,
      min: 0,
      max: 1.275,
      decimals: 2,
      // Byte B is this sensor's fuel trim, which is not shown.
      decode: (d) => d[0] / 200,
      tier: PidTier.normal,
    ),
    o2B1S2Voltage: PidDefinition(
      pid: o2B1S2Voltage,
      key: 'o2_b1s2_voltage',
      name: 'Oxygen sensor 2 voltage, bank 1',
      shortName: 'O2 sensor 2',
      unit: 'V',
      dataBytes: 2,
      min: 0,
      max: 1.275,
      decimals: 2,
      decode: (d) => d[0] / 200,
      tier: PidTier.normal,
    ),
    catalystTempB1S1: PidDefinition(
      pid: catalystTempB1S1,
      key: 'catalyst_temp_b1s1',
      name: 'Catalyst temperature, bank 1',
      shortName: 'Catalyst B1',
      unit: '°C',
      dataBytes: 2,
      min: -40,
      max: 6513.5,
      decimals: 0,
      decode: _temperature16,
      tier: PidTier.normal,
    ),
    catalystTempB2S1: PidDefinition(
      pid: catalystTempB2S1,
      key: 'catalyst_temp_b2s1',
      name: 'Catalyst temperature, bank 2',
      shortName: 'Catalyst B2',
      unit: '°C',
      dataBytes: 2,
      min: -40,
      max: 6513.5,
      decimals: 0,
      decode: _temperature16,
      tier: PidTier.normal,
    ),
    commandedEgr: PidDefinition(
      pid: commandedEgr,
      key: 'commanded_egr',
      name: 'Commanded EGR',
      shortName: 'EGR commanded',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: _percent,
      tier: PidTier.normal,
    ),
    egrError: PidDefinition(
      pid: egrError,
      key: 'egr_error',
      name: 'EGR error',
      shortName: 'EGR error',
      unit: '%',
      dataBytes: 1,
      min: -100,
      max: 99.21875,
      decimals: 0,
      decode: _trim,
      tier: PidTier.normal,
    ),
    evapPurge: PidDefinition(
      pid: evapPurge,
      key: 'evap_purge',
      name: 'Commanded evaporative purge',
      shortName: 'Evap purge',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: _percent,
      tier: PidTier.normal,
    ),
    evapVaporPressure: PidDefinition(
      pid: evapVaporPressure,
      key: 'evap_vapor_pressure',
      name: 'Evap system vapour pressure',
      shortName: 'Evap pressure',
      unit: 'Pa',
      dataBytes: 2,
      min: -8192,
      max: 8191.75,
      decimals: 0,
      // Two's complement: the vapour space can be under slight vacuum.
      decode: (d) {
        final raw = d[0] * 256 + d[1];
        return (raw >= 0x8000 ? raw - 0x10000 : raw) / 4;
      },
      tier: PidTier.slow,
    ),

    // ---------------------------------------------- distance and history --
    odometer: PidDefinition(
      pid: odometer,
      key: 'odometer',
      name: 'Odometer',
      shortName: 'Odometer',
      unit: 'km',
      dataBytes: 4,
      min: 0,
      max: 429496729.5,
      decimals: 1,
      decode: (d) => (d[0] * 16777216 + d[1] * 65536 + d[2] * 256 + d[3]) / 10,
      tier: PidTier.slow,
    ),
    distanceSinceClear: PidDefinition(
      pid: distanceSinceClear,
      key: 'distance_since_clear',
      name: 'Distance since codes were cleared',
      shortName: 'Distance since clear',
      unit: 'km',
      dataBytes: 2,
      min: 0,
      max: 65535,
      decimals: 0,
      decode: _word,
      tier: PidTier.slow,
    ),
    timeSinceClear: PidDefinition(
      pid: timeSinceClear,
      key: 'time_since_clear',
      name: 'Time since codes were cleared',
      shortName: 'Time since clear',
      unit: 'min',
      dataBytes: 2,
      min: 0,
      max: 65535,
      decimals: 0,
      decode: _word,
      tier: PidTier.slow,
    ),
    warmupsSinceClear: PidDefinition(
      pid: warmupsSinceClear,
      key: 'warmups_since_clear',
      name: 'Warm-ups since codes were cleared',
      shortName: 'Warm-ups since clear',
      unit: '',
      dataBytes: 1,
      min: 0,
      max: 255,
      decimals: 0,
      decode: _byte,
      tier: PidTier.slow,
    ),
    distanceWithMil: PidDefinition(
      pid: distanceWithMil,
      key: 'distance_with_mil',
      name: 'Distance driven with the check-engine light on',
      shortName: 'Distance, light on',
      unit: 'km',
      dataBytes: 2,
      min: 0,
      max: 65535,
      decimals: 0,
      decode: _word,
      tier: PidTier.slow,
    ),
    timeWithMil: PidDefinition(
      pid: timeWithMil,
      key: 'time_with_mil',
      name: 'Time run with the check-engine light on',
      shortName: 'Time, light on',
      unit: 'min',
      dataBytes: 2,
      min: 0,
      max: 65535,
      decimals: 0,
      decode: _word,
      tier: PidTier.slow,
    ),

    // ------------------------------------------------- about the vehicle --
    fuelType: PidDefinition(
      pid: fuelType,
      key: 'fuel_type',
      name: 'Fuel type',
      shortName: 'Fuel type',
      unit: '',
      dataBytes: 1,
      min: 0,
      max: 255,
      decimals: 0,
      decode: _byte,
      describe: (d) => fuelTypeText(d[0]),
      tier: PidTier.once,
    ),
    obdStandard: PidDefinition(
      pid: obdStandard,
      key: 'obd_standard',
      name: 'OBD standard',
      shortName: 'OBD standard',
      unit: '',
      dataBytes: 1,
      min: 0,
      max: 255,
      decimals: 0,
      decode: _byte,
      describe: (d) => obdStandardText(d[0]),
      tier: PidTier.once,
    ),
    hybridBatteryLife: PidDefinition(
      pid: hybridBatteryLife,
      key: 'hybrid_battery_life',
      name: 'Hybrid battery pack remaining life',
      shortName: 'Hybrid battery',
      unit: '%',
      dataBytes: 1,
      min: 0,
      max: 100,
      decimals: 0,
      decode: _percent,
      tier: PidTier.slow,
    ),
  };

  static final Map<String, PidDefinition> _byKey = {
    for (final d in all.values) d.key: d,
  };

  /// The definition whose [PidDefinition.key] is [key], if the app decodes it.
  static PidDefinition? byKey(String key) => _byKey[key];

  /// The PID number for [key], e.g. `0x0C` for `rpm`.
  static int? pidForKey(String key) => _byKey[key]?.pid;

  /// Parameters shown as gauges/tiles on the dashboard, in display order.
  static const dashboard = [
    rpm,
    speed,
    coolantTemp,
    moduleVoltage,
    engineLoad,
    throttle,
  ];

  /// Optional extra parameters shown in "More readings" when supported.
  static const extras = [
    intakeAirTemp,
    intakeMap,
    maf,
    fuelLevel,
    ambientTemp,
    oilTemp,
    runTime,
  ];

  /// Every mode 01 parameter the app decodes (all of [all]; monitor status
  /// has its own reader), in display order: the dashboard, the original
  /// extras, then fuel, air and torque, emissions, distances and history,
  /// and facts about the vehicle.
  static List<int> get allLive => _allLive;

  static const List<int> _allLive = [
    ...dashboard,
    ...extras,
    // Fuel and mixture
    fuelRate,
    fuelSystemStatus,
    stftB1,
    ltftB1,
    stftB2,
    ltftB2,
    commandedLambda,
    fuelPressure,
    fuelRailPressureRel,
    fuelRailGaugePressure,
    fuelRailAbsPressure,
    injectionTiming,
    ethanolPercent,
    // Air, throttle and torque
    baroPressure,
    timingAdvance,
    absoluteLoad,
    relativeThrottle,
    throttleB,
    commandedThrottle,
    relativePedal,
    pedalD,
    pedalE,
    demandTorque,
    actualTorque,
    // Emissions
    o2B1S1Voltage,
    o2B1S2Voltage,
    catalystTempB1S1,
    catalystTempB2S1,
    commandedEgr,
    egrError,
    evapPurge,
    evapVaporPressure,
    // Distance and history
    odometer,
    distanceSinceClear,
    timeSinceClear,
    warmupsSinceClear,
    distanceWithMil,
    timeWithMil,
    // About the vehicle
    fuelType,
    obdStandard,
    referenceTorque,
    hybridBatteryLife,
  ];

  /// Two-digit hex form of [pid], e.g. `0C`.
  static String hex(int pid) =>
      pid.toRadixString(16).padLeft(2, '0').toUpperCase();

  /// Fuel system status (PID 03, byte A) in plain English.
  static String fuelSystemText(int code) => switch (code) {
    0 => 'Engine off',
    1 => 'Open loop – engine still warming up',
    2 => 'Closed loop (using oxygen sensor)',
    4 => 'Open loop – heavy load or coasting',
    8 => 'Open loop – system fault',
    16 => 'Closed loop – oxygen sensor feedback fault',
    _ => 'Other (code $code)',
  };

  /// OBD standard the vehicle was built to (PID 1C).
  static String obdStandardText(int code) =>
      _obdStandards[code] ?? 'Other (code $code)';

  /// Fuel the vehicle is designed to use (PID 51).
  static String fuelTypeText(int code) =>
      _fuelTypes[code] ?? 'Other (code $code)';

  static const Map<int, String> _obdStandards = {
    1: 'OBD-II (California ARB)',
    2: 'OBD (US EPA)',
    3: 'OBD and OBD-II',
    4: 'OBD-I',
    5: 'Not OBD compliant',
    6: 'EOBD (Europe)',
    7: 'EOBD and OBD-II',
    8: 'EOBD and OBD',
    9: 'EOBD, OBD and OBD-II',
    10: 'JOBD (Japan)',
    11: 'JOBD and OBD-II',
    12: 'JOBD and EOBD',
    13: 'JOBD, EOBD and OBD-II',
    14: 'OBD, EOBD and KOBD',
    15: 'OBD, OBD-II, EOBD and KOBD',
    17: 'EMD',
    18: 'EMD+',
    19: 'HD OBD-C',
    20: 'HD OBD',
    21: 'WWH OBD',
    23: 'HD EOBD-I',
    24: 'HD EOBD-I N',
    25: 'HD EOBD-II',
    26: 'HD EOBD-II N',
    27: 'HD ZEV',
    28: 'OBDBr-1',
    29: 'OBDBr-2',
    30: 'KOBD (Korea)',
    31: 'IOBD I (India)',
    32: 'IOBD II (India)',
    33: 'HD EOBD-IV',
    34: 'OBD, OBD-II and HD OBD',
    35: 'OBDBr-3',
  };

  static const Map<int, String> _fuelTypes = {
    0: 'Not available',
    1: 'Petrol',
    2: 'Methanol',
    3: 'Ethanol',
    4: 'Diesel',
    5: 'LPG',
    6: 'CNG',
    7: 'Propane',
    8: 'Electric',
    9: 'Bi-fuel petrol',
    10: 'Bi-fuel methanol',
    11: 'Bi-fuel ethanol',
    12: 'Bi-fuel LPG',
    13: 'Bi-fuel CNG',
    14: 'Bi-fuel propane',
    15: 'Bi-fuel electricity',
    16: 'Bi-fuel electric and combustion',
    17: 'Hybrid petrol',
    18: 'Hybrid ethanol',
    19: 'Hybrid diesel',
    20: 'Hybrid electric',
    21: 'Hybrid electric and combustion',
    22: 'Hybrid regenerative',
    23: 'Bi-fuel diesel',
  };
}

/// Whether the vehicle reports a parameter.
enum SupportState {
  supported,
  unsupported,

  /// Its supported-PID range was never read, so nothing can be said.
  unknown,
}

/// Mode 01 supported-PID bitmaps (PIDs 00, 20, 40, ...).
@immutable
class SupportedPids {
  const SupportedPids(this.pids, {this.queriedRanges = const {}});

  static const SupportedPids none = SupportedPids({});

  /// Range bases whose bitmap the app reads, in chain order. The last
  /// decoded parameter is the odometer (A6).
  static const List<int> rangeBases = [0x00, 0x20, 0x40, 0x60, 0x80, 0xA0];

  final Set<int> pids;

  /// Range bases (0x00, 0x20, 0x40, ...) that were actually queried.
  final Set<int> queriedRanges;

  bool supports(int pid) => pids.contains(pid);

  /// Whether we know the answer for [pid] (its range was queried).
  bool knows(int pid) => queriedRanges.contains(rangeOf(pid));

  SupportState stateOf(int pid) => supports(pid)
      ? SupportState.supported
      : knows(pid)
      ? SupportState.unsupported
      : SupportState.unknown;

  /// The bitmap that advertises [pid]: 0x01–0x20 → 0x00, 0x21–0x40 → 0x20 …
  static int rangeOf(int pid) => pid <= 0 ? 0 : ((pid - 1) ~/ 0x20) * 0x20;

  /// Decodes the 4 data bytes following `41 <base>`.
  /// Bit 7 of byte A = PID base+1 ... bit 0 of byte D = PID base+0x20.
  static Set<int> decodeBitmap(int base, List<int> bytes) {
    final out = <int>{};
    for (var i = 0; i < 4 && i < bytes.length; i++) {
      for (var bit = 0; bit < 8; bit++) {
        if ((bytes[i] & (0x80 >> bit)) != 0) out.add(base + i * 8 + bit + 1);
      }
    }
    return out;
  }

  SupportedPids merge(int base, Set<int> more) => SupportedPids(
    {...pids, ...more},
    queriedRanges: {...queriedRanges, base},
  );
}

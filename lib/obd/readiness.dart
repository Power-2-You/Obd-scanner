import 'package:flutter/foundation.dart';

/// Engine type reported in mode 01 PID 01, byte B bit 3. It decides which
/// readiness monitors bytes C and D describe.
enum IgnitionType {
  spark('Spark ignition (petrol, LPG)'),
  compression('Compression ignition (diesel)');

  const IgnitionType(this.label);
  final String label;
}

/// The on-board self-tests ("readiness monitors") a vehicle runs to check its
/// emission systems. A monitor that has not finished since the codes were
/// last cleared (or the battery was disconnected) is "not ready", which is
/// why a car can fail a roadworthy emissions check with no codes stored.
enum ReadinessMonitor {
  misfire('misfire', 'Misfire'),
  fuelSystem('fuel_system', 'Fuel system'),
  components('components', 'Comprehensive components'),
  catalyst('catalyst', 'Catalytic converter'),
  heatedCatalyst('heated_catalyst', 'Heated catalyst'),
  evapSystem('evap_system', 'Evaporative system'),
  secondaryAir('secondary_air', 'Secondary air system'),

  /// Byte C/D bit 4 for spark ignition. Older SAE J1979 material lists this
  /// bit as A/C refrigerant monitoring (hence the key); the current standard
  /// assigns it to the gasoline (petrol) particulate filter monitor, which
  /// is what vehicles setting it today mean.
  acRefrigerant('ac_refrigerant', 'Petrol particulate filter'),
  o2Sensor('o2_sensor', 'Oxygen sensors'),
  o2SensorHeater('o2_sensor_heater', 'Oxygen sensor heaters'),
  egrVvt('egr_vvt', 'EGR and variable valve timing'),
  nmhcCatalyst('nmhc_catalyst', 'NMHC catalyst'),
  noxScr('nox_scr', 'NOx after-treatment'),
  boostPressure('boost_pressure', 'Boost pressure'),
  exhaustGasSensor('exhaust_gas_sensor', 'Exhaust gas sensors'),
  pmFilter('pm_filter', 'Diesel particulate filter');

  const ReadinessMonitor(this.key, this.label);

  /// Stable identifier, e.g. `evap_system`; the metric catalogue's
  /// explanations are keyed by it.
  final String key;

  /// Short name, e.g. "Evaporative system".
  final String label;

  /// Tests every engine reports in byte B, in bit order.
  static const common = [misfire, fuelSystem, components];

  /// Spark-ignition tests for bits 0–7 of bytes C/D.
  static const spark = [
    catalyst,
    heatedCatalyst,
    evapSystem,
    secondaryAir,
    acRefrigerant,
    o2Sensor,
    o2SensorHeater,
    egrVvt,
  ];

  /// Compression-ignition tests for bits 0–7 of bytes C/D (null = reserved).
  static const compression = [
    nmhcCatalyst,
    noxScr,
    null,
    boostPressure,
    null,
    exhaustGasSensor,
    pmFilter,
    egrVvt,
  ];

  /// Every test defined for [ignition], in report order.
  static List<ReadinessMonitor> forIgnition(IgnitionType ignition) => [
    ...common,
    ...switch (ignition) {
      IgnitionType.spark => spark,
      IgnitionType.compression => compression.whereType<ReadinessMonitor>(),
    },
  ];

  static ReadinessMonitor? byKey(String key) {
    for (final m in values) {
      if (m.key == key) return m;
    }
    return null;
  }
}

/// One readiness monitor as the vehicle reported it.
@immutable
class MonitorState {
  const MonitorState({
    required this.monitor,
    required this.available,
    required this.complete,
  });

  final ReadinessMonitor monitor;

  /// The vehicle has this test. False means it is not fitted, which is
  /// different from "not ready".
  final bool available;

  /// The test has run to completion since the codes were last cleared.
  /// Always false when the test is not [available].
  final bool complete;

  /// Fitted but not finished yet.
  bool get notReady => available && !complete;

  @override
  bool operator ==(Object other) =>
      other is MonitorState &&
      other.monitor == monitor &&
      other.available == available &&
      other.complete == complete;

  @override
  int get hashCode => Object.hash(monitor, available, complete);
}

/// Decoded mode 01 PID 01 (monitor status since DTCs cleared).
///
/// Byte A: check-engine light (bit 7) and stored-code count. Byte B: engine
/// type (bit 3), common tests available (bits 0–2) and incomplete (bits 4–6).
/// Bytes C and D: engine-specific tests available and incomplete.
@immutable
class MonitorStatus {
  const MonitorStatus({
    required this.milOn,
    required this.dtcCount,
    this.ignition = IgnitionType.spark,
    this.monitors = const [],
  });

  final bool milOn;
  final int dtcCount;

  /// Only meaningful when [hasReadiness]; spark is assumed otherwise.
  final IgnitionType ignition;

  /// Every test defined for [ignition], fitted or not, in report order.
  /// Empty when the vehicle only sent byte A, so readiness is unknown.
  final List<MonitorState> monitors;

  /// True when bytes B–D were read, so readiness is known.
  bool get hasReadiness => monitors.isNotEmpty;

  /// The tests this vehicle has.
  List<MonitorState> get supportedMonitors =>
      monitors.where((m) => m.available).toList();

  int get readyCount => monitors.where((m) => m.available && m.complete).length;
  int get notReadyCount => monitors.where((m) => m.notReady).length;

  /// Every fitted test has finished. False when nothing is known – unknown
  /// is never reported as ready.
  bool get allReady => monitors.any((m) => m.available) && notReadyCount == 0;

  MonitorState? stateOf(ReadinessMonitor monitor) {
    for (final m in monitors) {
      if (m.monitor == monitor) return m;
    }
    return null;
  }

  /// Decodes the data bytes after `41 01`. With only byte A (older callers
  /// and truncated replies) [monitors] is empty.
  static MonitorStatus decode(List<int> d) {
    final milOn = (d[0] & 0x80) != 0;
    final count = d[0] & 0x7F;
    if (d.length < 4) return MonitorStatus(milOn: milOn, dtcCount: count);
    final b = d[1];
    final ignition = (b & 0x08) != 0
        ? IgnitionType.compression
        : IgnitionType.spark;
    MonitorState state(ReadinessMonitor m, int available, int incomplete) {
      final fitted = available != 0;
      return MonitorState(
        monitor: m,
        available: fitted,
        complete: fitted && incomplete == 0,
      );
    }

    final specific = ignition == IgnitionType.spark
        ? ReadinessMonitor.spark
        : ReadinessMonitor.compression;
    return MonitorStatus(
      milOn: milOn,
      dtcCount: count,
      ignition: ignition,
      monitors: List.unmodifiable([
        for (var bit = 0; bit < 3; bit++)
          state(
            ReadinessMonitor.common[bit],
            b & (1 << bit),
            b & (1 << (bit + 4)),
          ),
        for (var bit = 0; bit < 8; bit++)
          if (specific[bit] case final m?)
            state(m, d[2] & (1 << bit), d[3] & (1 << bit)),
      ]),
    );
  }
}

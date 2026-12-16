import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show IconData;

import '../../obd/derived_metrics.dart';
import '../../obd/elm327_session.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/metric_catalog.dart';
import '../../obd/pids.dart';
import '../../obd/trip_computer.dart';
import '../widgets/category_icons.dart';
import '../widgets/reading_scale.dart' as ds;
import 'reading_feed.dart';

export '../widgets/category_icons.dart';

/// Where a reading comes from.
enum ReadingSource {
  /// Reported by the vehicle (a mode 01 parameter).
  vehicle,

  /// Measured by the scanner itself (the voltage at the port).
  scanner,

  /// Worked out by the app from other current readings.
  calculated,

  /// Added up by the app over this trip.
  trip,
}

/// One reading as the dashboard shows it: the value, or why there is none;
/// its status; and how it was obtained. Compared by what it shows, so a
/// tile only rebuilds when something visible changed.
@immutable
class ReadingView {
  const ReadingView({
    required this.key,
    required this.source,
    required this.label,
    this.unit = '',
    this.decimals = 0,
    this.value,
    this.text,
    this.statusText,
    this.status = ds.MetricStatus.normal,
    this.statusLabel,
    this.estimated = false,
    this.scale,
    this.history,
    this.readAt,
  });

  /// Metric key, e.g. `coolant_temp`.
  final String key;
  final ReadingSource source;

  /// Short label for a tile, e.g. "Coolant".
  final String label;

  /// Display unit and decimals. Durations are shown in s, min or h.
  final String unit;
  final int decimals;

  /// The current value in [unit]; null when there is none (see
  /// [statusText]) or for a reading shown as [text].
  final double? value;

  /// The current meaning of an enumerated reading ("Petrol").
  final String? text;

  /// Why there is no value: "Not supported by vehicle", "Out of date",
  /// "Reading…".
  final String? statusText;
  final ds.MetricStatus status;

  /// Spoken after the value: the status, or "estimated".
  final String? statusLabel;

  /// Rests on assumptions (fuel use estimated from airflow).
  final bool estimated;

  /// Where the value sits, for readings with a meaningful range.
  final ds.ReadingScale? scale;

  /// Recent values for a sparkline. Not compared: [readAt] changes with it.
  final Iterable<double>? history;

  /// When the value was read (or the calculation last sampled).
  final DateTime? readAt;

  bool get calculated =>
      source == ReadingSource.calculated || source == ReadingSource.trip;
  bool get hasValue => value != null || text != null;

  /// The value with its unit ("92 °C", "Petrol"), or the reason there is
  /// none.
  String get display {
    if (text != null) return text!;
    final v = value;
    if (v == null) return statusText ?? 'Not available';
    final n = ds.formatReading(v, decimals);
    if (unit.isEmpty) return n;
    return unit == '°' ? '$n°' : '$n $unit';
  }

  @override
  bool operator ==(Object other) =>
      other is ReadingView &&
      other.key == key &&
      other.source == source &&
      other.label == label &&
      other.unit == unit &&
      other.decimals == decimals &&
      other.value == value &&
      other.text == text &&
      other.statusText == statusText &&
      other.status == status &&
      other.statusLabel == statusLabel &&
      other.estimated == estimated &&
      other.scale == scale &&
      other.readAt == readAt;

  @override
  int get hashCode => Object.hash(
    key,
    source,
    label,
    unit,
    decimals,
    value,
    text,
    statusText,
    status,
    statusLabel,
    estimated,
    scale,
    readAt,
  );
}

/// The readings of one category: those the vehicle reports (shown as tiles)
/// and those it does not (listed quietly).
@immutable
class SectionLayout {
  const SectionLayout({
    required this.category,
    required this.shown,
    required this.notReported,
  });

  final MetricCategory category;
  final List<String> shown;
  final List<String> notReported;

  @override
  bool operator ==(Object other) =>
      other is SectionLayout &&
      other.category == category &&
      listEquals(other.shown, shown) &&
      listEquals(other.notReported, notReported);

  @override
  int get hashCode =>
      Object.hash(category, Object.hashAll(shown), Object.hashAll(notReported));
}

/// Works out what every reading shows right now, from current readings only:
/// nothing stale, guessed or filled in. Created per change by
/// [ReadingFeed.readings], so each value is computed at most once per
/// polling cycle however many widgets ask for it.
class Readings {
  Readings(this.feed);

  final ReadingFeed feed;
  LiveDataController get live => feed.live;
  TripSnapshot get trip => feed.trip.trip;
  bool get connected => live.connection.isReady;

  static const notSupported = 'Not supported by vehicle';

  /// Whether the engine is running, from a current engine-speed reading
  /// (the same test the health score uses); null when unknown.
  late final bool? engineRunning = MetricCatalog.isEngineRunning(
    live.freshValue(Pids.rpm),
  );

  /// Every calculated value right now.
  late final Map<String, DerivedValue> derived = DerivedMetrics.all(
    live.freshValueByKey,
    fuelTypeCode: live.fuelTypeCode,
  );

  /// Each category's readings, in the catalogue's order. A reading that
  /// would only repeat another ([shownKey]) is in neither list.
  late final List<SectionLayout> sections = [
    for (final c in MetricCategory.values)
      SectionLayout(
        category: c,
        shown: [
          for (final m in MetricCatalog.inCategory(c))
            if (!repeats(m.key) && reports(m.key)) m.key,
        ],
        notReported: [
          for (final m in MetricCatalog.inCategory(c))
            if (!repeats(m.key) && !reports(m.key)) m.key,
        ],
      ),
  ];

  /// The reading shown for [key]. Fuel flow is the engine's own fuel rate
  /// whenever the engine reports one – the same number, read from the car
  /// rather than worked out – so that reading stands in for it, instead of
  /// a second tile marked as calculated.
  String shownKey(String key) =>
      key == 'fuel_flow' && reportsPid(Pids.fuelRate) ? 'fuel_rate' : key;

  /// Whether [key] would only repeat another reading; see [shownKey].
  bool repeats(String key) => shownKey(key) != key;

  final Map<String, ReadingView> _views = {};

  static ReadingSource sourceOf(String key) {
    if (key == LiveDataController.adapterVoltageKey) {
      return ReadingSource.scanner;
    }
    if (DerivedMetrics.keys.contains(key)) return ReadingSource.calculated;
    if (MetricCatalog.forKey(key)?.category == MetricCategory.trip) {
      return ReadingSource.trip;
    }
    return ReadingSource.vehicle;
  }

  /// Whether the vehicle reports [key] – or, for a calculated reading,
  /// everything it needs. Readings it does not report are listed quietly
  /// rather than shown as tiles.
  bool reports(String key) {
    switch (sourceOf(key)) {
      case ReadingSource.trip:
        return true;
      case ReadingSource.scanner:
        return !_scannerSilentOnVoltage;
      case ReadingSource.calculated:
        return switch (key) {
          'boost_pressure' =>
            reportsPid(Pids.intakeMap) && reportsPid(Pids.baroPressure),
          'fuel_flow' => _fuelFlowPossible,
          'fuel_economy' => _fuelFlowPossible && reportsPid(Pids.speed),
          'engine_torque' => _torquePossible,
          'engine_power' => _torquePossible && reportsPid(Pids.rpm),
          _ => false,
        };
      case ReadingSource.vehicle:
        final pid = Pids.pidForKey(key);
        return pid != null && reportsPid(pid);
    }
  }

  /// The vehicle advertises [pid] – or it is one of the six dashboard
  /// readings, which are asked for even when the vehicle does not say.
  bool reportsPid(int pid) => switch (live.supportOf(pid)) {
    SupportState.supported => true,
    SupportState.unsupported => false,
    SupportState.unknown => Pids.dashboard.contains(pid),
  };

  /// The scanner has been asked for the port voltage and has never given
  /// one this connection (some scanners don't measure it). A refresh that
  /// fails after a good reading does not count.
  bool get _scannerSilentOnVoltage =>
      live.slowValuesAt != null &&
      live.adapterVoltage == null &&
      feed.seriesOf(LiveDataController.adapterVoltageKey).isEmpty;

  bool get _fuelFlowPossible {
    if (reportsPid(Pids.fuelRate)) return true;
    // Otherwise only petrol engines get an estimate from airflow.
    if (!reportsPid(Pids.maf) || !reportsPid(Pids.fuelType)) return false;
    final type = live.readings[Pids.fuelType]?.value?.round();
    return type == null || DerivedMetrics.petrolFuelTypes.contains(type);
  }

  bool get _torquePossible =>
      reportsPid(Pids.actualTorque) && reportsPid(Pids.referenceTorque);

  /// What the reading [key] shows right now.
  ReadingView view(String key) => _views[key] ??= _view(key);

  ReadingView _view(String key) {
    final info = MetricCatalog.forKey(key);
    final label = info?.shortTitle ?? key;
    switch (sourceOf(key)) {
      case ReadingSource.trip:
        return _tripView(key, label, info);
      case ReadingSource.scanner:
        return _scannerView(key, label);
      case ReadingSource.calculated:
        return _derivedView(derived[key]!, label);
      case ReadingSource.vehicle:
        final pid = Pids.pidForKey(key);
        if (pid == null) {
          return ReadingView(
            key: key,
            source: ReadingSource.vehicle,
            label: label,
            statusText: notSupported,
          );
        }
        return _pidView(pid, label, info);
    }
  }

  ReadingView _pidView(int pid, String label, MetricInfo? info) {
    final def = Pids.all[pid]!;
    final r = live.readings[pid];
    final raw = r != null && r.hasValue && live.isFresh(r) ? r.value : null;
    final why = raw == null ? _whyNot(pid, r) : null;
    if (def.isText) {
      return ReadingView(
        key: def.key,
        source: ReadingSource.vehicle,
        label: label,
        text: raw == null ? null : (r!.text ?? def.describeValue(raw)),
        statusText: why,
        readAt: r?.time,
      );
    }
    final shown = displayOf(def.key, raw, info?.unit ?? def.unit, def.decimals);
    final (status, spoken) = _judge(def.key, raw);
    return ReadingView(
      key: def.key,
      source: ReadingSource.vehicle,
      label: label,
      unit: shown.unit,
      decimals: shown.decimals,
      value: shown.value,
      statusText: why,
      status: status,
      statusLabel: spoken,
      scale: scaleFor(def.key),
      history: raw == null || info == null || !isTrended(info)
          ? null
          : live.history[pid],
      readAt: r?.time,
    );
  }

  /// Why [pid] has no current value.
  String _whyNot(int pid, PidReading? r) {
    if (!connected && r == null) return 'Not connected';
    if (live.supportOf(pid) == SupportState.unsupported) return notSupported;
    if (r == null) return live.polling ? 'Reading…' : 'Paused';
    return switch (r.status) {
      // It had a value that is no longer current.
      ReadingStatus.live => 'Out of date',
      ReadingStatus.noData => 'No answer from vehicle',
      ReadingStatus.error => 'Couldn’t be read',
      ReadingStatus.unsupported => notSupported,
    };
  }

  ReadingView _scannerView(String key, String label) {
    final v = live.freshAdapterVoltage;
    final (status, spoken) = _judge(key, v);
    final points = feed.seriesOf(key);
    return ReadingView(
      key: key,
      source: ReadingSource.scanner,
      label: label,
      unit: 'V',
      decimals: 1,
      value: v,
      statusText: v != null
          ? null
          : !connected
          ? 'Not connected'
          : _scannerSilentOnVoltage
          ? 'Not measured by this scanner'
          : points.isNotEmpty || live.adapterVoltage != null
          ? 'Out of date'
          : (live.polling ? 'Reading…' : 'Paused'),
      status: status,
      statusLabel: spoken,
      scale: scaleFor(key),
      history: v == null ? null : feed.historyOf(key),
      readAt: points.isEmpty ? null : points.last.time,
    );
  }

  ReadingView _derivedView(DerivedValue d, String label) {
    final v = d.value;
    final points = feed.seriesOf(d.key);
    return ReadingView(
      key: d.key,
      source: ReadingSource.calculated,
      label: label,
      unit: d.unit,
      decimals: d.decimals,
      value: v,
      statusText: v == null ? _whyNotDerived(d) : null,
      statusLabel: d.estimated ? 'estimated' : null,
      estimated: d.estimated,
      history: v == null ? null : feed.historyOf(d.key),
      readAt: points.isEmpty ? null : points.last.time,
    );
  }

  /// The readings a calculated value is built from, as this vehicle
  /// reports them.
  List<int> inputsOf(String key) {
    final flow = reportsPid(Pids.fuelRate)
        ? [Pids.fuelRate]
        : [Pids.maf, Pids.fuelType];
    return switch (key) {
      'boost_pressure' => [Pids.intakeMap, Pids.baroPressure],
      'fuel_flow' => flow,
      'fuel_economy' => [...flow, Pids.speed],
      'engine_torque' => [Pids.actualTorque, Pids.referenceTorque],
      'engine_power' => [Pids.actualTorque, Pids.referenceTorque, Pids.rpm],
      _ => const [],
    };
  }

  /// A short reason for a tile. The detail page gives the full one
  /// ([DerivedValue.unavailableReason]).
  String _whyNotDerived(DerivedValue d) {
    if (!connected) return 'Not connected';
    final inputs = inputsOf(d.key).where(reportsPid);
    if (inputs.any((p) => live.readings[p] == null)) {
      return live.polling ? 'Reading…' : 'Paused';
    }
    if (inputs.any(live.isStale)) return 'Out of date';
    switch (d.key) {
      case 'fuel_economy':
        final speed = live.freshValue(Pids.speed);
        if (speed != null && speed < DerivedMetrics.economyMinSpeedKmh) {
          return 'Shown when moving';
        }
      case 'engine_torque' || 'engine_power':
        final actual = live.freshValue(Pids.actualTorque);
        if (actual != null && actual < 0) return 'Engine braking';
    }
    return d.unavailableReason ?? 'Not available right now';
  }

  ReadingView _tripView(String key, String label, MetricInfo? info) {
    final raw = trip.valueByKey(key);
    final shown = displayOf(key, raw, info?.unit ?? '', info?.decimals ?? 0);
    // Fuel totals are estimates when the engine does not report its fuel
    // rate (airflow is used instead). Without a connection that can't be
    // known, so they are only called calculated.
    final estimated =
        (key == 'trip_fuel_used' || key == 'trip_avg_economy') &&
        raw != null &&
        connected &&
        !reportsPid(Pids.fuelRate);
    return ReadingView(
      key: key,
      source: ReadingSource.trip,
      label: label,
      unit: shown.unit,
      decimals: shown.decimals,
      value: shown.value,
      statusText: raw != null
          ? null
          : !trip.hasData
          ? (connected ? 'Waiting for live readings' : 'No trip yet')
          : switch (key) {
              'trip_avg_speed' => 'Shown once you’re moving',
              'trip_fuel_used' => 'Needs fuel-use readings',
              'trip_avg_economy' => 'Shown after 1 km',
              'trip_max_rpm' => 'Needs engine-speed readings',
              _ => 'Needs speed readings',
            },
      estimated: estimated,
      statusLabel: estimated ? 'estimated' : null,
      readAt: trip.lastSampleAt,
    );
  }

  /// Judges a raw value (catalogue units) for the current engine state.
  (ds.MetricStatus, String?) _judge(String key, double? raw) {
    if (raw == null) return (ds.MetricStatus.normal, null);
    return switch (MetricCatalog.statusOf(
      key,
      raw,
      engineRunning: engineRunning,
    )) {
      MetricStatus.unusual => (ds.MetricStatus.caution, 'unusual'),
      MetricStatus.alert => (ds.MetricStatus.alert, 'alert'),
      _ => (ds.MetricStatus.normal, null),
    };
  }

  /// The typical band for [key] in the current engine state.
  ds.TypicalBand? bandFor(String key) {
    final limits = MetricCatalog.forKey(key)
        ?.limitsFor(engineRunning: engineRunning);
    if (limits == null || !limits.hasTypicalBand) return null;
    return ds.TypicalBand(limits.typicalMin!, limits.typicalMax!);
  }

  /// A scale for readings where "where it sits" means more than a trend:
  /// temperatures, voltages, trims, pressures and levels.
  ds.ReadingScale? scaleFor(String key) {
    final range = _tileRanges[key];
    if (range == null) return null;
    return ds.ReadingScale(min: range.$1, max: range.$2, typical: bandFor(key));
  }

  /// [scaleFor], or – on a detail page – any reading with a typical band
  /// on its full range.
  ds.ReadingScale? detailScaleFor(String key) {
    final tile = scaleFor(key);
    if (tile != null) return tile;
    final band = bandFor(key);
    final def = Pids.byKey(key);
    if (band == null || def == null || def.max <= def.min) return null;
    return ds.ReadingScale(min: def.min, max: def.max, typical: band);
  }

  static const Map<String, (double, double)> _tileRanges = {
    'coolant_temp': (0, 130),
    'oil_temp': (0, 160),
    'catalyst_temp_b1s1': (0, 1000),
    'catalyst_temp_b2s1': (0, 1000),
    'stft_b1': (-30, 30),
    'ltft_b1': (-30, 30),
    'stft_b2': (-30, 30),
    'ltft_b2': (-30, 30),
    'fuel_pressure': (0, 700),
    'fuel_rail_pressure_rel': (0, 700),
    'module_voltage': (10, 16),
    'adapter_voltage': (10, 16),
    'fuel_level': (0, 100),
    'hybrid_battery_life': (0, 100),
  };
}

/// Whether a reading moves enough to be worth a trend line or a chart.
/// Counters (odometer, since codes were cleared), fixed facts, words and
/// trip totals are not.
bool isTrended(MetricInfo info) {
  if (info.unit.isEmpty) return false;
  if (const {
    MetricCategory.trip,
    MetricCategory.sinceCleared,
    MetricCategory.vehicle,
  }.contains(info.category)) {
    return false;
  }
  return info.key != 'odometer' && info.key != 'run_time';
}

/// [raw] (in catalogue units) as a tile shows it. Durations become s, min
/// or h; the odometer drops its tenths.
({double? value, String unit, int decimals}) displayOf(
  String key,
  double? raw,
  String unit,
  int decimals,
) {
  if (raw == null) return (value: null, unit: unit, decimals: decimals);
  if (unit == 's' || unit == 'min') {
    final seconds = unit == 's' ? raw : raw * 60;
    // Never finer than the vehicle counts: minutes stay minutes.
    if (unit == 's' && seconds < 60) {
      return (value: seconds.floorToDouble(), unit: 's', decimals: 0);
    }
    final minutes = seconds / 60;
    if (minutes < 120) {
      return (value: minutes.floorToDouble(), unit: 'min', decimals: 0);
    }
    final hours = minutes / 60;
    return hours < 10
        ? (value: (hours * 10).floorToDouble() / 10, unit: 'h', decimals: 1)
        : (value: hours.floorToDouble(), unit: 'h', decimals: 0);
  }
  if (key == 'odometer') {
    return (value: raw.floorToDouble(), unit: unit, decimals: 0);
  }
  return (value: raw, unit: unit, decimals: decimals);
}

/// "1 h 05 min", "12 min 34 s", "45 s".
String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  if (h > 0) return '$h h ${m.toString().padLeft(2, '0')} min';
  if (m > 0) return '$m min ${s.toString().padLeft(2, '0')} s';
  return '$s s';
}

/// The category's name on a filter chip.
String chipLabel(MetricCategory c) => switch (c) {
  MetricCategory.electrical => 'Electrical',
  MetricCategory.sinceCleared => 'Since cleared',
  MetricCategory.vehicle => 'Vehicle',
  MetricCategory.trip => 'Trip',
  _ => c.label,
};

/// The icon for the reading [key]'s category.
IconData iconFor(String key) =>
    categoryIcon(MetricCatalog.forKey(key)?.category ?? MetricCategory.vehicle);

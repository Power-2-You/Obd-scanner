import 'package:flutter/foundation.dart';

import '../vehicle/battery/battery_thresholds.dart';

part 'metric_catalog_entries.dart';

/// Groups of readings, declared in the order a dashboard shows them.
enum MetricCategory {
  driving('Driving', 'Speed and distance, straight from the car.'),
  engine('Engine', 'How fast and how hard the engine is working.'),
  temperatures(
    'Temperatures',
    'Heat in the engine, the air going into it and the exhaust.',
  ),
  fuel('Fuel', 'How much fuel the engine uses and how it mixes it with air.'),
  air(
    'Air & throttle',
    'How the engine breathes: your pedal, the throttle, airflow and boost.',
  ),
  electrical('Battery & electrical', 'Your battery and charging system.'),
  emissions('Emissions', 'The sensors and valves that keep the exhaust clean.'),
  sinceCleared(
    'Since codes were cleared',
    'Counters that show how long ago the fault codes were last cleared.',
  ),
  vehicle(
    'Vehicle details',
    'Fixed facts the engine computer reports about the car.',
  ),
  trip(
    'This trip',
    'Worked out by the app from live readings since you connected.',
  );

  const MetricCategory(this.label, this.blurb);

  /// Sentence-case section heading.
  final String label;

  /// One plain sentence about what the group covers.
  final String blurb;
}

/// How a value compares with the catalogue's guidance for its metric.
enum MetricStatus {
  /// No caution or alert threshold was crossed. Only returned for metrics
  /// that have thresholds, so it never stands in for "not checked".
  typical,

  /// Past a caution threshold: outside what is typical and worth keeping an
  /// eye on. Not a diagnosis.
  unusual,

  /// Past an alert threshold: act on [MetricInfo.whenToWorry].
  alert,

  /// Nothing to judge the value against: an unknown key, a value that is not
  /// a finite number, a metric with no widely accepted limits, or a reading
  /// that only means something while the engine runs when it is known to be
  /// off. Show the number without a verdict – never as "all clear".
  unknown,
}

/// A typical band plus caution and alert thresholds, in display units.
///
/// Thresholds are exclusive: a value has to go past one to count, so a
/// coolant reading of exactly 110°C with [cautionAbove] 110 is typical. When
/// present they are ordered `alertBelow < cautionBelow < cautionAbove <
/// alertAbove`, and the typical band sits inside the caution thresholds.
@immutable
class MetricLimits {
  const MetricLimits({
    this.typicalMin,
    this.typicalMax,
    this.cautionBelow,
    this.cautionAbove,
    this.alertBelow,
    this.alertAbove,
  });

  /// No band and no thresholds.
  static const MetricLimits none = MetricLimits();

  /// Lower edge of the typical band, for drawing it on a gauge. The band is a
  /// guide only; [statusOf] judges by the thresholds.
  final double? typicalMin;

  /// Upper edge of the typical band.
  final double? typicalMax;

  /// Below this the value is [MetricStatus.unusual].
  final double? cautionBelow;

  /// Above this the value is [MetricStatus.unusual].
  final double? cautionAbove;

  /// Below this the value is [MetricStatus.alert].
  final double? alertBelow;

  /// Above this the value is [MetricStatus.alert].
  final double? alertAbove;

  /// Whether both edges of the typical band are known.
  bool get hasTypicalBand => typicalMin != null && typicalMax != null;

  /// Whether there is anything to judge a value against.
  bool get hasThresholds =>
      cautionBelow != null ||
      cautionAbove != null ||
      alertBelow != null ||
      alertAbove != null;

  /// Judges [value] against the thresholds. [MetricStatus.unknown] when
  /// there are none or [value] is not a finite number.
  MetricStatus statusOf(double value) {
    if (!value.isFinite || !hasThresholds) return MetricStatus.unknown;
    if (_below(value, alertBelow) || _above(value, alertAbove)) {
      return MetricStatus.alert;
    }
    if (_below(value, cautionBelow) || _above(value, cautionAbove)) {
      return MetricStatus.unusual;
    }
    return MetricStatus.typical;
  }

  static bool _below(double v, double? limit) => limit != null && v < limit;
  static bool _above(double v, double? limit) => limit != null && v > limit;
}

/// Plain-English knowledge about one reading, keyed by its metric key
/// (the same string keys as `PidDefinition.key`, plus calculated and trip
/// keys such as `fuel_economy` and `trip_distance`).
///
/// The text is general guidance for non-mechanics. It is never a diagnosis:
/// it explains what the number is, what is typical for most cars and what to
/// do if it looks wrong.
@immutable
class MetricInfo {
  const MetricInfo({
    required this.key,
    required this.category,
    required this.title,
    required this.shortTitle,
    required this.unit,
    required this.decimals,
    required this.whatItIs,
    required this.typical,
    required this.whenToWorry,
    this.typicalMin,
    this.typicalMax,
    this.cautionBelow,
    this.cautionAbove,
    this.alertBelow,
    this.alertAbove,
    this.whenRunning,
    this.whenEngineOff,
    this.calculated = false,
    this.howCalculated,
    this.appliesTo,
    this.dependsOnEngineRunning = false,
    this.judgedAsShown = false,
    this.relatedKeys = const [],
  });

  /// Metric key, e.g. `coolant_temp`.
  final String key;
  final MetricCategory category;

  /// Sentence-case name, e.g. "Engine coolant temperature".
  final String title;

  /// Short label for tiles and gauges, e.g. "Coolant".
  final String shortTitle;

  /// Display unit, e.g. "°C" or "L/100 km". Empty for counts and for values
  /// shown as text (fuel type, OBD standard, fuel system status).
  final String unit;

  /// Suggested decimal places. For vehicle readings this matches the
  /// parameter definition; trip durations are in seconds.
  final int decimals;

  /// What the number is, with any jargon explained once.
  final String whatItIs;

  /// What is typical for most cars, hedged.
  final String typical;

  /// What to do if it looks wrong – calm and safety-first.
  final String whenToWorry;

  /// Typical band and thresholds in display units, used when it is not
  /// known whether the engine is running; see [limitsFor].
  final double? typicalMin;
  final double? typicalMax;
  final double? cautionBelow;
  final double? cautionAbove;
  final double? alertBelow;
  final double? alertAbove;

  /// Limits that replace the general ones while the engine is known to be
  /// running, e.g. battery voltage while the alternator is charging.
  final MetricLimits? whenRunning;

  /// Limits that replace the general ones while the engine is known to be
  /// off, e.g. a resting battery.
  final MetricLimits? whenEngineOff;

  /// True when the app works the value out itself (from other readings or
  /// over time) instead of reading it from the vehicle or the scanner. Such
  /// values must be labelled as calculated, with [howCalculated] available.
  final bool calculated;

  /// How the app works out a [calculated] value, in plain English.
  final String? howCalculated;

  /// The kind of vehicle this applies to, e.g. "Petrol engines", "Diesel
  /// engines" or "Hybrids". Null when it applies to any vehicle that reports
  /// it.
  final String? appliesTo;

  /// True when what is typical depends on whether the engine is running:
  /// most such readings are only meaningful while it runs (airflow, fuel
  /// trims), while battery voltages have their own engine-on and engine-off
  /// limits. With the engine known to be off, [statusOf] returns
  /// [MetricStatus.unknown] unless [whenEngineOff] limits exist.
  final bool dependsOnEngineRunning;

  /// True when [statusOf] judges the value as it is shown, to [decimals]
  /// places, so a reading is never flagged against a line it appears to
  /// meet. Battery voltages are judged this way, to 0.1 V – exactly as the
  /// battery test and the health score judge them.
  final bool judgedAsShown;

  /// Keys of readings worth showing alongside this one, most useful first.
  final List<String> relatedKeys;

  /// The general limits: the ones that apply when the engine state is not
  /// known, so only values abnormal either way are flagged.
  MetricLimits get limits => MetricLimits(
    typicalMin: typicalMin,
    typicalMax: typicalMax,
    cautionBelow: cautionBelow,
    cautionAbove: cautionAbove,
    alertBelow: alertBelow,
    alertAbove: alertAbove,
  );

  /// The limits that apply for [engineRunning] (null = not known).
  MetricLimits limitsFor({bool? engineRunning}) => switch (engineRunning) {
    true => whenRunning ?? limits,
    false => whenEngineOff ?? limits,
    null => limits,
  };

  /// Whether [statusOf] can ever return a verdict for this metric.
  bool get hasThresholds =>
      limits.hasThresholds ||
      (whenRunning?.hasThresholds ?? false) ||
      (whenEngineOff?.hasThresholds ?? false);

  /// Judges [value] (in [unit]) for the given engine state; see
  /// [MetricStatus] for what each result means.
  MetricStatus statusOf(double value, {bool? engineRunning}) {
    if (!value.isFinite) return MetricStatus.unknown;
    if (engineRunning == false &&
        dependsOnEngineRunning &&
        whenEngineOff == null) {
      return MetricStatus.unknown;
    }
    return limitsFor(engineRunning: engineRunning)
        .statusOf(judgedAsShown ? _asShown(value) : value);
  }

  /// [value] rounded to [decimals] places the way [roundVolts] rounds, so
  /// the two agree to the last digit.
  double _asShown(double value) {
    var scale = 1.0;
    for (var i = 0; i < decimals; i++) {
      scale *= 10;
    }
    return (value * scale + 1e-6).roundToDouble() / scale;
  }
}

/// Built-in knowledge about every reading the app can show.
class MetricCatalog {
  const MetricCatalog._();

  /// Engine speed above which the engine counts as running. Matches the
  /// health score, so the two never disagree about the engine state.
  static const double runningRpm = 400;

  static final Map<String, MetricInfo> _byKey = {
    for (final m in _metrics) m.key: m,
  };

  static final Map<MetricCategory, List<MetricInfo>> _byCategory = {
    for (final c in MetricCategory.values)
      c: List.unmodifiable(_metrics.where((m) => m.category == c)),
  };

  static final List<MetricInfo> _all = List.unmodifiable([
    for (final c in MetricCategory.values) ..._byCategory[c]!,
  ]);

  /// Knowledge for [key], or null when the app has none (never guessed).
  static MetricInfo? forKey(String key) => _byKey[key];

  /// Every metric, grouped by category in display order.
  static List<MetricInfo> get all => _all;

  /// The metrics in [category], most useful first.
  static List<MetricInfo> inCategory(MetricCategory category) =>
      _byCategory[category]!;

  /// Judges [value] for the metric [key]. Pass [engineRunning] when known
  /// (see [isEngineRunning]); when it is null only values that are abnormal
  /// whether or not the engine runs are flagged.
  static MetricStatus statusOf(
    String key,
    double value, {
    bool? engineRunning,
  }) =>
      forKey(key)?.statusOf(value, engineRunning: engineRunning) ??
      MetricStatus.unknown;

  /// Whether the engine is running, from a current engine-speed reading.
  /// Null when there is no current reading: unknown, not "off".
  static bool? isEngineRunning(double? rpm) =>
      rpm == null || !rpm.isFinite ? null : rpm > runningRpm;
}

/// Plain-English knowledge about one readiness monitor: a self-test the
/// engine computer runs on an emissions-related system.
@immutable
class MonitorInfo {
  const MonitorInfo({
    required this.key,
    required this.name,
    required this.whatItChecks,
    required this.whyNotReady,
    this.appliesTo,
  });

  /// Monitor key, e.g. `evap_system`.
  final String key;

  /// Sentence-case name, e.g. "Evaporative system".
  final String name;

  /// What the self-test looks at.
  final String whatItChecks;

  /// What it needs to finish, and why it may still show as not ready.
  final String whyNotReady;

  /// "Petrol engines" or "Diesel engines"; null for both.
  final String? appliesTo;
}

/// Built-in knowledge about the readiness monitors. The vehicle's answer is
/// decoded by `MonitorStatus` (lib/obd/readiness.dart); look its monitors up
/// here by `ReadinessMonitor.key`.
class MonitorCatalog {
  const MonitorCatalog._();

  /// Shown once above a readiness list.
  static const String aboutReadiness =
      'Your car runs self-tests, called readiness monitors, on its emissions '
      'systems as you drive. "Not ready" means a test hasn’t finished yet – '
      'not that it failed. Every test starts again when fault codes are '
      'cleared or the battery is disconnected, so a few not-ready results '
      'are normal for several days after a battery change or a repair. When '
      'buying a used car, several not-ready tests together with a low '
      'distance since codes were cleared can mean the codes were wiped '
      'recently – fair enough to ask why.';

  static final Map<String, MonitorInfo> _byKey = {
    for (final m in _monitors) m.key: m,
  };

  /// Knowledge for [key], or null when it is not a known monitor.
  static MonitorInfo? forKey(String key) => _byKey[key];

  /// Every monitor, continuous ones first.
  static List<MonitorInfo> get all => _monitors;
}

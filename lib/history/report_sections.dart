import 'package:flutter/foundation.dart';

import '../obd/derived_metrics.dart';
import '../obd/readiness.dart';
import '../obd/trip_computer.dart';
import '../vehicle/health_score.dart';

// Parts of a saved report added in report schema 2. Each is a plain snapshot
// taken when the report was made. Their readers are tolerant: a part that
// cannot be read is dropped and the rest of the report still loads. Nothing
// is ever filled in.

/// The vehicle's readiness monitors (self-tests) when the report was made.
@immutable
class ReadinessSnapshot {
  const ReadinessSnapshot({required this.ignition, required this.monitors});

  final IgnitionType ignition;

  /// Every test defined for [ignition], fitted or not, in report order.
  final List<MonitorState> monitors;

  /// The readiness part of [status]. Null when the vehicle did not send the
  /// readiness bytes: unknown, which is never "all ready".
  static ReadinessSnapshot? of(MonitorStatus? status) {
    if (status == null || !status.hasReadiness) return null;
    return ReadinessSnapshot(
      ignition: status.ignition,
      monitors: List.unmodifiable(status.monitors),
    );
  }

  /// The tests this vehicle has.
  List<MonitorState> get fitted => [
    for (final m in monitors)
      if (m.available) m,
  ];

  int get readyCount => monitors.where((m) => m.available && m.complete).length;
  int get notReadyCount => monitors.where((m) => m.notReady).length;

  /// Every fitted test has finished. False when none is fitted.
  bool get allReady => fitted.isNotEmpty && notReadyCount == 0;

  Map<String, Object?> toJson() => {
    'ignition': ignition.name,
    'monitors': [
      for (final m in monitors)
        {
          'key': m.monitor.key,
          'available': m.available,
          'complete': m.complete,
        },
    ],
  };

  /// Unknown monitor keys are dropped, never guessed. Null when nothing
  /// recognisable is left.
  static ReadinessSnapshot? fromJson(Map<String, dynamic> j) {
    final monitors = <MonitorState>[];
    for (final raw in j['monitors'] as List? ?? const []) {
      if (raw is! Map) continue;
      final monitor = ReadinessMonitor.byKey('${raw['key']}');
      if (monitor == null) continue;
      final available = raw['available'] == true;
      monitors.add(
        MonitorState(
          monitor: monitor,
          available: available,
          complete: available && raw['complete'] == true,
        ),
      );
    }
    if (monitors.isEmpty) return null;
    // Without a saved engine type, the tests themselves say which it is.
    final diesel = monitors.any(
      (m) =>
          ReadinessMonitor.compression.contains(m.monitor) &&
          !ReadinessMonitor.spark.contains(m.monitor),
    );
    return ReadinessSnapshot(
      ignition:
          IgnitionType.values.asNameMap()[j['ignition']] ??
          (diesel ? IgnitionType.compression : IgnitionType.spark),
      monitors: List.unmodifiable(monitors),
    );
  }
}

/// A value the app worked out from the vehicle's readings, with how.
@immutable
class CalculatedSnapshot {
  const CalculatedSnapshot({
    required this.key,
    required this.value,
    required this.unit,
    required this.decimals,
    required this.estimated,
    required this.source,
  });

  /// Metric key, matching `MetricCatalog` (e.g. `fuel_flow`).
  final String key;
  final double value;
  final String unit;
  final int decimals;

  /// Rests on assumptions (fuel use from airflow), so it is an estimate.
  /// Otherwise it is exact arithmetic on the vehicle's own readings.
  final bool estimated;

  /// How it was worked out, in plain English.
  final String source;

  /// Null when [d] has no value: nothing is recorded in its place.
  static CalculatedSnapshot? of(DerivedValue d) {
    final v = d.value;
    if (v == null || !v.isFinite) return null;
    return CalculatedSnapshot(
      key: d.key,
      value: v,
      unit: d.unit,
      decimals: d.decimals,
      estimated: d.estimated,
      source: d.source,
    );
  }

  Map<String, Object?> toJson() => {
    'key': key,
    'value': value,
    'unit': unit,
    'decimals': decimals,
    'estimated': estimated,
    'source': source,
  };

  /// Throws when the key or value is missing; the caller drops that entry.
  factory CalculatedSnapshot.fromJson(Map<String, dynamic> j) =>
      CalculatedSnapshot(
        key: j['key'] as String,
        value: (j['value'] as num).toDouble(),
        unit: j['unit'] as String? ?? '',
        decimals: (j['decimals'] as num?)?.toInt() ?? 0,
        // An entry that does not say is treated as the more cautious kind.
        estimated: j['estimated'] as bool? ?? true,
        source: j['source'] as String? ?? '',
      );
}

/// The trip since the scanner connected, as the app worked it out from live
/// readings. Mirrors `TripSnapshot` so it can be saved.
@immutable
class TripSummary {
  const TripSummary({
    required this.startedAt,
    this.endedAt,
    this.duration = Duration.zero,
    this.movingTime = Duration.zero,
    this.idleTime = Duration.zero,
    this.gapTime = Duration.zero,
    this.distanceKm = 0,
    this.avgSpeedKmh,
    this.maxSpeedKmh,
    this.maxRpm,
    this.fuelUsedL,
    this.fuelPartial = false,
    this.fuelEstimated,
    this.avgEconomyL100,
  });

  /// Null before the trip has any readings. [fuelEstimated] is whether any
  /// of the trip's fuel came from the airflow estimate, when known.
  static TripSummary? of(TripSnapshot? t, {bool? fuelEstimated}) {
    final start = t?.startedAt;
    if (t == null || start == null) return null;
    return TripSummary(
      startedAt: start,
      endedAt: t.lastSampleAt,
      duration: t.duration,
      movingTime: t.movingTime,
      idleTime: t.idleTime,
      gapTime: t.gapTime,
      distanceKm: t.distanceKm,
      avgSpeedKmh: t.avgSpeedKmh,
      maxSpeedKmh: t.maxSpeedKmh,
      maxRpm: t.maxRpm,
      fuelUsedL: t.fuelUsedL,
      fuelPartial: t.fuelPartial,
      fuelEstimated: t.fuelUsedL == null ? null : fuelEstimated,
      avgEconomyL100: t.avgEconomyL100,
    );
  }

  final DateTime startedAt;

  /// The last reading the trip took.
  final DateTime? endedAt;
  final Duration duration;
  final Duration movingTime;
  final Duration idleTime;

  /// Time with no usable speed readings; [distanceKm] does not cover it.
  final Duration gapTime;
  final double distanceKm;
  final double? avgSpeedKmh;
  final double? maxSpeedKmh;
  final double? maxRpm;

  /// Null when there was no fuel-flow source at all.
  final double? fuelUsedL;

  /// Fuel flow was missing for part of the trip.
  final bool fuelPartial;

  /// Some or all of [fuelUsedL] (and so [avgEconomyL100]) was estimated
  /// from airflow rather than read as the engine's fuel rate. Null when that
  /// wasn't recorded – an older report, or a trip whose source couldn't be
  /// told – never a guess.
  final bool? fuelEstimated;
  final double? avgEconomyL100;

  bool get distancePartial => gapTime > Duration.zero;

  Map<String, Object?> toJson() => {
    'startedAt': startedAt.toIso8601String(),
    'endedAt': endedAt?.toIso8601String(),
    'durationMs': duration.inMilliseconds,
    'movingMs': movingTime.inMilliseconds,
    'idleMs': idleTime.inMilliseconds,
    'gapMs': gapTime.inMilliseconds,
    'distanceKm': distanceKm,
    'avgSpeedKmh': avgSpeedKmh,
    'maxSpeedKmh': maxSpeedKmh,
    'maxRpm': maxRpm,
    'fuelUsedL': fuelUsedL,
    'fuelPartial': fuelPartial,
    if (fuelEstimated != null) 'fuelEstimated': fuelEstimated,
    'avgEconomyL100': avgEconomyL100,
  };

  /// Throws without a start time; the caller drops the trip.
  factory TripSummary.fromJson(Map<String, dynamic> j) {
    Duration ms(String k) =>
        Duration(milliseconds: (j[k] as num?)?.toInt() ?? 0);
    double? d(String k) => (j[k] as num?)?.toDouble();
    return TripSummary(
      startedAt: DateTime.parse(j['startedAt'] as String),
      endedAt: DateTime.tryParse(j['endedAt'] as String? ?? ''),
      duration: ms('durationMs'),
      movingTime: ms('movingMs'),
      idleTime: ms('idleMs'),
      gapTime: ms('gapMs'),
      distanceKm: d('distanceKm') ?? 0,
      avgSpeedKmh: d('avgSpeedKmh'),
      maxSpeedKmh: d('maxSpeedKmh'),
      maxRpm: d('maxRpm'),
      fuelUsedL: d('fuelUsedL'),
      fuelPartial: j['fuelPartial'] as bool? ?? false,
      fuelEstimated: switch (j['fuelEstimated']) {
        final bool b => b,
        _ => null,
      },
      avgEconomyL100: d('avgEconomyL100'),
    );
  }
}

/// The health score as it stood when the report was made, with every factor
/// behind it.
@immutable
class HealthSnapshot {
  const HealthSnapshot({
    required this.score,
    required this.level,
    required this.headline,
    required this.checks,
    this.factors = const [],
  });

  factory HealthSnapshot.of(HealthScore h) => HealthSnapshot(
    score: h.score,
    level: h.level,
    headline: h.headline,
    checks: h.checks,
    factors: List.unmodifiable(h.factors),
  );

  /// Null when there was not enough real data to score.
  final int? score;
  final HealthLevel level;
  final String headline;

  /// How many independent checks contributed.
  final int checks;
  final List<HealthFactor> factors;

  Map<String, Object?> toJson() => {
    'score': score,
    'level': level.name,
    'headline': headline,
    'checks': checks,
    'factors': [
      for (final f in factors)
        {'label': f.label, 'detail': f.detail, 'status': f.status.name},
    ],
  };

  factory HealthSnapshot.fromJson(Map<String, dynamic> j) {
    final level =
        HealthLevel.values.asNameMap()[j['level']] ?? HealthLevel.unknown;
    final score = (j['score'] as num?)?.toInt();
    return HealthSnapshot(
      // A level without a score is "not enough data", whatever it claims.
      score: score,
      level: score == null ? HealthLevel.unknown : level,
      headline: j['headline'] as String? ?? 'Not enough data yet',
      checks: (j['checks'] as num?)?.toInt() ?? 0,
      factors: [
        for (final f in j['factors'] as List? ?? const [])
          if (f is Map && f['label'] is String)
            HealthFactor(
              f['label'] as String,
              f['detail'] as String? ?? '',
              FactorStatus.values.asNameMap()[f['status']] ?? FactorStatus.info,
            ),
      ],
    );
  }
}

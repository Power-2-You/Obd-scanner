import 'package:flutter/foundation.dart';

import 'derived_metrics.dart';

/// A summary of the current trip, built only from real readings. Anything
/// the app could not measure is left out and flagged, never filled in.
@immutable
class TripSnapshot {
  const TripSnapshot({
    this.startedAt,
    this.lastSampleAt,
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
    this.fuelEstimated = false,
    this.avgEconomyL100,
  });

  /// No readings yet.
  static const TripSnapshot empty = TripSnapshot();

  /// Time of the first real reading (speed or engine speed) of the trip.
  final DateTime? startedAt;

  /// When the trip was last sampled. If this is old, the trip is paused:
  /// show the totals as "so far", not as live.
  final DateTime? lastSampleAt;

  /// From [startedAt] to [lastSampleAt], stops and gaps included.
  final Duration duration;

  /// Time moving at 1 km/h or more.
  final Duration movingTime;

  /// Time with the engine running (rpm above 0) below 1 km/h.
  final Duration idleTime;

  /// Time within [duration] with no usable speed readings: a gap of more
  /// than 10 seconds, missing speed, or a dropped connection. Distance,
  /// moving and idle time do not cover it.
  final Duration gapTime;

  /// Distance from speed readings, in km. Excludes [gapTime].
  final double distanceKm;

  /// Distance while moving ÷ [movingTime], in km/h. Null until moving.
  final double? avgSpeedKmh;
  final double? maxSpeedKmh;
  final double? maxRpm;

  /// Litres used, from the engine's fuel rate or the petrol airflow
  /// estimate. Null when there has been no fuel-flow source at all.
  final double? fuelUsedL;

  /// True when fuel flow was missing for part of the trip, so [fuelUsedL]
  /// covers only the rest.
  final bool fuelPartial;

  /// True when some of [fuelUsedL] (and so [avgEconomyL100]) was added up
  /// from the petrol airflow estimate rather than the engine's own fuel
  /// rate, so it must be shown as an estimate. False when there is no fuel
  /// figure.
  final bool fuelEstimated;

  /// L/100 km over the stretches where both fuel and distance were
  /// recorded, once those add up to at least 1 km. Null otherwise.
  final double? avgEconomyL100;

  bool get hasData => startedAt != null;

  /// True when [distanceKm] leaves out part of the trip ([gapTime]).
  bool get distancePartial => gapTime > Duration.zero;

  /// The value for a trip metric key, in the units of `MetricCatalog`
  /// (durations in seconds). Null for other keys, before the trip has data,
  /// or when the value is not known.
  double? valueByKey(String tripKey) {
    if (!hasData) return null;
    double seconds(Duration d) => d.inMicroseconds / 1e6;
    return switch (tripKey) {
      'trip_distance' => distanceKm,
      'trip_duration' => seconds(duration),
      'trip_moving_time' => seconds(movingTime),
      'trip_idle_time' => seconds(idleTime),
      'trip_avg_speed' => avgSpeedKmh,
      'trip_max_speed' => maxSpeedKmh,
      'trip_max_rpm' => maxRpm,
      'trip_fuel_used' => fuelUsedL,
      'trip_avg_economy' => avgEconomyL100,
      _ => null,
    };
  }
}

/// Builds a live trip summary while connected, from the same current
/// readings the dashboard shows.
///
/// It samples speed, engine speed and fuel flow ([DerivedMetrics.fuelFlow])
/// whenever [source] notifies, at most every [minSampleInterval]. Distance
/// and fuel are integrated with the trapezoid rule, but only across gaps of
/// [maxGap] or less: a longer gap, a missing speed or a dropped connection
/// breaks the integration and is counted as [TripSnapshot.gapTime] instead
/// of being filled in. Litres added up from the airflow estimate mark the
/// trip's fuel as estimated ([TripSnapshot.fuelEstimated]), however the rest
/// was measured.
///
/// The trip belongs to one connection: it starts again when [sessionKey]
/// returns a different non-null value. While it returns null (not
/// connected) nothing is sampled and the last trip stays available.
class TripComputer extends ChangeNotifier {
  TripComputer({
    required this.source,
    required this.read,
    required this.sessionKey,
    this.fuelTypeCode,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _key = sessionKey();
    source.addListener(_onSource);
  }

  /// Notifies when new readings may be available (the live-data
  /// controller).
  final Listenable source;

  /// Current real readings by metric key; see [MetricReader].
  final MetricReader read;

  /// Identifies the connection, e.g. when it was made. Null while not
  /// connected.
  final Object? Function() sessionKey;

  /// The SAE J1979 fuel type to fall back on when the vehicle's `fuel_type`
  /// reading is not current (it is only read once per connection).
  final int? Function()? fuelTypeCode;

  /// Notifications closer together than this are not sampled.
  static const Duration minSampleInterval = Duration(milliseconds: 200);

  /// Readings further apart than this are not integrated across.
  static const Duration maxGap = Duration(seconds: 10);

  /// At or above this speed the car counts as moving.
  static const double movingSpeedKmh = 1;

  /// Average economy is only shown over at least this distance.
  static const double minEconomyDistanceKm = 1;

  final DateTime Function() _clock;

  Object? _key;
  bool _disposed = false;
  DateTime? _lastSampledAt;
  _Sample? _prev;
  bool _broken = false;

  DateTime? _startedAt;
  double _distanceKm = 0;
  double _movingKm = 0;
  Duration _moving = Duration.zero;
  Duration _idle = Duration.zero;
  Duration _gap = Duration.zero;
  double? _maxSpeed;
  double? _maxRpm;
  double _fuelL = 0;
  bool _fuelKnown = false;
  bool _fuelMissing = false;
  bool _fuelEstimated = false;
  double _econKm = 0;
  double _econL = 0;
  TripSnapshot _trip = TripSnapshot.empty;

  /// The trip so far.
  TripSnapshot get trip => _trip;

  /// Shorthand for `trip.valueByKey`.
  double? valueByKey(String tripKey) => _trip.valueByKey(tripKey);

  /// Starts a new trip now, keeping the current connection.
  void reset() {
    _clear();
    _notify();
  }

  void _onSource() {
    if (_disposed) return;
    final key = sessionKey();
    if (key == null) {
      // Not connected: whatever happens until the next sample is unknown.
      _broken = true;
      return;
    }
    if (key != _key) {
      _key = key;
      final hadData = _trip.hasData;
      _clear();
      if (hadData) _notify();
    }
    final now = _clock();
    final last = _lastSampledAt;
    if (last != null && now.difference(last) < minSampleInterval) return;
    _lastSampledAt = now;
    if (_take(now)) _notify();
  }

  /// Records one sample. Returns whether the trip changed.
  bool _take(DateTime now) {
    final flow = DerivedMetrics.fuelFlow(
      read,
      fuelTypeCode: fuelTypeCode?.call(),
    );
    final sample = _Sample(
      now,
      speed: _finite(read('speed')),
      rpm: _finite(read('rpm')),
      flow: flow.value,
      flowEstimated: flow.estimated,
    );
    final prev = _prev;
    if (_startedAt == null) {
      // The trip starts with the first real reading.
      if (sample.speed == null && sample.rpm == null) return false;
      _startedAt = now;
    } else if (prev != null) {
      _integrate(prev, sample);
    }
    _prev = sample;
    _broken = false;
    final s = sample.speed, r = sample.rpm;
    if (s != null && (_maxSpeed == null || s > _maxSpeed!)) _maxSpeed = s;
    if (r != null && (_maxRpm == null || r > _maxRpm!)) _maxRpm = r;
    _trip = _snapshot(now);
    return true;
  }

  void _integrate(_Sample a, _Sample b) {
    final dt = b.time.difference(a.time);
    if (dt <= Duration.zero) return; // clock went backwards: skip
    if (_broken || dt > maxGap) {
      _gap += dt;
      _fuelMissing = true;
      return;
    }
    final hours = dt.inMicroseconds / Duration.microsecondsPerHour;

    double? km;
    final s0 = a.speed, s1 = b.speed;
    if (s0 != null && s1 != null) {
      final mean = (s0 + s1) / 2;
      km = mean * hours;
      _distanceKm += km;
      if (mean >= movingSpeedKmh) {
        _moving += dt;
        _movingKm += km;
      } else if ((a.rpm ?? 0) > 0 && (b.rpm ?? 0) > 0) {
        _idle += dt;
      }
    } else {
      _gap += dt;
    }

    final f0 = a.flow, f1 = b.flow;
    if (f0 != null && f1 != null) {
      final litres = (f0 + f1) / 2 * hours;
      _fuelL += litres;
      _fuelKnown = true;
      // Either end from airflow makes these litres an estimate.
      if (a.flowEstimated || b.flowEstimated) _fuelEstimated = true;
      if (km != null) {
        _econKm += km;
        _econL += litres;
      }
    } else {
      _fuelMissing = true;
    }
  }

  TripSnapshot _snapshot(DateTime now) {
    final movingHours = _moving.inMicroseconds / Duration.microsecondsPerHour;
    final elapsed = now.difference(_startedAt!);
    return TripSnapshot(
      startedAt: _startedAt,
      lastSampleAt: now,
      duration: elapsed.isNegative ? Duration.zero : elapsed,
      movingTime: _moving,
      idleTime: _idle,
      gapTime: _gap,
      distanceKm: _distanceKm,
      avgSpeedKmh: movingHours > 0 ? _movingKm / movingHours : null,
      maxSpeedKmh: _maxSpeed,
      maxRpm: _maxRpm,
      fuelUsedL: _fuelKnown ? _fuelL : null,
      fuelPartial: _fuelKnown && _fuelMissing,
      fuelEstimated: _fuelKnown && _fuelEstimated,
      avgEconomyL100: _fuelKnown && _econKm >= minEconomyDistanceKm
          ? _econL / _econKm * 100
          : null,
    );
  }

  void _clear() {
    _lastSampledAt = null;
    _prev = null;
    _broken = false;
    _startedAt = null;
    _distanceKm = 0;
    _movingKm = 0;
    _moving = Duration.zero;
    _idle = Duration.zero;
    _gap = Duration.zero;
    _maxSpeed = null;
    _maxRpm = null;
    _fuelL = 0;
    _fuelKnown = false;
    _fuelMissing = false;
    _fuelEstimated = false;
    _econKm = 0;
    _econL = 0;
    _trip = TripSnapshot.empty;
  }

  static double? _finite(double? v) => v != null && v.isFinite ? v : null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    source.removeListener(_onSource);
    super.dispose();
  }
}

/// One set of readings taken at [time].
class _Sample {
  const _Sample(
    this.time, {
    this.speed,
    this.rpm,
    this.flow,
    this.flowEstimated = false,
  });
  final DateTime time;
  final double? speed;
  final double? rpm;
  final double? flow;

  /// [flow] is the petrol airflow estimate, not the engine's fuel rate.
  final bool flowEstimated;
}

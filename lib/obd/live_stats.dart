import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// One reading at the moment the scanner produced it, for charts.
@immutable
class TimedValue {
  const TimedValue(this.time, this.value);

  final DateTime time;
  final double value;
}

/// Summary of every value read for one parameter since the scanner
/// connected. Only readings the vehicle gave count; gaps (no data, failed
/// reads) are never filled in.
@immutable
class PidStats {
  const PidStats({
    required this.min,
    required this.max,
    required this.mean,
    required this.count,
  });

  /// Stats holding a single reading.
  factory PidStats.first(double value) =>
      PidStats(min: value, max: value, mean: value, count: 1);

  final double min;
  final double max;

  /// Average of the readings (each reading weighs the same, however long
  /// apart they were taken).
  final double mean;

  /// Number of readings.
  final int count;

  /// These stats with one more reading.
  PidStats add(double value) => PidStats(
    min: math.min(min, value),
    max: math.max(max, value),
    mean: mean + (value - mean) / (count + 1),
    count: count + 1,
  );
}

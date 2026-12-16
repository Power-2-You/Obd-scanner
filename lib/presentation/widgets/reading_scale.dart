import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';

/// Values that are typical for a reading, e.g. 80–105 °C for warm coolant.
///
/// Reference information, not a reading: always call it "typical" on screen,
/// and never use it to fill in a value the vehicle did not report.
@immutable
class TypicalBand {
  const TypicalBand(this.low, this.high) : assert(low <= high);
  final double low;
  final double high;

  bool contains(double v) => v >= low && v <= high;

  @override
  bool operator ==(Object other) =>
      other is TypicalBand && other.low == low && other.high == high;

  @override
  int get hashCode => Object.hash(low, high);

  @override
  String toString() => 'TypicalBand($low–$high)';
}

/// The scale a reading lives on: its full range and, optionally, the band
/// that is typical. Shared by `RangeBar`, `MetricTile` and `LiveLineChart`.
@immutable
class ReadingScale {
  const ReadingScale({required this.min, required this.max, this.typical})
    : assert(max > min);

  final double min;
  final double max;
  final TypicalBand? typical;

  /// Where [v] sits between [min] (0) and [max] (1), clamped.
  double fraction(double v) => ((v - min) / (max - min)).clamp(0.0, 1.0);

  @override
  bool operator ==(Object other) =>
      other is ReadingScale &&
      other.min == min &&
      other.max == max &&
      other.typical == typical;

  @override
  int get hashCode => Object.hash(min, max, typical);
}

/// How a reading compares with what is expected. Only [caution] and [alert]
/// change how it looks: a status dot and a tinted value. Decide it from real
/// readings only; an unknown reading is never [normal] by default – show it
/// as unavailable instead.
enum MetricStatus {
  normal,
  caution,
  alert;

  /// The status colour, or null for [normal].
  Color? get color => switch (this) {
    MetricStatus.normal => null,
    MetricStatus.caution => BrandColors.caution,
    MetricStatus.alert => BrandColors.danger,
  };

  /// What VoiceOver says after the value, or null for [normal].
  String? get spoken => switch (this) {
    MetricStatus.normal => null,
    MetricStatus.caution => 'caution',
    MetricStatus.alert => 'alert',
  };
}

/// [v] with [decimals] places, never printed as "-0". From 10,000 up the
/// thousands are grouped ("132,878 km"), as everywhere else in the app;
/// four-digit readings ("2450 rpm") stay as they are.
String formatReading(double v, int decimals) {
  // Zero is judged on the rounded number: -0.04 to one place is "0.0".
  var x = double.parse(v.toStringAsFixed(decimals));
  if (x == 0) x = 0;
  if (!x.isFinite || x.abs() < 10000) return x.toStringAsFixed(decimals);
  final pattern = decimals > 0 ? '#,##0.${'0' * decimals}' : '#,##0';
  return NumberFormat(pattern, 'en_AU').format(x);
}

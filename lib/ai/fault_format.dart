import 'package:intl/intl.dart';

/// Text for the counters a car keeps about its fault codes. The counters
/// stop at the top of their range (SAE J1979) rather than wrapping, so a
/// value at the limit means "at least this much", and is shown that way.
class FaultFormat {
  const FaultFormat._();

  /// Highest distance PIDs 21 and 31 can report, in km.
  static const int maxDistanceKm = 65535;

  /// Highest warm-up count PID 30 can report.
  static const int maxWarmUps = 255;

  /// Highest running time PIDs 4D and 4E can report, in minutes.
  static const int maxMinutes = 65535;

  static final NumberFormat _whole = NumberFormat('#,##0');

  /// "1,204 km", or "65,535 km or more" at the counter's limit.
  static String distance(double km) => km >= maxDistanceKm
      ? '${_whole.format(maxDistanceKm)} km or more'
      : '${_whole.format(km.floor())} km';

  /// "41", or "255 or more" at the counter's limit.
  static String warmUps(int count) =>
      count >= maxWarmUps ? '$maxWarmUps or more' : '$count';

  /// "41 warm-ups", "1 warm-up", "255 or more warm-ups".
  static String warmUpsPhrase(int count) =>
      '${warmUps(count)} ${count == 1 ? 'warm-up' : 'warm-ups'}';

  /// Engine running time: "25 min", "5 h 12 min", "161 h", or
  /// "1,092 h or more" at the counter's limit.
  static String minutes(int minutes) {
    if (minutes >= maxMinutes) {
      return '${_whole.format(maxMinutes ~/ 60)} h or more';
    }
    if (minutes < 60) return '$minutes min';
    final h = minutes ~/ 60, m = minutes % 60;
    if (h >= 10) return '${_whole.format((minutes / 60).round())} h';
    return m == 0 ? '$h h' : '$h h $m min';
  }

  /// A short span in seconds: "45 s", "12 min 34 s", "1 h 3 min".
  static String seconds(int seconds) {
    if (seconds < 60) return '$seconds s';
    if (seconds < 3600) {
      final s = seconds % 60;
      return s == 0 ? '${seconds ~/ 60} min' : '${seconds ~/ 60} min $s s';
    }
    final m = (seconds % 3600) ~/ 60;
    return m == 0 ? '${seconds ~/ 3600} h' : '${seconds ~/ 3600} h $m min';
  }
}

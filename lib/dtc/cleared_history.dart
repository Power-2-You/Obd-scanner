import 'package:flutter/foundation.dart';

/// What the vehicle reports about the time since its trouble codes were last
/// cleared (mode 01 PIDs 30, 31, 4E) and how long the check-engine light has
/// been on (PIDs 21, 4D). Each field is null when the vehicle does not
/// report it or it could not be read – never zero by default.
///
/// A recent clear matters when buying a used car: clearing codes also resets
/// the readiness monitors, so a fault can be hidden for a while.
@immutable
class ClearedHistory {
  const ClearedHistory({
    this.warmUps,
    this.distanceKm,
    this.minutes,
    this.milDistanceKm,
    this.milMinutes,
  });

  /// Engine warm-ups since the codes were cleared (PID 30).
  final int? warmUps;

  /// Distance driven since the codes were cleared (PID 31).
  final double? distanceKm;

  /// Engine run time since the codes were cleared, in minutes (PID 4E).
  final int? minutes;

  /// Distance driven with the check-engine light on (PID 21).
  final double? milDistanceKm;

  /// Engine run time with the check-engine light on, in minutes (PID 4D).
  final int? milMinutes;

  /// Less distance than this since the clear counts as recent: most
  /// self-tests haven't had the chance to finish yet. The used-car check and
  /// the health score share this line.
  static const double recentDistanceKm = 150;

  /// Nothing was reported.
  bool get isEmpty =>
      warmUps == null &&
      distanceKm == null &&
      minutes == null &&
      milDistanceKm == null &&
      milMinutes == null;

  Map<String, Object?> toJson() => {
    'warmUps': warmUps,
    'distanceKm': distanceKm,
    'minutes': minutes,
    'milDistanceKm': milDistanceKm,
    'milMinutes': milMinutes,
  };

  factory ClearedHistory.fromJson(Map<String, dynamic> j) => ClearedHistory(
    warmUps: (j['warmUps'] as num?)?.toInt(),
    distanceKm: (j['distanceKm'] as num?)?.toDouble(),
    minutes: (j['minutes'] as num?)?.toInt(),
    milDistanceKm: (j['milDistanceKm'] as num?)?.toDouble(),
    milMinutes: (j['milMinutes'] as num?)?.toInt(),
  );
}

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'care_models.dart';

/// The thresholds behind a reminder's status.
class CareRules {
  const CareRules._();

  /// "Due soon" from this many days before the due date…
  static const int dueSoonDays = 30;

  /// …or this many kilometres before the due odometer.
  static const double dueSoonKm = 1000;

  /// The "due soon" window for [r] by date: [dueSoonDays], but never more
  /// than a quarter of its interval – a monthly check is not "due soon" the
  /// day after it was done.
  static int dueSoonDaysFor(Reminder r) {
    final months = r.repeatMonths;
    if (months == null) return dueSoonDays;
    return math.min(dueSoonDays, (months * 30.44 / 4).round());
  }

  /// The "due soon" window for [r] by odometer: [dueSoonKm], but never more
  /// than a quarter of its interval.
  static double dueSoonKmFor(Reminder r) {
    final km = r.repeatKm;
    if (km == null) return dueSoonKm;
    return math.min(dueSoonKm, km / 4);
  }

  /// An odometer reading older than this can still show that a service is
  /// due (the odometer only goes up), but no longer that it is not.
  static const Duration odometerCurrentFor = Duration(days: 60);

  /// Larger readings are typing mistakes.
  static const double maxOdometerKm = 2000000;
}

enum ReminderStatus {
  /// Past its due date or odometer.
  overdue,

  /// Within [CareRules.dueSoonDaysFor] or [CareRules.dueSoonKmFor]: 30 days
  /// or 1,000 km, less for short intervals.
  dueSoon,

  /// Every limit it has is known and still some way off.
  ok,

  /// Not enough to tell – never shown as "all clear". See [UnknownReason].
  unknown,
}

/// Why a reminder's status is [ReminderStatus.unknown].
enum UnknownReason {
  /// No due date or odometer set yet.
  notScheduled,

  /// Due at an odometer reading, but the vehicle's odometer is not known.
  needsOdometer,

  /// The last odometer reading is too old to say it is not due yet.
  odometerOutOfDate,
}

/// Which limit is closer: the date or the odometer.
enum DueBasis { date, distance }

/// A reminder measured against today and the vehicle's odometer.
@immutable
class ReminderDue {
  const ReminderDue({
    required this.reminder,
    required this.status,
    this.reason,
    this.daysLeft,
    this.kmLeft,
    this.progress,
    this.leadsBy,
  });

  final Reminder reminder;
  final ReminderStatus status;

  /// Set exactly when [status] is [ReminderStatus.unknown].
  final UnknownReason? reason;

  /// Whole days until the due date; negative once it has passed. Null
  /// without a due date.
  final int? daysLeft;

  /// Kilometres until the due odometer, from the last reading; negative once
  /// passed. Null without a due odometer or an odometer reading.
  final double? kmLeft;

  /// How far through the interval it is: 0 just after it was done, 1 when
  /// due, above 1 when overdue. Null when there is no start to measure from.
  final double? progress;

  /// The limit that comes first. Null when neither is known.
  final DueBasis? leadsBy;

  /// Sort key: lower is more pressing. Overdue first, then due soon, then
  /// the ones that need information, then the rest; within a group, the
  /// closest limit (30 days counts the same as 1,000 km).
  (int, double, int) get urgency => (
    switch (status) {
      ReminderStatus.overdue => 0,
      ReminderStatus.dueSoon => 1,
      ReminderStatus.unknown => 2,
      ReminderStatus.ok => 3,
    },
    _closeness(daysLeft, kmLeft) ?? double.infinity,
    reminder.type.index,
  );

  static int compareUrgency(ReminderDue a, ReminderDue b) {
    final x = a.urgency, y = b.urgency;
    if (x.$1 != y.$1) return x.$1.compareTo(y.$1);
    if (x.$2 != y.$2) return x.$2.compareTo(y.$2);
    return x.$3.compareTo(y.$3);
  }

  /// Measures [r] on [now] against an odometer reading of [odometerKm] taken
  /// at [odometerAt]. Nothing is estimated: a limit that cannot be checked
  /// from what is known leaves the status [ReminderStatus.unknown] unless
  /// another limit already shows it is due.
  static ReminderDue evaluate(
    Reminder r, {
    required DateTime now,
    double? odometerKm,
    DateTime? odometerAt,
  }) {
    final today = CareDates.dateOnly(now);

    // By date.
    int? daysLeft;
    ReminderStatus? byDate;
    double? dateProgress;
    final due = r.dueDate;
    if (due != null) {
      daysLeft = CareDates.daysBetween(today, due);
      byDate = _statusFor(
        daysLeft.toDouble(),
        CareRules.dueSoonDaysFor(r).toDouble(),
      );
      final start =
          r.lastDone ??
          (r.repeatMonths == null
              ? null
              : CareDates.addMonths(due, -r.repeatMonths!));
      if (start != null) {
        final span = CareDates.daysBetween(start, due);
        if (span > 0) {
          dateProgress = CareDates.daysBetween(start, today) / span;
        }
      }
    }

    // By odometer.
    double? kmLeft;
    ReminderStatus? byDistance;
    double? distanceProgress;
    UnknownReason? distanceUnknown;
    final dueKm = r.dueOdometerKm;
    if (dueKm != null) {
      if (odometerKm == null) {
        distanceUnknown = UnknownReason.needsOdometer;
      } else {
        kmLeft = dueKm - odometerKm;
        byDistance = _statusFor(kmLeft, CareRules.dueSoonKmFor(r));
        final current =
            odometerAt != null &&
            now.difference(odometerAt) <= CareRules.odometerCurrentFor;
        if (byDistance == ReminderStatus.ok && !current) {
          // An old reading can only under-count the distance driven.
          byDistance = null;
          distanceUnknown = UnknownReason.odometerOutOfDate;
        }
        final every = r.repeatKm;
        if (every != null && every > 0) {
          distanceProgress = (odometerKm - (dueKm - every)) / every;
        }
      }
    }

    final known = {?byDate, ?byDistance};
    final ReminderStatus status;
    UnknownReason? reason;
    if (known.contains(ReminderStatus.overdue)) {
      status = ReminderStatus.overdue;
    } else if (known.contains(ReminderStatus.dueSoon)) {
      status = ReminderStatus.dueSoon;
    } else if (!r.isScheduled) {
      status = ReminderStatus.unknown;
      reason = UnknownReason.notScheduled;
    } else if (distanceUnknown != null) {
      status = ReminderStatus.unknown;
      reason = distanceUnknown;
    } else {
      status = ReminderStatus.ok;
    }

    final progresses = [?dateProgress, ?distanceProgress];
    final DueBasis? leadsBy;
    if (daysLeft != null && kmLeft != null) {
      leadsBy = daysLeft / CareRules.dueSoonDays <= kmLeft / CareRules.dueSoonKm
          ? DueBasis.date
          : DueBasis.distance;
    } else if (daysLeft != null) {
      leadsBy = DueBasis.date;
    } else if (kmLeft != null) {
      leadsBy = DueBasis.distance;
    } else {
      leadsBy = null;
    }

    return ReminderDue(
      reminder: r,
      status: status,
      reason: reason,
      daysLeft: daysLeft,
      kmLeft: kmLeft,
      progress: progresses.isEmpty ? null : progresses.reduce(math.max),
      leadsBy: leadsBy,
    );
  }

  static ReminderStatus _statusFor(double left, double soon) => left < 0
      ? ReminderStatus.overdue
      : left <= soon
      ? ReminderStatus.dueSoon
      : ReminderStatus.ok;

  static double? _closeness(int? days, double? km) {
    final d = days == null ? null : days / CareRules.dueSoonDays;
    final k = km == null ? null : km / CareRules.dueSoonKm;
    if (d == null) return k;
    if (k == null) return d;
    return math.min(d, k);
  }
}

/// Calendar arithmetic on whole days, immune to daylight-saving shifts.
class CareDates {
  const CareDates._();

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Whole days from [from] to [to] (negative when [to] is earlier).
  static int daysBetween(DateTime from, DateTime to) => DateTime.utc(
    to.year,
    to.month,
    to.day,
  ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

  /// [d] moved by [months], keeping the day of the month where it exists and
  /// using the month's last day where it does not (31 Jan + 1 → 28/29 Feb).
  static DateTime addMonths(DateTime d, int months) {
    final total = d.year * 12 + (d.month - 1) + months;
    final year = total ~/ 12;
    final month = total % 12 + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, math.min(d.day, lastDay));
  }
}

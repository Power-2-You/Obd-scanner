import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../vehicle/care/vehicle_care_repository.dart';
import '../widgets/design_system.dart';

/// Numbers, dates and wording shared by the garage's care screens, so a
/// reminder reads the same on the dashboard, the vehicle page and in a sheet.
class CareFormat {
  const CareFormat._();

  static final _whole = NumberFormat('#,##0', 'en_US');
  static final _cents = NumberFormat.currency(
    locale: 'en_US',
    symbol: r'$',
    decimalDigits: 2,
  );
  static final _dollars = NumberFormat.currency(
    locale: 'en_US',
    symbol: r'$',
    decimalDigits: 0,
  );
  static final _day = DateFormat('d MMM yyyy');
  static final _dayThisYear = DateFormat('d MMM');
  static final _monthYear = DateFormat('MMM yyyy');

  /// 1 psi in kPa.
  static const kpaPerPsi = 6.894757;

  /// A space that keeps a number and its unit on one line.
  static const nbsp = '\u00A0';

  /// "132,878 km". An odometer is never rounded up.
  static String km(double km) => '${_whole.format(km.floor())}${nbsp}km';

  /// A distance to go or past due, to the nearest kilometre.
  static String distance(double km) =>
      '${_whole.format(km.abs().round())}${nbsp}km';

  static String whole(num v) => _whole.format(v.round());

  /// "$250" or "$249.95".
  static String money(double aud) =>
      aud == aud.roundToDouble() ? _dollars.format(aud) : _cents.format(aud);

  /// "26 Oct 2026".
  static String date(DateTime d) => _day.format(d);

  /// "Oct 2025".
  static String monthYear(DateTime d) => _monthYear.format(d);

  /// "26 Oct" this year, "26 Oct 2025" otherwise.
  static String shortDate(DateTime d, DateTime now) =>
      d.year == now.year ? _dayThisYear.format(d) : _day.format(d);

  /// "today", "yesterday", "3 days ago", else a date.
  static String when(DateTime d, DateTime now) {
    final days = CareDates.daysBetween(d, now);
    if (days == 0) return 'today';
    if (days == 1) return 'yesterday';
    if (days > 1 && days < 7) return '$days days ago';
    return shortDate(d, now);
  }

  /// "35 psi", "35.5 psi".
  static String psi(double psi) =>
      '${formatReading(psi, psi == psi.roundToDouble() ? 0 : 1)}${nbsp}psi';

  static int kpaOf(double psi) => (psi * kpaPerPsi).round();

  static String kpa(double psi) => '${kpaOf(psi)}${nbsp}kPa';

  /// "Every 10,000 km or 12 months", "Every month"; null with neither.
  static String? interval(int? km, int? months) {
    final parts = [
      if (km != null) '${_whole.format(km)}${nbsp}km',
      if (months != null) _months(months),
    ];
    return parts.isEmpty ? null : 'Every ${parts.join(' or ')}';
  }

  static String _months(int m) {
    if (m == 1) return 'month';
    if (m >= 24 && m % 12 == 0) return '${m ~/ 12} years';
    return '$m months';
  }

  /// A reminder's typical interval, e.g. "Every 10,000 km or 12 months".
  static String? typicalInterval(ServiceType t) =>
      interval(t.typicalKm, t.typicalMonths);

  // ---------------------------------------------------------- reminders

  /// Status colour: only for a status that needs attention. Never the only
  /// signal – [statusLabel] says it in words.
  static Color? statusColor(ReminderStatus s) => switch (s) {
    ReminderStatus.overdue => BrandColors.danger,
    ReminderStatus.dueSoon => BrandColors.caution,
    ReminderStatus.ok || ReminderStatus.unknown => null,
  };

  /// The pill beside a reminder; none when it is simply on track.
  static String? statusLabel(ReminderDue d) => switch (d.status) {
    ReminderStatus.overdue => 'Overdue',
    ReminderStatus.dueSoon => 'Due soon',
    ReminderStatus.ok => null,
    ReminderStatus.unknown =>
      d.reason == UnknownReason.notScheduled ? 'Not set' : 'Check odometer',
  };

  /// What VoiceOver says for the status.
  static String spokenStatus(ReminderDue d) => switch (d.status) {
    ReminderStatus.overdue => 'Overdue',
    ReminderStatus.dueSoon => 'Due soon',
    ReminderStatus.ok => 'On track',
    ReminderStatus.unknown =>
      d.reason == UnknownReason.notScheduled
          ? 'Not scheduled'
          : 'Needs an odometer reading',
  };

  /// When it is due, closest limit first: "Due in 12 days · or at 62,000 km",
  /// "800 km to go · or by 3 Mar 2027", "Overdue by 5 days".
  static String dueLine(ReminderDue d) => _line(d, besidePill: false);

  /// [dueLine] for a row that shows the status pill beside it: a limit that
  /// has passed reads "Was due 23 Oct 2026" instead of repeating "Overdue",
  /// and one that is not scheduled says what to do. A switched-off reminder
  /// shows how often it repeats.
  static String rowLine(ReminderDue d) {
    final r = d.reminder;
    if (!r.enabled) {
      return interval(r.repeatKm, r.repeatMonths) ?? 'Doesn’t repeat';
    }
    // Beside "Not set", say what to do rather than repeat it.
    if (!r.isScheduled) return 'Log the last one, or set when it’s due';
    return _line(d, besidePill: true);
  }

  static String _line(ReminderDue d, {required bool besidePill}) {
    final r = d.reminder;
    if (!r.isScheduled) return 'Not scheduled yet';
    final dueDate = r.dueDate;
    final dueKm = r.dueOdometerKm;
    final days = d.daysLeft;
    final kmLeft = d.kmLeft;
    final String? byDate;
    if (dueDate == null || days == null) {
      byDate = null;
    } else if (besidePill && days < 0) {
      byDate = 'Was due ${date(dueDate)}';
    } else {
      byDate = _datePhrase(days, dueDate);
    }
    final String? byKm;
    if (dueKm == null) {
      byKm = null;
    } else if (kmLeft == null) {
      byKm = 'Due at ${km(dueKm)}';
    } else if (besidePill && kmLeft < 0) {
      byKm = 'Was due at ${km(dueKm)}';
    } else {
      byKm = _kmPhrase(kmLeft, dueKm);
    }
    if (byDate == null) return byKm!;
    if (byKm == null) return byDate;
    return d.leadsBy == DueBasis.distance
        ? '$byKm · or by ${date(dueDate!)}'
        : '$byDate · or at ${km(dueKm!)}';
  }

  /// The typical interval and where the real one is: "Every 10,000 km or
  /// 12 months is typical – check your owner’s manual."
  static String intervalAdvice(ServiceType t) {
    final typical = typicalInterval(t);
    if (t == ServiceType.safetyCheck || typical == null) {
      return t == ServiceType.other
          ? 'Set how often it repeats, if it does.'
          : t.intervalNote;
    }
    if (t == ServiceType.registration || t == ServiceType.insurance) {
      return '$typical is usual – check your renewal notice.';
    }
    return '$typical is typical – check your owner’s manual.';
  }

  /// A second line when the status needs something from the person.
  static String? dueNote(ReminderDue d, {DateTime? odometerAt}) =>
      switch (d.reason) {
        UnknownReason.notScheduled =>
          'Log the last one, or set when it’s next due.',
        UnknownReason.needsOdometer =>
          'Add your odometer to check the distance.',
        UnknownReason.odometerOutOfDate =>
          odometerAt == null
              ? 'Update your odometer to check the distance.'
              : 'Odometer last updated ${date(odometerAt)} – update it to '
                    'check the distance.',
        null => null,
      };

  /// One sentence for VoiceOver.
  static String spoken(ReminderDue d, {DateTime? odometerAt}) {
    final note = dueNote(d, odometerAt: odometerAt);
    return [
      d.reminder.displayTitle,
      spokenStatus(d),
      if (d.reminder.isScheduled) dueLine(d).replaceAll(' · ', ', '),
      ?note,
    ].join('. ');
  }

  static String _datePhrase(int days, DateTime due) {
    if (days < -60) return 'Overdue since ${date(due)}';
    if (days < -1) return 'Overdue by ${-days} days';
    if (days == -1) return 'Overdue by 1 day';
    if (days == 0) return 'Due today';
    if (days == 1) return 'Due tomorrow';
    if (days <= 60) return 'Due in $days days';
    return 'Due ${date(due)}';
  }

  static String _kmPhrase(double left, double dueKm) {
    if (left < 0) return 'Overdue by ${distance(left)}';
    if (left < 1) return 'Due now';
    if (left <= CareRules.dueSoonKm) return '${distance(left)} to go';
    return 'Due at ${km(dueKm)}';
  }

  // ------------------------------------------------------------- entry

  /// Parses a number typed with or without thousands separators. Null when
  /// empty or not a number.
  static double? parse(String text) {
    final t = text.replaceAll(',', '').replaceAll(' ', '').trim();
    if (t.isEmpty) return null;
    final v = double.tryParse(t);
    return v == null || !v.isFinite ? null : v;
  }

  /// A number for a text field: grouped like the rest of the app, no
  /// needless decimals. [parse] reads it back.
  static String editable(double v) => v == v.roundToDouble()
      ? _whole.format(v.round())
      : NumberFormat('#,##0.##', 'en_US').format(v);
}

/// The glyph for each [ServiceType.iconName].
IconData serviceIcon(ServiceType type) =>
    _serviceIcons[type.iconName] ?? Icons.build_outlined;

const _serviceIcons = <String, IconData>{
  'oil': Icons.oil_barrel_outlined,
  'tyre': Icons.tire_repair_rounded,
  'rotation': Icons.rotate_right_rounded,
  'brakes': Icons.album_outlined,
  'battery': Icons.battery_full_rounded,
  'coolant': Icons.water_drop_outlined,
  'air_filter': Icons.air_rounded,
  'spark_plugs': Icons.electric_bolt_rounded,
  'alignment': Icons.straighten_rounded,
  'rego': Icons.badge_outlined,
  'insurance': Icons.shield_outlined,
  'safety': Icons.fact_check_outlined,
  'other': Icons.build_outlined,
};

/// Whether every [ServiceType] has its own glyph (for tests).
@visibleForTesting
bool everyServiceTypeHasIcon() =>
    ServiceType.values.every((t) => _serviceIcons.containsKey(t.iconName));

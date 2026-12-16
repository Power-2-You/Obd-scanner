import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/garage/care_format.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';

final _now = DateTime(2026, 10, 26, 14, 30);
// By calendar day: adding a Duration would slip an hour across daylight
// saving.
DateTime _in(int days) => DateTime(2026, 10, 26 + days);

Reminder _reminder({
  ServiceType type = ServiceType.oilAndFilter,
  DateTime? due,
  double? dueKm,
  int? months,
  int? km,
  DateTime? lastDone,
  bool enabled = true,
}) => Reminder(
  id: 'r-${type.name}-${due?.day}-$dueKm',
  vehicleId: 'v',
  type: type,
  dueDate: due,
  dueOdometerKm: dueKm,
  repeatMonths: months,
  repeatKm: km,
  lastDone: lastDone,
  enabled: enabled,
);

ReminderDue _eval(
  Reminder r, {
  double? odometer,
  Duration readingAge = const Duration(hours: 2),
}) => ReminderDue.evaluate(
  r,
  now: _now,
  odometerKm: odometer,
  odometerAt: odometer == null ? null : _now.subtract(readingAge),
);

void main() {
  group('By date', () {
    test('31 days out is fine; 30 is due soon; the day itself too', () {
      expect(_eval(_reminder(due: _in(31))).status, ReminderStatus.ok);
      expect(_eval(_reminder(due: _in(30))).status, ReminderStatus.dueSoon);
      final today = _eval(_reminder(due: _in(0)));
      expect(today.status, ReminderStatus.dueSoon);
      expect(today.daysLeft, 0);
      expect(CareFormat.dueLine(today), 'Due today');
    });

    test('the day after, it is overdue', () {
      final d = _eval(_reminder(due: _in(-1)));
      expect(d.status, ReminderStatus.overdue);
      expect(d.daysLeft, -1);
      expect(CareFormat.dueLine(d), 'Overdue by 1 day');
      expect(
        CareFormat.dueLine(_eval(_reminder(due: _in(-3)))),
        'Overdue by 3 days',
      );
    });

    test('a short interval has a shorter "due soon" window', () {
      // Checked today, due in a month: on track, not "due soon".
      final monthly = _reminder(
        type: ServiceType.tyrePressure,
        due: CareDates.addMonths(_in(0), 1),
        months: 1,
        lastDone: _in(0),
      );
      expect(_eval(monthly).status, ReminderStatus.ok);
      expect(CareRules.dueSoonDaysFor(monthly), 8);
      expect(
        _eval(_reminder(type: ServiceType.tyrePressure, due: _in(8), months: 1))
            .status,
        ReminderStatus.dueSoon,
      );
      expect(
        _eval(_reminder(type: ServiceType.tyrePressure, due: _in(9), months: 1))
            .status,
        ReminderStatus.ok,
      );
      // A yearly one keeps the full 30 days.
      expect(CareRules.dueSoonDaysFor(_reminder(months: 12)), 30);
      expect(CareRules.dueSoonDaysFor(_reminder()), 30);
    });

    test('progress runs from when it was last done to when it is due', () {
      final d = _eval(
        _reminder(due: _in(265), lastDone: _in(-100), months: 12),
      );
      expect(d.progress, closeTo(100 / 365, 0.001));
      // Without a last-done date the interval gives the start.
      final e = _eval(
        _reminder(due: CareDates.addMonths(_in(0), 6), months: 12),
      );
      expect(e.progress, closeTo(0.5, 0.01));
      // Overdue goes past 1.
      expect(
        _eval(_reminder(due: _in(-10), lastDone: _in(-375), months: 12))
            .progress,
        greaterThan(1),
      );
      // Nothing to measure from.
      expect(_eval(_reminder(due: _in(40))).progress, isNull);
    });
  });

  group('By odometer', () {
    test('1,001 km to go is fine; 1,000 is due soon; past it is overdue', () {
      final r = _reminder(dueKm: 50000);
      expect(_eval(r, odometer: 48999).status, ReminderStatus.ok);
      final soon = _eval(r, odometer: 49000);
      expect(soon.status, ReminderStatus.dueSoon);
      expect(soon.kmLeft, 1000);
      expect(CareFormat.dueLine(soon), '1,000 km to go');
      expect(_eval(r, odometer: 50000).status, ReminderStatus.dueSoon);
      final over = _eval(r, odometer: 50300);
      expect(over.status, ReminderStatus.overdue);
      expect(CareFormat.dueLine(over), 'Overdue by 300 km');
    });

    test('a short distance interval has a shorter window', () {
      final r = _reminder(dueKm: 50000, km: 2000);
      expect(CareRules.dueSoonKmFor(r), 500);
      expect(_eval(r, odometer: 49400).status, ReminderStatus.ok);
      expect(_eval(r, odometer: 49500).status, ReminderStatus.dueSoon);
    });

    test('without an odometer it is unknown, never "all clear"', () {
      final d = _eval(_reminder(dueKm: 50000));
      expect(d.status, ReminderStatus.unknown);
      expect(d.reason, UnknownReason.needsOdometer);
      expect(d.kmLeft, isNull);
      expect(CareFormat.statusLabel(d), 'Check odometer');
      expect(CareFormat.dueNote(d), contains('Add your odometer'));
    });

    test('an old reading can still show it is due, but not that it is not', () {
      final r = _reminder(dueKm: 50000, km: 10000);
      const old = Duration(days: 61);
      final fine = _eval(r, odometer: 45000, readingAge: old);
      expect(fine.status, ReminderStatus.unknown);
      expect(fine.reason, UnknownReason.odometerOutOfDate);
      expect(fine.kmLeft, 5000, reason: 'still shown, as of the last reading');
      expect(
        _eval(r, odometer: 49500, readingAge: old).status,
        ReminderStatus.dueSoon,
      );
      expect(
        _eval(r, odometer: 50500, readingAge: old).status,
        ReminderStatus.overdue,
      );
      // Within the window it is current.
      expect(
        _eval(r, odometer: 45000, readingAge: const Duration(days: 59)).status,
        ReminderStatus.ok,
      );
    });

    test('distance progress comes from the repeat interval', () {
      final d = _eval(_reminder(dueKm: 135000, km: 10000), odometer: 132878);
      expect(d.progress, closeTo(0.7878, 0.0001));
    });
  });

  group('Both limits: whichever comes first', () {
    test('a date that is due wins even without an odometer', () {
      final d = _eval(_reminder(due: _in(-2), dueKm: 50000));
      expect(d.status, ReminderStatus.overdue);
      expect(
        _eval(_reminder(due: _in(10), dueKm: 50000)).status,
        ReminderStatus.dueSoon,
      );
    });

    test('a date that is fine is not enough when the distance is unknown', () {
      final d = _eval(_reminder(due: _in(200), dueKm: 50000));
      expect(d.status, ReminderStatus.unknown);
      expect(d.reason, UnknownReason.needsOdometer);
    });

    test('the closer limit leads the wording', () {
      final byDate = _eval(
        _reminder(due: _in(12), dueKm: 133500),
        odometer: 132878,
      );
      expect(byDate.leadsBy, DueBasis.date);
      expect(CareFormat.dueLine(byDate), 'Due in 12 days · or at 133,500 km');
      final byKm = _eval(
        _reminder(due: _in(300), dueKm: 133500),
        odometer: 133100,
      );
      expect(byKm.leadsBy, DueBasis.distance);
      expect(byKm.status, ReminderStatus.dueSoon);
      expect(CareFormat.dueLine(byKm), startsWith('400 km to go · or by '));
    });

    test('a row with the status pill does not say "overdue" twice', () {
      final d = _eval(_reminder(due: DateTime(2026, 10, 23)));
      expect(CareFormat.statusLabel(d), 'Overdue');
      expect(CareFormat.rowLine(d), 'Was due 23 Oct 2026');
      expect(CareFormat.dueLine(d), 'Overdue by 3 days');
      final off = _eval(_reminder(due: _in(-3), months: 12, enabled: false));
      expect(CareFormat.rowLine(off), 'Every 12 months');
    });

    test('nothing set is unknown and says what to do', () {
      final d = _eval(_reminder(months: 12, km: 10000));
      expect(d.status, ReminderStatus.unknown);
      expect(d.reason, UnknownReason.notScheduled);
      expect(d.leadsBy, isNull);
      expect(CareFormat.statusLabel(d), 'Not set');
      expect(CareFormat.dueLine(d), 'Not scheduled yet');
      expect(CareFormat.dueNote(d), contains('Log the last one'));
      // Beside the pill, the row says what to do instead of repeating it.
      expect(CareFormat.rowLine(d), 'Log the last one, or set when it’s due');
      expect(
        CareFormat.spoken(d),
        'Oil and filter. Not scheduled. Log the last one, or set when it’s '
        'next due.',
      );
    });

    test('VoiceOver hears the status in words', () {
      final d = _eval(_reminder(due: _in(12), dueKm: 133500), odometer: 132878);
      expect(
        CareFormat.spoken(d),
        'Oil and filter. Due soon. Due in 12 days, or at 133,500 km',
      );
    });
  });

  group('Urgency', () {
    test(
      'overdue, then due soon, then unknown, then the rest by closeness',
      () {
        final list = [
          _eval(_reminder(type: ServiceType.brakes, due: _in(200))),
          _eval(_reminder(type: ServiceType.coolant, months: 24)),
          _eval(_reminder(type: ServiceType.battery, due: _in(20))),
          _eval(_reminder(type: ServiceType.registration, due: _in(-3))),
          _eval(_reminder(type: ServiceType.airFilter, due: _in(90))),
          _eval(_reminder(type: ServiceType.oilAndFilter, due: _in(5))),
          _eval(_reminder(type: ServiceType.insurance, due: _in(-40))),
        ]..sort(ReminderDue.compareUrgency);
        expect(list.map((d) => d.reminder.type), [
          ServiceType.insurance, // overdue by 40 days
          ServiceType.registration, // overdue by 3
          ServiceType.oilAndFilter, // due in 5
          ServiceType.battery, // due in 20
          ServiceType.coolant, // not scheduled
          ServiceType.airFilter, // 90 days
          ServiceType.brakes, // 200 days
        ]);
      },
    );

    test('30 days counts the same as 1,000 km', () {
      final a = _eval(_reminder(type: ServiceType.brakes, due: _in(45)));
      final b = _eval(
        _reminder(type: ServiceType.tyreRotation, dueKm: 52000),
        odometer: 50000,
      );
      // 1.5 windows by date against 2 by distance.
      expect(ReminderDue.compareUrgency(a, b), lessThan(0));
    });
  });
}

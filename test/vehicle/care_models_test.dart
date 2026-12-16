import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/garage/care_format.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';

void main() {
  group('Service types', () {
    test('typical intervals match the published starting points', () {
      Object? interval(ServiceType t) => (t.typicalKm, t.typicalMonths);
      expect(interval(ServiceType.oilAndFilter), (10000, 12));
      expect(interval(ServiceType.tyrePressure), (null, 1));
      expect(interval(ServiceType.tyreRotation), (10000, null));
      expect(interval(ServiceType.brakes), (20000, 12));
      expect(interval(ServiceType.battery), (null, 12));
      expect(interval(ServiceType.coolant), (40000, 24));
      expect(interval(ServiceType.airFilter), (20000, 24));
      expect(interval(ServiceType.sparkPlugs), (40000, null));
      expect(interval(ServiceType.wheelAlignment), (null, 12));
      expect(interval(ServiceType.registration), (null, 12));
      expect(interval(ServiceType.insurance), (null, 12));
      expect(interval(ServiceType.safetyCheck), (null, 12));
      expect(interval(ServiceType.other), (null, null));
      expect(ServiceType.registration.label, 'Rego');
    });

    test('every suggested interval says where the real one is', () {
      for (final t in ServiceType.values) {
        expect(t.intervalNote, contains('check'), reason: t.name);
        expect(t.about, isNotEmpty, reason: t.name);
      }
      expect(
        ServiceType.oilAndFilter.intervalNote,
        'Typical – check your owner’s manual.',
      );
      expect(
        CareFormat.intervalAdvice(ServiceType.oilAndFilter),
        'Every 10,000 km or 12 months is typical – check your owner’s '
        'manual.',
      );
      // Safety inspections differ by state: no single wording like "pink
      // slip" is presented as the rule.
      expect(ServiceType.safetyCheck.intervalNote, contains('state'));
      expect(ServiceType.safetyCheck.about, contains('roadworthy'));
      expect(ServiceType.safetyCheck.about, contains('pink slip'));
      expect(ServiceType.safetyCheck.about, contains('safety certificate'));
    });

    test('unknown saved names are read as "other", not lost', () {
      expect(ServiceType.fromName('oilAndFilter'), ServiceType.oilAndFilter);
      expect(ServiceType.fromName('hovercraftSkirt'), ServiceType.other);
      expect(ServiceType.fromName(42), ServiceType.other);
      expect(ServiceType.fromName(null), ServiceType.other);
    });

    test('every type has its own glyph', () {
      expect(everyServiceTypeHasIcon(), isTrue);
    });
  });

  group('Saved records survive a round trip and bad fields are dropped', () {
    test('service record', () {
      final r = ServiceRecord(
        id: 'a',
        vehicleId: 'v',
        type: ServiceType.other,
        date: DateTime(2026, 3, 9),
        odometerKm: 120450.5,
        cost: 249.95,
        workshop: 'Smith’s Auto',
        notes: 'Belt and water pump',
        title: 'Timing belt',
      );
      final back = ServiceRecord.fromJson(r.toJson());
      expect(back.toJson(), r.toJson());
      expect(back.date, DateTime(2026, 3, 9));
      expect(r.toJson()['date'], '2026-03-09');
      expect(back.displayTitle, 'Timing belt');

      final tolerant = ServiceRecord.fromJson({
        'id': 'b',
        'vehicleId': 'v',
        'type': 'somethingNew',
        'date': '2026-01-02T10:30:00',
        'odometerKm': -5,
        'cost': 'lots',
        'workshop': '   ',
      });
      expect(tolerant.type, ServiceType.other);
      expect(tolerant.displayTitle, 'Other');
      expect(tolerant.date, DateTime(2026, 1, 2));
      expect(tolerant.odometerKm, isNull);
      expect(tolerant.cost, isNull);
      expect(tolerant.workshop, isNull);
    });

    test('a record without an id, vehicle or date is unreadable', () {
      expect(
        () => ServiceRecord.fromJson({'vehicleId': 'v', 'date': '2026-01-01'}),
        throwsFormatException,
      );
      expect(
        () => ServiceRecord.fromJson({'id': 'a', 'vehicleId': 'v'}),
        throwsFormatException,
      );
    });

    test('reminder', () {
      final r = Reminder(
        id: 'r',
        vehicleId: 'v',
        type: ServiceType.oilAndFilter,
        dueDate: DateTime(2027, 3, 9),
        dueOdometerKm: 130450,
        repeatMonths: 12,
        repeatKm: 10000,
        lastDone: DateTime(2026, 3, 9),
        enabled: false,
      );
      expect(Reminder.fromJson(r.toJson()).toJson(), r.toJson());

      final tolerant = Reminder.fromJson({
        'id': 'r',
        'vehicleId': 'v',
        'type': 'brakes',
        'dueDate': 'soon',
        'repeatMonths': 0,
        'repeatKm': double.nan,
        'enabled': 'yes',
      });
      expect(tolerant.dueDate, isNull);
      expect(tolerant.repeatMonths, isNull);
      expect(tolerant.repeatKm, isNull);
      expect(tolerant.enabled, isTrue);
      expect(tolerant.isScheduled, isFalse);
    });

    test('profile keeps an odometer reading only with its date', () {
      final p = VehicleCareProfile(
        vehicleId: 'v',
        odometerKm: 48213.4,
        odometerAt: DateTime(2026, 10, 26, 8, 30),
        source: OdometerSource.readFromCar,
        tyreFrontPsi: 35,
        tyreRearPsi: 38,
      );
      expect(VehicleCareProfile.fromJson(p.toJson()).toJson(), p.toJson());

      final undated = VehicleCareProfile.fromJson({
        'vehicleId': 'v',
        'odometerKm': 1000,
        'source': 'teleport',
      });
      expect(undated.odometerKm, isNull);
      expect(undated.source, OdometerSource.manual);
      expect(undated.isEmpty, isTrue);
    });

    test('"other" entries match reminders by name', () {
      const belt = Reminder(
        id: 'r',
        vehicleId: 'v',
        type: ServiceType.other,
        title: 'Timing belt',
      );
      expect(belt.matches(ServiceType.other, ' timing BELT '), isTrue);
      expect(belt.matches(ServiceType.other, 'Wiper blades'), isFalse);
      expect(belt.matches(ServiceType.brakes, 'Timing belt'), isFalse);
      const oil = Reminder(
        id: 'o',
        vehicleId: 'v',
        type: ServiceType.oilAndFilter,
      );
      expect(oil.matches(ServiceType.oilAndFilter, null), isTrue);
    });
  });

  group('Calendar arithmetic', () {
    test('adding months keeps the day, or the month’s last day', () {
      expect(
        CareDates.addMonths(DateTime(2026, 1, 31), 1),
        DateTime(2026, 2, 28),
      );
      expect(
        CareDates.addMonths(DateTime(2028, 1, 31), 1),
        DateTime(2028, 2, 29),
      );
      expect(
        CareDates.addMonths(DateTime(2026, 3, 31), -1),
        DateTime(2026, 2, 28),
      );
      expect(
        CareDates.addMonths(DateTime(2026, 12, 15), 1),
        DateTime(2027, 1, 15),
      );
      expect(
        CareDates.addMonths(DateTime(2026, 1, 15), -13),
        DateTime(2024, 12, 15),
      );
      expect(
        CareDates.addMonths(DateTime(2026, 5, 9), 24),
        DateTime(2028, 5, 9),
      );
    });

    test('whole days ignore the clock and daylight saving', () {
      // Sydney's clocks go forward on 5 Oct 2025 and back on 6 Apr 2025.
      expect(
        CareDates.daysBetween(
          DateTime(2025, 10, 4, 23),
          DateTime(2025, 10, 6, 1),
        ),
        2,
      );
      expect(
        CareDates.daysBetween(DateTime(2025, 4, 7), DateTime(2025, 4, 5)),
        -2,
      );
      expect(
        CareDates.daysBetween(DateTime(2026, 1, 1), DateTime(2027, 1, 1)),
        365,
      );
    });
  });

  group('Formatting', () {
    test('kilometres, money, pressures', () {
      expect(CareFormat.km(132878.9), '132,878 km');
      expect(CareFormat.distance(-622.4), '622 km');
      expect(CareFormat.money(289), r'$289');
      expect(CareFormat.money(1859.4), r'$1,859.40');
      expect(CareFormat.psi(35), '35 psi');
      expect(CareFormat.psi(35.5), '35.5 psi');
      expect(CareFormat.kpaOf(35), 241);
      expect(CareFormat.kpa(38), '262 kPa');
      expect(CareFormat.interval(10000, 12), 'Every 10,000 km or 12 months');
      expect(CareFormat.interval(null, 1), 'Every month');
      expect(CareFormat.interval(40000, 24), 'Every 40,000 km or 2 years');
      expect(CareFormat.interval(null, null), isNull);
    });

    test('typed numbers are read with or without separators', () {
      expect(CareFormat.parse('132,878'), 132878);
      expect(CareFormat.parse(' 249.95 '), 249.95);
      expect(CareFormat.parse(''), isNull);
      expect(CareFormat.parse('1.2.3'), isNull);
      expect(CareFormat.editable(132878), '132,878');
      expect(CareFormat.editable(249.5), '249.5');
      expect(CareFormat.parse(CareFormat.editable(1234567.25)), 1234567.25);
    });
  });
}

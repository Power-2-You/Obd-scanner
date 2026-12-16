import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/ai/ai_mechanic_service.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/presentation/garage/care_format.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_detail_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';

import 'app_flow_test.dart' show NoRadioGateway, settle;

// ------------------------------------------------------------------ support

// By calendar day: adding a Duration would slip an hour across daylight
// saving.
DateTime _day(DateTime now, int daysFromToday) =>
    DateTime(now.year, now.month, now.day + daysFromToday);

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

Map<String, Object?> _vehicle(
  String id, {
  required String make,
  required String model,
  int? year,
  String engine = '',
  String nickname = '',
}) => {
  'id': id,
  'make': make,
  'model': model,
  'year': year,
  'engine': engine,
  'nickname': nickname,
  'createdAt': DateTime(2025, 6, 1).toIso8601String(),
  'updatedAt': DateTime(2025, 6, 1).toIso8601String(),
};

/// A phone that has used the garage for about a year: a ute with a full
/// service history and reminders in every state (overdue rego, oil due soon,
/// the rest on track, one switched off), and a second car with only an old
/// odometer reading. Dates are relative to [now].
Future<MemoryDocumentStore> seededGarageStore({
  DateTime? now,
  bool withReminders = true,
}) async {
  final n = now ?? DateTime.now();
  final store = MemoryDocumentStore();
  await store.write('settings', {'onboardingComplete': true});
  await store.write('vehicles', {
    'items': [
      _vehicle(
        'ute',
        make: 'Toyota',
        model: 'HiLux SR5',
        year: 2019,
        engine: '2.8L turbo diesel',
        nickname: 'Work ute',
      ),
      _vehicle('mazda', make: 'Mazda', model: 'CX-5 Maxx', year: 2021),
    ],
    'activeId': 'ute',
  });
  final oilDone = CareDates.addMonths(_day(n, 12), -12);
  final regoDone = CareDates.addMonths(_day(n, -3), -12);
  Map<String, Object?> record(
    String id,
    String type,
    DateTime date, {
    double? km,
    double? cost,
    String? workshop,
    String? notes,
  }) => {
    'id': id,
    'vehicleId': 'ute',
    'type': type,
    'date': _ymd(date),
    'odometerKm': km,
    'cost': cost,
    'workshop': workshop,
    'notes': notes,
  };
  await store.write('vehicle_care', {
    'schemaVersion': 1,
    'records': [
      record(
        'battery',
        'battery',
        _day(n, -425),
        km: 115020,
        cost: 259,
        workshop: 'Battery World',
      ),
      record(
        'rego',
        'registration',
        regoDone,
        cost: 851.4,
        workshop: 'Service NSW',
      ),
      record(
        'oil',
        'oilAndFilter',
        oilDone,
        km: 123500,
        cost: 289,
        workshop: 'Smith’s Auto, Penrith',
        notes: 'Penrite 5W-30 diesel oil and a genuine filter.',
      ),
      record(
        'rotation',
        'tyreRotation',
        _day(n, -270),
        km: 125000,
        cost: 40,
        workshop: 'Tyrepower',
      ),
      record(
        'brakes',
        'brakes',
        _day(n, -210),
        km: 127400,
        cost: 420,
        workshop: 'Smith’s Auto, Penrith',
        notes: 'Front pads replaced, fluid checked.',
      ),
      record(
        'tyres',
        'tyrePressure',
        _day(n, -5),
        km: 132650,
        workshop: 'DIY with the IQ',
      ),
    ],
    'reminders': [
      if (withReminders) ...[
        {
          'id': 'r-oil',
          'vehicleId': 'ute',
          'type': 'oilAndFilter',
          'dueDate': _ymd(CareDates.addMonths(oilDone, 12)),
          'dueOdometerKm': 133500,
          'repeatMonths': 12,
          'repeatKm': 10000,
          'lastDone': _ymd(oilDone),
        },
        {
          'id': 'r-rego',
          'vehicleId': 'ute',
          'type': 'registration',
          'dueDate': _ymd(CareDates.addMonths(regoDone, 12)),
          'repeatMonths': 12,
          'lastDone': _ymd(regoDone),
        },
        {
          'id': 'r-tyres',
          'vehicleId': 'ute',
          'type': 'tyrePressure',
          'dueDate': _ymd(CareDates.addMonths(_day(n, -5), 1)),
          'repeatMonths': 1,
          'lastDone': _ymd(_day(n, -5)),
        },
        {
          'id': 'r-rotation',
          'vehicleId': 'ute',
          'type': 'tyreRotation',
          'dueOdometerKm': 135000,
          'repeatKm': 10000,
          'lastDone': _ymd(_day(n, -270)),
        },
        {
          'id': 'r-brakes',
          'vehicleId': 'ute',
          'type': 'brakes',
          'dueDate': _ymd(CareDates.addMonths(_day(n, -210), 12)),
          'dueOdometerKm': 147400,
          'repeatMonths': 12,
          'repeatKm': 20000,
          'lastDone': _ymd(_day(n, -210)),
        },
        {
          'id': 'r-battery',
          'vehicleId': 'ute',
          'type': 'battery',
          'dueDate': _ymd(CareDates.addMonths(_day(n, -425), 12)),
          'repeatMonths': 12,
          'lastDone': _ymd(_day(n, -425)),
          'enabled': false,
        },
      ],
    ],
    'profiles': [
      {
        'vehicleId': 'ute',
        'odometerKm': 132878.4,
        'odometerAt': n.subtract(const Duration(hours: 3)).toIso8601String(),
        'source': 'readFromCar',
        'tyreFrontPsi': 35,
        'tyreRearPsi': 38,
      },
      {
        'vehicleId': 'mazda',
        'odometerKm': 41250,
        'odometerAt': n.subtract(const Duration(days: 95)).toIso8601String(),
        'source': 'manual',
      },
    ],
  });
  return store;
}

/// Starts the app on [store] at phone size (as `boot` does for an empty one).
Future<AppServices> bootGarage(
  WidgetTester tester,
  MemoryDocumentStore store,
) async {
  tester.view.physicalSize = const Size(1179, 2556);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final services = await AppServices.create(
    store: store,
    gateway: NoRadioGateway(),
    aiService: const UnconfiguredAiMechanicService(),
  );
  await tester.pumpWidget(MghApp(services: services, showSplash: false));
  await tester.pump();
  return services;
}

/// A saved report for the ute from [daysAgo] days ago.
DiagnosticReport uteReport(DateTime now, {int daysAgo = 2}) => DiagnosticReport(
  id: 'report-ute-$daysAgo',
  createdAt: now.subtract(Duration(days: daysAgo)),
  dataOrigin: 'live',
  scannerName: 'Boost N’ Inflate IQ',
  vehicleId: 'ute',
  vehicle: const {
    'make': 'Toyota',
    'model': 'HiLux SR5',
    'year': 2019,
    'nickname': 'Work ute',
  },
  faultScan: FaultScanState.complete,
);

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await settle(tester, steps: 12);
}

// -------------------------------------------------------------------- tests

void main() {
  testWidgets('the garage shows each vehicle’s odometer and what is next', (
    tester,
  ) async {
    final s = await bootGarage(tester, await seededGarageStore());
    await settle(tester, steps: 4);
    await openTab(tester, 'Garage');

    expect(find.text('Work ute'), findsOneWidget);
    expect(find.text(CareFormat.km(132878)), findsOneWidget);
    expect(find.textContaining('From your car'), findsOneWidget);
    // The overdue rego leads the ute's card.
    expect(find.text('Rego'), findsOneWidget);
    // (Not the exact day count: a run that straddles midnight adds one.)
    expect(find.textContaining('Overdue by'), findsOneWidget);
    // The Mazda has no reminders and an old, typed-in odometer.
    expect(find.text('2021 Mazda CX-5 Maxx'), findsOneWidget);
    expect(find.text(CareFormat.km(41250)), findsOneWidget);
    expect(find.text('No reminders'), findsOneWidget);
    expect(s.care.recordsFor('ute'), hasLength(6));
  });

  testWidgets(
    'logging a service updates the history and reschedules its reminder',
    (tester) async {
      final s = await bootGarage(tester, await seededGarageStore());
      await settle(tester, steps: 4);
      final oil = s.care.reminderById('r-oil')!;
      expect(s.care.statusOf(oil).status, ReminderStatus.dueSoon);

      unawaited(
        VehicleDetailScreen.open(
          tester.element(find.byType(Scaffold).first),
          'ute',
        ),
      );
      await settle(tester, steps: 10);
      expect(find.text('Up next'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.text('Due soon'), findsOneWidget);

      await tester.tap(find.text('Log a service').first);
      await settle(tester, steps: 8);
      expect(find.text('Log a service'), findsWidgets);
      // Oil and filter is the default, the odometer starts from the latest
      // reading.
      expect(find.text('Oil and filter'), findsWidgets);
      expect(find.text('132,878'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, '132,878'),
        '133010',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Cost (optional)'),
        '289.50',
      );
      await tester.ensureVisible(find.text('Save service'));
      await tester.tap(find.text('Save service'));
      await settle(tester, steps: 8);

      expect(
        find.textContaining('Service saved. Oil and filter: due'),
        findsOneWidget,
      );
      final records = s.care.recordsFor('ute');
      expect(records.first.type, ServiceType.oilAndFilter);
      expect(records.first.odometerKm, 133010);
      expect(records.first.cost, 289.5);
      final after = s.care.reminderById('r-oil')!;
      expect(after.dueOdometerKm, 143010);
      expect(
        CareDates.daysBetween(after.lastDone!, DateTime.now()),
        inInclusiveRange(0, 1),
        reason: 'logged for today',
      );
      expect(s.care.statusOf(after).status, ReminderStatus.ok);
      // The odometer moved on with it, typed in this time.
      expect(s.care.profileFor('ute').odometerKm, 133010);
      expect(s.care.profileFor('ute').source, OdometerSource.manual);
      expect(find.text('Due soon'), findsNothing);
    },
  );

  testWidgets('removing a vehicle removes its care records too', (
    tester,
  ) async {
    final s = await bootGarage(tester, await seededGarageStore());
    await settle(tester, steps: 4);
    unawaited(
      VehicleDetailScreen.open(
        tester.element(find.byType(Scaffold).first),
        'ute',
      ),
    );
    await settle(tester, steps: 10);

    await tester.scrollUntilVisible(
      find.text('Remove vehicle'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Remove vehicle'));
    await settle(tester, steps: 4);
    expect(find.textContaining('service history, reminders'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await settle(tester, steps: 8);

    expect(s.vehicles.byId('ute'), isNull);
    expect(s.care.recordsFor('ute'), isEmpty);
    expect(s.care.remindersFor('ute'), isEmpty);
    expect(s.care.profileFor('ute').isEmpty, isTrue);
    // The other vehicle's records are untouched.
    expect(s.care.profileFor('mazda').odometerKm, 41250);
  });

  testWidgets('a reminder is switched off from the reminders screen', (
    tester,
  ) async {
    final s = await bootGarage(tester, await seededGarageStore());
    await settle(tester, steps: 4);
    unawaited(
      VehicleDetailScreen.open(
        tester.element(find.byType(Scaffold).first),
        'ute',
      ),
    );
    await settle(tester, steps: 10);
    await tester.tap(find.text('All reminders'));
    await settle(tester, steps: 10);

    expect(find.text('Reminders'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget); // the battery
    final rego = find.bySemanticsLabel('Remind me about Rego');
    expect(rego, findsOneWidget);
    await tester.tap(rego);
    await settle(tester, steps: 4);
    expect(s.care.reminderById('r-rego')!.enabled, isFalse);
    expect(
      s.care.upNext('ute').map((d) => d.reminder.id),
      isNot(contains('r-rego')),
    );
  });
}

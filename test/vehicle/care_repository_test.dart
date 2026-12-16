import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';

class FlakyStore extends MemoryDocumentStore {
  bool failWrites = false;
  int writes = 0;

  @override
  Future<void> write(String key, Object json) async {
    if (failWrites) throw StateError('disk full');
    writes++;
    return super.write(key, json);
  }
}

final _now = DateTime(2026, 10, 26, 9);

Future<VehicleCareRepository> _repo([DocumentStore? store]) async {
  final r = VehicleCareRepository(
    store ?? MemoryDocumentStore(),
    clock: () => _now,
  );
  await r.load();
  return r;
}

void main() {
  group('Everything is kept on the phone and read back', () {
    test('records, reminders, odometer, tyres and the prompt', () async {
      final store = MemoryDocumentStore();
      final care = await _repo(store);
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.oilAndFilter,
        date: DateTime(2026, 3, 9),
        odometerKm: 120450,
        cost: 289,
        workshop: ' Smith’s Auto ',
        notes: '  ',
      );
      await care.addReminder(
        vehicleId: 'v',
        type: ServiceType.registration,
        dueDate: DateTime(2027, 2, 1),
        repeatMonths: 12,
      );
      await care.setOdometer('v', 121000);
      await care.setTyrePressures('v', frontPsi: 35, rearPsi: 38);
      await care.dismissSetupPrompt('w');

      final again = await _repo(store);
      final r = again.recordsFor('v').single;
      expect(r.odometerKm, 120450);
      expect(r.workshop, 'Smith’s Auto');
      expect(r.notes, isNull);
      expect(again.remindersFor('v').single.type, ServiceType.registration);
      expect(again.profileFor('v').odometerKm, 121000);
      expect(again.profileFor('v').source, OdometerSource.manual);
      expect(again.profileFor('v').tyreRearPsi, 38);
      expect(again.isSetupPromptDismissed('w'), isTrue);
      expect(again.isSetupPromptDismissed('v'), isFalse);
      final raw = await store.read(VehicleCareRepository.storageKey) as Map;
      expect(raw['schemaVersion'], VehicleCareRepository.schemaVersion);
    });

    test('one unreadable item is set aside; the rest survive', () async {
      final store = MemoryDocumentStore();
      await store.write(VehicleCareRepository.storageKey, {
        'records': [
          {'id': 'a', 'vehicleId': 'v', 'type': 'brakes', 'date': '2026-01-02'},
          {'id': 'b', 'vehicleId': 'v'}, // no date
          'nonsense',
        ],
        'reminders': [
          {'id': 'r', 'vehicleId': 'v', 'type': 'battery', 'repeatMonths': 12},
        ],
        'profiles': 'not a list',
        'dismissedPrompts': ['v', 7],
      });
      final care = await _repo(store);
      expect(care.recordsFor('v').map((r) => r.id), ['a']);
      expect(care.remindersFor('v'), hasLength(1));
      expect(care.isSetupPromptDismissed('v'), isTrue);
      expect(care.quarantinedCount, 2);
      final q = await store.read('vehicle_care_quarantine') as List;
      expect(q, hasLength(2));
    });

    test('a file that is not a document starts an empty log', () async {
      final store = MemoryDocumentStore();
      await store.write(VehicleCareRepository.storageKey, [1, 2, 3]);
      final care = await _repo(store);
      expect(care.loaded, isTrue);
      expect(care.recordsFor('v'), isEmpty);
    });

    test('a failed write leaves memory matching the disk', () async {
      final store = FlakyStore();
      final care = await _repo(store);
      await care.setOdometer('v', 1000);
      store.failWrites = true;
      await expectLater(
        care.logService(
          vehicleId: 'v',
          type: ServiceType.brakes,
          date: _now,
          odometerKm: 2000,
        ),
        throwsStateError,
      );
      expect(care.recordsFor('v'), isEmpty);
      expect(care.profileFor('v').odometerKm, 1000);
      await expectLater(care.removeVehicle('v'), throwsStateError);
      expect(care.profileFor('v').odometerKm, 1000);
    });
  });

  group('Logging a service moves its reminder on', () {
    late VehicleCareRepository care;
    late Reminder oil;

    setUp(() async {
      care = await _repo();
      oil = await care.addReminder(
        vehicleId: 'v',
        type: ServiceType.oilAndFilter,
        dueDate: DateTime(2026, 11, 1),
        dueOdometerKm: 125000,
        repeatMonths: 12,
        repeatKm: 10000,
      );
    });

    test('last done, next due by date and by odometer', () async {
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.oilAndFilter,
        date: DateTime(2026, 10, 20, 15, 45),
        odometerKm: 124610,
      );
      final r = care.reminderById(oil.id)!;
      expect(r.lastDone, DateTime(2026, 10, 20));
      expect(r.dueDate, DateTime(2027, 10, 20));
      expect(r.dueOdometerKm, 134610);
      expect(care.statusOf(r).status, ReminderStatus.ok);
    });

    test('without an odometer the distance limit is left unset', () async {
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.oilAndFilter,
        date: DateTime(2026, 10, 20),
      );
      final r = care.reminderById(oil.id)!;
      expect(r.dueDate, DateTime(2027, 10, 20));
      expect(r.dueOdometerKm, isNull);
    });

    test('an older service filled in later does not move it back', () async {
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.oilAndFilter,
        date: DateTime(2026, 10, 20),
        odometerKm: 124610,
      );
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.oilAndFilter,
        date: DateTime(2025, 10, 2),
        odometerKm: 114900,
      );
      expect(care.reminderById(oil.id)!.lastDone, DateTime(2026, 10, 20));
      // Newest first.
      expect(care.recordsFor('v').map((r) => r.odometerKm), [124610, 114900]);
      // The odometer never goes back either.
      expect(care.profileFor('v').odometerKm, 124610);
    });

    test(
      'correcting the latest service follows; deleting it does not',
      () async {
        final rec = await care.logService(
          vehicleId: 'v',
          type: ServiceType.oilAndFilter,
          date: DateTime(2026, 10, 20),
          odometerKm: 124610,
        );
        await care.updateRecord(rec.copyWith(odometerKm: 124710));
        expect(care.reminderById(oil.id)!.dueOdometerKm, 134710);

        await care.deleteRecord(rec.id);
        expect(care.recordsFor('v'), isEmpty);
        expect(care.reminderById(oil.id)!.dueOdometerKm, 134710);
      },
    );

    test('other services and other vehicles leave it alone', () async {
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.brakes,
        date: DateTime(2026, 10, 20),
      );
      await care.logService(
        vehicleId: 'w',
        type: ServiceType.oilAndFilter,
        date: DateTime(2026, 10, 20),
      );
      expect(care.reminderById(oil.id)!.lastDone, isNull);
      expect(care.reminderById(oil.id)!.dueDate, DateTime(2026, 11, 1));
    });

    test('"remind me" starts a reminder from the typical interval', () async {
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.brakes,
        date: DateTime(2026, 10, 20),
        odometerKm: 124610,
        remind: true,
      );
      final brakes = care
          .remindersFor('v')
          .singleWhere((r) => r.type == ServiceType.brakes);
      expect(brakes.repeatMonths, 12);
      expect(brakes.repeatKm, 20000);
      expect(brakes.dueDate, DateTime(2027, 10, 20));
      expect(brakes.dueOdometerKm, 144610);

      // Not a second one when it already exists.
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.oilAndFilter,
        date: DateTime(2026, 10, 21),
        remind: true,
      );
      expect(care.remindersFor('v'), hasLength(2));
    });

    test('"other" reminders follow services with the same name', () async {
      final belt = await care.addReminder(
        vehicleId: 'v',
        type: ServiceType.other,
        title: 'Timing belt',
        repeatKm: 100000,
      );
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.other,
        title: 'Wiper blades',
        date: DateTime(2026, 10, 1),
        odometerKm: 120000,
      );
      expect(care.reminderById(belt.id)!.dueOdometerKm, isNull);
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.other,
        title: 'timing belt',
        date: DateTime(2026, 10, 2),
        odometerKm: 120100,
      );
      expect(care.reminderById(belt.id)!.dueOdometerKm, 220100);
    });
  });

  group('Setting up reminders', () {
    test('typical reminders use the history that is already there', () async {
      final care = await _repo();
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.registration,
        date: DateTime(2026, 2, 14),
      );
      final added = await care.addTypicalReminders('v', [
        ServiceType.registration,
        ServiceType.oilAndFilter,
        ServiceType.other,
      ]);
      expect(added.map((r) => r.type), [
        ServiceType.registration,
        ServiceType.oilAndFilter,
      ]);
      final rego = added.first;
      expect(rego.lastDone, DateTime(2026, 2, 14));
      expect(rego.dueDate, DateTime(2027, 2, 14));
      final oil = added.last;
      expect(oil.isScheduled, isFalse);
      expect(care.statusOf(oil).reason, UnknownReason.notScheduled);

      // Asking again adds nothing twice.
      final again = await care.addTypicalReminders('v', [
        ServiceType.registration,
      ]);
      expect(again, isEmpty);
    });

    test('a reminder with its own due date keeps it', () async {
      final care = await _repo();
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.battery,
        date: DateTime(2026, 1, 5),
      );
      final r = await care.addReminder(
        vehicleId: 'v',
        type: ServiceType.battery,
        dueDate: DateTime(2026, 12, 1),
        repeatMonths: 12,
      );
      expect(r.dueDate, DateTime(2026, 12, 1));
      expect(r.lastDone, DateTime(2026, 1, 5));
    });

    test('Up next: switched-on only, most pressing first, capped', () async {
      final care = await _repo();
      await care.setOdometer('v', 50000);
      Future<void> add(ServiceType t, {DateTime? due, double? km}) =>
          care.addReminder(
            vehicleId: 'v',
            type: t,
            dueDate: due,
            dueOdometerKm: km,
          );
      await add(ServiceType.brakes, due: DateTime(2027, 6, 1));
      await add(ServiceType.registration, due: DateTime(2026, 10, 20));
      await add(ServiceType.tyreRotation, km: 50600);
      await add(ServiceType.insurance);
      final off = await care.addReminder(
        vehicleId: 'v',
        type: ServiceType.battery,
        dueDate: DateTime(2026, 1, 1),
      );
      await care.setReminderEnabled(off.id, false);

      expect(care.upNext('v').map((d) => d.reminder.type), [
        ServiceType.registration,
        ServiceType.tyreRotation,
        ServiceType.insurance,
        ServiceType.brakes,
      ]);
      expect(care.upNext('v', limit: 3), hasLength(3));
      expect(care.upNext('w'), isEmpty);
    });
  });

  group('Odometer', () {
    test('a higher service odometer becomes the vehicle’s', () async {
      final care = await _repo();
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.brakes,
        date: _now,
        odometerKm: 1000,
      );
      final p = care.profileFor('v');
      expect(p.odometerKm, 1000);
      expect(p.odometerAt, _now, reason: 'logged today: read now');

      await care.logService(
        vehicleId: 'v',
        type: ServiceType.brakes,
        date: DateTime(2026, 9, 1),
        odometerKm: 1500,
      );
      expect(care.profileFor('v').odometerKm, 1500);
      expect(care.profileFor('v').odometerAt, DateTime(2026, 9, 1));
    });

    test('typing a lower one corrects it', () async {
      final care = await _repo();
      await care.setOdometer('v', 210000);
      await care.setOdometer('v', 21000);
      expect(care.profileFor('v').odometerKm, 21000);
    });
  });

  group('Removing', () {
    test('a vehicle’s records go with it; others stay', () async {
      final store = MemoryDocumentStore();
      final care = await _repo(store);
      for (final v in ['v', 'w']) {
        await care.logService(
          vehicleId: v,
          type: ServiceType.oilAndFilter,
          date: _now,
          odometerKm: 1000,
          remind: true,
        );
        await care.setTyrePressures(v, frontPsi: 33, rearPsi: 33);
        await care.dismissSetupPrompt(v);
      }
      await care.removeVehicle('v');

      final again = await _repo(store);
      expect(again.recordsFor('v'), isEmpty);
      expect(again.remindersFor('v'), isEmpty);
      expect(again.profileFor('v').isEmpty, isTrue);
      expect(again.isSetupPromptDismissed('v'), isFalse);
      expect(again.recordsFor('w'), hasLength(1));
      expect(again.remindersFor('w'), hasLength(1));
      expect(again.profileFor('w').tyreFrontPsi, 33);
    });

    test('clearing removes everything, including set-aside items', () async {
      final store = MemoryDocumentStore();
      await store.write('vehicle_care_quarantine', ['old']);
      final care = await _repo(store);
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.battery,
        date: _now,
      );
      var notified = 0;
      care.addListener(() => notified++);
      await care.clearAll();

      expect(notified, 1);
      expect(care.recordsFor('v'), isEmpty);
      expect(await store.read(VehicleCareRepository.storageKey), isNull);
      expect(await store.read('vehicle_care_quarantine'), isNull);
      expect((await _repo(store)).recordsFor('v'), isEmpty);
    });

    test('export holds everything kept, readable', () async {
      final care = await _repo();
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.battery,
        date: _now,
        cost: 259,
      );
      final out = care.exportJson();
      expect((out['records'] as List).single, containsPair('cost', 259.0));
      expect(out['schemaVersion'], VehicleCareRepository.schemaVersion);
    });
  });
}

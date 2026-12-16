import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';

import 'care_car_support.dart';

/// What the file store throws after setting a corrupt file aside.
const _setAside = StorageException(
  'Saved data was unreadable and has been reset.',
);

/// What a locked phone (or a broken disk) throws: the file is there, intact.
final _cannotOpen = StateError('Operation not permitted');

final _now = DateTime(2026, 10, 26, 9);

Map<String, Object?> _record(String id, String vehicleId) => {
  'id': id,
  'vehicleId': vehicleId,
  'type': 'oilAndFilter',
  'date': '2026-09-01',
  'odometerKm': 61000,
};

Map<String, Object?> _vehicle(String id, {String? vin}) => {
  'id': id,
  'make': 'Toyota',
  'model': 'HiLux',
  'vin': vin,
  'createdAt': DateTime(2026).toIso8601String(),
  'updatedAt': DateTime(2026).toIso8601String(),
};

Future<VehicleCareRepository> _care(DocumentStore store) async {
  final care = VehicleCareRepository(store, clock: () => _now);
  await care.load();
  return care;
}

void main() {
  group('A service log that cannot be read is never lost silently', () {
    test(
      'a corrupt file the store set aside: an empty log, said once',
      () async {
        final store = TroubledStore();
        store.readErrors[VehicleCareRepository.storageKey] = _setAside;
        final care = await _care(store);
        expect(care.loaded, isTrue);
        expect(care.loadProblem, LoadProblem.reset);
        expect(care.hasLoadNotice, isTrue);
        expect(care.recordsFor('v'), isEmpty);

        // New services are kept as usual.
        store.readErrors.clear();
        await care.logService(
          vehicleId: 'v',
          type: ServiceType.brakes,
          date: _now,
        );
        expect((await _care(store)).recordsFor('v'), hasLength(1));

        var notified = 0;
        care.addListener(() => notified++);
        care.dismissLoadNotice();
        expect(care.hasLoadNotice, isFalse);
        expect(notified, 1);
      },
    );

    test('a file that cannot be opened is never written over', () async {
      final store = TroubledStore();
      await store.write(VehicleCareRepository.storageKey, {
        'schemaVersion': 1,
        'records': [_record('kept', 'v')],
      });
      store.writes.clear();
      store.readErrors[VehicleCareRepository.storageKey] = _cannotOpen;
      final care = await _care(store);
      expect(care.loadProblem, LoadProblem.unreadable);
      expect(care.hasLoadNotice, isTrue);
      expect(care.recordsFor('v'), isEmpty);

      await expectLater(
        care.logService(vehicleId: 'v', type: ServiceType.brakes, date: _now),
        throwsA(isA<StorageException>()),
      );
      await expectLater(
        care.setOdometer('v', 1000),
        throwsA(isA<StorageException>()),
      );
      expect(await care.retryLoad(), isFalse);
      expect(store.writes, isEmpty, reason: 'the intact file is untouched');

      // Once it opens, it is read before the change is saved on top of it.
      store.readErrors.clear();
      await care.logService(
        vehicleId: 'v',
        type: ServiceType.brakes,
        date: _now,
      );
      expect(care.loadProblem, isNull);
      expect(care.hasLoadNotice, isFalse);
      final again = await _care(store);
      expect(again.recordsFor('v').map((r) => r.id), contains('kept'));
      expect(again.recordsFor('v'), hasLength(2));
    });

    test('trying again opens it', () async {
      final store = TroubledStore();
      await store.write(VehicleCareRepository.storageKey, {
        'records': [_record('kept', 'v')],
      });
      store.readErrors[VehicleCareRepository.storageKey] = _cannotOpen;
      final care = await _care(store);
      store.readErrors.clear();
      var notified = 0;
      care.addListener(() => notified++);
      expect(await care.retryLoad(), isTrue);
      expect(care.recordsFor('v').single.id, 'kept');
      expect(care.loadProblem, isNull);
      expect(notified, greaterThan(0));
    });

    test(
      'nothing read from a car is saved over a file that cannot be opened',
      () async {
        final store = TroubledStore();
        await store.write(VehicleCareRepository.storageKey, {
          'records': [_record('kept', 'v')],
        });
        store.writes.clear();
        store.readErrors[VehicleCareRepository.storageKey] = _cannotOpen;
        final care = VehicleCareRepository(
          store,
          clock: () => _now,
          odometerSaveDelay: const Duration(milliseconds: 10),
        );
        await care.load();
        final vehicles = VehicleRepository(MemoryDocumentStore());
        await vehicles.add(make: 'Toyota', model: 'HiLux');
        final connection = TestConnection();
        final live = TestLive(connection);
        care.bindScanner(
          live: live,
          connection: connection,
          vehicles: vehicles,
        );
        addTearDown(() {
          care.dispose();
          live.dispose();
        });

        connection.set(ConnectionPhase.ready);
        live.tick(48213.4);
        expect(care.carCheck, isNull);
        connection.unplug();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(store.writes, isEmpty);
      },
    );

    test('unreadable items are set aside once, not on every start', () async {
      final store = TroubledStore();
      await store.write(VehicleCareRepository.storageKey, {
        'records': [
          _record('good', 'v'),
          {'id': 'no vehicle or date'},
        ],
      });
      final first = await _care(store);
      expect(first.quarantinedCount, 1);
      expect(first.hasLoadNotice, isTrue);

      final second = await _care(store);
      expect(second.quarantinedCount, 0);
      expect(second.hasLoadNotice, isFalse);
      expect(second.recordsFor('v').single.id, 'good');
      expect(await store.read('vehicle_care_quarantine'), hasLength(1));
    });

    test('a file that is not a service log is kept aside, and said', () async {
      final store = TroubledStore();
      await store.write(VehicleCareRepository.storageKey, [1, 2, 3]);
      final care = await _care(store);
      expect(care.loadProblem, LoadProblem.reset);
      final q = await store.read('vehicle_care_quarantine') as List;
      expect((q.single as Map)['item'], [1, 2, 3]);
    });
  });

  group('A garage that cannot be read is never lost silently', () {
    test(
      'a corrupt file the store set aside: an empty garage, said once',
      () async {
        final store = TroubledStore();
        store.readErrors['vehicles'] = _setAside;
        final garage = VehicleRepository(store);
        await garage.load();
        expect(garage.loaded, isTrue);
        expect(garage.loadProblem, LoadProblem.reset);
        expect(garage.hasLoadNotice, isTrue);
        store.readErrors.clear();
        await garage.add(make: 'Mazda', model: 'CX-5');
        garage.dismissLoadNotice();
        expect(garage.hasLoadNotice, isFalse);
      },
    );

    test('a file that cannot be opened is never written over – not even by '
        'a cloud backup', () async {
      final store = TroubledStore();
      await store.write('vehicles', {
        'items': [_vehicle('ute', vin: 'MR0FB8CD3H0123456')],
        'activeId': 'ute',
      });
      store.writes.clear();
      store.readErrors['vehicles'] = _cannotOpen;
      final garage = VehicleRepository(store);
      await garage.load();
      expect(garage.loadProblem, LoadProblem.unreadable);
      expect(garage.vehicles, isEmpty);

      await expectLater(
        garage.add(make: 'Mazda', model: 'CX-5'),
        throwsA(isA<StorageException>()),
      );
      await expectLater(
        garage.mergeRemote([Vehicle.fromJson(_vehicle('from-cloud'))]),
        throwsA(isA<StorageException>()),
      );
      expect(await garage.retryLoad(), isFalse);
      expect(store.writes, isEmpty);

      store.readErrors.clear();
      await garage.add(make: 'Mazda', model: 'CX-5');
      final again = VehicleRepository(store);
      await again.load();
      expect(again.vehicles, hasLength(2));
      expect(again.byId('ute')!.vin, 'MR0FB8CD3H0123456');
      expect(again.active!.id, 'ute');
    });

    test('unreadable vehicles are set aside once', () async {
      final store = TroubledStore();
      await store.write('vehicles', {
        'items': [
          _vehicle('ute'),
          {'make': 'no id'},
        ],
      });
      final first = VehicleRepository(store);
      await first.load();
      expect(first.quarantinedCount, 1);
      final second = VehicleRepository(store);
      await second.load();
      expect(second.quarantinedCount, 0);
      expect(second.vehicles.single.id, 'ute');
      expect(await store.read('vehicles_quarantine'), hasLength(1));
    });
  });

  group('What is kept for a removed vehicle is removed with it', () {
    /// Service history for the ute and for 'gone', a vehicle no longer in
    /// the garage – [removed] when the person removed it, else only missing.
    Future<TroubledStore> seeded({bool removed = true}) async {
      final store = TroubledStore();
      await store.write(VehicleCareRepository.storageKey, {
        'schemaVersion': 1,
        'records': [_record('ute-oil', 'ute'), _record('gone-oil', 'gone')],
        'reminders': [
          {'id': 'gone-rego', 'vehicleId': 'gone', 'type': 'registration'},
        ],
        'profiles': [
          {
            'vehicleId': 'gone',
            'odometerKm': 61000,
            'odometerAt': _now.toIso8601String(),
          },
        ],
        'dismissedPrompts': ['gone', 'ute'],
      });
      await store.write('vehicle_care_quarantine', [
        {
          'at': '2026-10-01',
          'item': {'vehicleId': 'gone', 'notes': 'x'},
        },
        {
          'at': '2026-10-01',
          'item': {'vehicleId': 'ute'},
        },
        {'at': '2026-10-01', 'item': 'unreadable'},
      ]);
      await store.write('vehicles', {
        'items': [_vehicle('ute')],
        'removedIds': [if (removed) 'gone'],
      });
      return store;
    }

    test('removing vehicles drops all they had, set-aside items too', () async {
      final store = await seeded();
      final care = await _care(store);
      await care.removeVehicles({'gone'});

      final again = await _care(store);
      expect(again.recordsFor('ute').single.id, 'ute-oil');
      expect(again.recordsFor('gone'), isEmpty);
      expect(again.remindersFor('gone'), isEmpty);
      expect(again.profileFor('gone').isEmpty, isTrue);
      expect(again.isSetupPromptDismissed('gone'), isFalse);
      expect(again.isSetupPromptDismissed('ute'), isTrue);
      final q = await store.read('vehicle_care_quarantine') as List;
      expect(q, hasLength(2), reason: 'the ute’s and the unattributed one');
      expect(
        [
          for (final e in q)
            if ((e as Map)['item'] case {'vehicleId': final String id}) id,
        ],
        ['ute'],
      );
    });

    /// Starts the care log bound to [garage], as the app does.
    Future<VehicleCareRepository> start(
      TroubledStore store,
      VehicleRepository garage,
    ) async {
      final care = await _care(store);
      final connection = TestConnection();
      final live = TestLive(connection);
      care.bindScanner(live: live, connection: connection, vehicles: garage);
      addTearDown(() {
        care.dispose();
        live.dispose();
      });
      await pumpEventQueue();
      return care;
    }

    Future<VehicleRepository> garageOf(TroubledStore store) async {
      final garage = VehicleRepository(store);
      await garage.load();
      return garage;
    }

    test(
      'left behind by a failed delete, they go when the app starts',
      () async {
        final store = await seeded();
        final care = await start(store, await garageOf(store));
        expect(care.recordsFor('gone'), isEmpty);
        expect(care.recordsFor('ute'), hasLength(1));
        expect((await _care(store)).recordsFor('gone'), isEmpty);
      },
    );

    test('a vehicle only missing from the garage keeps its history', () async {
      final store = await seeded(removed: false);
      final care = await start(store, await garageOf(store));
      expect(care.recordsFor('gone'), hasLength(1));
      expect(care.remindersFor('gone'), hasLength(1));
    });

    test(
      'so does every vehicle of a garage that could not be opened',
      () async {
        final store = await seeded();
        store.readErrors['vehicles'] = _cannotOpen;
        final care = await start(store, await garageOf(store));
        expect(care.recordsFor('gone'), hasLength(1));
        expect(care.recordsFor('ute'), hasLength(1));
      },
    );

    test('and of a garage set aside as unreadable – on that start and every '
        'one after', () async {
      final store = await seeded(removed: false);
      store.readErrors['vehicles'] = _setAside;
      var care = await start(store, await garageOf(store));
      expect(care.recordsFor('ute'), hasLength(1));

      // The store renamed the file: next time the garage is just empty.
      store.readErrors.clear();
      await store.delete('vehicles');
      final garage = await garageOf(store);
      expect(garage.loadProblem, isNull);
      expect(garage.vehicles, isEmpty);
      care = await start(store, garage);
      expect(care.recordsFor('ute'), hasLength(1));
      expect((await _care(store)).recordsFor('gone'), hasLength(1));
    });

    test('and of a vehicle set aside as unreadable', () async {
      final store = await seeded(removed: false);
      await store.write('vehicles', {
        'items': [
          _vehicle('ute'),
          {'id': 'gone', 'make': 7},
        ],
      });
      var care = await start(store, await garageOf(store));
      expect(care.recordsFor('gone'), hasLength(1), reason: 'set aside now');
      care = await start(store, await garageOf(store));
      expect(care.recordsFor('gone'), hasLength(1), reason: 'set aside before');
    });

    test('nothing goes with a garage that was never loaded', () async {
      final store = await seeded();
      final care = await start(store, VehicleRepository(store));
      expect(care.recordsFor('gone'), hasLength(1));
    });

    test('the garage remembers what was removed, until it comes back from the '
        'backup', () async {
      final store = TroubledStore();
      final garage = VehicleRepository(store);
      final ute = await garage.add(make: 'Toyota', model: 'HiLux');
      final mazda = await garage.add(make: 'Mazda', model: 'CX-5');

      // A failed save forgets the removal too.
      store.writeErrors['vehicles'] = StateError('disk full');
      await expectLater(garage.remove(ute.id), throwsStateError);
      expect(garage.removedIds, isEmpty);
      store.writeErrors.clear();

      await garage.remove(ute.id);
      await garage.remove('never-in-the-garage');
      expect(garage.removedIds, {ute.id});
      expect((await garageOf(store)).removedIds, {ute.id});

      await garage.mergeRemote([ute]);
      expect(garage.byId(ute.id), isNotNull);
      expect(garage.removedIds, isEmpty);
      expect(garage.byId(mazda.id), isNotNull);
    });

    test('it remembers the latest ${VehicleRepository.maxRemembered} '
        'removals', () async {
      final store = TroubledStore();
      final garage = VehicleRepository(store);
      final ids = [
        for (var i = 0; i <= VehicleRepository.maxRemembered; i++)
          (await garage.add(make: 'Toyota', model: 'Car $i')).id,
      ];
      for (final id in ids) {
        await garage.remove(id);
      }
      expect(garage.removedIds, ids.skip(1).toSet());
    });
  });
}

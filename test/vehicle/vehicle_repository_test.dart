import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';

class FlakyStore extends MemoryDocumentStore {
  bool failWrites = false;

  @override
  Future<void> write(String key, Object json) async {
    if (failWrites) throw StateError('disk full');
    return super.write(key, json);
  }
}

Map<String, Object?> vehicleJson(String id, {String make = 'Toyota'}) => {
  'id': id,
  'make': make,
  'model': 'Corolla',
  'year': 2015,
  'engine': '',
  'nickname': '',
  'createdAt': DateTime(2026).toIso8601String(),
  'updatedAt': DateTime(2026).toIso8601String(),
};

void main() {
  group('Loading tolerates one bad vehicle', () {
    test('good vehicles survive; the bad one is quarantined', () async {
      final store = MemoryDocumentStore();
      await store.write('vehicles', {
        'items': [
          vehicleJson('a'),
          {'make': 'no id'}, // throws in fromJson
          vehicleJson('b'),
        ],
        'activeId': 'b',
      });
      final repo = VehicleRepository(store);
      await repo.load();

      expect(repo.vehicles.map((v) => v.id), ['a', 'b']);
      expect(repo.active!.id, 'b');
      expect(repo.quarantinedCount, 1);
      final q = await store.read('vehicles_quarantine') as List;
      expect((q.single as Map)['item'], {'make': 'no id'});

      // Saving afterwards keeps both good vehicles.
      await repo.add(make: 'Mazda', model: '3');
      final again = VehicleRepository(store);
      await again.load();
      expect(again.vehicles, hasLength(3));
    });

    test(
      'files without schemaVersion still load; new files have one',
      () async {
        final store = MemoryDocumentStore();
        await store.write('vehicles', {
          'items': [vehicleJson('a')],
          'activeId': 'a',
        });
        final repo = VehicleRepository(store);
        await repo.load();
        expect(repo.vehicles.single.id, 'a');

        await repo.setActive('a');
        final raw = await store.read('vehicles') as Map;
        expect(raw['schemaVersion'], VehicleRepository.schemaVersion);
      },
    );
  });

  group('A failed write leaves memory matching the disk', () {
    test('add rolls back', () async {
      final store = FlakyStore();
      final repo = VehicleRepository(store);
      await repo.add(make: 'Toyota', model: 'Corolla');
      store.failWrites = true;
      await expectLater(repo.add(make: 'Mazda', model: '3'), throwsStateError);
      expect(repo.vehicles.map((v) => v.make), ['Toyota']);
    });

    test(
      'remove and setActive roll back, including the active vehicle',
      () async {
        final store = FlakyStore();
        final repo = VehicleRepository(store);
        final a = await repo.add(make: 'Toyota', model: 'Corolla');
        final b = await repo.add(make: 'Mazda', model: '3');
        expect(repo.active!.id, a.id);

        store.failWrites = true;
        await expectLater(repo.setActive(b.id), throwsStateError);
        expect(repo.active!.id, a.id);
        await expectLater(repo.remove(a.id), throwsStateError);
        expect(repo.vehicles, hasLength(2));
        expect(repo.active!.id, a.id);
      },
    );

    test('update rolls back', () async {
      final store = FlakyStore();
      final repo = VehicleRepository(store);
      final a = await repo.add(make: 'Toyota', model: 'Corolla');
      store.failWrites = true;
      await expectLater(
        repo.update(a.copyWith(make: 'Changed')),
        throwsStateError,
      );
      expect(repo.byId(a.id)!.make, 'Toyota');
    });
  });
}

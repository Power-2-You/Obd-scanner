import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_result.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_store.dart';

import '../transport/fake_ble.dart';

/// Counts writes, to show that nothing is written when nothing changes.
class _Store extends MemoryDocumentStore {
  final List<String> writes = [];

  @override
  Future<void> write(String key, Object json) {
    writes.add(key);
    return super.write(key, json);
  }
}

BatteryTestResult _result(String id, String? vehicleId) => BatteryTestResult(
  id: id,
  testedAt: DateTime(2026, 10, 20),
  simulated: false,
  vehicleId: vehicleId,
  resting: const RestingReading(
    volts: 12.6,
    source: VoltageSource.port,
    samples: 12,
  ),
);

Map<String, Object?> _vehicle(String id) => {
  'id': id,
  'make': 'Toyota',
  'model': 'HiLux',
  'createdAt': DateTime(2026).toIso8601String(),
  'updatedAt': DateTime(2026).toIso8601String(),
};

/// Removing a vehicle removes its battery tests. When that failed at the
/// time (or the app closed in between), they go at the next start – only
/// for vehicles the person removed, never for one that is merely missing.
void main() {
  Future<_Store> seeded({required List<String> removed}) async {
    final store = _Store();
    await store.write(BatteryTestStore.key, {
      'schemaVersion': BatteryTestStore.schemaVersion,
      'items': [
        _result('kept', 'ute').toJson(),
        _result('left-behind', 'gone').toJson(),
        _result('missing', 'lost').toJson(),
        _result('no-car', null).toJson(),
        // An entry this version can't read, for the removed vehicle.
        {'id': 'future', 'vehicleId': 'gone', 'format': 99},
      ],
    });
    await store.write('vehicles', {
      'items': [_vehicle('ute')],
      'removedIds': removed,
    });
    store.writes.clear();
    return store;
  }

  Future<AppServices> start(_Store store) async {
    final s = await AppServices.create(
      store: store,
      gateway: FakeBleGateway(services: const []),
    );
    addTearDown(s.dispose);
    await pumpEventQueue();
    return s;
  }

  test('a removed vehicle’s results go at the next start', () async {
    final store = await seeded(removed: ['gone']);
    final s = await start(store);
    expect(
      s.batteryTests.all.map((r) => r.id),
      unorderedEquals(['kept', 'missing', 'no-car']),
    );
    // On the phone too, including the entry this version can't read.
    final saved = await store.read(BatteryTestStore.key) as Map;
    final ids = [for (final i in saved['items'] as List) (i as Map)['id']];
    expect(ids, unorderedEquals(['kept', 'missing', 'no-car']));
  });

  test('a vehicle that is only missing keeps its results, and nothing is '
      'written', () async {
    final store = await seeded(removed: []);
    final s = await start(store);
    expect(s.batteryTests.all, hasLength(4));
    expect(store.writes, isNot(contains(BatteryTestStore.key)));
  });

  test(
    'a removed vehicle that is back in the garage keeps its results',
    () async {
      final store = await seeded(removed: ['ute']);
      final s = await start(store);
      expect(s.batteryTests.all.map((r) => r.id), contains('kept'));
      expect(store.writes, isNot(contains(BatteryTestStore.key)));
    },
  );
}

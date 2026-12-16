import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_controller.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_store.dart';

import 'battery_test_logic_test.dart' show Rig, fastClock;

/// The phone's copy of the results, with reads that fail on demand.
class _FlakyDisk implements DocumentStore {
  final MemoryDocumentStore inner = MemoryDocumentStore();

  /// Reads still to fail, each with [error].
  int failReads = 0;
  Object error = const FileSystemException('Locked', 'battery_tests.json');

  @override
  Future<Object?> read(String key) async {
    if (failReads > 0) {
      failReads--;
      throw error;
    }
    return inner.read(key);
  }

  @override
  Future<void> write(String key, Object json) => inner.write(key, json);

  @override
  Future<void> delete(String key) => inner.delete(key);
}

BatteryTestResult _result(String id, String? vehicle, DateTime at) =>
    BatteryTestResult(
      id: id,
      testedAt: at,
      simulated: false,
      vehicleId: vehicle,
      resting: const RestingReading(
        volts: 12.6,
        source: VoltageSource.port,
        samples: 8,
      ),
    );

void main() {
  test('a read that fails during a save keeps every saved result, and the '
      'save says it failed', () async {
    final disk = _FlakyDisk();
    final store = BatteryTestStore(disk);
    for (var i = 0; i < 5; i++) {
      await store.save(_result('$i', 'v', DateTime(2026, 1, i + 1)));
    }
    disk.failReads = 1;
    await expectLater(
      store.save(_result('new', 'v', DateTime(2026, 2, 1))),
      throwsA(isA<FileSystemException>()),
    );
    expect(store.all.map((r) => r.id), ['4', '3', '2', '1', '0']);

    final again = BatteryTestStore(disk.inner);
    await again.load();
    expect(again.all.map((r) => r.id), ['4', '3', '2', '1', '0']);

    // Once reads work again, so do saves – on top of what was kept.
    await store.save(_result('new', 'v', DateTime(2026, 2, 1)));
    await again.load();
    expect(again.all.map((r) => r.id), ['new', '4', '3', '2', '1', '0']);
  });

  test('a load that fails keeps what is shown, says so, and writes nothing '
      'until a read succeeds', () async {
    final disk = _FlakyDisk();
    final store = BatteryTestStore(disk);
    await store.save(_result('a', 'v', DateTime(2026, 1, 1)));
    disk.failReads = 2;
    await store.load();
    expect(store.readFailed, isTrue);
    expect(store.all.map((r) => r.id), ['a'], reason: 'still shown');
    await expectLater(store.delete('a'), throwsA(isA<FileSystemException>()));
    expect(await disk.inner.read(BatteryTestStore.key), isNotNull);
    await store.load();
    expect(store.readFailed, isFalse);
    expect(store.all.map((r) => r.id), ['a']);
  });

  test(
    'a file the store found corrupt (already set aside) starts afresh',
    () async {
      final disk = _FlakyDisk()
        ..failReads = 1
        ..error = const StorageException(
          'Saved data was unreadable and has been reset.',
        );
      final store = BatteryTestStore(disk);
      await store.save(_result('fresh', null, DateTime(2026, 3, 1)));
      expect(store.all.map((r) => r.id), ['fresh']);
      expect(store.readFailed, isFalse);
    },
  );

  test('entries this version can’t read are kept through every change, and '
      'leave only with their vehicle, their id or clear-all', () async {
    final disk = MemoryDocumentStore();
    // Saved by a later version in a shape this one can't parse.
    final utesLater = {
      'id': 'later-1',
      'vehicleId': 'ute',
      'testedAt': 'in a later format',
      'crank': {'lowest': 'a later format too'},
    };
    final carsLater = {
      'id': 'later-2',
      'vehicleId': 'car',
      'testedAt': 'in a later format',
    };
    await disk.write(BatteryTestStore.key, {
      'schemaVersion': 1,
      'items': [
        'junk',
        utesLater,
        carsLater,
        _result('ok', 'ute', DateTime(2026, 5, 1)).toJson(),
      ],
    });
    final store = BatteryTestStore(disk, maxPerVehicle: 1);
    await store.load();
    expect(store.all.map((r) => r.id), ['ok']);
    expect(store.unreadable, 3);

    Future<List<Object?>> items() async =>
        ((await disk.read(BatteryTestStore.key))! as Map)['items'] as List;

    // A save – trimming to one result per vehicle – keeps them as they were.
    await store.save(_result('new', 'ute', DateTime(2026, 6, 1)));
    expect(store.all.map((r) => r.id), ['new']);
    final afterSave = await items();
    expect(afterSave, contains('junk'));
    expect(afterSave, contains(equals(utesLater)));
    expect(afterSave, contains(equals(carsLater)));

    // Removing a vehicle takes its unreadable entries with it.
    await store.removeVehicle('ute');
    expect(store.all, isEmpty);
    final afterRemove = await items();
    expect(afterRemove, isNot(contains(equals(utesLater))));
    expect(afterRemove, contains(equals(carsLater)));
    expect(store.unreadable, 2);

    // So does deleting one by its id.
    await store.delete('later-2');
    expect(await items(), ['junk']);
    expect(store.unreadable, 1);

    await store.clearAll();
    expect(await disk.read(BatteryTestStore.key), isNull);
    expect(store.unreadable, 0);
  });

  test('a document in a layout this version doesn’t know is never written '
      'over', () async {
    final disk = MemoryDocumentStore();
    final later = {
      'schemaVersion': 2,
      'results': [
        {'id': 'x'},
      ],
    };
    await disk.write(BatteryTestStore.key, later);
    final store = BatteryTestStore(disk);
    await store.load();
    expect(store.readFailed, isTrue);
    expect(store.all, isEmpty);
    await expectLater(
      store.save(_result('new', null, DateTime(2026, 7, 1))),
      throwsA(isA<FormatException>()),
    );
    expect(await disk.read(BatteryTestStore.key), later);
  });

  test('the finished test says it couldn’t be kept, and nothing saved before '
      'is lost', () async {
    final rig = await Rig.connect(SimulationScenario.healthyDriving);
    addTearDown(rig.close);
    final disk = _FlakyDisk();
    final store = BatteryTestStore(disk);
    addTearDown(store.dispose);
    await store.save(_result('earlier', null, DateTime(2026, 1, 1)));
    final t = BatteryTestController(
      connection: rig.connection,
      live: rig.live,
      store: store,
      clock: fastClock(),
      restingWindow: const Duration(seconds: 2),
      samplePace: const Duration(milliseconds: 10),
    );
    addTearDown(t.dispose);
    t.begin();
    await t.measure();
    expect(t.resting, isNotNull);
    disk.failReads = 1;
    final r = await t.finish();
    expect(r, isNotNull);
    expect(t.saveFailed, isTrue);
    final again = BatteryTestStore(disk.inner);
    await again.load();
    expect(again.all.map((x) => x.id), ['earlier']);
  });
}

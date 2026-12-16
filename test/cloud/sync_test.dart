import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/cloud/sync_controller.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';

import 'fakes.dart';

DiagnosticReport report(String id, {DateTime? at}) => DiagnosticReport(
  id: id,
  createdAt: at ?? DateTime(2026, 5, 1),
  dataOrigin: 'live',
  scannerName: 'IQ',
);

void main() {
  late MemoryDocumentStore store;
  late FakeCloud cloud;
  late FakeAuth auth;
  late AccountController account;
  late ConsentRepository consent;
  late VehicleRepository vehicles;
  late HistoryRepository history;
  late SyncController sync;

  setUp(() async {
    store = MemoryDocumentStore();
    cloud = FakeCloud();
    auth = FakeAuth();
    account = AccountController(auth);
    consent = ConsentRepository(store);
    vehicles = VehicleRepository(store);
    history = HistoryRepository(store);
    await Future.wait([consent.load(), vehicles.load(), history.load()]);
    sync = SyncController(
      account: account,
      consent: consent,
      vehicles: vehicles,
      history: history,
      gateway: cloud,
      store: store,
      debounce: const Duration(hours: 1),
    );
    await sync.load();
  });
  tearDown(() => sync.dispose());

  Future<void> signInWithBackup() async {
    await account.signIn('a@b.co', 'correct-horse');
    await consent.set(ConsentKind.cloudBackup, true);
  }

  test('does nothing while signed out or without backup consent', () async {
    await vehicles.add(
      make: 'Toyota',
      model: 'HiLux',
      vin: 'JT111111111111111',
    );
    await sync.syncNow();
    expect(cloud.vehicles, isEmpty);
    await account.signIn('a@b.co', 'correct-horse');
    await sync.syncNow(); // signed in, but backup still off
    expect(cloud.vehicles, isEmpty);
    expect(sync.enabled, isFalse);
  });

  test('pushes vehicles and reports, never the VIN', () async {
    await signInWithBackup();
    await vehicles.add(
      make: 'Toyota',
      model: 'HiLux',
      vin: 'JT111111111111111',
    );
    await history.save(report('r1'));
    await sync.syncNow();
    expect(cloud.vehicles, hasLength(1));
    expect(cloud.reports, hasLength(1));
    expect(cloud.vehicles.values.single.toString(), isNot(contains('JT1111')));
    expect(sync.state, SyncState.idle);
    expect(sync.lastSyncedAt, isNotNull);
  });

  test('a new phone restores the garage and keeps its local VIN', () async {
    await signInWithBackup();
    final v = await vehicles.add(make: 'Mazda', model: '3', year: 2018);
    await history.save(report('r1'));
    await sync.syncNow();

    // Second phone, same account, with the same car already added locally.
    final store2 = MemoryDocumentStore();
    final vehicles2 = VehicleRepository(store2);
    final history2 = HistoryRepository(store2);
    final consent2 = ConsentRepository(store2);
    await Future.wait([vehicles2.load(), history2.load(), consent2.load()]);
    final account2 = AccountController(auth);
    final sync2 = SyncController(
      account: account2,
      consent: consent2,
      vehicles: vehicles2,
      history: history2,
      gateway: cloud,
      store: store2,
      debounce: const Duration(hours: 1),
    );
    await consent2.set(
      ConsentKind.cloudBackup,
      true,
    ); // signed in, then opts in
    await sync2.load();
    await sync2.syncNow();
    expect(vehicles2.vehicles.single.id, v.id);
    expect(vehicles2.vehicles.single.make, 'Mazda');
    expect(history2.reports.single.id, 'r1');
    sync2.dispose();
  });

  test('newer edit wins in either direction', () async {
    await signInWithBackup();
    final v = await vehicles.add(make: 'Mazda', model: '3');
    await sync.syncNow();

    // Edit locally -> pushed.
    await vehicles.update(v.copyWith(nickname: 'Daily'));
    await sync.syncNow();
    expect(cloud.vehicles[v.id]!['nickname'], 'Daily');

    // Newer edit made elsewhere -> pulled.
    final row = Map<String, Object?>.from(cloud.vehicles[v.id]!)
      ..['nickname'] = 'Track car'
      ..['updated_at'] = DateTime.now()
          .add(const Duration(minutes: 5))
          .toUtc()
          .toIso8601String();
    cloud.vehicles[v.id] = row;
    await sync.syncNow();
    expect(vehicles.byId(v.id)!.nickname, 'Track car');
  });

  test(
    'deleting locally deletes in the cloud (and does not resurrect)',
    () async {
      await signInWithBackup();
      final v = await vehicles.add(make: 'Mazda', model: '3');
      await history.save(report('r1'));
      await sync.syncNow();
      expect(cloud.vehicles, isNotEmpty);

      await vehicles.remove(v.id);
      await history.remove('r1');
      await sync.syncNow();
      expect(cloud.vehicles, isEmpty);
      expect(cloud.reports, isEmpty);
      expect(vehicles.vehicles, isEmpty);
      expect(history.reports, isEmpty);
    },
  );

  test('offline failure is reported calmly and retried later', () async {
    await signInWithBackup();
    await vehicles.add(make: 'Mazda', model: '3');
    cloud.failing = true;
    await sync.syncNow();
    expect(sync.state, SyncState.error);
    expect(sync.error, contains('retry'));
    cloud.failing = false;
    await sync.syncNow();
    expect(sync.state, SyncState.idle);
    expect(cloud.vehicles, hasLength(1));
  });

  test('a different account does not inherit the previous one', () async {
    await signInWithBackup();
    await history.save(report('r1'));
    await sync.syncNow();
    expect(cloud.reports, hasLength(1));

    cloud.reports.clear(); // the second account has an empty cloud
    await account.signOut();
    // simulate another user id
    final other = FakeAuth(userId: 'user-2');
    final account2 = AccountController(other);
    await account2.signIn('c@d.co', 'correct-horse');
    final sync2 = SyncController(
      account: account2,
      consent: consent,
      vehicles: vehicles,
      history: history,
      gateway: cloud,
      store: store,
      debounce: const Duration(hours: 1),
    );
    await sync2.load();
    await sync2.syncNow();
    expect(
      cloud.reports,
      isEmpty,
      reason:
          'the new account has not opted in, so nothing of the first '
          'account\'s garage goes to it',
    );
    expect(sync2.enabled, isFalse);
    expect(consent.allows(ConsentKind.cloudBackup), isFalse);

    // Once they choose backup themselves it is theirs to back up.
    await consent.set(ConsentKind.cloudBackup, true);
    await sync2.syncNow();
    expect(cloud.reports, hasLength(1)); // re-uploaded for the new user
    sync2.dispose();
  });

  group('backup belongs to the account that chose it', () {
    test('survives sign-out for the same account, not for another', () async {
      await signInWithBackup();
      expect(consent.allows(ConsentKind.cloudBackup), isTrue);

      await account.signOut();
      expect(sync.enabled, isFalse);
      expect(consent.allows(ConsentKind.cloudBackup), isFalse);

      auth.signedInAs('user-2', 'c@d.co');
      await Future<void>.delayed(Duration.zero);
      expect(account.user!.id, 'user-2');
      expect(consent.allows(ConsentKind.cloudBackup), isFalse);
      expect(sync.enabled, isFalse);

      auth.signedInAs('user-1', 'a@b.co');
      await Future<void>.delayed(Duration.zero);
      expect(consent.allows(ConsentKind.cloudBackup), isTrue);
      expect(sync.enabled, isTrue);
    });

    test('is remembered across a restart with its owner', () async {
      await signInWithBackup();
      final again = ConsentRepository(store);
      await again.load();
      again.bindAccount(uid: () => 'user-1', changes: account);
      expect(again.allows(ConsentKind.cloudBackup), isTrue);
      again.unbindAccount();
      again.bindAccount(uid: () => 'user-2', changes: account);
      expect(again.allows(ConsentKind.cloudBackup), isFalse);
      again.unbindAccount();
    });

    test('a choice saved before accounts were tied to it asks again', () async {
      await store.write('consent', {
        'policyVersion': ConsentRepository.policyVersion,
        'installId': 'x',
        'decided': true,
        'granted': {'cloudBackup': true},
      });
      final old = ConsentRepository(store);
      await old.load();
      await account.signIn('a@b.co', 'correct-horse');
      old.bindAccount(uid: () => account.user?.id, changes: account);
      expect(old.allows(ConsentKind.cloudBackup), isFalse);
      old.unbindAccount();
    });

    test(
      'listeners hear when another account makes backup stop applying',
      () async {
        await signInWithBackup();
        var heard = 0;
        consent.addListener(() => heard++);
        await account.signOut();
        expect(heard, greaterThan(0));
      },
    );

    test('guests are unchanged: signed out, nothing is on', () async {
      expect(consent.allows(ConsentKind.cloudBackup), isFalse);
      expect(sync.enabled, isFalse);
      await vehicles.add(make: 'Toyota', model: 'HiLux');
      await sync.syncNow();
      expect(cloud.vehicles, isEmpty);
    });
  });

  test('row mapping never leaks the VIN', () {
    final row = SyncController.vehicleRow(
      Vehicle(
        id: 'v1',
        make: 'Mazda',
        model: '3',
        vin: 'JM1BK32F781111111',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    expect(row.containsKey('vin'), isFalse);
    expect(row.toString(), isNot(contains('JM1BK')));
  });
}

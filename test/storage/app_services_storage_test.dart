import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../transport/fake_ble.dart';

void main() {
  test(
    'if storage cannot be opened the app runs on memory and says so once',
    () async {
      final s = await AppServices.create(
        storeFactory: () async =>
            throw const FileSystemException('Cannot open documents directory'),
        gateway: FakeBleGateway(services: const []),
      );
      addTearDown(s.dispose);

      expect(s.usingTemporaryStorage, isTrue);
      expect(s.takeStorageNotice(), isTrue); // the UI may tell the user…
      expect(s.takeStorageNotice(), isFalse); // …once

      // The app is usable: things can be saved for this session.
      await s.vehicles.add(make: 'Toyota', model: 'Corolla');
      expect(s.vehicles.vehicles, hasLength(1));
    },
  );

  test('with working storage there is no notice', () async {
    final s = await AppServices.create(
      storeFactory: () async => MemoryDocumentStore(),
      gateway: FakeBleGateway(services: const []),
    );
    addTearDown(s.dispose);
    expect(s.usingTemporaryStorage, isFalse);
    expect(s.takeStorageNotice(), isFalse);
  });

  test('an injected store is used as given', () async {
    final s = await AppServices.create(
      store: MemoryDocumentStore(),
      gateway: FakeBleGateway(services: const []),
    );
    addTearDown(s.dispose);
    expect(s.usingTemporaryStorage, isFalse);
  });
}

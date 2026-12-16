import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/storage/file_document_store.dart';

void main() {
  late Directory dir;
  late FileDocumentStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mgh_store_test');
    store = FileDocumentStore(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('overlapping writes to one key all complete; the last one wins', () async {
    // Fired without awaiting in between, like two saves from different screens.
    final writes = [
      for (var i = 0; i < 25; i++) store.write('reports', {'n': i}),
    ];
    await Future.wait(writes); // none may throw
    expect(await store.read('reports'), {'n': 24});
  });

  test('no temp files are left behind', () async {
    await Future.wait([
      for (var i = 0; i < 10; i++) store.write('vehicles', {'n': i}),
    ]);
    final names = dir.listSync().map((e) => e.path.split('/').last).toList();
    expect(names, ['vehicles.json']);
  });

  test('different keys do not interfere', () async {
    await Future.wait([
      store.write('reports', [1, 2, 3]),
      store.write('vehicles', {'a': 1}),
    ]);
    expect(await store.read('reports'), [1, 2, 3]);
    expect(await store.read('vehicles'), {'a': 1});
  });

  test('a failed write does not block the next one for that key', () async {
    // A directory where the key's file should be makes the rename fail.
    Directory('${dir.path}/blocked.json').createSync();
    await expectLater(store.write('blocked', {'x': 1}), throwsA(anything));
    Directory('${dir.path}/blocked.json').deleteSync();
    await store.write('blocked', {'x': 2});
    expect(await store.read('blocked'), {'x': 2});
    expect(
      dir.listSync().any((e) => e.path.endsWith('.tmp')),
      isFalse,
      reason: 'the failed write cleaned up its temp file',
    );
  });

  test('delete is ordered after earlier writes', () async {
    final w = store.write('reports', {'n': 1});
    final d = store.delete('reports');
    await Future.wait([w, d]);
    expect(await store.read('reports'), isNull);
  });
}

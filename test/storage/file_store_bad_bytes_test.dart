import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/storage/file_document_store.dart';

/// A saved file whose bytes aren't valid text is set aside like one that
/// isn't valid JSON, so it can never block later saves.
void main() {
  late Directory dir;
  late FileDocumentStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('mgh_store_bytes');
    store = FileDocumentStore(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  List<String> names() => [
    for (final e in dir.listSync()) e.path.split('/').last,
  ];

  test('bad UTF-8 is set aside and reported as unreadable', () async {
    File('${dir.path}/battery_tests.json').writeAsBytesSync([0xFF, 0xFE]);
    await expectLater(
      store.read('battery_tests'),
      throwsA(isA<StorageException>()),
    );
    expect(names(), isNot(contains('battery_tests.json')));
    expect(
      names().where((n) => n.startsWith('battery_tests.json.corrupt-')),
      hasLength(1),
    );
    // Nothing is left in the way: the next read starts empty and saves work.
    expect(await store.read('battery_tests'), isNull);
    await store.write('battery_tests', {'items': <Object>[]});
    expect(await store.read('battery_tests'), {'items': <Object>[]});
  });

  test('text in any language still reads back', () async {
    await store.write('settings', {'nickname': 'Ute – “Bluey” 🚙 车'});
    expect(await store.read('settings'), {'nickname': 'Ute – “Bluey” 🚙 车'});
  });
}

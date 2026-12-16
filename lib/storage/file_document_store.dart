import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../core/errors/app_exception.dart';
import 'document_store.dart';
import 'serial_queue.dart';

/// JSON files in the app's private Documents directory (included in the
/// user's encrypted iCloud/iTunes device backup, never shared with other apps).
class FileDocumentStore implements DocumentStore {
  FileDocumentStore(this._dir);

  final Directory _dir;

  // Writes to one key are applied strictly in order, each through its own
  // temp file, so overlapping saves can neither lose an update nor trip over
  // a shared temp file.
  final Map<String, SerialQueue> _queues = {};
  int _tmpCounter = 0;

  SerialQueue _queue(String key) => _queues.putIfAbsent(key, SerialQueue.new);

  static final RegExp _safeKey = RegExp(r'^[a-z0-9_\-]+$');

  File _file(String key) {
    if (!_safeKey.hasMatch(key)) {
      throw StorageException('Invalid storage key', detail: key);
    }
    return File('${_dir.path}/$key.json');
  }

  @override
  Future<Object?> read(String key) async {
    final f = _file(key);
    if (!await f.exists()) return null;
    try {
      // Decoded here, not by readAsString: bad UTF-8 is then a
      // FormatException, set aside like bad JSON, instead of a file error
      // that would leave a corrupt file blocking every later save.
      return jsonDecode(utf8.decode(await f.readAsBytes()));
    } on FormatException catch (e) {
      // Keep the corrupt file for support, start fresh.
      await f.rename(
        '${f.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}',
      );
      throw StorageException(
        'Saved data was unreadable and has been reset.',
        detail: '$key: $e',
      );
    }
  }

  @override
  Future<void> write(String key, Object json) async {
    final f = _file(key);
    final text = jsonEncode(json);
    await _queue(key).run(() async {
      final tmp = File(
        '${f.path}.${DateTime.now().microsecondsSinceEpoch}.${_tmpCounter++}.tmp',
      );
      try {
        await tmp.writeAsString(text, flush: true);
        await tmp.rename(f.path); // atomic replace
      } catch (_) {
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
        rethrow;
      }
    });
  }

  @override
  Future<void> delete(String key) async {
    final f = _file(key);
    await _queue(key).run(() async {
      if (await f.exists()) await f.delete();
    });
  }
}

Future<DocumentStore> createPlatformDocumentStore() async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/mgh_iq');
  if (!await dir.exists()) await dir.create(recursive: true);
  return FileDocumentStore(dir);
}

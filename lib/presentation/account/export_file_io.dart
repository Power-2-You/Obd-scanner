import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Where the temporary export folder goes. Replaced in tests.
@visibleForTesting
Future<String> Function() exportRoot = () async =>
    (await getTemporaryDirectory()).path;

/// Writes [bytes] to a private temporary file called [name], hands it to
/// [use] (the share sheet) and deletes it afterwards, so no extra copy of the
/// person's data is left behind on the phone.
Future<void> withExportFile(
  Uint8List bytes,
  String name,
  Future<void> Function(XFile file) use,
) async {
  final dir = Directory('${await exportRoot()}/data_export');
  // A copy left by a share the app was closed during goes first.
  if (dir.existsSync()) await dir.delete(recursive: true);
  await dir.create(recursive: true);
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  try {
    await use(XFile(file.path, mimeType: 'application/json', name: name));
  } finally {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }
}

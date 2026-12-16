import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Writes [bytes] to a private temporary file called [name], hands it to
/// [use] (the share sheet) and deletes it afterwards, so no copy of the
/// report is left behind on the phone.
Future<void> withPdfFile(
  Uint8List bytes,
  String name,
  Future<void> Function(XFile file) use,
) async {
  final root = await getTemporaryDirectory();
  final dir = Directory('${root.path}/report_share');
  // A copy left by a share the app was closed during goes first.
  if (dir.existsSync()) await dir.delete(recursive: true);
  await dir.create(recursive: true);
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  try {
    await use(XFile(file.path, mimeType: 'application/pdf', name: name));
  } finally {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }
}

import 'dart:convert';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import 'export_file_stub.dart'
    if (dart.library.io) 'export_file_io.dart'
    show withExportFile;

/// Hands "Export my data" to the iOS share sheet as a JSON file, so it can be
/// saved to Files or attached to an email instead of arriving as a long paste
/// of text. Nothing is uploaded by the app: where the file goes is the
/// person's choice in the share sheet.
abstract final class DataExport {
  static const subject = 'My Garage Hero IQ – my data';

  /// "my-garage-hero-data-2026-10-27.json", dated in the phone's own time.
  static String fileNameFor(DateTime when) =>
      'my-garage-hero-data-${DateFormat('yyyy-MM-dd').format(when)}.json';

  /// Replaces the share sheet in tests; receives exactly what would be
  /// shared.
  @visibleForTesting
  static Future<void> Function(ShareParams params)? debugShare;

  /// Shares [data] as one indented JSON file. Throws if the file cannot be
  /// written or the share sheet cannot open, so the caller can say so.
  static Future<void> share(
    Map<String, Object?> data, {
    Rect? origin,
    DateTime? now,
  }) async {
    final bytes = Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent('  ').convert(data)),
    );
    final name = fileNameFor(now ?? DateTime.now());
    final hook = debugShare;
    if (hook != null) {
      return hook(
        ShareParams(
          files: [
            XFile.fromData(bytes, mimeType: 'application/json', name: name),
          ],
          fileNameOverrides: [name],
          subject: subject,
          sharePositionOrigin: origin,
        ),
      );
    }
    await withExportFile(
      bytes,
      name,
      (file) => SharePlus.instance.share(
        ShareParams(
          files: [file],
          subject: subject,
          sharePositionOrigin: origin,
        ),
      ),
    );
  }
}

import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// On the web preview there is no file system: the bytes are handed over
/// directly and the browser decides what to do with them.
Future<void> withExportFile(
  Uint8List bytes,
  String name,
  Future<void> Function(XFile file) use,
) => use(XFile.fromData(bytes, mimeType: 'application/json', name: name));

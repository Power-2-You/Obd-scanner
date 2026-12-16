import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// iOS Simulator: options come from `Documents/preview.json` in the app's
/// container, e.g. `{"screen": "faults", "scenario": "checkEngine"}`.
/// (Simulator launches do not pass environment variables through to Dart.)
Future<Map<String, String>> previewParameters() async {
  try {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/preview.json');
    if (!file.existsSync()) return const {};
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return json.map((k, v) => MapEntry(k, '$v'));
  } on Object {
    return const {};
  }
}

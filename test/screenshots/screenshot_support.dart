import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Screenshot tests render real screens to PNG files so a person (or an
/// agent) can look at a layout without a phone or simulator. They are skipped
/// in normal test runs; run them with
///
///   flutter test test/screenshots --dart-define=SCREENSHOTS=true
///
/// and open the files in `build/screenshots/`. Text uses Roboto from the
/// Flutter SDK (the iPhone uses San Francisco), so letter shapes differ
/// slightly from the device; spacing, colour and layout are faithful.
const bool screenshotsEnabled = bool.fromEnvironment('SCREENSHOTS');

/// Pass as `skip:` so the tests only run when screenshots were asked for.
const bool skipScreenshots = !screenshotsEnabled;

bool _fontsLoaded = false;

/// Loads Roboto (every weight) and the Material icon font from the SDK cache,
/// replacing the blocky test font.
Future<void> loadScreenshotFonts() async {
  if (_fontsLoaded) return;
  final fonts = _materialFontsDir();
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      final bytes = File('${fonts.path}/$f').readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  const roboto = [
    'Roboto-Thin.ttf',
    'Roboto-Light.ttf',
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Black.ttf',
  ];
  await family('Roboto', roboto);
  final barlow = FontLoader('Barlow Semi Condensed');
  for (final w in ['Medium', 'SemiBold', 'Bold']) {
    final bytes = File('assets/fonts/BarlowSemiCondensed-$w.ttf')
        .readAsBytesSync();
    barlow.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await barlow.load();
  await family('MaterialIcons', ['MaterialIcons-Regular.otf']);
  _fontsLoaded = true;
}

Directory _materialFontsDir() {
  // flutter_tester lives in <sdk>/bin/cache/artifacts/engine/<platform>/.
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 6; i++) {
    final candidate = Directory('${dir.path}/artifacts/material_fonts');
    if (candidate.existsSync()) return candidate;
    final sibling = Directory('${dir.path}/material_fonts');
    if (sibling.existsSync()) return sibling;
    dir = dir.parent;
  }
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final d = Directory('$root/bin/cache/artifacts/material_fonts');
    if (d.existsSync()) return d;
  }
  throw StateError('Could not find the Flutter SDK material_fonts folder');
}

/// Writes the whole screen to `build/screenshots/<name>.png` at the view's
/// device pixel ratio.
Future<File> captureScreen(WidgetTester tester, String name) async {
  final view = tester.binding.renderViews.first;
  // The root layer already applies the device pixel ratio, so capture it in
  // physical pixels at a ratio of 1.
  final layer = view.debugLayer! as OffsetLayer;
  late File file;
  await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final dir = Directory('build/screenshots')..createSync(recursive: true);
    file = File('${dir.path}/$name.png')
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
  return file;
}

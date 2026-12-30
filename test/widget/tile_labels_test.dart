import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/derived_metrics.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart'
    show MetricCatalog, MetricInfo;
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/reading_row.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/readings.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';

import '../screenshots/screenshot_support.dart' show loadScreenshotFonts;

/// Every reading's label is read in full – never cut to "Fu…" – on
/// the phones and text sizes people use. Measured with a real typeface
/// (Roboto, close to the iPhone's San Francisco): the blocky test font
/// would make every width meaningless. An ellipsis is not an overflow, so
/// the layout tests alone would not catch this.
void main() {
  setUpAll(loadScreenshotFonts);

  /// [m] as the Live data tab draws it, with a value – and, when
  /// [flagged], the status line a reading outside its typical range gets.
  /// Only readings from the car are judged, so a calculated reading (with
  /// its badge) is never flagged.
  ReadingView viewOf(MetricInfo m, {bool flagged = false}) {
    final def = Pids.byKey(m.key);
    final text = def?.isText ?? false;
    final source = Readings.sourceOf(m.key);
    final judged =
        source == ReadingSource.vehicle || source == ReadingSource.scanner;
    return ReadingView(
      key: m.key,
      source: source,
      label: m.shortTitle,
      unit: m.unit,
      decimals: m.decimals,
      value: text ? null : 1234.5,
      text: text ? 'Closed loop, using oxygen sensor' : null,
      status: flagged && judged ? MetricStatus.caution : MetricStatus.normal,
      // Fuel use estimated from airflow carries the longer badge.
      estimated:
          DerivedMetrics.keys.contains(m.key) && m.key.startsWith('fuel'),
    );
  }

  Future<List<String>> cutLabels(
    WidgetTester tester, {
    required double width,
    required double text,
    bool flagged = false,
  }) async {
    tester.view.physicalSize = Size(width, 900) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final cut = <String>[];
    for (final m in MetricCatalog.all) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 900),
              textScaler: TextScaler.linear(text),
            ),
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.screen),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ReadingRowView(view: viewOf(m, flagged: flagged)),
                ),
              ),
            ),
          ),
        ),
      );
      final label = tester.renderObject<RenderParagraph>(
        find.text(m.shortTitle).first,
      );
      // Never shortened, and never squeezed until a word breaks.
      final longest = [
        for (final word in m.shortTitle.split(' '))
          (TextPainter(
            text: TextSpan(text: word, style: label.text.style),
            textDirection: TextDirection.ltr,
            textScaler: label.textScaler,
          )..layout()).width,
      ].reduce(math.max);
      if (label.didExceedMaxLines || label.size.width < longest - 0.5) {
        cut.add(m.shortTitle);
      }
      expect(tester.takeException(), isNull, reason: m.key);
    }
    return cut;
  }

  // Phones from the narrowest (320 points: an iPhone mini with Display Zoom)
  // to the widest, at iOS text sizes from Small to the largest the app
  // supports.
  for (final (width, text) in [
    (320.0, 0.88),
    (393.0, 1.0),
    (375.0, 1.0),
    (320.0, 1.0),
    (375.0, 1.12),
    (393.0, 1.24),
    (393.0, 1.3),
    (320.0, 1.3),
    (393.0, 1.35),
    (430.0, 1.64),
    (393.0, 2.0),
    (320.0, 2.0),
  ]) {
    testWidgets('every label in full at ${(text * 100).round()}% text on a '
        '${width.round()}-point phone', (tester) async {
      expect(
        await cutLabels(tester, width: width, text: text),
        isEmpty,
        reason: 'labels cut short',
      );
      expect(
        await cutLabels(tester, width: width, text: text, flagged: true),
        isEmpty,
        reason: 'labels cut short beside a status icon',
      );
    });
  }

  testWidgets('the number sits beside its name, and under it above 130% '
      'text', (tester) async {
    final m = MetricCatalog.forKey('coolant_temp')!;
    Future<(Rect, Rect)> at(double text) async {
      tester.view.physicalSize = const Size(393, 900) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(393, 900),
              textScaler: TextScaler.linear(text),
            ),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: ReadingRowView(view: viewOf(m)),
              ),
            ),
          ),
        ),
      );
      return (
        tester.getRect(find.text(m.shortTitle)),
        tester.getRect(find.text(m.unit)),
      );
    }

    var (name, unit) = await at(1.3);
    expect(unit.left, greaterThan(name.right));
    (name, unit) = await at(1.35);
    expect(unit.bottom, greaterThan(name.bottom + 20));
  });
}

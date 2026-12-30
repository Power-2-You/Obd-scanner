import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/history/report_content.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart' show MetricCategory;
import 'package:my_garage_hero_iq/presentation/report/report_parts.dart';
import 'package:my_garage_hero_iq/presentation/widgets/category_icons.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';

void main() {
  group('readings as tiles show them', () {
    test('big numbers are grouped, as everywhere else in the app', () {
      expect(formatReading(132878, 0), '132,878');
      expect(formatReading(87412.4, 0), '87,412');
      expect(formatReading(35000, 1), '35,000.0');
      expect(formatReading(-12345, 0), '-12,345');
    });

    test('four-digit readings stay as they are', () {
      expect(formatReading(2450, 0), '2450');
      expect(formatReading(9999.94, 1), '9999.9');
      expect(formatReading(14.12, 1), '14.1');
    });

    test('never "-0", judged on the rounded number', () {
      expect(formatReading(-0.04, 1), '0.0');
      expect(formatReading(-0.4, 0), '0');
      expect(formatReading(-0.06, 1), '-0.1');
    });
  });

  testWidgets('the report heads its readings with the dashboard’s category '
      'icons', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: ReadingsCard(
              groups: [
                ReadingGroup('Engine', [], category: MetricCategory.engine),
                ReadingGroup('Driving', [], category: MetricCategory.driving),
                ReadingGroup(
                  'Battery & electrical',
                  [],
                  category: MetricCategory.electrical,
                ),
                ReadingGroup('Other', []),
              ],
            ),
          ),
        ),
      ),
    );
    for (final c in [
      MetricCategory.engine,
      MetricCategory.driving,
      MetricCategory.electrical,
    ]) {
      expect(find.byIcon(categoryIcon(c)), findsOneWidget, reason: c.name);
    }
    expect(categoryIcon(MetricCategory.engine), Icons.speed_rounded);
    expect(categoryIcon(MetricCategory.driving), Icons.directions_car_outlined);
    expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
  });
}

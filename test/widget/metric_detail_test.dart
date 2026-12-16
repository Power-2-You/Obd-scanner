import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_screen.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/metric_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import 'app_flow_test.dart' show boot, settle, shutdown;

void main() {
  Future<AppServices> connect(
    WidgetTester tester,
    SimulationScenario scenario,
  ) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 4);
    unawaited(s.connection.connectSimulated(scenario));
    await settle(tester, steps: 40);
    expect(s.connection.isReady, isTrue);
    return s;
  }

  Future<void> open(WidgetTester tester, String key) async {
    final context = tester.element(find.byType(DashboardScreen));
    unawaited(MetricDetailScreen.open(context, key));
    await settle(tester, steps: 10);
  }

  Finder detail(Finder f) =>
      find.descendant(of: find.byType(MetricDetailScreen).last, matching: f);

  Future<void> scrollTo(WidgetTester tester, Finder target) =>
      tester.scrollUntilVisible(
        target,
        300,
        scrollable: detail(find.byType(Scrollable)).first,
      );

  Finder header(String title) => detail(
    find.byWidgetPredicate((w) => w is SectionHeader && w.title == title),
  );

  testWidgets('a live reading: value, verdict, chart, stats and guidance', (
    tester,
  ) async {
    final s = await connect(tester, SimulationScenario.healthyDriving);
    await open(tester, 'coolant_temp');
    expect(detail(find.text('Engine coolant temperature')), findsOneWidget);
    expect(detail(find.text('Live')), findsOneWidget);
    // A cold engine is below the typical band but crosses no limit: it is
    // never called "typical".
    expect(detail(find.text('Nothing unusual')), findsOneWidget);
    expect(detail(find.text('Typical')), findsNothing);
    final bar = tester.widget<RangeBar>(detail(find.byType(RangeBar)));
    expect(bar.showLabels, isTrue);
    expect(bar.scale.typical, const TypicalBand(80, 105));
    // Plain English: no protocol numbers.
    expect(
      detail(find.text('Reported by the engine computer.')),
      findsOneWidget,
    );
    expect(detail(find.textContaining('PID')), findsNothing);
    // Coolant is one of the starting pins.
    expect(tester.widget<Switch>(detail(find.byType(Switch))).value, isTrue);

    await scrollTo(tester, detail(find.byType(LiveLineChart)));
    final chart = tester.widget<LiveLineChart>(
      detail(find.byType(LiveLineChart)),
    );
    expect(chart.points, isNotEmpty);
    expect(chart.typical, const TypicalBand(80, 105));
    await scrollTo(tester, detail(find.text('Highest')));
    expect(detail(find.textContaining('since you connected')), findsOneWidget);

    await scrollTo(tester, detail(find.text('When to worry')));
    expect(detail(find.text('What it is')), findsOneWidget);
    expect(detail(find.text('What’s typical')), findsOneWidget);
    await scrollTo(tester, header('Related readings'));
    final oil = detail(
      find.byWidgetPredicate((w) => w is MetricTile && w.label == 'Oil temp'),
    );
    await scrollTo(tester, oil);
    await tester.tap(oil);
    await settle(tester, steps: 10);
    expect(
      detail(find.text('Engine oil temperature')),
      findsOneWidget,
      reason: 'a related reading opens its own page',
    );
    await shutdown(tester, s);
  });

  testWidgets('a calculated reading says how, and what it uses right now', (
    tester,
  ) async {
    final s = await connect(tester, SimulationScenario.turboDiesel);
    await open(tester, 'fuel_economy');
    expect(detail(find.text('≈ Calculated')), findsOneWidget);
    expect(
      detail(find.text('Worked out by the app from live readings.')),
      findsOneWidget,
    );
    await scrollTo(tester, header('How it’s calculated'));
    await scrollTo(
      tester,
      detail(
        find.text('Right now: From the engine’s fuel-rate reading and speed.'),
      ),
    );
    await shutdown(tester, s);
  });

  testWidgets('a reading the vehicle does not report says so', (tester) async {
    final s = await connect(tester, SimulationScenario.legacyIso9141);
    await open(tester, 'oil_temp');
    expect(detail(find.text('Not supported by vehicle')), findsOneWidget);
    expect(
      detail(find.text('Shown on the dashboard when a vehicle reports it.')),
      findsOneWidget,
    );
    expect(detail(find.byType(LiveLineChart)), findsNothing);
    expect(detail(find.text('Live')), findsNothing);
    await shutdown(tester, s);
  });

  testWidgets('a reading in words is shown in words', (tester) async {
    final s = await connect(tester, SimulationScenario.healthyDriving);
    await open(tester, 'fuel_type');
    expect(detail(find.text('Petrol')), findsOneWidget);
    expect(detail(find.byType(LiveLineChart)), findsNothing);
    await shutdown(tester, s);
  });

  testWidgets('a trip reading lists the whole trip', (tester) async {
    final s = await connect(tester, SimulationScenario.turboDiesel);
    await open(tester, 'trip_distance');
    expect(detail(find.text('Trip distance')), findsWidgets);
    expect(detail(find.text('≈ Calculated')), findsOneWidget);
    expect(detail(find.byType(LiveLineChart)), findsNothing);
    await scrollTo(tester, header('This trip'));
    await scrollTo(tester, detail(find.text('Average speed (moving)')));
    expect(detail(find.text('Top speed this trip')), findsOneWidget);
    await scrollTo(
      tester,
      detail(find.textContaining('A new trip starts each time you connect')),
    );
    await shutdown(tester, s);
  });

  testWidgets('the pin switch pins and unpins', (tester) async {
    final s = await connect(tester, SimulationScenario.healthyDriving);
    await open(tester, 'oil_temp');
    expect(s.settings.isPinned('oil_temp'), isFalse);
    await tester.tap(detail(find.byType(Switch)));
    await settle(tester, steps: 4);
    expect(s.settings.isPinned('oil_temp'), isTrue);
    expect(tester.widget<Switch>(detail(find.byType(Switch))).value, isTrue);
    await tester.tap(detail(find.byType(Switch)));
    await settle(tester, steps: 4);
    expect(s.settings.isPinned('oil_temp'), isFalse);
    await shutdown(tester, s);
  });

  testWidgets('when the link drops the last value is shown as not current', (
    tester,
  ) async {
    final s = await connect(tester, SimulationScenario.healthyDriving);
    await open(tester, 'coolant_temp');
    expect(detail(find.text('Live')), findsOneWidget);
    // The scanner's link drops (it closes on its own, in fake time).
    unawaited(s.connection.transport!.close());
    await settle(tester, steps: 8);
    expect(detail(find.text('Out of date')), findsOneWidget);
    expect(
      detail(find.textContaining('It’s no longer current.')),
      findsOneWidget,
    );
    expect(detail(find.text('Live')), findsNothing);
    await shutdown(tester, s);
  });

  testWidgets('without a connection the guidance is still there', (
    tester,
  ) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 4);
    await open(tester, 'coolant_temp');
    expect(detail(find.text('Not connected')), findsOneWidget);
    expect(
      detail(find.text('Connect your IQ to see this reading live.')),
      findsOneWidget,
    );
    final chart = tester.widget<LiveLineChart>(
      detail(find.byType(LiveLineChart)),
    );
    expect(chart.points, isEmpty);
    expect(chart.emptyText, 'Connect your IQ to chart this reading');
    await scrollTo(tester, detail(find.text('What it is')));
    await shutdown(tester, s);
  });

  testWidgets('an unknown reading is said to be unknown', (tester) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 4);
    await open(tester, 'not_a_reading');
    expect(find.text('Unknown reading'), findsOneWidget);
    await shutdown(tester, s);
  });
}

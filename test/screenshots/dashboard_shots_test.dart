import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_screen.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/metric_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/widgets/filter_chips.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders the dashboard and metric pages to build/screenshots/dash-*.png
/// (see screenshot_support.dart). Skipped unless --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  void phone(WidgetTester tester, {Size points = const Size(393, 852)}) {
    tester.view.physicalSize = points * 3;
    tester.view.devicePixelRatio = 3;
  }

  Future<AppServices> start(
    WidgetTester tester, {
    Size points = const Size(393, 852),
    double text = 1,
  }) async {
    final s = await boot(tester);
    phone(tester, points: points);
    if (text != 1) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    await s.settings.completeOnboarding();
    // Steady-state shots: the one-time "For your safety" card has been
    // read (safety_support_shots_test.dart shoots it).
    await s.settings.acknowledgeLiveDataSafety();
    await s.vehicles.add(
      make: 'Toyota',
      model: 'HiLux SR5',
      year: 2019,
      engine: '2.8L turbo diesel',
      nickname: 'Work ute',
    );
    await settle(tester, steps: 6);
    return s;
  }

  /// Polls for a while. The simulator follows the wall clock, so real time
  /// passes too and the car warms up and moves a little.
  Future<void> drive(WidgetTester tester, {int seconds = 6}) async {
    for (var i = 0; i < seconds * 2; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump(const Duration(milliseconds: 500));
    }
    await settle(tester, steps: 6);
  }

  ScrollableState dashboardScroll(WidgetTester tester) => tester
      .stateList<ScrollableState>(
        find.descendant(
          of: find.byType(DashboardScreen),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        ),
      )
      .first;

  Future<void> scrollTo(WidgetTester tester, double offset) async {
    final p = dashboardScroll(tester).position;
    p.jumpTo(offset.clamp(0, p.maxScrollExtent));
    await settle(tester, steps: 6);
  }

  Future<void> scrollToEnd(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      final p = dashboardScroll(tester).position;
      p.jumpTo(p.maxScrollExtent);
      await settle(tester, steps: 3);
    }
    await settle(tester, steps: 4);
  }

  Future<void> shootDashboard(
    WidgetTester tester,
    SimulationScenario scenario,
    String name, {
    int seconds = 6,
  }) async {
    final s = await start(tester);
    unawaited(s.connection.connectSimulated(scenario));
    await settle(tester, steps: 20);
    await drive(tester, seconds: seconds);
    await captureScreen(tester, 'dash-$name-top');
    await scrollTo(tester, 760);
    await captureScreen(tester, 'dash-$name-mid');
    await scrollTo(tester, 1700);
    await captureScreen(tester, 'dash-$name-mid2');
    await scrollToEnd(tester);
    await captureScreen(tester, 'dash-$name-bottom');
    // The trip card, clear of the pinned filter bar.
    final p = dashboardScroll(tester).position;
    p.jumpTo(p.maxScrollExtent - 640);
    await settle(tester, steps: 6);
    await captureScreen(tester, 'dash-$name-trip');
    await shutdown(tester, s);
  }

  testWidgets('healthy drive', (tester) async {
    await shootDashboard(
      tester,
      SimulationScenario.healthyDriving,
      'healthy',
      seconds: 14,
    );
  }, skip: skipScreenshots);

  testWidgets('check engine', (tester) async {
    await shootDashboard(tester, SimulationScenario.checkEngine, 'check');
  }, skip: skipScreenshots);

  testWidgets('turbo diesel', (tester) async {
    await shootDashboard(tester, SimulationScenario.turboDiesel, 'diesel');
  }, skip: skipScreenshots);

  testWidgets('older car', (tester) async {
    await shootDashboard(tester, SimulationScenario.legacyIso9141, 'legacy');
  }, skip: skipScreenshots);

  testWidgets('not connected, with a saved scan', (tester) async {
    final s = await start(tester);
    await captureScreen(tester, 'dash-disconnected-empty');
    final car = s.vehicles.active!;
    await s.history.save(
      DiagnosticReport(
        id: 'saved-1',
        createdAt: DateTime(2026, 10, 12, 15, 41),
        dataOrigin: 'simulated',
        scannerName: 'Demo IQ (simulated)',
        vehicleId: car.id,
        vehicle: car.toJson(includeVin: false),
        storedCodes: const [
          DiagnosticTroubleCode(code: 'P0301', status: DtcStatus.stored),
          DiagnosticTroubleCode(code: 'P0420', status: DtcStatus.stored),
        ],
        faultScan: FaultScanState.complete,
        milOn: true,
        readings: const [
          ReadingSnapshot(
            key: 'coolant_temp',
            name: 'Engine coolant temperature',
            unit: '°C',
            status: 'live',
            value: 92,
          ),
          ReadingSnapshot(
            key: 'module_voltage',
            name: 'Control module voltage',
            unit: 'V',
            status: 'live',
            value: 14.1,
            decimals: 1,
          ),
        ],
      ),
    );
    await settle(tester, steps: 12);
    await captureScreen(tester, 'dash-disconnected');
    await scrollToEnd(tester);
    await captureScreen(tester, 'dash-disconnected-bottom');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  Future<void> shootDetail(
    WidgetTester tester,
    SimulationScenario scenario,
    String key, {
    Size points = const Size(393, 852),
    double text = 1,
    String suffix = '',
  }) async {
    final s = await start(tester, points: points, text: text);
    unawaited(s.connection.connectSimulated(scenario));
    await settle(tester, steps: 20);
    await drive(tester, seconds: 8);
    final context = tester.element(find.byType(DashboardScreen));
    unawaited(MetricDetailScreen.open(context, key));
    await settle(tester, steps: 12);
    await captureScreen(tester, 'detail-$key$suffix');
    final list = find.descendant(
      of: find.byType(MetricDetailScreen),
      matching: find.byType(Scrollable),
    );
    final p = tester.stateList<ScrollableState>(list).first.position;
    p.jumpTo(p.maxScrollExtent * 0.5);
    await settle(tester, steps: 6);
    await captureScreen(tester, 'detail-$key$suffix-mid');
    p.jumpTo(p.maxScrollExtent);
    await settle(tester, steps: 6);
    await captureScreen(tester, 'detail-$key$suffix-bottom');
    Navigator.of(context).pop();
    await settle(tester, steps: 6);
    await shutdown(tester, s);
  }

  testWidgets('coolant detail', (tester) async {
    await shootDetail(
      tester,
      SimulationScenario.healthyDriving,
      'coolant_temp',
    );
  }, skip: skipScreenshots);

  testWidgets('fuel economy detail', (tester) async {
    await shootDetail(tester, SimulationScenario.turboDiesel, 'fuel_economy');
  }, skip: skipScreenshots);

  testWidgets('trip detail', (tester) async {
    await shootDetail(tester, SimulationScenario.turboDiesel, 'trip_distance');
  }, skip: skipScreenshots);

  testWidgets('filtered to one category', (tester) async {
    final s = await start(tester);
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await settle(tester, steps: 20);
    await drive(tester, seconds: 4);
    final chip = find.descendant(
      of: find.byType(FilterChips<MetricCategory?>),
      matching: find.text('Fuel'),
    );
    await scrollTo(tester, 1500);
    await tester.ensureVisible(chip);
    await settle(tester, steps: 4);
    await tester.tap(chip);
    await settle(tester, steps: 8);
    await captureScreen(tester, 'dash-filter-fuel');
    final p = dashboardScroll(tester).position;
    p.jumpTo(p.pixels + 500);
    await settle(tester, steps: 6);
    await captureScreen(tester, 'dash-filter-fuel-2');

    // The counters since the codes were last cleared, with their short
    // tile titles.
    final cleared = find.descendant(
      of: find.byType(FilterChips<MetricCategory?>),
      matching: find.text('Since cleared'),
    );
    await tester.ensureVisible(cleared);
    await settle(tester, steps: 4);
    await tester.tap(cleared);
    await settle(tester, steps: 8);
    await captureScreen(tester, 'dash-filter-cleared');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('a calculated reading the car can\'t give', (tester) async {
    await shootDetail(
      tester,
      SimulationScenario.legacyIso9141,
      'boost_pressure',
    );
  }, skip: skipScreenshots);

  testWidgets('detail after the link drops', (tester) async {
    final s = await start(tester);
    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await settle(tester, steps: 20);
    await drive(tester, seconds: 4);
    final context = tester.element(find.byType(DashboardScreen));
    unawaited(MetricDetailScreen.open(context, 'module_voltage'));
    await settle(tester, steps: 10);
    unawaited(s.connection.transport!.close());
    await settle(tester, steps: 20);
    await captureScreen(tester, 'detail-link-lost');
    Navigator.of(context).pop();
    await settle(tester, steps: 6);
    await captureScreen(tester, 'dash-link-lost');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('small phone at 200% text', (tester) async {
    final s = await start(tester, points: const Size(320, 568), text: 2);
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 20);
    await drive(tester, seconds: 4);
    await captureScreen(tester, 'dash-200-top');
    // The live-data controls under the dials, then the health card.
    await scrollTo(tester, 380);
    await captureScreen(tester, 'dash-200-cockpit');
    await scrollTo(tester, 640);
    await captureScreen(tester, 'dash-200-health');
    await scrollTo(tester, 900);
    await captureScreen(tester, 'dash-200-mid');
    await scrollTo(tester, 2600);
    await captureScreen(tester, 'dash-200-mid2');
    await scrollToEnd(tester);
    await captureScreen(tester, 'dash-200-bottom');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('small phone detail at 200% text', (tester) async {
    await shootDetail(
      tester,
      SimulationScenario.healthyDriving,
      'coolant_temp',
      points: const Size(320, 568),
      text: 2,
      suffix: '-200',
    );
  }, skip: skipScreenshots);

  testWidgets('small phone at 100% text', (tester) async {
    final s = await start(tester, points: const Size(320, 568));
    unawaited(s.connection.connectSimulated(SimulationScenario.turboDiesel));
    await settle(tester, steps: 20);
    await drive(tester, seconds: 4);
    await captureScreen(tester, 'dash-small-top');
    await scrollTo(tester, 700);
    await captureScreen(tester, 'dash-small-mid');
    await shutdown(tester, s);
  }, skip: skipScreenshots);
}

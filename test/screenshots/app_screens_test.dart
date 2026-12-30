import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/battery/battery_test_screen.dart';
import 'package:my_garage_hero_iq/presentation/connect/connect_screen.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/metric_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/faults/clear_codes_screen.dart';
import 'package:my_garage_hero_iq/presentation/faults/fault_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/presentation/mechanic/mechanic_screen.dart';
import 'package:my_garage_hero_iq/presentation/report/report_screen.dart';

import '../support/simulator/simulated_transport.dart';
import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders the main screens to build/screenshots/*.png (see
/// screenshot_support.dart). Skipped unless --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  void phone(WidgetTester tester) {
    // iPhone 15/16/17-sized (393 x 852 points), with its safe areas.
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    tester.view.padding = const FakeViewPadding(top: 177, bottom: 102);
    tester.view.viewPadding = const FakeViewPadding(top: 177, bottom: 102);
  }

  Future<void> tab(WidgetTester tester, int i) async {
    await tester.tap(find.text(HomeTabs.labels[i]).last);
    await settle(tester, steps: 12);
  }

  BuildContext home(WidgetTester tester) =>
      tester.element(find.byType(Scaffold).first);

  /// Shoots a pushed screen, then goes back.
  Future<void> page(
    WidgetTester tester,
    String name,
    Future<void> Function(BuildContext) open, {
    double scroll = 0,
  }) async {
    unawaited(open(home(tester)));
    await settle(tester, steps: 14);
    await captureScreen(tester, name);
    if (scroll > 0) {
      await tester.dragFrom(const Offset(196, 600), Offset(0, -scroll));
      await settle(tester, steps: 8);
      await captureScreen(tester, '$name-2');
    }
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle(tester, steps: 8);
  }

  testWidgets('first run, not connected', (tester) async {
    final s = await boot(tester);
    phone(tester);
    await settle(tester, steps: 10);
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/brand/mgh_icon_ink.png'),
        tester.element(find.byType(Scaffold).first),
      ),
    );
    await settle(tester, steps: 2);
    await captureScreen(tester, '01-first-run');

    await s.settings.completeOnboarding();
    await s.settings.acknowledgeLiveDataSafety();
    await settle(tester, steps: 12);
    await captureScreen(tester, '02-scan-not-connected');
    await page(tester, '03-connect', ConnectScreen.open);
    await page(tester, '16-settings', AccountScreen.open, scroll: 500);
    await tab(tester, HomeTabs.codes);
    await captureScreen(tester, '05-codes-not-connected');
    await tab(tester, HomeTabs.live);
    await captureScreen(tester, '05-live-not-connected');
    await tab(tester, HomeTabs.garage);
    await captureScreen(tester, '15-garage-empty');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('a car with its check-engine light on', (tester) async {
    final s = await boot(tester);
    phone(tester);
    await s.settings.completeOnboarding();
    await s.settings.acknowledgeLiveDataSafety();
    await s.vehicles.add(
      make: 'Toyota',
      model: 'HiLux SR5',
      year: 2019,
      engine: '2.8L turbo diesel',
      nickname: 'Work ute',
    );
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 40);
    (s.connection.transport! as SimulatedTransport).device.vehicle.engineOff =
        false;
    await captureScreen(tester, '04-scan-ready');
    await tester.tap(find.text('Scan for codes').first);
    await settle(tester, steps: 40);
    await captureScreen(tester, '06-scan-codes-found');
    await tab(tester, HomeTabs.codes);
    await captureScreen(tester, '07-codes');
    await tester.dragFrom(const Offset(196, 600), const Offset(0, -500));
    await settle(tester, steps: 8);
    await captureScreen(tester, '07-codes-2');
    await page(
      tester,
      '08-code-detail',
      (c) => FaultDetailScreen.open(c, s.faults.allCodes.first),
      scroll: 450,
    );
    await page(tester, '09-diagnose', MechanicScreen.open, scroll: 450);
    await page(tester, '14-report', ReportScreen.openDraft, scroll: 500);
    await page(tester, '13-battery', BatteryTestScreen.open);
    await tab(tester, HomeTabs.live);
    await captureScreen(tester, '12-live-data');
    await tester.dragFrom(const Offset(196, 600), const Offset(0, -500));
    await settle(tester, steps: 8);
    await captureScreen(tester, '12-live-data-2');
    await page(
      tester,
      '12-reading',
      (c) => MetricDetailScreen.open(c, 'coolant_temp'),
    );
    await tab(tester, HomeTabs.garage);
    await captureScreen(tester, '15-garage');

    // Clearing: engine off, ignition on.
    (s.connection.transport! as SimulatedTransport).device.vehicle.engineOff =
        true;
    await settle(tester, steps: 10);
    unawaited(ClearCodesScreen.open(home(tester)));
    await settle(tester, steps: 14);
    await captureScreen(tester, '10-clear-codes');
    await tester.tap(find.textContaining(RegExp(r'^Clear \d')).last);
    await settle(tester, steps: 6);
    await captureScreen(tester, '10-clear-confirm');
    await tester.tap(find.text('Clear codes').last);
    await settle(tester, steps: 60);
    await captureScreen(tester, '11-cleared');
    await shutdown(tester, s);
  }, skip: skipScreenshots);
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/garage/log_service_sheet.dart';
import 'package:my_garage_hero_iq/presentation/garage/reminder_setup_sheet.dart';
import 'package:my_garage_hero_iq/presentation/garage/reminder_sheet.dart';
import 'package:my_garage_hero_iq/presentation/garage/reminders_screen.dart';
import 'package:my_garage_hero_iq/presentation/garage/up_next_card.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';

import '../widget/app_flow_test.dart' show settle;
import '../widget/garage_flow_test.dart'
    show bootGarage, openTab, seededGarageStore, uteReport;
import 'screenshot_support.dart';

/// Renders the garage, a vehicle's page, its sheets and the dashboard's
/// "Up next" card to build/screenshots/garage-*.png (see
/// screenshot_support.dart). Skipped unless --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  void phone(WidgetTester tester, {Size points = const Size(393, 852)}) {
    tester.view.physicalSize = points * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  BuildContext home(WidgetTester tester) =>
      tester.element(find.byType(Scaffold).first);

  Future<void> scrollPage(WidgetTester tester, double by) async {
    await tester.drag(find.byType(Scrollable).last, Offset(0, -by));
    await settle(tester, steps: 8);
  }

  testWidgets('garage list', (tester) async {
    final now = DateTime.now();
    final s = await bootGarage(tester, await seededGarageStore(now: now));
    phone(tester);
    await s.history.save(uteReport(now));
    await openTab(tester, 'Garage');
    await captureScreen(tester, 'garage-list');
  }, skip: skipScreenshots);

  testWidgets('vehicle page', (tester) async {
    final now = DateTime.now();
    final s = await bootGarage(tester, await seededGarageStore(now: now));
    phone(tester);
    await s.history.save(uteReport(now));
    await settle(tester, steps: 4);
    unawaited(VehicleDetailScreen.open(home(tester), 'ute'));
    await settle(tester, steps: 12);
    await captureScreen(tester, 'garage-vehicle-top');
    await scrollPage(tester, 640);
    await captureScreen(tester, 'garage-vehicle-tyres-history');
    await scrollPage(tester, 700);
    await captureScreen(tester, 'garage-vehicle-history-end');
    await scrollPage(tester, 900);
    await captureScreen(tester, 'garage-vehicle-bottom');
  }, skip: skipScreenshots);

  testWidgets('vehicle page with nothing logged', (tester) async {
    await bootGarage(tester, await seededGarageStore());
    phone(tester);
    await settle(tester, steps: 4);
    unawaited(VehicleDetailScreen.open(home(tester), 'mazda'));
    await settle(tester, steps: 12);
    await captureScreen(tester, 'garage-vehicle-empty');
    await scrollPage(tester, 600);
    await captureScreen(tester, 'garage-vehicle-empty-scrolled');
  }, skip: skipScreenshots);

  testWidgets('sheets', (tester) async {
    final s = await bootGarage(tester, await seededGarageStore());
    phone(tester);
    await settle(tester, steps: 4);
    unawaited(
      LogServiceSheet.open(
        home(tester),
        vehicleId: 'ute',
        vehicleName: 'Work ute',
      ),
    );
    await settle(tester, steps: 10);
    await captureScreen(tester, 'garage-log-service');
    Navigator.of(home(tester)).pop();
    await settle(tester, steps: 6);

    unawaited(
      LogServiceSheet.open(
        home(tester),
        vehicleId: 'ute',
        vehicleName: 'Work ute',
        record: s.care.recordById('oil'),
      ),
    );
    await settle(tester, steps: 10);
    await captureScreen(tester, 'garage-edit-service');
    Navigator.of(home(tester)).pop();
    await settle(tester, steps: 6);

    unawaited(
      ReminderSheet.open(
        home(tester),
        vehicleId: 'ute',
        reminder: s.care.reminderById('r-oil'),
      ),
    );
    await settle(tester, steps: 10);
    await captureScreen(tester, 'garage-reminder-sheet');
    Navigator.of(home(tester)).pop();
    await settle(tester, steps: 6);

    unawaited(ReminderSetupSheet.open(home(tester), vehicleId: 'mazda'));
    await settle(tester, steps: 10);
    await captureScreen(tester, 'garage-reminder-setup');
    await scrollPage(tester, 900);
    await captureScreen(tester, 'garage-reminder-setup-end');
    Navigator.of(home(tester)).pop();
    await settle(tester, steps: 6);
  }, skip: skipScreenshots);

  testWidgets('reminders screen', (tester) async {
    await bootGarage(tester, await seededGarageStore());
    phone(tester);
    await settle(tester, steps: 4);
    unawaited(RemindersScreen.open(home(tester), 'ute'));
    await settle(tester, steps: 12);
    await captureScreen(tester, 'garage-reminders');
  }, skip: skipScreenshots);

  testWidgets('up next card states', (tester) async {
    final s = await bootGarage(tester, await seededGarageStore());
    phone(tester);
    await settle(tester, steps: 4);
    unawaited(
      Navigator.of(home(tester))
          .push(MaterialPageRoute(builder: (_) => const _CardPage())),
    );
    await settle(tester, steps: 12);
    await captureScreen(tester, 'garage-up-next-card');

    // A vehicle with no reminders gets the calm prompt.
    await s.vehicles.setActive('mazda');
    await settle(tester, steps: 8);
    await captureScreen(tester, 'garage-up-next-prompt');

    // Just set up: nothing says when they are due yet, so they say so.
    await s.care.addTypicalReminders('mazda', ReminderSetupSheet.starters);
    await settle(tester, steps: 8);
    await captureScreen(tester, 'garage-up-next-not-set');
  }, skip: skipScreenshots);

  testWidgets('200% text on a 320-point phone', (tester) async {
    final now = DateTime.now();
    final s = await bootGarage(tester, await seededGarageStore(now: now));
    phone(tester, points: const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await s.history.save(uteReport(now));
    await openTab(tester, 'Garage');
    await captureScreen(tester, 'garage-list-200');
    unawaited(VehicleDetailScreen.open(home(tester), 'ute'));
    await settle(tester, steps: 12);
    await captureScreen(tester, 'garage-vehicle-200');
    await scrollPage(tester, 900);
    await captureScreen(tester, 'garage-vehicle-200-scrolled');
    await scrollPage(tester, 900);
    await captureScreen(tester, 'garage-vehicle-200-scrolled-2');
    await scrollPage(tester, 1400);
    await captureScreen(tester, 'garage-vehicle-200-history');
    Navigator.of(home(tester)).pop();
    await settle(tester, steps: 6);

    unawaited(
      LogServiceSheet.open(
        home(tester),
        vehicleId: 'ute',
        vehicleName: 'Work ute',
      ),
    );
    await settle(tester, steps: 10);
    await captureScreen(tester, 'garage-log-service-200');
  }, skip: skipScreenshots);
}

/// The "Up next" card as the dashboard shows it, on the tab canvas.
class _CardPage extends StatelessWidget {
  const _CardPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: MghBackdrop(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              0,
              Space.screen,
              Space.xxl,
            ),
            children: const [UpNextCard()],
          ),
        ),
      ),
    );
  }
}

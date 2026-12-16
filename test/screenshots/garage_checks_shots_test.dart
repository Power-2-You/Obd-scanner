import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/presentation/garage/care_fields.dart';
import 'package:my_garage_hero_iq/presentation/garage/odometer_sheet.dart';
import 'package:my_garage_hero_iq/presentation/garage/up_next_card.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_editor_screen.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';

import '../vehicle/care_car_support.dart';
import '../widget/app_flow_test.dart' show settle, shutdown;
import '../widget/garage_flow_test.dart'
    show bootGarage, openTab, seededGarageStore;
import 'screenshot_support.dart';

/// Renders the garage's questions about the car plugged in, the notice about
/// saved data that could not be read, and the vehicle editor with the demo
/// connected, to build/screenshots/garage-check-*.png (see
/// screenshot_support.dart). Skipped unless --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  void phone(
    WidgetTester tester, {
    Size points = const Size(393, 852),
    double text = 1,
  }) {
    tester.view.physicalSize = points * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    if (text != 1) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
  }

  BuildContext home(WidgetTester tester) =>
      tester.element(find.byType(Scaffold).first);

  Future<void> scrollPage(WidgetTester tester, double by) async {
    await tester.drag(find.byType(Scrollable).last, Offset(0, -by));
    await settle(tester, steps: 8);
  }

  /// A real scanner (a test double) feeding the app's care log.
  (TestConnection, TestLive) scanner(AppServices s) {
    final connection = TestConnection();
    final live = TestLive(connection);
    s.care.bindScanner(
      live: live,
      connection: connection,
      vehicles: s.vehicles,
    );
    addTearDown(live.dispose);
    return (connection, live);
  }

  /// The seeded garage, with one service record that cannot be read.
  Future<TroubledStore> withSetAside() async {
    final store = await TroubledStore.copy(await seededGarageStore(), const [
      'settings',
      'vehicles',
      VehicleCareRepository.storageKey,
    ]);
    final saved = await store.read(
      VehicleCareRepository.storageKey,
    ) as Map<String, dynamic>;
    await store.write(VehicleCareRepository.storageKey, {
      ...saved,
      'records': [...saved['records'] as List, 'unreadable'],
    });
    return store;
  }

  for (final (suffix, points, text) in [
    ('', const Size(393, 852), 1.0),
    ('-320-200', const Size(320, 568), 2.0),
  ]) {
    testWidgets('a car to confirm$suffix', (tester) async {
      final s = await bootGarage(tester, await seededGarageStore());
      phone(tester, points: points, text: text);
      final (connection, live) = scanner(s);
      connection.set(ConnectionPhase.ready);
      live.tick(187400);
      await openTab(tester, 'Garage');
      await captureScreen(tester, 'garage-check-confirm$suffix');
      if (text > 1) {
        await scrollPage(tester, 300);
        await captureScreen(tester, 'garage-check-confirm$suffix-scrolled');
      }

      unawaited(VehicleDetailScreen.open(home(tester), 'ute'));
      await settle(tester, steps: 12);
      if (text > 1) await scrollPage(tester, 500);
      await captureScreen(tester, 'garage-check-vehicle$suffix');
      Navigator.of(home(tester)).pop();
      await settle(tester, steps: 6);

      // As the dashboard shows it, above the reminders.
      unawaited(
        Navigator.of(home(tester))
            .push(MaterialPageRoute(builder: (_) => const _CardPage())),
      );
      await settle(tester, steps: 12);
      await captureScreen(tester, 'garage-check-up-next$suffix');
      connection.unplug();
      await settle(tester, steps: 2);
    }, skip: skipScreenshots);

    testWidgets('another car$suffix', (tester) async {
      final s = await bootGarage(tester, await seededGarageStore());
      phone(tester, points: points, text: text);
      await s.vehicles.update(
        s.vehicles.byId('ute')!.copyWith(vin: 'MR0FB8CD3H0123456'),
      );
      await s.vehicles.update(
        s.vehicles.byId('mazda')!.copyWith(vin: 'JM0KF4W7A00123456'),
      );
      final (connection, live) = scanner(s);
      connection.plugInto(VinCar('JM0KF4W7A00123456'));
      live.tick(41300);
      await openTab(tester, 'Garage');
      await captureScreen(tester, 'garage-check-other-car$suffix');
      if (text > 1) {
        await scrollPage(tester, 450);
        await captureScreen(tester, 'garage-check-other-car$suffix-scrolled');
      }
      connection.unplug();
      await settle(tester, steps: 2);
    }, skip: skipScreenshots);

    testWidgets('saved data set aside$suffix', (tester) async {
      await bootGarage(tester, await withSetAside());
      phone(tester, points: points, text: text);
      await openTab(tester, 'Garage');
      await captureScreen(tester, 'garage-check-set-aside$suffix');
    }, skip: skipScreenshots);

    testWidgets('saved data that would not open$suffix', (tester) async {
      final store = await TroubledStore.copy(await seededGarageStore(), const [
        'settings',
        'vehicles',
        VehicleCareRepository.storageKey,
      ]);
      store.readErrors[VehicleCareRepository.storageKey] = StateError(
        'Operation not permitted',
      );
      await bootGarage(tester, store);
      phone(tester, points: points, text: text);
      await openTab(tester, 'Garage');
      await captureScreen(tester, 'garage-check-unreadable$suffix');
      if (text > 1) {
        await scrollPage(tester, 300);
        await captureScreen(tester, 'garage-check-unreadable$suffix-scrolled');
      }
    }, skip: skipScreenshots);

    testWidgets('editor that could not save$suffix', (tester) async {
      final store = await TroubledStore.copy(await seededGarageStore(), const [
        'settings',
        'vehicles',
        VehicleCareRepository.storageKey,
      ]);
      store.readErrors['vehicles'] = StateError('Operation not permitted');
      await bootGarage(tester, store);
      phone(tester, points: points, text: text);
      await settle(tester, steps: 4);
      unawaited(VehicleEditorScreen.open(home(tester)));
      await settle(tester, steps: 10);
      await tester.enterText(find.widgetWithText(TextFormField, 'Make'), 'Kia');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Model'),
        'Sportage',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester, steps: 4);
      // The form's list, not a text field's own scrollable. At large text the
      // button is not built until it is scrolled to.
      final form = find
          .descendant(
            of: find.byType(VehicleEditorScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Add to garage'),
        300,
        scrollable: form,
      );
      await tester.tap(find.text('Add to garage'));
      await settle(tester, steps: 6);
      await tester.scrollUntilVisible(
        find.text('Could not save on this phone. Please try again.'),
        300,
        scrollable: form,
      );
      await settle(tester, steps: 4);
      await captureScreen(tester, 'garage-check-editor-failed$suffix');
    }, skip: skipScreenshots);

    testWidgets('odometer sheet$suffix', (tester) async {
      await bootGarage(tester, await seededGarageStore());
      phone(tester, points: points, text: text);
      await settle(tester, steps: 4);
      unawaited(OdometerSheet.open(home(tester), 'ute'));
      await settle(tester, steps: 10);
      if (text > 1) {
        await tester.drag(
          find
              .descendant(
                of: find.byType(CareSheetBody),
                matching: find.byType(Scrollable),
              )
              .first,
          const Offset(0, -600),
        );
        await settle(tester, steps: 6);
      }
      await captureScreen(tester, 'garage-check-odometer-sheet$suffix');
    }, skip: skipScreenshots);

    testWidgets('editor with the demo connected$suffix', (tester) async {
      final s = await bootGarage(tester, await seededGarageStore());
      phone(tester, points: points, text: text);
      await settle(tester, steps: 4);
      unawaited(
        s.connection.connectSimulated(SimulationScenario.healthyDriving),
      );
      await settle(tester, steps: 40);
      unawaited(VehicleEditorScreen.open(home(tester)));
      await settle(tester, steps: 10);
      await tester.scrollUntilVisible(
        find.text(VehicleEditorScreen.demoVinNote),
        300,
        // The form's list, not a text field's own scrollable.
        scrollable: find
            .descendant(
              of: find.byType(VehicleEditorScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await settle(tester, steps: 4);
      await captureScreen(tester, 'garage-check-editor-demo$suffix');
      Navigator.of(tester.element(find.byType(VehicleEditorScreen))).pop();
      await settle(tester, steps: 6);
      await shutdown(tester, s);
    }, skip: skipScreenshots);
  }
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

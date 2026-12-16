import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/garage/care_fields.dart';
import 'package:my_garage_hero_iq/presentation/garage/garage_screen.dart';
import 'package:my_garage_hero_iq/presentation/garage/log_service_sheet.dart';
import 'package:my_garage_hero_iq/presentation/garage/odometer_sheet.dart';
import 'package:my_garage_hero_iq/presentation/garage/reminder_setup_sheet.dart';
import 'package:my_garage_hero_iq/presentation/garage/reminder_sheet.dart';
import 'package:my_garage_hero_iq/presentation/garage/reminders_screen.dart';
import 'package:my_garage_hero_iq/presentation/garage/tyre_pressure_sheet.dart';
import 'package:my_garage_hero_iq/presentation/garage/up_next_card.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_detail_screen.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';

import 'app_flow_test.dart' show settle;
import 'garage_flow_test.dart'
    show bootGarage, openTab, seededGarageStore, uteReport;

/// Every garage screen and sheet at large text on the smallest phone. An
/// overflow is reported as an exception, so it fails here rather than on
/// someone's iPhone SE.
void main() {
  for (final scale in [1.3, 2.0]) {
    testWidgets('the garage fits at ${(scale * 100).round()}% text on a '
        '320-point phone', (tester) async {
      final now = DateTime.now();
      final s = await bootGarage(tester, await seededGarageStore(now: now));
      tester.view.physicalSize = const Size(640, 1136);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await s.history.save(uteReport(now));

      final reports = <FlutterErrorDetails>[];
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        reports.add(details);
        original?.call(details);
      };
      addTearDown(() => FlutterError.onError = original);

      Future<void> step(String where) async {
        await settle(tester, steps: 6);
        final error = tester.takeException();
        if (error != null) {
          FlutterError.onError = original;
          fail(
            'Layout problem at $where: $error\n'
            '${reports.map((d) => d.toDiagnosticsNode().toStringDeep()).join('\n')}',
          );
        }
      }

      /// Scrolls [list] to its end, checking as it goes.
      Future<void> scrollThrough(String where, Finder list) async {
        for (var i = 0; i < 60; i++) {
          final pos = tester.state<ScrollableState>(list).position;
          if (pos.pixels >= pos.maxScrollExtent) return;
          // From the margin, so a filled text field does not take the
          // gesture.
          final box = tester.getRect(list);
          await tester.dragFrom(
            Offset(box.left + 6, box.center.dy),
            const Offset(0, -400),
          );
          await step('$where, scrolled ${i + 1}');
        }
        fail('$where never reached its end');
      }

      // The page on top: its own list, not one inside a text field.
      Finder page() => find.byType(Scrollable).last;
      Finder sheetList() => find
          .descendant(
            of: find.byType(CareSheetBody),
            matching: find.byType(Scrollable),
          )
          .first;

      BuildContext home() => tester.element(find.byType(Scaffold).first);

      Future<void> sheet(String where, Future<void> Function() open) async {
        unawaited(open());
        await step(where);
        await scrollThrough(where, sheetList());
        Navigator.of(home()).pop();
        await step('$where closed');
      }

      await openTab(tester, 'Garage');
      await step('garage tab');
      await scrollThrough(
        'garage tab',
        find
            .descendant(
              of: find.byType(GarageScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );

      unawaited(VehicleDetailScreen.open(home(), 'ute'));
      await step('vehicle page');
      await scrollThrough('vehicle page', page());
      Navigator.of(home()).pop();
      await step('vehicle page closed');

      unawaited(VehicleDetailScreen.open(home(), 'mazda'));
      await step('empty vehicle page');
      await scrollThrough('empty vehicle page', page());
      Navigator.of(home()).pop();
      await step('empty vehicle page closed');

      unawaited(RemindersScreen.open(home(), 'ute'));
      await step('reminders screen');
      await scrollThrough('reminders screen', page());
      Navigator.of(home()).pop();
      await step('reminders screen closed');

      await sheet(
        'log a service',
        () => LogServiceSheet.open(
          home(),
          vehicleId: 'ute',
          vehicleName: 'Work ute',
        ),
      );
      await sheet(
        'edit a service',
        () => LogServiceSheet.open(
          home(),
          vehicleId: 'ute',
          record: s.care.recordById('oil'),
        ),
      );
      await sheet(
        'edit a reminder',
        () => ReminderSheet.open(
          home(),
          vehicleId: 'ute',
          reminder: s.care.reminderById('r-oil'),
        ),
      );
      await sheet(
        'new reminder',
        () => ReminderSheet.open(
          home(),
          vehicleId: 'ute',
          type: ServiceType.other,
        ),
      );
      await sheet(
        'set up reminders',
        () => ReminderSetupSheet.open(home(), vehicleId: 'mazda'),
      );
      await sheet('odometer', () => OdometerSheet.open(home(), 'ute'));
      await sheet(
        'tyre pressures',
        () => TyrePressureSheet.open(home(), 'ute'),
      );

      // The dashboard card, with reminders and as the set-up prompt.
      unawaited(
        Navigator.of(home()).push(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(20),
                children: const [UpNextCard()],
              ),
            ),
          ),
        ),
      );
      await step('up next card');
      await s.vehicles.setActive('mazda');
      await step('up next prompt');
    });
  }
}

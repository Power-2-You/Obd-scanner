import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/presentation/account/privacy_screen.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/garage/vehicle_editor_screen.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_result.dart';
import 'package:my_garage_hero_iq/vehicle/care/vehicle_care_repository.dart';
import 'package:provider/provider.dart';

import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders what the integration pass changed to build/screenshots/int-*.png:
/// permanent codes on the Faults tab and in the used-car check, the latest
/// battery test on a vehicle's page, Data & privacy, and the garage's wording
/// without the AI proxy. Skipped unless --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  const phone = Size(393, 852);
  const small = Size(320, 568);

  void size(WidgetTester tester, Size points, {double ratio = 3}) {
    tester.view.physicalSize = points * ratio;
    tester.view.devicePixelRatio = ratio;
  }

  void bigText(WidgetTester tester) {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  /// The viewport, then the whole page in one tall image.
  Future<void> both(
    WidgetTester tester,
    String name, {
    double tall = 3600,
  }) async {
    final scroll = find.byType(Scrollable).last;
    tester.state<ScrollableState>(scroll).position.jumpTo(0);
    await settle(tester, steps: 4);
    await captureScreen(tester, name);
    final ratio = tester.view.devicePixelRatio;
    final before = tester.view.physicalSize / ratio;
    size(tester, Size(before.width, tall), ratio: ratio);
    await settle(tester, steps: 6);
    await captureScreen(tester, '$name-full');
    size(tester, before, ratio: ratio);
    await settle(tester, steps: 6);
  }

  Future<AppServices> scanned(
    WidgetTester tester,
    SimulationScenario scenario, {
    Size points = phone,
    bool large = false,
  }) async {
    final s = await boot(tester);
    size(tester, points, ratio: points == small ? 2 : 3);
    if (large) bigText(tester);
    await s.settings.completeOnboarding();
    unawaited(s.connection.connectSimulated(scenario));
    await settle(tester, steps: 40);
    await tester.tap(find.text('Faults').last);
    await settle(tester, steps: 12);
    final scan = find.text('Scan for codes');
    await tester.ensureVisible(scan);
    await tester.tap(scan);
    await settle(tester, steps: 40);
    return s;
  }

  BatteryTestResult result(String vehicleId, {bool simulated = true}) =>
      BatteryTestResult(
        id: 'latest',
        testedAt: DateTime.now().subtract(const Duration(days: 2)),
        simulated: simulated,
        vehicleId: vehicleId,
        vehicleName: 'Work ute',
        resting: const RestingReading(
          volts: 12.6,
          source: VoltageSource.port,
          samples: 12,
        ),
        crank: const CrankReading(
          lowest: 10.3,
          dipSeen: true,
          started: true,
          samples: 60,
        ),
        charging: const ChargingReading(
          volts: 14.1,
          source: VoltageSource.port,
          samples: 40,
        ),
      );

  testWidgets('permanent codes: recently cleared car', (tester) async {
    final s = await scanned(tester, SimulationScenario.recentlyCleared);
    await both(tester, 'int-faults-recently-cleared', tall: 4200);
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('permanent codes: check-engine car', (tester) async {
    final s = await scanned(tester, SimulationScenario.checkEngine);
    await both(tester, 'int-faults-check-engine', tall: 4600);
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('permanent codes: older car', (tester) async {
    final s = await scanned(tester, SimulationScenario.legacyIso9141);
    await both(tester, 'int-faults-legacy', tall: 3200);
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('permanent codes at 200% text on a 320-point phone', (
    tester,
  ) async {
    final s = await scanned(
      tester,
      SimulationScenario.recentlyCleared,
      points: small,
      large: true,
    );
    await both(tester, 'int-faults-recently-cleared-200', tall: 9000);
    await shutdown(tester, s);
    final c = await scanned(
      tester,
      SimulationScenario.checkEngine,
      points: small,
      large: true,
    );
    await both(tester, 'int-faults-check-engine-200', tall: 11000);
    await shutdown(tester, c);
  }, skip: skipScreenshots);

  Future<(AppServices, String)> garage(
    WidgetTester tester, {
    Size points = phone,
    bool large = false,
  }) async {
    final s = await boot(tester);
    size(tester, points, ratio: points == small ? 2 : 3);
    if (large) bigText(tester);
    await s.settings.completeOnboarding();
    final ute = await s.vehicles.add(
      make: 'Toyota',
      model: 'HiLux SR5',
      year: 2019,
      engine: '2.8L turbo diesel',
      nickname: 'Work ute',
    );
    await s.care.logService(
      vehicleId: ute.id,
      type: ServiceType.oilAndFilter,
      date: DateTime.now().subtract(const Duration(days: 40)),
      odometerKm: 132000,
      cost: 189,
      workshop: 'Corner Garage',
    );
    await s.batteryTests.save(result(ute.id));
    await settle(tester, steps: 6);
    return (s, ute.id);
  }

  Future<void> openVehicle(WidgetTester tester, String id) async {
    unawaited(
      VehicleDetailScreen.open(tester.element(find.byType(Scaffold).first), id),
    );
    await settle(tester, steps: 12);
  }

  testWidgets('vehicle page: the latest battery test', (tester) async {
    final (s, ute) = await garage(tester);
    await openVehicle(tester, ute);
    await both(tester, 'int-vehicle-battery', tall: 3000);
    await tester.scrollUntilVisible(
      find.text('Battery & charging'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await settle(tester, steps: 4);
    await captureScreen(tester, 'int-vehicle-battery-section');

    await tester.scrollUntilVisible(
      find.text('Remove vehicle'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Remove vehicle'));
    await settle(tester, steps: 6);
    await captureScreen(tester, 'int-vehicle-remove-dialog');
    await tester.tap(find.text('Cancel'));
    await settle(tester, steps: 6);
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('vehicle page at 200% text on a 320-point phone', (tester) async {
    final (s, ute) = await garage(tester, points: small, large: true);
    await openVehicle(tester, ute);
    await tester.scrollUntilVisible(
      find.text('Battery & charging'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await settle(tester, steps: 4);
    await captureScreen(tester, 'int-vehicle-battery-200');
    await both(tester, 'int-vehicle-200', tall: 7000);
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('garage without the AI proxy', (tester) async {
    final s = await boot(tester);
    size(tester, phone);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    await tester.tap(find.text('Garage').last);
    await settle(tester, steps: 12);
    await captureScreen(tester, 'int-garage-empty');
    unawaited(
      VehicleEditorScreen.open(tester.element(find.byType(Scaffold).first)),
    );
    await settle(tester, steps: 12);
    await tester.scrollUntilVisible(
      find.textContaining('Your VIN is stored only on this phone'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await settle(tester, steps: 4);
    await captureScreen(tester, 'int-garage-editor-vin');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  for (final large in [false, true]) {
    testWidgets('Data & privacy${large ? ' at 200% on 320 pt' : ''}', (
      tester,
    ) async {
      final (s, _) = await garage(
        tester,
        points: large ? small : phone,
        large: large,
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider.value(value: s),
            ChangeNotifierProvider.value(value: s.consent),
            ChangeNotifierProvider.value(value: s.vehicles),
            ChangeNotifierProvider.value(value: s.history),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.dark(),
            home: const PrivacyScreen(),
          ),
        ),
      );
      await settle(tester, steps: 12);
      await both(
        tester,
        'int-privacy${large ? '-200' : ''}',
        tall: large ? 4000 : 2000,
      );
      await tester.pumpWidget(const SizedBox());
    }, skip: skipScreenshots);
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/mechanic/mechanic_guide.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/presentation/mechanic/mechanic_guide_view.dart';
import 'package:my_garage_hero_iq/presentation/faults/fault_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/faults/faults_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';

import '../obd/simulator_data_test.dart' show ready;
import '../obd/test_support.dart';
import 'screenshot_support.dart';

/// Renders the states where the check-engine light changed after a scan, and
/// where the car keeps a permanent code, to build/screenshots/monitor-*.png
/// (see screenshot_support.dart). Skipped unless
/// --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  void size(WidgetTester tester, Size points, {double ratio = 3}) {
    tester.view.physicalSize = points * ratio;
    tester.view.devicePixelRatio = ratio;
  }

  /// A demo car scanned 20 minutes ago; with [lightOn], live data has since
  /// read the check-engine light on with one stored code.
  Future<(FaultScanController, LiveDataController)> scanned(
    WidgetTester tester,
    SimulationScenario scenario, {
    bool lightOn = false,
  }) async {
    final session = await tester.runAsync(() => ready(scenario));
    final c = readyConnection(session!);
    final faults = FaultScanController(
      connection: c,
      telemetry: Telemetry(log: DiagnosticLog()),
    );
    await tester.runAsync(faults.scan);
    final live = LiveDataController(
      connection: c,
      settings: SettingsRepository(MemoryDocumentStore()),
      log: DiagnosticLog(),
    );
    if (lightOn) {
      final now = DateTime.now();
      faults.scannedAt = now.subtract(const Duration(minutes: 20));
      live
        ..monitorStatus = MonitorStatus(
          milOn: true,
          dtcCount: 1,
          monitors: faults.monitor?.monitors ?? const [],
        )
        ..slowValuesAt = now;
    }
    return (faults, live);
  }

  Future<void> pump(
    WidgetTester tester,
    FaultScanController faults,
    LiveDataController live,
    Widget page,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ConnectionController>.value(
            value: faults.connection,
          ),
          ChangeNotifierProvider<FaultScanController>.value(value: faults),
          ChangeNotifierProvider<LiveDataController>.value(value: live),
          ChangeNotifierProvider<VehicleRepository>(
            create: (_) => VehicleRepository(MemoryDocumentStore()),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          debugShowCheckedModeBanner: false,
          home: page,
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Widget guide(Set<GuideQuestion> open) => Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.screen),
        child: MechanicGuideView(open: open, onToggle: (_) {}),
      ),
    ),
  );

  /// At phone size, then tall enough to show the whole page.
  Future<void> shoot(
    WidgetTester tester,
    String name,
    Widget page,
    FaultScanController faults,
    LiveDataController live, {
    Size phone = const Size(393, 852),
    double ratio = 3,
    double tall = 2600,
  }) async {
    size(tester, phone, ratio: ratio);
    await pump(tester, faults, live, page);
    await captureScreen(tester, name);
    size(tester, Size(phone.width, tall), ratio: ratio);
    await pump(tester, faults, live, page);
    await captureScreen(tester, '$name-full');
  }

  for (final big in [false, true]) {
    final suffix = big ? '-200' : '';
    final phone = big ? const Size(320, 568) : const Size(393, 852);
    final ratio = big ? 2.0 : 3.0;

    testWidgets('light on after a clean scan$suffix', (tester) async {
      if (big) {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      addTearDown(tester.view.reset);
      final (faults, live) = await scanned(
        tester,
        SimulationScenario.healthyDriving,
        lightOn: true,
      );
      await shoot(
        tester,
        'monitor-faults-light-after-scan$suffix',
        const Scaffold(body: FaultsScreen()),
        faults,
        live,
        phone: phone,
        ratio: ratio,
        tall: big ? 7000 : 3000,
      );
      await shoot(
        tester,
        'monitor-guide-light-after-scan$suffix',
        guide({GuideQuestion.checkFirst, GuideQuestion.safety}),
        faults,
        live,
        phone: phone,
        ratio: ratio,
        tall: big ? 9000 : 4000,
      );
    }, skip: skipScreenshots);

    testWidgets('permanent codes$suffix', (tester) async {
      if (big) {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      addTearDown(tester.view.reset);
      final (cleared, clearedLive) = await scanned(
        tester,
        SimulationScenario.recentlyCleared,
      );
      await shoot(
        tester,
        'monitor-guide-permanent-only$suffix',
        guide({GuideQuestion.codes, GuideQuestion.readiness}),
        cleared,
        clearedLive,
        phone: phone,
        ratio: ratio,
        tall: big ? 9000 : 4000,
      );

      final (engine, engineLive) = await scanned(
        tester,
        SimulationScenario.checkEngine,
      );
      final p0420 = engine.stored!.codes.firstWhere((c) => c.code == 'P0420');
      await shoot(
        tester,
        'monitor-detail-also-permanent$suffix',
        FaultDetailScreen(dtc: p0420, tabs: null),
        engine,
        engineLive,
        phone: phone,
        ratio: ratio,
        tall: big ? 6000 : 2800,
      );
    }, skip: skipScreenshots);
  }
}

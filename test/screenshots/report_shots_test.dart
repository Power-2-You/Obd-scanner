import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/history/report_builder.dart';
import 'package:my_garage_hero_iq/history/report_pdf.dart';
import 'package:my_garage_hero_iq/obd/trip_computer.dart';
import 'package:my_garage_hero_iq/presentation/report/report_screen.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import '../history/report_rig.dart' show richReport, sampleTrip;
import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders the diagnostic report to build/screenshots/report-*.png, top to
/// bottom, plus the shared PDF and text (see screenshot_support.dart).
/// Skipped unless --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  /// Connects the demo scanner, scans for codes and drives for a while so
  /// the trip and every reading have something to show.
  Future<AppServices> session(
    WidgetTester tester,
    SimulationScenario scenario, {
    required String make,
    required String model,
    required int year,
    required String engine,
    String nickname = '',
    Size size = const Size(1179, 2556),
    double ratio = 3,
  }) async {
    final s = await boot(tester);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = ratio;
    await s.settings.completeOnboarding();
    await s.vehicles.add(
      make: make,
      model: model,
      year: year,
      engine: engine,
      nickname: nickname,
      vin: 'MGHDEM00000000099',
    );
    unawaited(s.connection.connectSimulated(scenario));
    await settle(tester, steps: 40);
    unawaited(s.faults.scan());
    await settle(tester, steps: 40);
    await settle(tester, steps: 160); // about half a minute of driving
    return s;
  }

  /// Opens a draft report as the app does. The trip computer runs on wall
  /// time, which barely moves in a widget test, so a realistic trip is
  /// passed in; everything else comes from the demo scanner.
  Future<void> openReport(
    WidgetTester tester,
    AppServices s, {
    TripSnapshot? trip,
  }) async {
    final ctx = tester.element(find.byType(Scaffold).first);
    final report = ReportBuilder.snapshot(
      connection: s.connection,
      faults: s.faults,
      live: s.live,
      vehicle: s.vehicles.active,
      trip: trip ?? s.trip.trip,
    );
    unawaited(
      Navigator.of(ctx).push(
        MaterialPageRoute<void>(
          builder: (_) => ReportScreen(report: report, saved: false),
        ),
      ),
    );
    await settle(tester, steps: 14);
  }

  Finder reportList() => find
      .descendant(
        of: find.byType(ReportScreen),
        matching: find.byType(Scrollable),
      )
      .first;

  ScrollPosition position(WidgetTester tester) =>
      tester.state<ScrollableState>(reportList()).position;

  Future<void> expand(WidgetTester tester, String section) async {
    final header = find.text(section);
    await tester.scrollUntilVisible(header, 300, scrollable: reportList());
    await tester.pump();
    await tester.tap(header);
    await settle(tester, steps: 6);
  }

  /// Captures the report a screen at a time, top to bottom.
  Future<void> captureAll(WidgetTester tester, String prefix) async {
    final pos = position(tester);
    pos.jumpTo(0);
    await settle(tester, steps: 4);
    var i = 0;
    await captureScreen(tester, '$prefix-${i++}');
    while (pos.pixels < pos.maxScrollExtent - 1 && i < 20) {
      pos.jumpTo(
        math.min(pos.pixels + pos.viewportDimension * 0.8, pos.maxScrollExtent),
      );
      await settle(tester, steps: 4);
      await captureScreen(tester, '$prefix-${i++}');
    }
  }

  Future<void> writeShares(WidgetTester tester, String name) async {
    final screen = tester.state(find.byType(ReportScreen));
    final report = (screen.widget as ReportScreen).report;
    await tester.runAsync(() async {
      Future<Uint8List> asset(String path) async =>
          (await rootBundle.load(path)).buffer.asUint8List();
      final bytes = await ReportPdf.build(
        report,
        brand: ReportPdfBrand(
          mark: await asset('assets/brand/mgh_icon_gold.png'),
          wordmark: await asset('assets/brand/mgh_wordmark_white.png'),
        ),
      );
      final dir = Directory('build/screenshots')..createSync(recursive: true);
      File('${dir.path}/$name.pdf').writeAsBytesSync(bytes);
      File('${dir.path}/$name.txt')
          .writeAsStringSync(ReportBuilder.toText(report));
    });
  }

  testWidgets('check-engine report', (tester) async {
    final s = await session(
      tester,
      SimulationScenario.checkEngine,
      make: 'Mazda',
      model: '3 SP25',
      year: 2016,
      engine: '2.5L petrol',
    );
    final now = DateTime.now();
    await openReport(
      tester,
      s,
      // Idling in the driveway while the codes were read.
      trip: TripSnapshot(
        startedAt: now.subtract(const Duration(minutes: 6, seconds: 40)),
        lastSampleAt: now,
        duration: const Duration(minutes: 6, seconds: 40),
        idleTime: const Duration(minutes: 6, seconds: 25),
        gapTime: const Duration(seconds: 15),
        maxSpeedKmh: 0,
        maxRpm: 1480,
        fuelUsedL: 0.11,
      ),
    );
    await captureScreen(tester, 'report-check-engine-top');
    await expand(tester, 'Live readings');
    await captureAll(tester, 'report-check-engine');
    await writeShares(tester, 'report-check-engine');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('turbo-diesel report', (tester) async {
    final s = await session(
      tester,
      SimulationScenario.turboDiesel,
      make: 'Toyota',
      model: 'HiLux SR5',
      year: 2019,
      engine: '2.8L turbo diesel',
      nickname: 'Work ute',
    );
    await openReport(tester, s, trip: sampleTrip(end: DateTime.now()));
    await captureScreen(tester, 'report-turbo-diesel-top');
    await expand(tester, 'Live readings');
    await captureAll(tester, 'report-turbo-diesel');
    await writeShares(tester, 'report-turbo-diesel');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('saved report with an AI explanation', (tester) async {
    final s = await boot(tester);
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    await s.settings.completeOnboarding();
    await settle(tester, steps: 4);
    final ctx = tester.element(find.byType(Scaffold).first);
    unawaited(ReportScreen.openSaved(ctx, richReport(withAi: true)));
    await settle(tester, steps: 14);
    await captureAll(tester, 'report-saved-ai');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('recently cleared report, small phone at 200 % text', (
    tester,
  ) async {
    final s = await session(
      tester,
      SimulationScenario.recentlyCleared,
      make: 'Hyundai',
      model: 'i30',
      year: 2017,
      engine: '2.0L petrol',
      size: const Size(640, 1136),
      ratio: 2,
    );
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openReport(tester, s, trip: sampleTrip(end: DateTime.now()));
    await expand(tester, 'Live readings');
    await captureAll(tester, 'report-small-200');
    expect(tester.takeException(), isNull);
    await shutdown(tester, s);
  }, skip: skipScreenshots);
}

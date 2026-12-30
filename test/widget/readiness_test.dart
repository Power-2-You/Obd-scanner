import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/mechanic/current_monitor.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/presentation/faults/fault_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/faults/fault_widgets.dart';
import 'package:my_garage_hero_iq/presentation/faults/faults_screen.dart';
import 'package:my_garage_hero_iq/presentation/faults/freeze_frame_card.dart';
import 'package:my_garage_hero_iq/presentation/faults/readiness_card.dart';
import 'package:my_garage_hero_iq/presentation/faults/scan_check_screen.dart';
import 'package:my_garage_hero_iq/presentation/faults/used_car_check.dart';

import '../support/simulator/simulated_vehicle.dart';

import 'package:provider/provider.dart';

import '../obd/simulator_data_test.dart' show ready;
import '../obd/test_support.dart';

/// Mode 01 PID 01 bytes after `41 01` (A, B, C, D) for a spark-ignition car
/// with misfire, fuel system, components, catalyst, evaporative, oxygen
/// sensor and heater tests fitted (7), [incomplete] being byte D.
MonitorStatus spark7({int incomplete = 0x00}) =>
    MonitorStatus.decode([0x00, 0x07, 0x65, incomplete]);

ClearedHistory history({double? km, int? warmUps, int? minutes}) =>
    ClearedHistory(distanceKm: km, warmUps: warmUps, minutes: minutes);

/// A simulated car, connected and scanned.
Future<FaultScanController> scanned(
  WidgetTester tester,
  SimulationScenario scenario,
) async {
  final session = await tester.runAsync(() => ready(scenario));
  final faults = FaultScanController(
    connection: readyConnection(session!),
    telemetry: Telemetry(log: DiagnosticLog()),
  );
  await tester.runAsync(faults.scan);
  return faults;
}

/// A scripted car, connected and scanned.
Future<FaultScanController> scannedScript(
  WidgetTester tester,
  Map<String, List<String?>> vehicle,
) async {
  final session = await tester.runAsync(
    () => readySession(ScriptedElm({...handshake(), ...vehicle})),
  );
  final faults = FaultScanController(
    connection: readyConnection(session!),
    telemetry: Telemetry(log: DiagnosticLog()),
  );
  await tester.runAsync(faults.scan);
  return faults;
}

Future<void> pumpPage(
  WidgetTester tester,
  FaultScanController faults,
  Widget page,
) async {
  tester.view.physicalSize = const Size(1179, 2556);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  // Nothing pushed on the last page stays on top of this one.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ConnectionController>.value(
          value: faults.connection,
        ),
        ChangeNotifierProvider<FaultScanController>.value(value: faults),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: page),
    ),
  );
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> showFaults(WidgetTester tester, FaultScanController f) =>
    pumpPage(tester, f, const Scaffold(body: FaultsScreen()));

/// One of the scan's extra checks, on its own page.
Future<void> showCheck(
  WidgetTester tester,
  FaultScanController f,
  ScanCheck check,
) => pumpPage(tester, f, ScanCheckScreen(check));

Future<void> showCard(WidgetTester tester, Widget card) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: SingleChildScrollView(child: card)),
    ),
  );
  await tester.pump(const Duration(seconds: 1));
}

/// The value shown on the row labelled [label].
Finder valueOf(String label, String value) => find.descendant(
  of: find.widgetWithText(FactRow, label),
  matching: find.text(value),
);

void main() {
  group('Used-car thresholds', () {
    UsedCarVerdict verdict({MonitorStatus? readiness, ClearedHistory? since}) =>
        UsedCarCheck.evaluate(
          readiness: readiness,
          sinceCleared: since,
        ).verdict;

    test('under 150 km since the clear reads as recent', () {
      expect(
        verdict(readiness: spark7(), since: history(km: 149, warmUps: 50)),
        UsedCarVerdict.recentlyCleared,
      );
      expect(
        verdict(readiness: spark7(), since: history(km: 150, warmUps: 50)),
        UsedCarVerdict.noSign,
      );
      expect(UsedCarCheck.recentDistanceKm, 150);
    });

    test('fewer than 10 warm-ups reads as recent', () {
      expect(
        verdict(readiness: spark7(), since: history(km: 900, warmUps: 9)),
        UsedCarVerdict.recentlyCleared,
      );
      expect(
        verdict(readiness: spark7(), since: history(km: 900, warmUps: 10)),
        UsedCarVerdict.noSign,
      );
      expect(UsedCarCheck.recentWarmUps, 10);
    });

    test('two unfinished self-tests read as recent when nothing else says '
        'otherwise', () {
      // Catalyst and evaporative tests unfinished, no counters reported.
      expect(
        verdict(readiness: spark7(incomplete: 0x05)),
        UsedCarVerdict.recentlyCleared,
      );
      // One unfinished test on its own is common: no verdict either way.
      expect(
        verdict(readiness: spark7(incomplete: 0x04)),
        UsedCarVerdict.cantTell,
      );
      expect(UsedCarCheck.manyNotReady, 2);
    });

    test('a clear long ago with tests still unfinished is its own caution', () {
      final check = UsedCarCheck.evaluate(
        readiness: spark7(incomplete: 0x05),
        sinceCleared: history(km: 8431, warmUps: 212),
      );
      expect(check.verdict, UsedCarVerdict.testsUnfinished);
      expect(check.isCaution, isTrue);
      expect(check.summary, contains('2 of its 7 self-tests still haven’t'));
    });

    test(
      'running time decides only when distance and warm-ups are missing',
      () {
        expect(
          verdict(readiness: spark7(), since: history(minutes: 239)),
          UsedCarVerdict.recentlyCleared,
        );
        expect(
          verdict(readiness: spark7(), since: history(minutes: 240)),
          UsedCarVerdict.noSign,
        );
        expect(
          verdict(readiness: spark7(), since: history(km: 5000, minutes: 30)),
          UsedCarVerdict.noSign,
        );
      },
    );

    test('nothing reported: can’t tell, and nothing is claimed', () {
      final check = UsedCarCheck.evaluate();
      expect(check.verdict, UsedCarVerdict.cantTell);
      expect(check.isCaution, isFalse);
      expect(check.summary, isNot(contains('finished')));
      expect(check.summary, isNot(contains('km')));
      // Readiness from byte A only (no B–D) is unknown, not "all ready".
      final byteA = UsedCarCheck.evaluate(
        readiness: MonitorStatus.decode([0x00]),
      );
      expect(byteA.verdict, UsedCarVerdict.cantTell);
      expect(byteA.supported, isNull);
    });

    test('counters without readiness say what the verdict rests on', () {
      final check = UsedCarCheck.evaluate(
        sinceCleared: history(km: 8431, warmUps: 212),
      );
      expect(check.verdict, UsedCarVerdict.noSign);
      expect(check.summary, contains('didn’t report its self-tests'));
    });

    test('counters at the top of their range read as "or more"', () {
      final check = UsedCarCheck.evaluate(
        readiness: spark7(),
        sinceCleared: history(km: 65535, warmUps: 255),
      );
      expect(check.summary, contains('65,535 km or more'));
      expect(check.summary, contains('255 or more warm-ups'));
    });

    test('codes found adds a question about them', () {
      final check = UsedCarCheck.evaluate(
        readiness: spark7(),
        sinceCleared: history(km: 1204, warmUps: 41),
        codes: 4,
      );
      expect(check.askTheSeller.first, contains('codes listed above'));
    });
  });

  group('Readiness source', () {
    final scanAt = DateTime(2026, 10, 26, 9);
    final scan = spark7(incomplete: 0x05);
    final live = spark7();

    test('live data read after the scan is used, and says so', () {
      final s = CurrentMonitor.pick(
        scanned: scan,
        scannedAt: scanAt,
        fresh: live,
        freshAt: scanAt.add(const Duration(minutes: 2)),
      );
      expect(s.status, same(live));
      expect(s.live, isTrue);
    });

    test('older or missing live data leaves the scan’s answer', () {
      expect(
        CurrentMonitor.pick(
          scanned: scan,
          scannedAt: scanAt,
          fresh: live,
          freshAt: scanAt.subtract(const Duration(minutes: 1)),
        ).status,
        same(scan),
      );
      final none = CurrentMonitor.pick(scanned: scan, scannedAt: scanAt);
      expect(none.status, same(scan));
      expect(none.live, isFalse);
    });
  });

  group('Readiness card', () {
    testWidgets('ready, not ready and not fitted tests', (tester) async {
      // Recently cleared: catalyst, evaporative, oxygen sensor and EGR tests
      // unfinished; heated catalyst, secondary air and the particulate
      // filter not fitted.
      await showCard(
        tester,
        ReadinessCard(
          monitor: CurrentMonitor(
            status: MonitorStatus.decode([0x00, 0x07, 0xE5, 0xA5]),
          ),
        ),
      );

      expect(find.text('4 not ready yet'), findsOneWidget);
      expect(
        find.bySemanticsLabel('4 of 8 emissions self-tests ready'),
        findsOneWidget,
      );
      expect(find.text(ReadinessCard.notReadyMeaning), findsOneWidget);
      for (final name in [
        'Catalytic converter',
        'Evaporative system',
        'Oxygen sensors',
        'EGR and variable valve timing',
      ]) {
        expect(valueOf(name, 'Not ready'), findsOneWidget, reason: name);
      }
      for (final name in [
        'Misfire',
        'Fuel system',
        'Comprehensive components',
        'Oxygen sensor heaters',
      ]) {
        expect(valueOf(name, 'Ready'), findsOneWidget, reason: name);
      }
      expect(find.text('Spark ignition (petrol, LPG)'), findsOneWidget);

      // Tests the car doesn't have are tucked away, never "not ready".
      expect(find.text('Not fitted to this car (3)'), findsOneWidget);
      expect(find.textContaining('Heated catalyst'), findsNothing);
      await tester.tap(find.text('Not fitted to this car (3)'));
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.textContaining(
          'Heated catalyst, Secondary air system, Petrol particulate filter.',
        ),
        findsOneWidget,
      );

      // Each test explains itself.
      await tester.tap(find.text('Evaporative system'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('What it needs to finish'), findsOneWidget);
      expect(
        find.textContaining('Often the slowest to finish'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Scan again once you’re parked'),
        findsOneWidget,
      );
    });

    testWidgets('all ready', (tester) async {
      await showCard(
        tester,
        ReadinessCard(monitor: CurrentMonitor(status: spark7())),
      );
      expect(find.text('All 7 self-tests ready'), findsOneWidget);
      expect(find.text('Not ready'), findsNothing);
      expect(find.text(ReadinessCard.notReadyMeaning), findsNothing);
      expect(find.text('Not fitted to this car (4)'), findsOneWidget);
    });

    testWidgets('readiness the car didn’t report is unknown, not ready', (
      tester,
    ) async {
      for (final status in [
        null,
        MonitorStatus.decode([0x00]),
      ]) {
        await showCard(
          tester,
          ReadinessCard(monitor: CurrentMonitor(status: status)),
        );
        expect(find.text('Not reported'), findsOneWidget);
        expect(find.bySemanticsLabel('Readiness not reported'), findsOneWidget);
        expect(find.text('Ready'), findsNothing);
        expect(find.textContaining('self-tests ready'), findsNothing);
      }
    });
  });

  group('Simulated cars', () {
    testWidgets('healthy car: no sign of recent clearing', (tester) async {
      final f = await scanned(tester, SimulationScenario.healthyDriving);
      await showFaults(tester, f);
      // The rows carry the short answers.
      expect(find.text('No sign of recent clearing'), findsOneWidget);
      expect(find.text('All self-tests ready'), findsOneWidget);
      expect(find.text('8,431 km driven'), findsOneWidget);
      await tester.ensureVisible(find.text('Used-car check'));
      await tester.tap(find.text('Used-car check'));
      await tester.pumpAndSettle();
      expect(find.text('Worth asking the seller'), findsNothing);
      expect(find.text('No sign of recent clearing'), findsOneWidget);
      expect(find.textContaining('8,431 km and 212 warm-ups'), findsOneWidget);
      await showCheck(tester, f, ScanCheck.readiness);
      expect(find.text('All 7 self-tests ready'), findsOneWidget);
      await showCheck(tester, f, ScanCheck.sinceCleared);
      expect(valueOf('Distance driven', '8,431 km'), findsOneWidget);
      expect(valueOf('Engine warm-ups', '212'), findsOneWidget);
      expect(valueOf('Engine running time', '304 h'), findsOneWidget);
      // The light is off and never was: no light-on counters.
      expect(find.textContaining('check-engine light on'), findsNothing);
    });

    testWidgets('check-engine car: codes, but no sign of recent clearing', (
      tester,
    ) async {
      final f = await scanned(tester, SimulationScenario.checkEngine);
      await showFaults(tester, f);
      expect(find.text('4 codes found'), findsOneWidget);
      expect(find.text('Check-engine light on'), findsOneWidget);
      await showCheck(tester, f, ScanCheck.usedCar);
      expect(find.text('No sign of recent clearing'), findsOneWidget);
      expect(
        find.text('What’s been done about the codes listed above?'),
        findsOneWidget,
      );
      await showCheck(tester, f, ScanCheck.sinceCleared);
      // Counters for the time the light has been on, as the car reports.
      expect(
        valueOf('Distance with the check-engine light on', '148 km'),
        findsOneWidget,
      );
      expect(
        valueOf('Running time with the check-engine light on', '5 h 12 min'),
        findsOneWidget,
      );
      await showFaults(tester, f);
      // Codes grouped by kind, each with its urgency.
      expect(find.text('Stored codes'), findsOneWidget);
      expect(find.text('Pending codes'), findsOneWidget);
      expect(find.text('Permanent codes'), findsNothing);
      expect(find.text('P0301'), findsOneWidget);
      expect(find.text('Inspect promptly'), findsNWidgets(2));
      expect(find.text('Check soon'), findsNWidgets(2));
    });

    testWidgets('recently cleared car: codes may have been cleared', (
      tester,
    ) async {
      final f = await scanned(tester, SimulationScenario.recentlyCleared);
      await showCheck(tester, f, ScanCheck.usedCar);
      expect(find.text('Codes may have been cleared recently'), findsOneWidget);
      expect(find.text('No sign of recent clearing'), findsNothing);
      expect(
        find.textContaining(
          '12 km and 2 warm-ups since its codes were last cleared, and 4 of '
          'its 8 self-tests haven’t finished',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('isn’t proof of a problem'), findsOneWidget);
      expect(
        find.text('When were the codes last cleared, and why?'),
        findsOneWidget,
      );
      await showFaults(tester, f);
      // No stored or pending codes, but the car keeps a permanent one, so
      // never "No codes found" – and qualified by the unfinished tests.
      expect(find.text('No codes found'), findsNothing);
      expect(find.text('1 permanent code'), findsOneWidget);
      expect(find.textContaining('may not have shown up yet'), findsOneWidget);
      expect(find.text('4 of 8 self-tests ready'), findsOneWidget);
      await showCheck(tester, f, ScanCheck.readiness);
      expect(find.text('4 not ready yet'), findsOneWidget);
    });

    testWidgets('turbo-diesel: compression-ignition self-tests', (
      tester,
    ) async {
      final f = await scanned(tester, SimulationScenario.turboDiesel);
      await showCheck(tester, f, ScanCheck.readiness);
      expect(find.text('Compression ignition (diesel)'), findsOneWidget);
      expect(find.text('All 9 self-tests ready'), findsOneWidget);
      for (final name in [
        'NMHC catalyst',
        'NOx after-treatment',
        'Boost pressure',
        'Exhaust gas sensors',
        'Diesel particulate filter',
        'EGR and variable valve timing',
      ]) {
        expect(valueOf(name, 'Ready'), findsOneWidget, reason: name);
      }
      // Petrol tests don't apply, so they aren't listed even as not fitted.
      expect(find.text('Catalytic converter'), findsNothing);
      expect(find.text('Evaporative system'), findsNothing);
      expect(find.textContaining('Not fitted'), findsNothing);
      await showCheck(tester, f, ScanCheck.usedCar);
      expect(find.text('No sign of recent clearing'), findsOneWidget);
    });

    testWidgets('older car that reports no counters: can’t tell', (
      tester,
    ) async {
      final f = await scanned(tester, SimulationScenario.legacyIso9141);
      await showCheck(tester, f, ScanCheck.usedCar);
      expect(
        find.text('Can’t tell when the codes were last cleared'),
        findsOneWidget,
      );
      expect(
        find.textContaining('which usually takes several drives'),
        findsOneWidget,
      );
      await showCheck(tester, f, ScanCheck.sinceCleared);
      expect(find.textContaining('didn’t report how far'), findsOneWidget);
    });
  });

  group('Nothing is claimed without data', () {
    testWidgets('no readiness and no counters', (tester) async {
      final f = await scannedScript(tester, {
        '03': ['7E80243000000000000\r\r>'],
        '07': ['7E80247000000000000\r\r>'],
        '0101': ['NO DATA\r\r>'],
      });
      expect(f.monitor, isNull);
      expect(f.sinceCleared, isNull);
      await showFaults(tester, f);
      // The light's state wasn't read, so it isn't shown either way.
      expect(find.textContaining('Check-engine light o'), findsNothing);
      expect(find.text('Not reported by this car'), findsOneWidget);
      expect(find.textContaining(' km'), findsNothing);

      await showCheck(tester, f, ScanCheck.readiness);
      expect(find.text('Not reported'), findsOneWidget);
      expect(find.text('Ready'), findsNothing);
      expect(find.text('Not ready'), findsNothing);
      await showCheck(tester, f, ScanCheck.usedCar);
      expect(
        find.text('Can’t tell when the codes were last cleared'),
        findsOneWidget,
      );
      expect(find.text('No sign of recent clearing'), findsNothing);
      expect(find.text('Codes may have been cleared recently'), findsNothing);
      expect(
        find.textContaining('didn’t report its self-tests'),
        findsOneWidget,
      );
      expect(find.textContaining(' km'), findsNothing);
      await showCheck(tester, f, ScanCheck.sinceCleared);
      expect(find.textContaining('didn’t report how far'), findsOneWidget);
      expect(find.textContaining(' km'), findsNothing);
    });
  });

  group('Freeze frame', () {
    testWidgets('check-engine car: P0301 shows when it happened', (
      tester,
    ) async {
      final f = await scanned(tester, SimulationScenario.checkEngine);
      final code = f.allCodes.firstWhere((c) => c.code == 'P0301');
      await pumpPage(tester, f, FaultDetailScreen(dtc: code));

      expect(find.text('When it happened'), findsOneWidget);
      expect(
        find.textContaining('A freeze frame is a snapshot of readings'),
        findsOneWidget,
      );
      for (final (label, value) in [
        ('Engine speed', '2140 rpm'),
        ('Vehicle speed', '62 km/h'),
        ('Coolant temperature', '88 °C'),
        ('Engine load', '41 %'),
        ('Short-term fuel trim', '+4.7 %'),
        ('Long-term fuel trim', '+7.8 %'),
        ('Manifold pressure', '58 kPa'),
        ('Intake air temperature', '28 °C'),
        ('Throttle position', '18 %'),
        ('Ignition timing', '12.0°'),
        ('Control module voltage', '14.2 V'),
        ('Time since engine start', '12 min 34 s'),
      ]) {
        expect(valueOf(label, value), findsOneWidget, reason: label);
      }
      expect(find.text('Closed loop (using oxygen sensor)'), findsOneWidget);
      // Each reading says what it means.
      expect(find.text('How fast the engine was turning.'), findsOneWidget);
      // The time is when the app read it, not when the fault happened.
      expect(find.textContaining('Read from your car at'), findsOneWidget);
      // The existing sections and the way to Diagnose remain.
      expect(find.text('Technical details'), findsOneWidget);
      expect(find.text(FaultDetailScreen.askLabel('P0301')), findsOneWidget);
    });

    testWidgets('another code shows the car’s one frame, labelled as such', (
      tester,
    ) async {
      final f = await scanned(tester, SimulationScenario.checkEngine);
      final code = f.allCodes.firstWhere((c) => c.code == 'P0420');
      await pumpPage(tester, f, FaultDetailScreen(dtc: code));

      expect(find.text('When it happened'), findsNothing);
      expect(find.text('Your car’s freeze frame'), findsOneWidget);
      expect(
        find.textContaining('belongs to P0301, so it may not describe P0420'),
        findsOneWidget,
      );
    });

    testWidgets('no frame, no section', (tester) async {
      final f = await scanned(tester, SimulationScenario.recentlyCleared);
      expect(f.freezeFrame, isNull);
      await pumpPage(
        tester,
        f,
        const FaultDetailScreen(
          dtc: DiagnosticTroubleCode(code: 'P0420', status: DtcStatus.stored),
        ),
      );
      expect(find.text('When it happened'), findsNothing);
      expect(find.text('Your car’s freeze frame'), findsNothing);
    });

    testWidgets('readings outside the catalogue’s limits say so in words', (
      tester,
    ) async {
      await showCard(
        tester,
        FreezeFrameCard(
          code: 'P0171',
          frame: FreezeFrame(
            triggerCode: 'P0171',
            values: const {
              Pids.rpm: 800,
              Pids.ltftB1: 14.1,
              Pids.moduleVoltage: 11.5,
              Pids.coolantTemp: 90,
            },
            readAt: DateTime(2026, 10, 26, 9),
          ),
        ),
      );
      expect(valueOf('Long-term fuel trim', '+14.1 % (high)'), findsOneWidget);
      expect(
        valueOf('Control module voltage', '11.5 V (very low)'),
        findsOneWidget,
      );
      expect(valueOf('Coolant temperature', '90 °C'), findsOneWidget);
    });
  });
}

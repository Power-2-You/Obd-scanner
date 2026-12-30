import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/dashboard_screen.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/metric_detail_screen.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/reading_feed.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/reading_row.dart';
import 'package:my_garage_hero_iq/presentation/dashboard/readings.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../support/simulator/simulated_transport.dart';

import 'app_flow_test.dart' show boot, settle, shutdown;
import 'live_tab_support.dart';

void main() {
  Future<AppServices> connect(
    WidgetTester tester,
    SimulationScenario scenario,
  ) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    // These look at the readings; the one-time "only when parked" card has
    // its own tests (dashboard_safety_test.dart).
    await s.settings.acknowledgeLiveDataSafety();
    await settle(tester, steps: 4);
    unawaited(s.connection.connectSimulated(scenario));
    await openLiveData(tester);
    await settle(tester, steps: 40);
    expect(s.connection.isReady, isTrue, reason: '$scenario should connect');
    return s;
  }

  Finder dashboard(Finder f) =>
      find.descendant(of: find.byType(DashboardScreen), matching: f);

  final scrollable = find
      .descendant(
        of: find.byType(DashboardScreen),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      )
      .first;

  /// Scrolls the dashboard from the top until [target] is on screen.
  Future<void> scrollTo(WidgetTester tester, Finder target) async {
    tester.state<ScrollableState>(scrollable).position.jumpTo(0);
    await settle(tester, steps: 2);
    await tester.scrollUntilVisible(target, 300, scrollable: scrollable);
    await settle(tester, steps: 2);
  }

  Finder header(String title) => dashboard(
    find.byWidgetPredicate((w) => w is SectionHeader && w.title == title),
  );

  Finder tile(String label) => dashboard(
    find.byWidgetPredicate((w) => w is MetricRow && w.label == label),
  );

  Finder check(String title) => dashboard(
    find.byWidgetPredicate((w) => w is CheckRow && w.title == title),
  );

  /// One line of the checks under the readings.
  Future<CheckRow> checkRow(WidgetTester tester, String title) async {
    await scrollTo(tester, check(title));
    return tester.widget<CheckRow>(check(title));
  }

  group('dashboard with each car', () {
    testWidgets('healthy drive: dials, pins, every category, then checks', (
      tester,
    ) async {
      final s = await connect(tester, SimulationScenario.healthyDriving);
      expect(dashboard(find.byType(ArcGauge)), findsNWidgets(2));
      // The facts line: odometer from the car, its fuel and the bus.
      expect(
        dashboard(find.textContaining(RegExp(r'^Petrol, [\d,]+ km, CAN$'))),
        findsOneWidget,
      );
      // It is a reading screen: dials before pins, and no health score,
      // checks or reminders in the way of the readings.
      expect(find.byType(HealthRow), findsNothing);

      await scrollTo(tester, header('Pinned'));
      for (final label in ['Coolant', 'Voltage', 'Fuel', 'Engine load']) {
        expect(tile(label), findsWidgets, reason: label);
      }

      // A section per category, each reading a row.
      for (final title in [
        'Driving',
        'Engine',
        'Temperatures',
        'Fuel',
        'Air & throttle',
        'Battery & electrical',
        'Emissions',
        'Since codes were cleared',
        'Vehicle details',
        'This trip',
      ]) {
        await scrollTo(tester, header(title));
        expect(header(title), findsOneWidget, reason: title);
      }
      // What isn't a live reading comes after them, a line each.
      expect((await checkRow(tester, 'Fault codes')).value, '0');
      expect(dashboard(find.byType(HealthRow)), findsOneWidget);
      expect(check('Battery test'), findsOneWidget);
      // Words, not codes, for enumerated readings.
      await scrollTo(tester, dashboard(find.text('OBD standard')));
      expect(dashboard(find.text('Fuel type')), findsOneWidget);

      // Calculated values are recorded once per cycle for their trends.
      final feed = ReadingFeed.of(tester.element(find.byType(DashboardScreen)));
      expect(feed.seriesOf('fuel_flow'), isNotEmpty);
      expect(feed.seriesOf('adapter_voltage'), isNotEmpty);
      await shutdown(tester, s);
    });

    testWidgets('check engine: codes and the light are flagged', (
      tester,
    ) async {
      final s = await connect(tester, SimulationScenario.checkEngine);
      final codes = await checkRow(tester, 'Fault codes');
      expect(codes.value, '3');
      expect(codes.status, AppColors.danger);
      // Before a scan the light and the three codes the car reports are
      // scored, as a scan's codes would be.
      expect(find.textContaining('Needs attention'), findsOneWidget);
      // Idling: economy waits for the car to move instead of guessing.
      await scrollTo(tester, tile('Economy'));
      final economy = tester.widget<MetricRow>(tile('Economy').first);
      expect(economy.value, isNull);
      expect(economy.statusText, 'Shown when moving');
      expect(economy.calculated, isTrue);
      await shutdown(tester, s);
    });

    testWidgets('two modules: the missing voltage is listed, not a row', (
      tester,
    ) async {
      final s = await connect(tester, SimulationScenario.multiModule);
      await scrollTo(tester, header('Pinned'));
      expect(tile('Voltage'), findsNothing);
      expect(
        dashboard(find.textContaining('Not reported by this vehicle: Voltage')),
        findsOneWidget,
      );
      await scrollTo(tester, header('Battery & electrical'));
      // The scanner's own measurement stands in.
      await scrollTo(tester, tile('Battery at port'));
      expect(tile('Battery at port'), findsOneWidget);
      await shutdown(tester, s);
    });

    testWidgets('older car: few readings, the rest quietly not reported', (
      tester,
    ) async {
      final s = await connect(tester, SimulationScenario.legacyIso9141);
      expect(dashboard(find.textContaining('ISO 9141-2')), findsOneWidget);
      await scrollTo(tester, header('Fuel'));
      // Nothing in the fuel section but the quiet line, which opens.
      expect(tile('Fuel'), findsNothing);
      expect(tile('Boost'), findsNothing);
      final fuelLine = find.text('Not reported by this vehicle (16)');
      await scrollTo(tester, fuelLine);
      await tester.tap(fuelLine);
      await settle(tester, steps: 6);
      expect(find.text('Fuel tank level'), findsOneWidget);
      // Each name leads to its explanation.
      await tester.tap(find.text('Fuel tank level'));
      await settle(tester, steps: 8);
      expect(find.byType(MetricDetailScreen), findsOneWidget);
      expect(find.text('Not supported by vehicle'), findsOneWidget);
      await tester.pageBack();
      await settle(tester, steps: 6);
      await shutdown(tester, s);
    });

    testWidgets('turbo diesel: boost from the car\'s own pressures', (
      tester,
    ) async {
      final s = await connect(tester, SimulationScenario.turboDiesel);
      expect(dashboard(find.textContaining('Diesel')), findsOneWidget);
      // A diesel's dial reds out sooner.
      final rpm = tester.widget<ArcGauge>(
        dashboard(
          find.byWidgetPredicate((w) => w is ArcGauge && w.unit == 'rpm'),
        ),
      );
      expect((rpm.max, rpm.warnAbove), (6000, 4500));
      await scrollTo(tester, tile('Boost'));
      final boost = tester.widget<MetricRow>(tile('Boost').first);
      expect(boost.value, isNotNull);
      expect(boost.value, greaterThanOrEqualTo(0));
      expect(boost.calculated, isTrue);
      await shutdown(tester, s);
    });

    testWidgets('codes recently cleared: the counters and self-tests show it', (
      tester,
    ) async {
      final s = await connect(tester, SimulationScenario.recentlyCleared);
      await settle(tester, steps: 40);
      final ready = (await checkRow(tester, 'Emissions self-tests')).value!;
      final parts = ready.split(' of ').map(int.parse).toList();
      expect(parts.first, lessThan(parts.last), reason: ready);
      await scrollTo(tester, tile('Distance since clear'));
      final distance = tester.widget<MetricRow>(tile('Distance since clear'));
      expect(distance.value, lessThan(100));
      final notFinished = dashboard(find.textContaining('Not finished yet:'));
      await scrollTo(tester, notFinished);
      expect(notFinished, findsOneWidget);
      await shutdown(tester, s);
    });

    testWidgets('ignition off: asks for the ignition', (tester) async {
      final s = await boot(tester);
      await s.settings.completeOnboarding();
      await settle(tester, steps: 4);
      unawaited(s.connection.connectSimulated(SimulationScenario.ignitionOff));
      await openLiveData(tester);
      await settle(tester, steps: 60);
      expect(
        dashboard(find.textContaining('your car isn’t answering. Turn the')),
        findsOneWidget,
      );
      expect(dashboard(find.text('Connect scanner')), findsOneWidget);
      await shutdown(tester, s);
    });
  });

  testWidgets('filter chips show one category at a time', (tester) async {
    final s = await connect(tester, SimulationScenario.healthyDriving);
    final temps = dashboard(
      find.byWidgetPredicate(
        (w) =>
            w is FilterChips && w.options.any((o) => o.label == 'Temperatures'),
      ),
    );
    Future<void> pick(String label) async {
      final chip = find.descendant(of: temps, matching: find.text(label));
      await tester.ensureVisible(chip);
      await settle(tester, steps: 4);
      await tester.tap(chip);
      await settle(tester, steps: 6);
    }

    await scrollTo(tester, temps);
    await pick('Temperatures');
    await scrollTo(tester, header('Temperatures'));
    expect(header('Temperatures'), findsOneWidget);
    expect(header('Driving'), findsNothing);
    expect(header('Engine'), findsNothing);
    await scrollTo(tester, tile('Oil temp'));
    expect(tile('Oil temp'), findsOneWidget);

    await pick('All');
    await scrollTo(tester, header('Driving'));
    expect(header('Driving'), findsOneWidget);
    await shutdown(tester, s);
  });

  testWidgets('a row opens its reading; pins are kept on the phone', (
    tester,
  ) async {
    final s = await connect(tester, SimulationScenario.healthyDriving);
    expect(s.settings.isPinned('oil_temp'), isFalse);

    await scrollTo(tester, tile('Oil temp'));
    await tester.tap(tile('Oil temp').first);
    await settle(tester, steps: 10);
    expect(find.byType(MetricDetailScreen), findsOneWidget);
    expect(find.text('Engine oil temperature'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await settle(tester, steps: 4);
    expect(s.settings.dashboardPins.last, 'oil_temp');
    await tester.pageBack();
    await settle(tester, steps: 8);

    // Pinned at the end of the list, and saved.
    await scrollTo(tester, header('Pinned'));
    final reloaded = SettingsRepository(s.store);
    await reloaded.load();
    expect(reloaded.dashboardPins, contains('oil_temp'));

    // Unpinned from the Edit sheet.
    await tester.tap(
      find.descendant(of: header('Pinned'), matching: find.text('Edit')),
    );
    await settle(tester, steps: 8);
    await tester.tap(find.byTooltip('Unpin Coolant'));
    await settle(tester, steps: 4);
    expect(s.settings.isPinned('coolant_temp'), isFalse);
    await tester.tap(find.text('Restore the original pins'));
    await settle(tester, steps: 4);
    expect(s.settings.dashboardPins, SettingsRepository.defaultDashboardPins);
    await tester.tapAt(const Offset(20, 40));
    await settle(tester, steps: 8);
    await shutdown(tester, s);
  });

  testWidgets('an estimated reading is marked "≈ est." and said once', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Center(
            child: SizedBox(
              width: 260,
              child: ReadingRowView(
                view: ReadingView(
                  key: 'fuel_flow',
                  source: ReadingSource.calculated,
                  label: 'Fuel flow',
                  unit: 'L/h',
                  decimals: 1,
                  value: 3.1,
                  estimated: true,
                  statusLabel: 'estimated',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('≈ est.'), findsOneWidget);
    expect(find.bySemanticsLabel('Fuel flow, 3.1 L/h, estimated'), findsOne);
    handle.dispose();
  });

  testWidgets('the checks say in words what their colours show', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final s = await connect(tester, SimulationScenario.checkEngine);
    await checkRow(tester, 'Emissions self-tests');
    expect(
      find.bySemanticsLabel(
        'Fault codes, 3 stored, as reported by your car, check-engine '
        'light on',
      ),
      findsOne,
    );
    expect(
      find.text(
        'Check-engine light is on. Reported by your car. Scan to read '
        'them.',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Emissions self-tests\. \d+ of \d+ ready\. '),
      ),
      findsOne,
    );
    await shutdown(tester, s);
    handle.dispose();
  });

  testWidgets('pause and resume keep the honest labels', (tester) async {
    final s = await connect(tester, SimulationScenario.healthyDriving);
    expect(find.textContaining('Live, updated'), findsOneWidget);
    await tester.tap(find.byTooltip('Pause live data'));
    await settle(tester, steps: 4);
    expect(s.live.polling, isFalse);
    expect(find.text('Paused'), findsWidgets);
    await tester.tap(find.byTooltip('Resume live data'));
    await settle(tester, steps: 6);
    expect(s.live.polling, isTrue);
    await shutdown(tester, s);
  });

  testWidgets('not connected: one way in, and the last scan stays on Scan', (
    tester,
  ) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await s.vehicles.add(make: 'Toyota', model: 'Corolla', year: 2015);
    final car = s.vehicles.active!;
    await s.history.save(
      DiagnosticReport(
        id: 'saved-1',
        createdAt: DateTime(2026, 10, 12, 15, 41),
        scannerName: 'OBDII',
        vehicleId: car.id,
        vehicle: car.toJson(includeVin: false),
        storedCodes: const [
          DiagnosticTroubleCode(code: 'P0301', status: DtcStatus.stored),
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
            key: 'rpm',
            name: 'Engine speed',
            unit: 'rpm',
            status: 'live',
            value: 780,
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
    await settle(tester, steps: 10);

    await openLiveData(tester);
    expect(dashboard(find.text('Connect your OBD2 scanner')), findsOneWidget);
    expect(dashboard(find.text('Connect scanner')), findsOneWidget);
    // Nothing of an old scan here to take for a live reading.
    expect(dashboard(find.textContaining('12 Oct')), findsNothing);

    await tester.tap(find.text(HomeTabs.labels[HomeTabs.scan]));
    await settle(tester, steps: 6);
    final when = find.textContaining('12 Oct');
    await tester.scrollUntilVisible(when, 300);
    await settle(tester, steps: 2);
    expect(when, findsOneWidget);
    // The health those saved readings gave: the light (−25) and one code
    // (−10), the same checks as the live score.
    expect(tester.widget<ScoreRing>(find.byType(ScoreRing)).value, 65);
    await tester.tap(when);
    await settle(tester, steps: 10);
    expect(find.text('P0301'), findsWidgets);
    await tester.pageBack();
    await settle(tester, steps: 6);
  });

  test('durations and counters read naturally, never finer than reported', () {
    ({double? value, String unit, int decimals}) d(
      String key,
      double v,
      String unit,
    ) => displayOf(key, v, unit, 0);
    expect(d('run_time', 45, 's'), (value: 45, unit: 's', decimals: 0));
    expect(d('run_time', 754, 's'), (value: 12, unit: 'min', decimals: 0));
    // Minutes from the car stay minutes: 0 min is not "0 s".
    expect(d('time_with_mil', 0, 'min'), (value: 0, unit: 'min', decimals: 0));
    expect(d('time_with_mil', 312, 'min'), (
      value: 5.2,
      unit: 'h',
      decimals: 1,
    ));
    expect(d('time_since_clear', 18240, 'min'), (
      value: 304,
      unit: 'h',
      decimals: 0,
    ));
    expect(displayOf('odometer', 48213.7, 'km', 1), (
      value: 48213,
      unit: 'km',
      decimals: 0,
    ));
    expect(displayOf('coolant_temp', 92.4, '°C', 0), (
      value: 92.4,
      unit: '°C',
      decimals: 0,
    ));
    expect(displayOf('speed', null, 'km/h', 0).value, isNull);
    expect(formatDuration(const Duration(hours: 1, minutes: 5)), '1 h 05 min');
    expect(
      formatDuration(const Duration(minutes: 12, seconds: 4)),
      '12 min 04 s',
    );
    expect(formatDuration(const Duration(seconds: 45)), '45 s');
  });

  test('pins load and save like the other settings', () async {
    final store = MemoryDocumentStore();
    final a = SettingsRepository(store);
    await a.load();
    expect(a.dashboardPins, SettingsRepository.defaultDashboardPins);
    await a.setPinned('oil_temp', true);
    await a.setPinned('coolant_temp', false);
    await a.setPinned('oil_temp', true); // already pinned: no duplicate
    final b = SettingsRepository(store);
    await b.load();
    expect(b.dashboardPins.first, 'module_voltage');
    expect(b.dashboardPins.last, 'oil_temp');
    expect(b.dashboardPins.where((k) => k == 'oil_temp'), hasLength(1));
    expect(b.isPinned('coolant_temp'), isFalse);
    await b.setDashboardPins(const []);
    final c = SettingsRepository(store);
    await c.load();
    expect(c.dashboardPins, isEmpty);
  });
}

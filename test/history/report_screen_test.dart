import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/history/report_content.dart';
import 'package:my_garage_hero_iq/presentation/report/report_parts.dart';
import 'package:my_garage_hero_iq/presentation/report/report_screen.dart';
import 'package:my_garage_hero_iq/presentation/report/report_share.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../transport/fake_ble.dart';
import '../widget/app_flow_test.dart' show boot, settle, shutdown;
import 'report_rig.dart';

Future<AppServices> pumpReport(
  WidgetTester tester,
  DiagnosticReport report, {
  bool saved = false,
  Size size = const Size(1179, 2556),
  double ratio = 3,
  Future<void> Function(AppServices s)? before,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  final s = await AppServices.create(
    store: MemoryDocumentStore(),
    gateway: FakeBleGateway(services: const []),
  );
  addTearDown(s.dispose);
  await before?.call(s);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<AppServices>.value(value: s),
        ChangeNotifierProvider<HistoryRepository>.value(value: s.history),
        ChangeNotifierProvider<VehicleRepository>.value(value: s.vehicles),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: ReportScreen(report: report, saved: saved),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return s;
}

Finder get _list => find
    .descendant(
      of: find.byType(ReportScreen),
      matching: find.byType(Scrollable),
    )
    .first;

/// Scrolls the report from the top until [target] is on screen.
Future<void> scrollTo(WidgetTester tester, Finder target) async {
  tester.state<ScrollableState>(_list).position.jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(target, 250, scrollable: _list);
  await tester.pump();
}

void main() {
  tearDown(() => ReportShare.debugShare = null);

  testWidgets('every part of the report has its section', (tester) async {
    await pumpReport(tester, richReport());
    expect(find.text('Simulated data · not from a real vehicle'), findsOne);
    expect(find.text('Work ute'), findsOneWidget);
    expect(find.text('Needs attention'), findsOneWidget);
    for (final title in [
      'Fault codes',
      'Freeze frame · P0301',
      'Readiness monitors',
      'Since codes were last cleared',
      'Live readings',
      'Calculated by the app',
      'Trip since connecting',
      'Vehicle and scanner',
      'Recommended next steps',
    ]) {
      await scrollTo(tester, find.text(title));
      expect(find.text(title), findsOneWidget, reason: title);
    }
    await scrollTo(tester, find.text('Catalytic converter'));
    expect(find.text('Not ready'), findsWidgets);
    await scrollTo(tester, find.text('≈ 1.6 L/h'));
    expect(find.text('Estimated from airflow – petrol engines only'), findsOne);
  });

  testWidgets('long sections open and close', (tester) async {
    await pumpReport(tester, richReport());
    await scrollTo(tester, find.text('Live readings'));
    expect(find.byType(ReadingsCard), findsNothing, reason: 'closed at first');
    await tester.tap(find.text('Live readings'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('112 °C · high'));
    expect(find.byType(ReadingsCard), findsOneWidget);
    expect(find.text('Not supported by vehicle'), findsOneWidget);
    expect(find.text('Out of date'), findsOneWidget);

    await scrollTo(tester, find.text('Freeze frame · P0301'));
    await tester.tap(find.text('Freeze frame · P0301'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Saved by ECU 7E8'), findsNothing);
  });

  testWidgets('the section headings say whether they are open', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpReport(tester, richReport());
    await scrollTo(tester, find.text('Live readings'));
    expect(
      tester.getSemantics(find.text('Live readings')),
      matchesSemantics(
        label: 'Live readings, 6',
        isHeader: true,
        isButton: true,
        hasExpandedState: true,
        isExpanded: false,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
        hint: 'Shows this section',
      ),
    );
    semantics.dispose();
  });

  testWidgets('Share as text hands over the whole report', (tester) async {
    ShareParams? shared;
    ReportShare.debugShare = (p) async => shared = p;
    await pumpReport(tester, richReport(), saved: true);
    await scrollTo(tester, find.text('Share as text'));
    await tester.tap(find.text('Share as text'));
    await tester.pump();
    expect(shared!.subject, 'Diagnostic report (simulated) – Work ute');
    expect(shared!.text, contains('*** SIMULATED DATA'));
    expect(shared!.text, contains('FREEZE FRAME (P0301)'));
    expect(shared!.text, contains('READINESS MONITORS (SELF-TESTS)'));
    expect(shared!.text, contains('TRIP SINCE CONNECTING'));
  });

  testWidgets('Share PDF hands over a PDF file and says when it is busy', (
    tester,
  ) async {
    ShareParams? shared;
    ReportShare.debugShare = (p) async => shared = p;
    await pumpReport(tester, richReport(), saved: true);
    await scrollTo(tester, find.text('Share PDF'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Share PDF'));
      // Real time for the document to be laid out.
      for (var i = 0; i < 50 && shared == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await tester.pump();
      }
    });
    await tester.pump();
    final file = shared!.files!.single;
    expect(file.mimeType, 'application/pdf');
    final bytes = await tester.runAsync(file.readAsBytes);
    expect(String.fromCharCodes(bytes!.take(5)), '%PDF-');
    expect(
      shared!.fileNameOverrides!.single,
      'Diagnostic report - Work ute - 26 Oct 2026 (simulated).pdf',
    );
    expect(find.text('Share PDF'), findsOneWidget, reason: 'ready again');
  });

  testWidgets('the header share button offers both formats', (tester) async {
    ShareParams? shared;
    ReportShare.debugShare = (p) async => shared = p;
    await pumpReport(tester, richReport());
    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    expect(find.text('Share this report'), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    expect(shared!.text, contains('DIAGNOSTIC REPORT'));
  });

  testWidgets('choosing a vehicle keeps the VIN out of the report', (
    tester,
  ) async {
    final s = await pumpReport(
      tester,
      DiagnosticReport(
        id: 'pick-1',
        createdAt: DateTime(2026, 10, 26),
        dataOrigin: 'live',
        scannerName: 'IQ',
      ),
      before: (s) async {
        await s.vehicles.add(
          make: 'Mazda',
          model: 'CX-5',
          year: 2021,
          vin: 'JM3KFBDM1M0123456',
          nickname: 'Family wagon',
        );
      },
    );
    expect(find.text('Choose a vehicle'), findsOneWidget);
    await tester.tap(find.text('Choose a vehicle'));
    await tester.pumpAndSettle();
    expect(find.text('Which vehicle is this report for?'), findsOneWidget);
    await tester.tap(find.text('Family wagon').last);
    await tester.pumpAndSettle();
    expect(find.text('Family wagon'), findsOneWidget);
    expect(find.text('2021 Mazda CX-5'), findsOneWidget);

    await scrollTo(tester, find.text('Save to garage'));
    await tester.tap(find.text('Save to garage'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final saved = s.history.reports.single;
    expect(saved.vehicleName, 'Family wagon');
    expect(saved.vehicle!.containsKey('vin'), isFalse);
    expect(saved.toJson().toString(), isNot(contains('JM3KFBDM1M0123456')));
  });

  testWidgets('a report from the previous version says what it never '
      'recorded', (tester) async {
    await pumpReport(
      tester,
      DiagnosticReport.fromJson(legacyJson()),
      saved: true,
    );
    expect(find.text('Readiness monitors'), findsNothing);
    expect(find.text('Freeze frame'), findsNothing);
    expect(find.text('Self-tests not reported'), findsNothing);
    expect(find.text('Distance since clear not reported'), findsNothing);
    expect(find.text('Check-engine light'), findsWidgets);
    await scrollTo(tester, find.text(ReportContent.earlierVersionNote));
    expect(find.text(ReportContent.earlierVersionNote), findsOneWidget);
  });

  testWidgets('a draft from the app holds everything the scan found', (
    tester,
  ) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 30);
    unawaited(s.faults.scan());
    await settle(tester, steps: 30);

    unawaited(
      ReportScreen.openDraft(tester.element(find.byType(Scaffold).first)),
    );
    await settle(tester, steps: 12);
    final report = tester
        .widget<ReportScreen>(find.byType(ReportScreen))
        .report;
    expect(report.isSimulated, isTrue);
    expect(report.freezeFrame?.triggerCode, 'P0301');
    expect(report.readiness, isNotNull);
    expect(report.trip, isNotNull, reason: 'from the app-wide trip computer');
    expect(report.health?.score, isNotNull);
    expect(find.text('Simulated data · not from a real vehicle'), findsOne);
    await scrollTo(tester, find.text('Freeze frame · P0301'));
    expect(find.text('Freeze frame · P0301'), findsOneWidget);
    await shutdown(tester, s);
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('fits a 320-point phone at ${(scale * 100).round()}% text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpReport(
        tester,
        richReport(withAi: true),
        size: const Size(640, 1136),
        ratio: 2,
      );
      await scrollTo(tester, find.text('Live readings'));
      await tester.tap(find.text('Live readings'));
      await tester.pumpAndSettle();
      final pos = tester.state<ScrollableState>(_list).position;
      while (pos.pixels < pos.maxScrollExtent) {
        pos.jumpTo((pos.pixels + 400).clamp(0, pos.maxScrollExtent));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Share as text'), findsOneWidget);
    });
  }
}

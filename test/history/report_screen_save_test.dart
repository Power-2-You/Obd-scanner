import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/presentation/report/report_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';

import '../transport/fake_ble.dart';

class FlakyStore extends MemoryDocumentStore {
  bool failWrites = false;

  @override
  Future<void> write(String key, Object json) async {
    if (failWrites) throw StateError('disk full');
    return super.write(key, json);
  }
}

DiagnosticReport sample(FaultScanState state) => DiagnosticReport(
  id: 'r1',
  createdAt: DateTime(2026, 1, 1, 9),
  dataOrigin: 'live',
  scannerName: 'IQ',
  faultScan: state,
  milOn: true,
  reportedDtcCount: 3,
);

Future<AppServices> pumpReport(
  WidgetTester tester,
  DocumentStore store,
  DiagnosticReport report,
) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final s = await AppServices.create(
    store: store,
    gateway: FakeBleGateway(services: const []),
  );
  addTearDown(s.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<AppServices>.value(value: s),
        ChangeNotifierProvider<HistoryRepository>.value(value: s.history),
        ChangeNotifierProvider<VehicleRepository>.value(value: s.vehicles),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: ReportScreen(report: report, saved: false),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return s;
}

void main() {
  testWidgets('a failed save says so calmly and does not claim it saved', (
    tester,
  ) async {
    final store = FlakyStore();
    final s = await pumpReport(tester, store, sample(FaultScanState.complete));
    store.failWrites = true;

    await tester.scrollUntilVisible(
      find.text('Save to garage'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save to garage'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Couldn’t save the report'), findsOneWidget);
    expect(find.text('Saved'), findsNothing);
    expect(find.text('Save to garage'), findsOneWidget); // can try again
    expect(s.history.reports, isEmpty); // memory matches disk

    // Once the disk works again the same button saves it.
    store.failWrites = false;
    await tester.tap(find.text('Save to garage'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Saved'), findsOneWidget);
    expect(s.history.reports.single.id, 'r1');
  });

  testWidgets('a report with no fault answer says "Result unknown"', (
    tester,
  ) async {
    await pumpReport(
      tester,
      MemoryDocumentStore(),
      sample(FaultScanState.unreadable),
    );
    expect(find.text('Fault codes'), findsOneWidget); // no "(0)" count
    expect(find.textContaining('Result unknown'), findsOneWidget);
    expect(find.textContaining('not an all-clear'), findsOneWidget);
    expect(find.textContaining('No stored or pending codes'), findsNothing);
    expect(find.textContaining('reports 3 stored codes'), findsWidgets);
  });

  testWidgets('a report that was never scanned says "Not scanned"', (
    tester,
  ) async {
    await pumpReport(
      tester,
      MemoryDocumentStore(),
      sample(FaultScanState.notScanned),
    );
    expect(find.textContaining('Not scanned'), findsOneWidget);
    expect(find.textContaining('No stored or pending codes'), findsNothing);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/presentation/faults/faults_screen.dart';
import 'package:provider/provider.dart';

import '../obd/test_support.dart';

const _noData = 'NO DATA\r\r>';

Future<void> show(
  WidgetTester tester,
  Map<String, List<String?>> vehicle, {
  bool scan = true,
  double bottomInset = 0,
}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final session = await tester.runAsync(
    () => readySession(ScriptedElm({...handshake(), ...vehicle})),
  );
  final ConnectionController connection = readyConnection(session!);
  final faults = FaultScanController(
    connection: connection,
    telemetry: Telemetry(log: DiagnosticLog()),
  );
  if (scan) await tester.runAsync(faults.scan);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ConnectionController>.value(value: connection),
        ChangeNotifierProvider<FaultScanController>.value(value: faults),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        // The shell reports the floating tab bar's height as bottom padding
        // when content scrolls under it.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(padding: EdgeInsets.only(bottom: bottomInset)),
          child: child!,
        ),
        home: const Scaffold(body: FaultsScreen()),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('no module answered: unknown, never the green "No fault codes"', (
    tester,
  ) async {
    await show(tester, {
      '03': [_noData],
      '07': [_noData],
      '0101': ['7E80641018307650000\r\r>'], // MIL on, 3 DTCs
    });

    expect(find.text('No fault codes'), findsNothing);
    expect(find.textContaining('did not report any stored'), findsNothing);
    expect(find.text('Scan complete'), findsNothing);
    expect(find.text('Result unknown'), findsOneWidget);
    expect(find.text('Couldn’t read the codes'), findsOneWidget);
    expect(find.textContaining('not an all-clear'), findsOneWidget);
    expect(find.text('Check-engine light on'), findsOneWidget);
    expect(find.textContaining('reports 3 stored codes'), findsOneWidget);
    // The way forward is offered.
    expect(find.text('Scan again'), findsOneWidget);
  });

  testWidgets('a module that answered with zero codes is a real all-clear', (
    tester,
  ) async {
    await show(tester, {
      '03': ['7E80243000000000000\r\r>'],
      '07': ['7E80247000000000000\r\r>'],
      '0101': ['7E80641010007650000\r\r>'], // MIL off, 0 DTCs
    });
    expect(find.text('No fault codes'), findsOneWidget);
    expect(find.text('Scan complete'), findsOneWidget);
    expect(find.text('Result unknown'), findsNothing);
  });

  testWidgets('stored answered but pending silent is not a full all-clear', (
    tester,
  ) async {
    await show(tester, {
      '03': ['7E80243000000000000\r\r>'],
      '07': [_noData],
      '0101': ['7E80641010007650000\r\r>'],
    });
    expect(find.text('No fault codes'), findsNothing);
    expect(find.text('No codes returned'), findsOneWidget);
    expect(find.text('Scan incomplete'), findsOneWidget);
    expect(find.textContaining('pending codes are unknown'), findsOneWidget);
  });

  testWidgets('MIL on with nothing returned carries a caution, not green', (
    tester,
  ) async {
    await show(tester, {
      '03': ['7E80243000000000000\r\r>'],
      '07': ['7E80247000000000000\r\r>'],
      '0101': ['7E80641018007650000\r\r>'], // MIL on, 0 DTCs
    });
    expect(find.text('No fault codes'), findsNothing);
    expect(find.textContaining('check-engine light is on'), findsOneWidget);
  });

  testWidgets('before a scan: what the scan checks, and how to do it safely', (
    tester,
  ) async {
    await show(tester, const {}, scan: false);
    expect(find.text('Check for fault codes'), findsOneWidget);
    for (final item in [
      'Stored, pending and permanent codes',
      'Emissions readiness',
      'Freeze frame',
      'Since codes were cleared',
    ]) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
    expect(find.text('Scan for codes'), findsOneWidget);
    expect(find.textContaining('handbrake on'), findsOneWidget);
    // Nothing is claimed before the car has been asked.
    expect(find.text('Used-car check'), findsNothing);
    expect(find.textContaining('Check-engine light'), findsNothing);
  });

  testWidgets('scroll content clears the floating tab bar', (tester) async {
    await show(tester, const {
      '03': ['7E80243000000000000\r\r>'],
      '07': ['7E80247000000000000\r\r>'],
      '0101': ['7E80641010007650000\r\r>'],
    }, bottomInset: 96);
    final scroll = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    );
    expect((scroll.padding! as EdgeInsets).bottom, Space.section + 96);
  });
}

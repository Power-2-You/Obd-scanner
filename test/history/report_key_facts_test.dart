import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/presentation/report/report_summary.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';

/// The report's "Codes" chip is green only for a real all-clear – the same
/// rule as the Faults tab – never for a scan the light has since outdated.
void main() {
  DiagnosticReport report({
    bool milOn = false,
    int reported = 0,
    bool? scanMilOn,
    int? scanReported,
    List<DiagnosticTroubleCode> stored = const [],
    List<String> permanent = const [],
  }) => DiagnosticReport(
    id: 'r',
    createdAt: DateTime(2026, 10, 27, 15),
    dataOrigin: 'live',
    scannerName: 'IQ',
    faultScan: FaultScanState.complete,
    scannedAt: DateTime(2026, 10, 27, 14, 31),
    storedCodes: stored,
    reportedDtcCount: reported,
    milOn: milOn,
    scanMilOn: scanMilOn,
    scanReportedDtcCount: scanReported,
    permanentAnswered: true,
    permanentCodes: [
      for (final c in permanent)
        DiagnosticTroubleCode(code: c, status: DtcStatus.permanent),
    ],
  );

  Future<Color?> codesChip(WidgetTester tester, DiagnosticReport r) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(body: ReportKeyFacts(report: r)),
      ),
    );
    final chip = tester.widget<StatChip>(
      find.byWidgetPredicate(
        (w) => w is StatChip && (w.label == 'Codes' || w.label == 'Code'),
      ),
    );
    return chip.status;
  }

  testWidgets('a clean, complete scan is green', (tester) async {
    expect(await codesChip(tester, report()), BrandColors.success);
  });

  testWidgets('not green once the light came on after the scan', (
    tester,
  ) async {
    final r = report(
      milOn: true,
      reported: 1,
      scanMilOn: false,
      scanReported: 0,
    );
    expect(r.changedSinceScan, isTrue);
    expect(await codesChip(tester, r), isNull);
  });

  testWidgets('not green with the light on and no codes back', (tester) async {
    expect(await codesChip(tester, report(milOn: true)), isNull);
  });

  testWidgets('not green while a permanent code is kept', (tester) async {
    expect(await codesChip(tester, report(permanent: ['P0420'])), isNull);
  });

  testWidgets('codes found stay amber', (tester) async {
    final r = report(
      milOn: true,
      reported: 1,
      stored: const [
        DiagnosticTroubleCode(code: 'P0301', status: DtcStatus.stored),
      ],
    );
    expect(await codesChip(tester, r), BrandColors.caution);
  });
}

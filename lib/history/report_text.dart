import '../dtc/dtc_guidance.dart';
import 'diagnostic_report.dart';
import 'report_builder.dart';
import 'report_content.dart';

/// The report as plain text for the share sheet (Mail, Messages, Notes).
/// Plain lines that read well in any font: a heading per section, then
/// "Label: value" facts.
class ReportText {
  const ReportText._();

  static String render(DiagnosticReport r) {
    final c = ReportContent(r);
    final df = ReportContent.dateTime;
    final b = StringBuffer();
    void line([String s = '']) => b.writeln(s);
    void heading(String s) {
      line();
      line(s.toUpperCase());
      line('-' * s.length);
    }

    void fact(ReportFact f, {String indent = '', bool details = true}) {
      final badge = f.badge == null ? '' : ' (${f.badge!.toLowerCase()})';
      line('$indent${f.label}: ${f.value}$badge');
      if (details && f.detail != null) line('$indent  ${f.detail}');
    }

    line('OBD2 DIAGNOSTIC REPORT');
    line(df.format(r.createdAt));

    heading('Vehicle');
    line(r.vehicleName);
    final engine = r.vehicle?['engine'] as String? ?? '';
    if (engine.isNotEmpty) line('Engine: $engine');
    for (final f in c.vehicleFacts) {
      if (f.label != 'Vehicle protocol') fact(f);
    }

    heading('Summary');
    line('Fault codes: ${c.codesSummary}');
    if (c.healthSummary case final h?) line('Health score: $h');
    if (c.readinessSummary case final s?) line('Self-tests: $s');
    if (c.distanceSinceCleared case final d?) {
      line('Distance since codes were cleared: $d');
    }

    heading('Fault codes');
    if (r.storedCodes.isEmpty && r.pendingCodes.isEmpty) {
      line(ReportBuilder.faultCodesNote(r));
    } else if (!r.faultScan.pendingKnown) {
      line('Pending codes could not be read.');
    }
    for (final code in [...r.storedCodes, ...r.pendingCodes]) {
      final g = DtcGuidance.forCode(code);
      line('${code.code}  [${code.status.label}]');
      line(
        '  ${code.description ?? 'Description not available in local database'}',
      );
      line(
        '  ${code.system.label}, ${code.subsystem}, '
        '${code.definitionType.label}',
      );
      line('  Source: ${code.ecuLabel}');
      line('  Guidance: ${g.level.label} – ${g.safetyNote}');
    }
    if (c.permanentSummary case final p?) {
      line('Permanent codes: $p');
      if (r.permanentCodes.isNotEmpty) line('  ${ReportContent.permanentNote}');
    }
    for (final n in r.crossChecks) {
      line('Note: $n');
    }

    heading('Diagnostic session');
    line('Date: ${df.format(r.createdAt)}');
    line(
      'Scanner: ${r.scannerName}'
      '${r.scannerFamily == null ? '' : ' (${r.scannerFamily})'}',
    );
    if (r.protocol != null) line('Vehicle protocol: ${r.protocol}');
    line(
      'Fault scan: '
      '${r.scannedAt == null ? 'not scanned' : df.format(r.scannedAt!)}',
    );
    line(
      'Check-engine light: ${r.milOn == null
          ? 'not reported'
          : r.milOn!
          ? 'ON'
          : 'OFF'}',
    );

    if (r.recordsDetails) {
      final frame = r.freezeFrame;
      heading(
        frame?.triggerCode == null
            ? 'Freeze frame'
            : 'Freeze frame (${frame!.triggerCode})',
      );
      if (c.freezeFrameIntro case final intro?) {
        line(intro);
        for (final f in c.freezeFrameFacts) {
          fact(f, indent: '  ');
        }
      } else {
        line(c.freezeFrameMissing!);
      }

      heading('Readiness monitors (self-tests)');
      if (r.readiness case final rd?) {
        line('${c.readinessSummary}. ${rd.ignition.label}');
        // Why a test is still running is for the owner; the list stays short.
        for (final f in c.readinessFacts) {
          fact(f, indent: '  ', details: false);
        }
        line(ReportContent.readinessNote);
      } else {
        line(c.readinessMissing!);
      }

      heading('Since codes were last cleared');
      // Readiness has its own section just above.
      final cleared = c.sinceClearedFacts(withReadiness: false);
      if (r.sinceCleared == null) line(c.sinceClearedMissing!);
      for (final f in cleared) {
        fact(f, indent: '  ');
      }
      if (r.sinceCleared != null) line(ReportContent.sinceClearedNote);
    }

    heading('Live readings');
    final groups = c.readingGroups;
    if (c.readingCount == 0) {
      line('No live readings were captured.');
    } else {
      line(ReportContent.readingsNote);
      for (final g in groups) {
        line();
        line(g.title);
        for (final f in g.facts) {
          fact(f, indent: '  ');
        }
      }
    }

    if (r.calculated.isNotEmpty) {
      heading('Calculated by the app');
      line(ReportContent.calculatedNote);
      for (final f in c.calculatedFacts) {
        fact(f, indent: '  ');
      }
    }

    if (r.recordsDetails) {
      heading('Trip since connecting');
      if (!c.tripShown) {
        line(c.tripMissing!);
      } else {
        line('${ReportContent.tripNote} ${c.tripStarted}.');
        for (final f in c.tripFacts) {
          fact(f, indent: '  ');
        }
      }
    }

    if (r.health case final h?) {
      heading('Health score');
      line(c.healthSummary!);
      for (final f in c.healthFacts) {
        line('  • ${f.label}: ${f.value}');
      }
      if (h.score != null) line(c.healthBasis!);
      line(ReportContent.healthNote);
    }

    heading('Recommended next steps');
    for (final s in ReportBuilder.nextSteps(r)) {
      line('• $s');
    }
    if (r.notes.isNotEmpty) {
      heading('Notes');
      line(r.notes);
    }
    line();
    if (!r.recordsDetails) {
      line(ReportContent.earlierVersionNote);
      line();
    }
    line(
      'Trouble codes and readings come from the vehicle\'s on-board '
      'diagnostics. This report is not a substitute for inspection by a '
      'qualified mechanic.',
    );
    line();
    line('Made with the My Garage Hero app.');
    return b.toString();
  }
}

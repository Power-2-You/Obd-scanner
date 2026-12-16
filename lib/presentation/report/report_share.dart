import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../history/diagnostic_report.dart';
import '../../history/report_builder.dart';
import '../../history/report_pdf.dart';
import 'pdf_file.dart';

/// Hands a report to the iOS share sheet, as a PDF or as plain text. Nothing
/// is uploaded by the app: where the report goes is the person's choice in
/// the share sheet.
class ReportShare {
  const ReportShare._();

  /// Replaces the share sheet in tests; receives exactly what would be
  /// shared.
  @visibleForTesting
  static Future<void> Function(ShareParams params)? debugShare;

  static Future<void> _share(ShareParams p) async {
    final hook = debugShare;
    if (hook != null) return hook(p);
    await SharePlus.instance.share(p);
  }

  /// "Diagnostic report – Work ute", marked when simulated.
  static String subjectFor(DiagnosticReport r) =>
      'Diagnostic report${r.isSimulated ? ' (simulated)' : ''} – '
      '${r.vehicleName}';

  /// A plain file name: "Diagnostic report - Work ute - 26 Oct 2026.pdf".
  static String fileNameFor(DiagnosticReport r) {
    final vehicle = r.vehicleName
        .replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final date = DateFormat('d MMM yyyy').format(r.createdAt);
    final parts = [
      'Diagnostic report',
      if (vehicle.isNotEmpty) vehicle,
      '$date${r.isSimulated ? ' (simulated)' : ''}',
    ];
    return '${parts.join(' - ')}.pdf';
  }

  static Future<void> text(DiagnosticReport r, {Rect? origin}) => _share(
    ShareParams(
      text: ReportBuilder.toText(r),
      subject: subjectFor(r),
      sharePositionOrigin: origin,
    ),
  );

  /// Builds the PDF and shares it as a file. A temporary copy exists only
  /// while the share sheet is open.
  static Future<void> pdf(DiagnosticReport r, {Rect? origin}) async {
    final bytes = await ReportPdf.build(r, brand: await _brand());
    final name = fileNameFor(r);
    if (debugShare != null) {
      return _share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'application/pdf')],
          fileNameOverrides: [name],
          subject: subjectFor(r),
          sharePositionOrigin: origin,
        ),
      );
    }
    await withPdfFile(
      bytes,
      name,
      (file) => _share(
        ShareParams(
          files: [file],
          subject: subjectFor(r),
          sharePositionOrigin: origin,
        ),
      ),
    );
  }

  /// The logo for the masthead; the PDF spells the name out without it.
  static Future<ReportPdfBrand?> _brand() async {
    try {
      final mark = await rootBundle.load('assets/brand/mgh_icon_gold.png');
      final word = await rootBundle.load('assets/brand/mgh_wordmark_white.png');
      return ReportPdfBrand(
        mark: mark.buffer.asUint8List(mark.offsetInBytes, mark.lengthInBytes),
        wordmark: word.buffer.asUint8List(
          word.offsetInBytes,
          word.lengthInBytes,
        ),
      );
    } catch (_) {
      return null;
    }
  }
}

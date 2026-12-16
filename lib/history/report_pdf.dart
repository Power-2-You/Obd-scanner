import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../dtc/dtc.dart';
import '../dtc/dtc_guidance.dart';
import 'diagnostic_report.dart';
import 'report_builder.dart';
import 'report_content.dart';

/// Logo images for the PDF masthead (PNG bytes). Without them the masthead
/// spells the name out.
class ReportPdfBrand {
  const ReportPdfBrand({this.mark, this.wordmark});

  /// The house-and-wrench mark (gold).
  final Uint8List? mark;

  /// The "MY GARAGE HERO" lettering (white, for the dark masthead).
  final Uint8List? wordmark;
}

/// The report as a clean, printable A4 PDF for a mechanic or a buyer: the
/// same words as the screen and the text share ([ReportContent]), laid out
/// on white with the brand masthead. Simulated reports say so on every page.
///
/// It uses the PDF standard fonts, so the app ships no font files; text is
/// kept to the Latin-1 characters those fonts can draw (see [pdfSafe]).
class ReportPdf {
  const ReportPdf._();

  static const _ink = PdfColor.fromInt(0xFF17191C);
  static const _muted = PdfColor.fromInt(0xFF5C636B); // 6:1 on white
  static const _hairline = PdfColor.fromInt(0xFFE2E4E7);
  static const _panel = PdfColor.fromInt(0xFFF6F4EF);
  static const _gold = PdfColor.fromInt(0xFFEBC565);
  static const _goldDeep = PdfColor.fromInt(0xFFC79E3F);
  static const _goldWash = PdfColor.fromInt(0xFFFBF3DC);
  static const _good = PdfColor.fromInt(0xFF1D7A4C);
  static const _caution = PdfColor.fromInt(0xFFA65200);
  static const _alert = PdfColor.fromInt(0xFFC0332B);

  static PdfColor _tone(FactTone t) => switch (t) {
    FactTone.plain => _ink,
    FactTone.quiet => _muted,
    FactTone.good => _good,
    FactTone.caution => _caution,
    FactTone.alert => _alert,
  };

  static PdfColor _guidance(GuidanceLevel l) => switch (l) {
    GuidanceLevel.checkSoon => _goldDeep,
    GuidanceLevel.inspectPromptly => _caution,
    GuidanceLevel.stopAndInspect => _alert,
  };

  /// Builds the PDF. [generatedAt] (default now) is printed in the footer.
  /// [compress] is turned off only by tests that read the text back.
  static Future<Uint8List> build(
    DiagnosticReport r, {
    ReportPdfBrand? brand,
    DateTime? generatedAt,
    @visibleForTesting bool compress = true,
  }) {
    final c = ReportContent(r);
    final made = ReportContent.dateTime.format(r.createdAt);
    final doc = pw.Document(
      compress: compress,
      title: pdfSafe('Diagnostic report – ${r.vehicleName}'),
      author: 'My Garage Hero IQ',
      creator: 'My Garage Hero IQ',
      subject: pdfSafe(
        r.isSimulated
            ? 'Simulated diagnostic report (demo scanner)'
            : 'Vehicle diagnostic report, $made',
      ),
      theme: pw.ThemeData.withFont(
        base: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
        italic: pw.Font.helveticaOblique(),
        boldItalic: pw.Font.helveticaBoldOblique(),
      ),
    );
    final printed = ReportContent.dateTime.format(
      generatedAt ?? DateTime.now(),
    );
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(40, 36, 40, 32),
        maxPages: 20,
        header: (ctx) => ctx.pageNumber == 1
            ? _masthead(r, brand, made)
            : _runningHead(r, made),
        footer: (ctx) => _footer(ctx, r, printed),
        build: (_) => [
          if (r.isSimulated) _simulatedStrip(),
          ..._vehicle(r, c),
          _summaryTiles(r, c),
          ..._section('Vehicle and scanner', _tiles(_vehicleFacts(r, c))),
          ..._faultCodes(r),
          if (r.recordsDetails) ...[
            ..._freezeFrame(r, c),
            ..._readiness(r, c),
            ..._sinceCleared(r, c),
          ],
          ..._readings(c),
          if (r.calculated.isNotEmpty)
            ..._section(
              'Calculated by the app',
              _rows(c.calculatedFacts, badges: true),
              intro: ReportContent.calculatedNote,
            ),
          if (r.recordsDetails)
            ..._section(
              'Trip since connecting',
              c.tripShown ? _rows(c.tripFacts) : const [],
              intro: !c.tripShown
                  ? c.tripMissing
                  : '${ReportContent.tripNote} ${c.tripStarted}.',
            ),
          if (r.health != null) ..._health(r, c),
          if (r.aiAnswer != null) ..._ai(r),
          ..._section(
            'Recommended next steps',
            _numbered(ReportBuilder.nextSteps(r)),
          ),
          if (r.notes.isNotEmpty)
            ..._section('Notes', [
              for (final piece in _pieces(_noteText(r.notes)))
                _para(piece, color: _ink),
            ]),
          pw.SizedBox(height: 14),
          if (!r.recordsDetails) _para(ReportContent.earlierVersionNote),
          _para(
            'Trouble codes and readings come from the vehicle’s on-board '
            'diagnostics. This report is not a substitute for inspection by '
            'a qualified mechanic.',
          ),
        ],
      ),
    );
    return doc.save();
  }

  // ------------------------------------------------------------- chrome

  static pw.Widget _masthead(
    DiagnosticReport r,
    ReportPdfBrand? brand,
    String made,
  ) {
    final mark = brand?.mark;
    final wordmark = brand?.wordmark;
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 16),
      padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: const pw.BoxDecoration(
        color: _ink,
        borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          if (mark != null) ...[
            pw.Image(pw.MemoryImage(mark), width: 24, height: 24),
            pw.SizedBox(width: 9),
          ],
          if (wordmark != null)
            pw.Image(pw.MemoryImage(wordmark), height: 10)
          else
            pw.Text(
              'MY GARAGE HERO',
              style: pw.TextStyle(
                color: PdfColors.white,
                fontWeight: pw.FontWeight.bold,
                fontSize: 11,
                letterSpacing: 1,
              ),
            ),
          pw.SizedBox(width: 7),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: const pw.BoxDecoration(
              color: _gold,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Text(
              'IQ',
              style: pw.TextStyle(
                color: _ink,
                fontWeight: pw.FontWeight.bold,
                fontSize: 8,
              ),
            ),
          ),
          pw.Spacer(),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                r.isSimulated
                    ? 'Diagnostic report (simulated)'
                    : 'Diagnostic report',
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 11,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                pdfSafe(made),
                style: const pw.TextStyle(
                  color: PdfColor.fromInt(0xFFC4C9CF),
                  fontSize: 8.5,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _runningHead(DiagnosticReport r, String made) =>
      pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 14),
        padding: const pw.EdgeInsets.only(bottom: 6),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _hairline)),
        ),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text(
                pdfSafe('${r.vehicleName} · diagnostic report · $made'),
                style: const pw.TextStyle(color: _muted, fontSize: 8),
              ),
            ),
            if (r.isSimulated)
              pw.Text(
                'SIMULATED DATA',
                style: pw.TextStyle(
                  color: _caution,
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
          ],
        ),
      );

  static pw.Widget _footer(pw.Context ctx, DiagnosticReport r, String printed) {
    final note = r.isSimulated
        ? 'Simulated data from the in-app demo scanner – not a real vehicle.'
        : 'Not a substitute for inspection by a qualified mechanic.';
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _hairline)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Text(
              pdfSafe('My Garage Hero IQ · made $printed · $note'),
              style: pw.TextStyle(
                color: r.isSimulated ? _caution : _muted,
                fontSize: 7.5,
              ),
            ),
          ),
          pw.SizedBox(width: 12),
          pw.Text(
            'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(color: _muted, fontSize: 7.5),
          ),
        ],
      ),
    );
  }

  static pw.Widget _simulatedStrip() => pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 14),
    padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: const pw.BoxDecoration(
      color: _goldWash,
      borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
    ),
    child: pw.Text(
      pdfSafe(
        'SIMULATED DATA – generated by the in-app demo scanner, not read '
        'from a real vehicle.',
      ),
      style: pw.TextStyle(
        color: _ink,
        fontSize: 9.5,
        fontWeight: pw.FontWeight.bold,
      ),
    ),
  );

  // ------------------------------------------------------------ content

  static List<pw.Widget> _vehicle(DiagnosticReport r, ReportContent c) => [
    pw.Text(
      pdfSafe(r.vehicleName),
      style: pw.TextStyle(
        color: _ink,
        fontSize: 20,
        fontWeight: pw.FontWeight.bold,
      ),
    ),
    if (c.vehicleSubtitle.isNotEmpty) ...[
      pw.SizedBox(height: 3),
      pw.Text(
        pdfSafe(c.vehicleSubtitle),
        style: const pw.TextStyle(color: _muted, fontSize: 10),
      ),
    ],
    pw.SizedBox(height: 14),
  ];

  static pw.Widget _summaryTiles(DiagnosticReport r, ReportContent c) {
    final h = r.health;
    final readiness = r.readiness;
    pw.Widget tile(String label, String value, String? note, PdfColor tone) =>
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.fromLTRB(10, 9, 10, 10),
            decoration: const pw.BoxDecoration(
              color: _panel,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  label.toUpperCase(),
                  style: pw.TextStyle(
                    color: _muted,
                    fontSize: 7,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 0.6,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  pdfSafe(value),
                  style: pw.TextStyle(
                    color: tone,
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                // Every tile has a note line, so the row lines up.
                pw.SizedBox(height: 2),
                pw.Text(
                  pdfSafe(note ?? ' '),
                  style: const pw.TextStyle(color: _muted, fontSize: 7.5),
                ),
              ],
            ),
          ),
        );
    final codes = r.knownCodeCount;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        tile(
          'Health score',
          h?.score == null ? '–' : '${h!.score}/100',
          h?.headline ?? 'Not recorded',
          _ink,
        ),
        pw.SizedBox(width: 8),
        tile(
          'Fault codes',
          codes == null ? 'Not read' : '$codes',
          codes == null
              ? 'Result unknown'
              : '${r.storedCodes.length} stored · ${r.pendingCodes.length} '
                    'pending',
          codes != null && codes > 0 ? _caution : _ink,
        ),
        pw.SizedBox(width: 8),
        tile(
          'Check-engine light',
          c.milSummary,
          null,
          r.milOn == true ? _caution : _ink,
        ),
        pw.SizedBox(width: 8),
        tile(
          'Self-tests',
          readiness == null || readiness.fitted.isEmpty
              ? 'Not reported'
              : '${readiness.readyCount} of ${readiness.fitted.length}',
          readiness == null || readiness.fitted.isEmpty ? null : 'ready',
          _ink,
        ),
      ],
    );
  }

  static List<ReportFact> _vehicleFacts(
    DiagnosticReport r,
    ReportContent c,
  ) => [
    if ((r.vehicle?['engine'] as String? ?? '').isNotEmpty)
      ReportFact('Engine (from your garage)', r.vehicle!['engine'] as String),
    ...c.vehicleFacts,
    ReportFact('Scanner', c.scannerLine),
    ReportFact(
      'Fault scan',
      r.scannedAt == null
          ? 'Not run for this report'
          : ReportContent.dateTime.format(r.scannedAt!),
    ),
  ];

  static List<pw.Widget> _faultCodes(DiagnosticReport r) {
    final codes = [...r.storedCodes, ...r.pendingCodes];
    return _section('Fault codes', [
      if (codes.isEmpty)
        _para(ReportBuilder.faultCodesNote(r), color: _ink)
      else if (!r.faultScan.pendingKnown)
        _para('Pending codes could not be read.', color: _ink),
      for (final code in codes) _codeRow(code),
      if (ReportContent(r).permanentSummary case final p?)
        _para(
          'Permanent codes: $p'
          '${r.permanentCodes.isEmpty ? '' : '. ${ReportContent.permanentNote}'}',
          color: _ink,
        ),
      for (final n in r.crossChecks) _para('Note: $n', color: _caution),
    ]);
  }

  static pw.Widget _codeRow(DiagnosticTroubleCode code) {
    final g = DtcGuidance.forCode(code);
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _hairline, width: 0.6)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 52,
            child: pw.Text(
              code.code,
              style: pw.TextStyle(
                color: _ink,
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  pdfSafe(code.description ?? 'Description not available'),
                  style: const pw.TextStyle(color: _ink, fontSize: 9.5),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  pdfSafe(
                    '${code.status.label} · ${code.ecuLabel} · '
                    '${g.safetyNote}',
                  ),
                  style: const pw.TextStyle(color: _muted, fontSize: 8),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 10),
          pw.Text(
            g.level.label,
            style: pw.TextStyle(
              color: _guidance(g.level),
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  static List<pw.Widget> _freezeFrame(DiagnosticReport r, ReportContent c) {
    final trigger = r.freezeFrame?.triggerCode;
    return _section(
      trigger == null ? 'Freeze frame' : 'Freeze frame ($trigger)',
      r.freezeFrame == null ? const [] : _tiles(c.freezeFrameFacts),
      intro: c.freezeFrameIntro ?? c.freezeFrameMissing,
    );
  }

  static List<pw.Widget> _readiness(DiagnosticReport r, ReportContent c) {
    final rd = r.readiness;
    return _section(
      'Readiness monitors (self-tests)',
      rd == null
          ? const []
          : [
              ..._tiles(c.readinessFacts),
              pw.SizedBox(height: 4),
              _para(ReportContent.readinessNote),
            ],
      intro: rd == null
          ? c.readinessMissing
          : '${c.readinessSummary} · ${rd.ignition.label}',
    );
  }

  static List<pw.Widget> _sinceCleared(DiagnosticReport r, ReportContent c) {
    final facts = c.sinceClearedFacts();
    return _section('Since codes were last cleared', [
      ..._tiles(facts),
      if (r.sinceCleared != null) ...[
        pw.SizedBox(height: 4),
        _para(ReportContent.sinceClearedNote),
      ],
    ], intro: c.sinceClearedMissing);
  }

  static List<pw.Widget> _readings(ReportContent c) {
    if (c.readingCount == 0) {
      return _section(
        'Live readings',
        const [],
        intro:
            'No live readings '
            'were captured.',
      );
    }
    return _section('Live readings', [
      for (final g in c.readingGroups)
        // Each group's heading stays with its first row.
        ..._tiles(g.facts).indexed.map(
          (e) => e.$1 > 0
              ? e.$2
              : pw.Inseparable(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 6, bottom: 2),
                        child: pw.Text(
                          pdfSafe(g.title),
                          style: pw.TextStyle(
                            color: _ink,
                            fontSize: 9,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ),
                      e.$2,
                    ],
                  ),
                ),
        ),
    ], intro: ReportContent.readingsNote);
  }

  static List<pw.Widget> _health(DiagnosticReport r, ReportContent c) {
    final h = r.health!;
    return _section('Health score', [
      ..._rows(c.healthFacts),
      pw.SizedBox(height: 4),
      _para(
        [
          if (h.score != null) c.healthBasis!,
          ReportContent.healthNote,
        ].join(' '),
      ),
    ], intro: c.healthSummary);
  }

  static List<pw.Widget> _ai(DiagnosticReport r) {
    final a = r.aiAnswer!;
    return _section('AI mechanic explanation (not a confirmed diagnosis)', [
      if (r.aiQuestion != null)
        _para('Question: “${r.aiQuestion}”', color: _muted),
      _para(a.summary, color: _ink),
      if (a.possibleCauses.isNotEmpty)
        _para(
          'Possible causes: ${a.possibleCauses.map((p) => '${p.cause} '
              '(${p.likelihood.replaceAll('_', ' ')})').join('; ')}.',
          color: _ink,
        ),
      _para('Safety: ${a.safetyLevel.label}', color: _ink),
      _para(a.disclaimer),
    ]);
  }

  // ---------------------------------------------------------- building

  /// A heading, an optional intro and the body. The heading travels with
  /// the intro and the first piece of the body, so it is never left alone
  /// at the foot of a page.
  static List<pw.Widget> _section(
    String title,
    List<pw.Widget> body, {
    String? intro,
  }) {
    final head = [
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 13, bottom: 5),
        padding: const pw.EdgeInsets.only(bottom: 3),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _gold, width: 1.2)),
        ),
        child: pw.Text(
          pdfSafe(title.toUpperCase()),
          style: pw.TextStyle(
            color: _ink,
            fontSize: 8.5,
            fontWeight: pw.FontWeight.bold,
            letterSpacing: 0.8,
          ),
        ),
      ),
      if (intro != null) _para(intro),
    ];
    return [
      pw.Inseparable(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [...head, ...body.take(1)],
        ),
      ),
      ...body.skip(1),
    ];
  }

  /// Notes beyond this are left out of the PDF (and it says so); the app
  /// keeps them whole.
  static const int maxNoteLength = 4000;

  static String _noteText(String notes) => notes.length <= maxNoteLength
      ? notes
      : '${notes.substring(0, maxNoteLength).trimRight()} … (shortened – the '
            'full note is in the app)';

  /// [text] in paragraphs of at most [max] characters, broken between
  /// words, so free text of any length can flow across pages.
  static List<String> _pieces(String text, {int max = 600}) {
    final out = <String>[];
    for (final para in text.split('\n')) {
      var rest = para.trim();
      while (rest.isNotEmpty) {
        var cut = rest.length;
        if (cut > max) {
          cut = rest.lastIndexOf(' ', max);
          if (cut <= 0) cut = max;
        }
        out.add(rest.substring(0, cut).trim());
        rest = rest.substring(cut).trim();
      }
    }
    return out;
  }

  static pw.Widget _para(String text, {PdfColor color = _muted}) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 4),
    child: pw.Text(
      pdfSafe(text),
      style: pw.TextStyle(color: color, fontSize: 8.5, lineSpacing: 1.5),
    ),
  );

  /// Label-over-value tiles, four to a row. One row per widget, so a long
  /// list can break across pages.
  static List<pw.Widget> _tiles(List<ReportFact> facts, {int columns = 4}) {
    pw.Widget cell(ReportFact? f) => f == null
        ? pw.SizedBox()
        : pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                pdfSafe(f.label),
                style: const pw.TextStyle(color: _muted, fontSize: 7.5),
              ),
              pw.SizedBox(height: 1.5),
              pw.Text(
                pdfSafe(f.value),
                style: pw.TextStyle(
                  color: _tone(f.tone),
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          );
    return [
      for (var i = 0; i < facts.length; i += columns)
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3.5),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (var j = 0; j < columns; j++) ...[
                if (j > 0) pw.SizedBox(width: 12),
                pw.Expanded(
                  child: cell(i + j < facts.length ? facts[i + j] : null),
                ),
              ],
            ],
          ),
        ),
    ];
  }

  /// Label on the left, value on the right, any detail under the label;
  /// hairlines between rows.
  static List<pw.Widget> _rows(
    List<ReportFact> facts, {
    bool badges = false,
  }) => [
    for (final f in facts)
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 4.5),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            bottom: pw.BorderSide(color: _hairline, width: 0.6),
          ),
        ),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              flex: 5,
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    pdfSafe(f.label),
                    style: const pw.TextStyle(color: _muted, fontSize: 8.5),
                  ),
                  if (f.detail != null)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 1.5),
                      child: pw.Text(
                        pdfSafe(f.detail!),
                        style: const pw.TextStyle(color: _muted, fontSize: 7.5),
                      ),
                    ),
                ],
              ),
            ),
            pw.SizedBox(width: 12),
            pw.Expanded(
              flex: 4,
              child: pw.Text(
                pdfSafe(
                  badges && f.badge != null
                      ? '${f.value} (${f.badge!.toLowerCase()})'
                      : f.value,
                ),
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                  color: _tone(f.tone),
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
  ];

  static List<pw.Widget> _numbered(List<String> steps) => [
    for (final (i, s) in steps.indexed)
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 4),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
              width: 16,
              child: pw.Text(
                '${i + 1}.',
                style: pw.TextStyle(
                  color: _muted,
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.Expanded(
              child: pw.Text(
                pdfSafe(s),
                style: const pw.TextStyle(
                  color: _ink,
                  fontSize: 8.5,
                  lineSpacing: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
  ];
}

/// [s] in the characters the PDF standard fonts can draw (Latin-1): dashes,
/// quotes and symbols become their plain equivalents, and anything else
/// becomes "?" rather than breaking the document.
String pdfSafe(String s) {
  const swaps = {
    '–': '-',
    '—': '-',
    '‘': "'",
    '’': "'",
    '“': '"',
    '”': '"',
    '•': '-',
    '…': '...',
    '≈': '~',
    'λ': 'lambda',
    '·': '-',
    '−': '-',
    ' ': ' ',
    ' ': ' ',
  };
  final out = StringBuffer();
  for (final rune in s.runes) {
    final ch = String.fromCharCode(rune);
    final swap = swaps[ch];
    if (swap != null) {
      out.write(swap);
    } else if (rune == 0x0A || (rune >= 0x20 && rune < 0x7F)) {
      out.write(ch);
    } else if (rune >= 0xA0 && rune <= 0xFF) {
      out.write(ch);
    } else if (rune == 0x09) {
      out.write(' ');
    } else {
      out.write('?');
    }
  }
  return out.toString();
}

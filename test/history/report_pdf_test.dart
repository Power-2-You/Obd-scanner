import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/report_pdf.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';

import 'report_rig.dart';

/// The words drawn on the PDF's pages, in order (it must have been built
/// uncompressed). Each word is its own text operation: `[(WORD)]TJ`.
String pdfText(Uint8List bytes) => RegExp(r'\[\(((?:\\.|[^\\)])*)\)\]TJ')
    .allMatches(latin1.decode(bytes))
    .map(
      (m) => m.group(1)!.replaceAllMapped(RegExp(r'\\(.)'), (e) => e.group(1)!),
    )
    .join(' ');

void main() {
  final brand = ReportPdfBrand(
    mark: File('assets/brand/mgh_icon_gold.png').readAsBytesSync(),
    wordmark: File('assets/brand/mgh_wordmark_white.png').readAsBytesSync(),
  );

  bool isPdf(Uint8List b) =>
      latin1.decode(b.sublist(0, 5)) == '%PDF-' &&
      latin1.decode(b.sublist(b.length - 8)).contains('%%EOF');

  group('The PDF builds for every simulator scenario', () {
    for (final scenario in SimulationScenario.values) {
      test(scenario.name, () async {
        final rig = await ScenarioRig.start(scenario);
        final report = rig.snapshot(
          vehicle: sampleVehicle(),
          trip: scenario == SimulationScenario.turboDiesel
              ? sampleTrip()
              : null,
        );
        final bytes = await ReportPdf.build(report, brand: brand);
        expect(isPdf(bytes), isTrue);
        expect(bytes.length, greaterThan(4000));

        final plain = pdfText(
          await ReportPdf.build(report, brand: brand, compress: false),
        );
        // Simulated data says so on the first page and in every footer.
        expect(plain, contains('SIMULATED DATA'));
        expect(plain, isNot(contains('JTFST22P800012345')));
      });
    }
  });

  test('every part of a full report is in it, in plain characters', () async {
    final plain = pdfText(
      await ReportPdf.build(
        richReport(withAi: true),
        brand: brand,
        compress: false,
      ),
    );
    for (final part in [
      'Work ute',
      'FAULT CODES',
      'P0301',
      'FREEZE FRAME (P0301)',
      'READINESS MONITORS (SELF-TESTS)',
      'SINCE CODES WERE LAST CLEARED',
      'LIVE READINGS',
      'CALCULATED BY THE APP',
      'TRIP SINCE CONNECTING',
      'HEALTH SCORE',
      'AI MECHANIC EXPLANATION',
      'RECOMMENDED NEXT STEPS',
      '87,412 km',
      '(estimate)',
    ]) {
      expect(plain, contains(part), reason: part);
    }
  });

  test(
    'a live report has no simulated label; an old one still builds',
    () async {
      final live = pdfText(
        await ReportPdf.build(richReport(dataOrigin: 'live'), compress: false),
      );
      expect(live, isNot(contains('SIMULATED')));
      // Without logo images the masthead spells the name out.
      expect(live, contains('MY GARAGE HERO'));

      final old = DiagnosticReport.fromJson(legacyJson());
      expect(isPdf(await ReportPdf.build(old)), isTrue);
    },
  );

  test('a long report flows onto more pages instead of failing', () async {
    final r = richReport(withAi: true);
    final long = r.copyWith(
      notes: List.filled(900, 'Rough idle when cold.').join(' '),
    );
    final plain = pdfText(await ReportPdf.build(long, compress: false));
    expect(plain, contains('Page 2 of'));
    expect(plain, contains('(shortened - the full note is in the app)'));
  });

  group('pdfSafe keeps text inside what the standard fonts can draw', () {
    test('punctuation becomes its plain equivalent', () {
      expect(
        pdfSafe('2–3 · “ok” – it’s… ≈ 4 λ'),
        '2-3 - "ok" - it\'s... ~ 4 lambda',
      );
    });

    test('Latin-1 letters and symbols stay; anything else is marked', () {
      expect(pdfSafe('88 °C, café, 50 × 2'), '88 °C, café, 50 × 2');
      expect(pdfSafe('Ute 🚗 名'), 'Ute ? ?');
      expect(pdfSafe('a\tb\nc'), 'a b\nc');
    });
  });
}

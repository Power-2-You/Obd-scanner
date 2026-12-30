import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/presentation/account/data_export.dart';
import 'package:my_garage_hero_iq/presentation/account/export_file_io.dart'
    as io;
import 'package:my_garage_hero_iq/presentation/account/legal_links.dart';
import 'package:my_garage_hero_iq/presentation/account/privacy_screen.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../cloud/fakes.dart';
import '../screenshots/screenshot_support.dart' show loadScreenshotFonts;
import '../widget/app_flow_test.dart' show NoRadioGateway;
import '../widget/customer_ui_support.dart' show useView;

void main() {
  Future<AppServices> boot({bool cloud = false}) => AppServices.create(
    store: MemoryDocumentStore(),
    gateway: NoRadioGateway(),
    authService: cloud ? FakeAuth() : null,
    cloudGateway: cloud ? FakeCloud() : null,
  );

  Widget app(AppServices s, {double textScale = 1}) => MultiProvider(
    providers: [
      Provider.value(value: s),
      ChangeNotifierProvider.value(value: s.consent),
      ChangeNotifierProvider.value(value: s.vehicles),
      ChangeNotifierProvider.value(value: s.history),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const PrivacyScreen(),
    ),
  );

  Future<void> end(WidgetTester tester, AppServices s) async {
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  }

  Future<void> tapExport(WidgetTester tester) async {
    final tile = find.text('Export my data');
    await tester.scrollUntilVisible(
      tile,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    // Built is not the same as on screen: the list builds a little ahead.
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pump();
    await tester.pump();
  }

  tearDown(() => DataExport.debugShare = null);

  group('Export my data', () {
    test('the file is named for the day it was made', () {
      expect(
        DataExport.fileNameFor(DateTime(2026, 10, 7, 23, 59)),
        'my-garage-hero-data-2026-10-07.json',
      );
    });

    testWidgets('shares one JSON file, not a paste of text', (tester) async {
      useView(tester, height: 2000);
      final s = await boot();
      await s.customer.updateDetails(firstName: 'Tom');
      ShareParams? shared;
      DataExport.debugShare = (p) async => shared = p;
      await tester.pumpWidget(app(s));
      await tester.pump();
      await tapExport(tester);

      final p = shared!;
      expect(p.text, isNull);
      expect(p.files, hasLength(1));
      final file = p.files!.single;
      expect(file.mimeType, 'application/json');
      expect(
        p.fileNameOverrides!.single,
        matches(RegExp(r'^my-garage-hero-data-\d{4}-\d{2}-\d{2}\.json$')),
      );
      expect(p.subject, 'OBD2 scanner app – my data');
      expect(
        p.sharePositionOrigin,
        isNotNull,
        reason: 'the iPad share sheet needs somewhere to point',
      );
      final data = jsonDecode(utf8.decode(await file.readAsBytes())) as Map;
      expect(data.keys, containsAll(['exportedAt', 'onThisPhone', 'sharing']));
      final mine = (data['onThisPhone'] as Map)['customer'] as Map;
      expect((mine['profile'] as Map)['firstName'], 'Tom');
      await end(tester, s);
    });

    testWidgets('a failure is said out loud, not swallowed', (tester) async {
      useView(tester, height: 2000);
      final s = await boot();
      DataExport.debugShare = (_) async => throw const FileSystemException();
      await tester.pumpWidget(app(s));
      await tester.pump();
      await tapExport(tester);

      expect(
        find.text('Could not export your data. Try again.'),
        findsOneWidget,
      );
      // And it can be tried again.
      ShareParams? shared;
      DataExport.debugShare = (p) async => shared = p;
      await tester.pump(const Duration(seconds: 5));
      await tapExport(tester);
      expect(shared, isNotNull);
      await end(tester, s);
    });

    testWidgets('taps while an export is under way do not start another', (
      tester,
    ) async {
      useView(tester, height: 2000);
      final s = await boot();
      final open = Completer<void>();
      var shares = 0;
      DataExport.debugShare = (_) async {
        shares++;
        await open.future; // the share sheet is still up
      };
      await tester.pumpWidget(app(s));
      await tester.pump();
      await tapExport(tester);
      await tapExport(tester);
      await tapExport(tester);
      expect(shares, 1);
      // The row shows it is working, and says so to a screen reader.
      final busy = find.byType(CircularProgressIndicator);
      expect(busy, findsOneWidget);
      expect(
        tester.widget<CircularProgressIndicator>(busy).semanticsLabel,
        'Exporting',
      );

      open.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tapExport(tester);
      expect(shares, 2, reason: 'once it is done, another export is fine');
      await end(tester, s);
    });

    test('the file exists only while the share sheet has it', () async {
      final tmp = Directory.systemTemp.createTempSync('mgh-export-test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final before = io.exportRoot;
      io.exportRoot = () async => tmp.path;
      addTearDown(() => io.exportRoot = before);

      final bytes = Uint8List.fromList(utf8.encode('{"a": 1}'));
      String? seen;
      await io.withExportFile(bytes, 'my-data.json', (file) async {
        expect(file.mimeType, 'application/json');
        expect(file.path, endsWith('my-data.json'));
        seen = File(file.path).readAsStringSync();
      });
      expect(seen, '{"a": 1}');
      expect(Directory('${tmp.path}/data_export').existsSync(), isFalse);
    });

    test('the file is removed even when sharing fails', () async {
      final tmp = Directory.systemTemp.createTempSync('mgh-export-test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final before = io.exportRoot;
      io.exportRoot = () async => tmp.path;
      addTearDown(() => io.exportRoot = before);

      await expectLater(
        io.withExportFile(
          Uint8List(0),
          'x.json',
          (_) async => throw StateError('no share sheet'),
        ),
        throwsStateError,
      );
      expect(Directory('${tmp.path}/data_export').existsSync(), isFalse);
    });
  });

  group('How the app uses your data', () {
    String all(List<PrivacyFact> facts) =>
        facts.map((f) => '${f.title}: ${f.body}').join('\n');

    test(
      'without a backend: the scanner, the Shop, diagnostics and removal',
      () {
        final facts = PrivacyScreen.summaryFor(cloud: false);
        expect(facts.map((f) => f.title), [
          'Your car and scanner',
          'The Shop',
          'Connection log',
          'Removing your data',
        ]);
        final text = all(facts);
        expect(text, contains('reads your car’s codes and data'));
        expect(
          text,
          contains('clears codes only when you ask it to and confirm'),
        );
        expect(text, contains('changes nothing else in your car'));
        expect(text, contains('load from the My Garage Hero website'));
        expect(text, contains('where its own privacy policy applies'));
        expect(text, contains('never sees your payment information'));
        expect(text, contains('only if you share it'));
        expect(text, contains('Deleting the app removes everything'));
        for (final word in ['Klaviyo', 'account', 'backup', 'AI']) {
          expect(text, isNot(contains(word)), reason: word);
        }
      },
    );

    test(
      'with a backend: also the account, emails and texts, and deletion',
      () {
        final text = all(PrivacyScreen.summaryFor(cloud: true));
        expect(text, contains('An account is optional'));
        expect(text, contains('never VINs'));
        expect(text, contains('Klaviyo'));
        expect(text, contains('Only if you agree'));
        expect(text, contains('reply STOP'));
        expect(text, contains('Deleting your account'));
        expect(text, isNot(contains('AI')));
      },
    );

    testWidgets('the page shows it, with a link to the contact page', (
      tester,
    ) async {
      useView(tester, height: 2000);
      final s = await boot();
      final opened = <Uri>[];
      final before = LegalLinks.opener;
      LegalLinks.opener = (uri) async {
        opened.add(uri);
        return true;
      };
      addTearDown(() => LegalLinks.opener = before);
      await tester.pumpWidget(app(s));
      await tester.pump();

      await tester.scrollUntilVisible(
        find.text('How the app uses your data'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      for (final f in PrivacyScreen.summaryFor(cloud: false)) {
        await tester.scrollUntilVisible(
          find.text(f.body),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(f.title), findsWidgets, reason: f.title);
      }
      final contact = find.text('Contact us');
      await tester.scrollUntilVisible(
        contact,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(contact);
      await tester.pump();
      await tester.tap(contact);
      await tester.pump();
      expect(opened.single, LegalLinks.support);
      await end(tester, s);
    });

    testWidgets('the whole page fits at 200% text on a 320-point phone', (
      tester,
    ) async {
      await tester.runAsync(loadScreenshotFonts);
      useView(tester, width: 320, height: 568);
      for (final cloud in [false, true]) {
        final s = await boot(cloud: cloud);
        await tester.pumpWidget(app(s, textScale: 2));
        await tester.pump();
        await tester.scrollUntilVisible(
          find.text('Contact us'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.takeException(), isNull, reason: 'cloud: $cloud');
        await end(tester, s);
      }
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';

import '../screenshots/screenshot_support.dart' show loadScreenshotFonts;
import 'app_flow_test.dart' show boot, settle;

void main() {
  testWidgets('every tab: one title size, and the settings button in '
      'the same place', (tester) async {
    final s = await boot(tester);
    await s.settings.completeOnboarding();
    await settle(tester, steps: 6);
    Rect account() =>
        tester.getRect(find.byType(AccountButton).hitTestable().first);
    final home = account();
    final width = tester.getSize(find.byType(HomeShell)).width;
    expect(home.right, width - Space.l);

    for (final i in [HomeTabs.codes, HomeTabs.garage]) {
      final tab = HomeTabs.labels[i];
      await tester.tap(find.text(tab).last);
      await settle(tester, steps: 6);
      expect(account(), home, reason: tab);
      // The header of the tab on screen: the one round the button just seen.
      final header = find.ancestor(
        of: find.byType(AccountButton).hitTestable().first,
        matching: find.byType(TabHeader),
      );
      final title = tester.widget<Text>(
        find.descendant(
          of: header,
          matching: find.text(tester.widget<TabHeader>(header).title),
        ),
      );
      expect(title.style?.fontSize, 30, reason: tab);
    }
  });

  group('with real type', () {
    setUpAll(loadScreenshotFonts);

    Future<void> pump(
      WidgetTester tester, {
      required double width,
      double text = 1,
    }) async {
      tester.view.physicalSize = Size(width, 600) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 600),
              textScaler: TextScaler.linear(text),
            ),
            child: const Scaffold(
              body: Padding(
                padding: TabHeader.margin,
                child: TabHeader(
                  title: 'Diagnostic reports',
                  subtitle: 'Plain-English answers from your scan.',
                  actions: [
                    // As wide as the pill saying "Connected", and the
                    // account button.
                    SizedBox(key: Key('pill'), width: 112, height: 44),
                    SizedBox(key: Key('account'), width: 44, height: 44),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    RenderParagraph title(WidgetTester tester) =>
        tester.renderObject<RenderParagraph>(find.text('Diagnostic reports'));

    void wholeWords(WidgetTester tester) {
      final p = title(tester);
      expect(
        p.size.width,
        greaterThanOrEqualTo(p.getMinIntrinsicWidth(double.infinity) - 0.5),
        reason: 'a word would be broken',
      );
      expect(tester.takeException(), isNull);
    }

    testWidgets('beside the actions on a roomy phone', (tester) async {
      await pump(tester, width: 430);
      wholeWords(tester);
      final heading = tester.getRect(find.text('Diagnostic reports'));
      final account = tester.getRect(find.byKey(const Key('account')));
      expect(heading.top, lessThan(account.bottom));
      expect(account.right, 430 - Space.l);
    });

    for (final (width, text) in [(320.0, 1.0), (375.0, 1.3), (320.0, 2.0)]) {
      testWidgets('never broken mid-word at ${(text * 100).round()}% text on '
          'a ${width.round()}-point phone', (tester) async {
        await pump(tester, width: width, text: text);
        wholeWords(tester);
        final account = tester.getRect(find.byKey(const Key('account')));
        expect(account.right, width - Space.l);
        expect(account.top, Space.s);
      });
    }
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/presentation/onboarding/onboarding_pages.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../widget/app_flow_test.dart' show NoRadioGateway, settle;
import 'screenshot_support.dart';

/// Renders what the onboarding privacy page says leaves the phone, in the
/// build without a backend (on the page, scrolled to the card) and in the
/// build with the AI mechanic (its wording on a card – that build is chosen
/// when the app is compiled), to build/screenshots/onboarding-privacy-*.png.
/// Add --dart-define=AI_PROXY_URL=https://ai.example.invalid to see the
/// AI build's wording on the page itself. Skipped unless
/// --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  void view(WidgetTester tester, {required Size points, double text = 1}) {
    tester.view.physicalSize = points * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    if (text != 1) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
  }

  for (final (points, text, suffix) in [
    (const Size(393, 852), 1.0, ''),
    (const Size(320, 568), 2.0, '-200'),
  ]) {
    testWidgets('the page, scrolled to what leaves the phone$suffix', (
      tester,
    ) async {
      view(tester, points: points, text: text);
      final s = await AppServices.create(
        store: MemoryDocumentStore(),
        gateway: NoRadioGateway(),
      );
      await tester.pumpWidget(MghApp(services: s, showSplash: false));
      await settle(tester, steps: 4);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Continue'));
        await settle(tester, steps: 8);
      }
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -900));
      await settle(tester, steps: 8);
      await captureScreen(tester, 'onboarding-privacy-offline$suffix');
      // The end of the page: the whole card can be read (the AI build's
      // wording is longer, so it runs further at large text).
      final page = tester.state<ScrollableState>(find.byType(Scrollable).last);
      page.position.jumpTo(page.position.maxScrollExtent);
      await settle(tester, steps: 4);
      await captureScreen(tester, 'onboarding-privacy-offline$suffix-end');
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    }, skip: skipScreenshots);

    testWidgets('the AI build\'s wording$suffix', (tester) async {
      view(tester, points: points, text: text);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: SafeArea(
              child: Padding(
                padding: EdgeInsets.all(Space.xl),
                child: MghCard(
                  padding: EdgeInsets.symmetric(
                    horizontal: Space.l,
                    vertical: Space.s,
                  ),
                  child: OnboardingCheck(PrivacyPage.aiNote),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      await captureScreen(tester, 'onboarding-privacy-ai$suffix');
    }, skip: skipScreenshots);
  }
}

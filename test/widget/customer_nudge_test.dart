import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/customer/customer_repository.dart';
import 'package:my_garage_hero_iq/customer/profile_questions.dart';
import 'package:my_garage_hero_iq/customer/profile_step.dart';
import 'package:my_garage_hero_iq/presentation/customer/profile_nudge.dart';
import 'package:my_garage_hero_iq/presentation/widgets/common.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:provider/provider.dart';

import '../screenshots/screenshot_support.dart' show loadScreenshotFonts;
import 'customer_ui_support.dart';

void main() {
  // Measured with a real typeface: the blocky test font draws every letter a
  // full square wide, so at 200% text even "details" could not fit on a
  // line, which no phone shows.
  setUpAll(loadScreenshotFonts);

  late UiKit kit;

  Future<void> start(
    WidgetTester tester, {
    double width = 390,
    double textScale = 1,
  }) async {
    useView(tester, width: width);
    kit = await UiKit.create();
  }

  Future<void> show(WidgetTester tester, {double textScale = 1}) => kit.mount(
    tester,
    listPage(const ProfileNudgeCard()),
    textScale: textScale,
  );

  /// A profile that has a product, so the nudge asks a question next.
  Future<void> withProduct() async {
    await kit.repo.registerProduct(productName: 'Boost N\' Inflate IQ');
  }

  testWidgets('asks to save your IQ’s details first, with equal choices', (
    tester,
  ) async {
    await start(tester);
    await show(tester);

    expect(find.text('Save your IQ’s details'), findsOneWidget);
    expect(
      find.text(
        'Keep its serial number and purchase date on this phone – handy for a '
        'warranty claim.',
      ),
      findsOneWidget,
    );
    final yes = tester.getSize(
      find.widgetWithText(FilledButton, 'Add details'),
    );
    final no = tester.getSize(find.widgetWithText(FilledButton, 'Maybe later'));
    expect(no, yes, reason: '"Maybe later" is as big as "Add details"');
    await kit.finish(tester);
  });

  testWidgets('at 200% text on a small phone the two choices stack, still '
      'equal', (tester) async {
    await start(tester, width: 320);
    await show(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    final yes = find.widgetWithText(FilledButton, 'Add details');
    final no = find.widgetWithText(FilledButton, 'Maybe later');
    // One above the other, each the full width, the same size.
    expect(tester.getTopLeft(no).dy, greaterThan(tester.getBottomLeft(yes).dy));
    expect(tester.getTopLeft(no).dx, tester.getTopLeft(yes).dx);
    expect(tester.getSize(no), tester.getSize(yes));
    // Side by side again at standard text.
    await show(tester);
    expect(tester.getCenter(no).dy, tester.getCenter(yes).dy);
    expect(tester.getTopLeft(no).dx, greaterThan(tester.getTopRight(yes).dx));
    await kit.finish(tester);
  });

  testWidgets(
    'the nudge never adds a second gold button: both choices are tonal',
    (tester) async {
      await start(tester);
      await show(tester);

      Color? fill(String label) => tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, label))
          .style
          ?.backgroundColor
          ?.resolve({});
      expect(fill('Add details'), BrandColors.surfaceHigh);
      expect(fill('Maybe later'), fill('Add details'), reason: 'equal weight');
      expect(fill('Add details'), isNot(BrandColors.yellow));
      await kit.finish(tester);
    },
  );

  testWidgets('every step of the nudge is tonal, never gold', (tester) async {
    await start(tester);
    await withProduct();
    await kit.repo.updateDetails(email: 'tom@example.com');
    // A multiple-choice question: "Save answer" sits beside "Maybe later".
    await kit.repo.saveAnswer('main_use', ['commute']);
    kit.h.clock.advance(const Duration(days: 4));
    await kit.repo.saveAnswer('car_care', ['diy']);
    kit.h.clock.advance(const Duration(days: 4));
    await show(tester);
    for (final b in tester.widgetList<FilledButton>(
      find.byType(FilledButton),
    )) {
      expect(b.style?.backgroundColor?.resolve({}), isNot(BrandColors.yellow));
    }
    expect(find.byType(FilledButton), findsNWidgets(2));
    await kit.finish(tester);
  });

  testWidgets('shows nothing until the profile has loaded', (tester) async {
    useView(tester);
    kit = await UiKit.create();
    final unloaded = CustomerRepository(MemoryDocumentStore());
    await tester.pumpWidget(
      ChangeNotifierProvider<CustomerRepository>.value(
        value: unloaded,
        child: MaterialApp(home: listPage(const ProfileNudgeCard())),
      ),
    );
    expect(find.text('Save your IQ’s details'), findsNothing);
    expect(find.byType(MghCard), findsNothing);
    await kit.finish(tester);
  });

  testWidgets('shows nothing, and does not throw, without a repository', (
    tester,
  ) async {
    useView(tester);
    kit = await UiKit.create();
    await tester.pumpWidget(
      MaterialApp(home: listPage(const ProfileNudgeCard())),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Save your IQ’s details'), findsNothing);
    await kit.finish(tester);
  });

  testWidgets('"Maybe later" hides the card and snoozes the step', (
    tester,
  ) async {
    await start(tester);
    await show(tester);

    await tester.tap(find.text('Maybe later'));
    await tester.pumpAndSettle();

    expect(find.text('Save your IQ’s details'), findsNothing);
    expect(kit.repo.nextStep(), isNull, reason: 'quiet for three days');

    // After the gap, that step stays snoozed and the next thing is asked.
    kit.h.clock.advance(const Duration(days: 4));
    expect(kit.repo.nextStep(), isA<AnswerQuestion>());
    kit.h.clock.advance(const Duration(days: 4));
    expect(kit.repo.nextStep(), isA<RegisterProduct>());
    await kit.finish(tester);
  });

  testWidgets('the small close button hides the whole card for a while', (
    tester,
  ) async {
    await start(tester);
    await show(tester);

    await tester.tap(find.byTooltip('Hide this for now'));
    await tester.pumpAndSettle();

    expect(find.text('Save your IQ’s details'), findsNothing);
    expect(kit.repo.promptAllowed(), isFalse);
    kit.h.clock.advance(const Duration(days: 13));
    expect(kit.repo.promptAllowed(), isFalse);
    kit.h.clock.advance(const Duration(days: 2));
    expect(kit.repo.promptAllowed(), isTrue);
    await kit.finish(tester);
  });

  testWidgets('one tap answers a question, says thanks, then fades away', (
    tester,
  ) async {
    await start(tester);
    await withProduct();
    await show(tester);

    expect(find.text('Quick question'), findsOneWidget);
    expect(find.text('What do you mainly use your car for?'), findsOneWidget);

    await tester.tap(find.text('Daily commute'));
    await tester.pump();
    await tester.pump();

    expect(kit.repo.answerFor('main_use')!.values, ['commute']);
    expect(find.text('Thanks, saved.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.text('Thanks, saved.'), findsNothing);
    expect(find.text('Quick question'), findsNothing);
    expect(kit.repo.nextStep(), isNull, reason: 'nothing more for three days');
    expect(kit.events, contains('profile.question_answered'));
    await kit.finish(tester);
  });

  testWidgets(
    'a "choose all that apply" question saves once, from the button',
    (tester) async {
      await start(tester);
      await withProduct();
      await kit.repo.updateDetails(email: 'tom@example.com');
      await kit.repo.saveAnswer('main_use', ['commute']);
      kit.h.clock.advance(const Duration(days: 4));
      await kit.repo.saveAnswer('car_care', ['diy']);
      kit.h.clock.advance(const Duration(days: 4));
      await show(tester);

      expect(find.text('What worries you most on the road?'), findsOneWidget);
      expect(find.text('Choose all that apply.'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, 'Save answer');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.tap(find.text('A flat battery'));
      await tester.pump();
      await tester.tap(find.text('Repair costs'));
      await tester.pump();
      expect(kit.repo.answerFor('road_worries'), isNull, reason: 'not yet');
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);

      await tester.tap(save);
      await tester.pump();
      await tester.pump();
      expect(kit.repo.answerFor('road_worries')!.values, [
        'flat_battery',
        'repair_costs',
      ]);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await kit.finish(tester);
    },
  );

  testWidgets('the email is asked right after the first question', (
    tester,
  ) async {
    await start(tester);
    await withProduct();
    await kit.repo.saveAnswer('main_use', ['commute']);
    kit.h.clock.advance(const Duration(days: 4));
    await show(tester);
    expect(find.text('Add your email'), findsOneWidget);
    expect(find.text('Quick question'), findsNothing);
    await kit.finish(tester);
  });

  testWidgets('asking for an email only happens for guests and is optional', (
    tester,
  ) async {
    await start(tester);
    await withProduct();
    for (final q in ProfileQuestions.all) {
      await kit.repo.saveAnswer(q.id, [q.options.first.id]);
    }
    kit.h.clock.advance(const Duration(days: 4));
    await show(tester);

    expect(find.text('Add your email'), findsOneWidget);
    expect(
      find.text('It stays on this phone unless you choose to share it.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'not-an-email');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    expect(find.text('Check this email address'), findsOneWidget);
    expect(kit.repo.profile.email, isNull);

    await tester.enterText(find.byType(TextField), 'tom@example.com');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    await tester.pump();
    expect(kit.repo.profile.email, 'tom@example.com');
    expect(find.text('Thanks, saved.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await kit.finish(tester);
  });

  testWidgets(
    'signed-in people are never asked for the email they signed in with',
    (tester) async {
      await start(tester);
      await withProduct();
      for (final q in ProfileQuestions.all) {
        await kit.repo.saveAnswer(q.id, [q.options.first.id]);
      }
      kit.h.clock.advance(const Duration(days: 4));
      await show(tester);
      await kit.signIn(tester);

      expect(find.text('Add your email'), findsNothing);
      expect(find.text('Finish your details'), findsOneWidget);
      await kit.finish(tester);
    },
  );

  testWidgets('Add details opens the form and starts the quiet period', (
    tester,
  ) async {
    await start(tester);
    await show(tester);

    await tester.tap(find.widgetWithText(FilledButton, 'Add details'));
    await tester.pumpAndSettle();
    expect(find.text('Add a product'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Save your IQ’s details'), findsNothing);
    expect(kit.repo.promptAllowed(), isFalse);
    await kit.finish(tester);
  });

  testWidgets('at 200% text the heading uses the full card width', (
    tester,
  ) async {
    await start(tester, width: 320);
    await show(tester, textScale: 2.0);
    final title = tester.getRect(find.text('Save your IQ’s details'));
    final close = tester.getRect(find.byTooltip('Hide this for now'));
    // The ring and the close button sit above the words, not beside them.
    expect(title.top, greaterThanOrEqualTo(close.bottom));
    expect(title.width, greaterThan(200));
    expect(tester.takeException(), isNull);
    await kit.finish(tester);
  });

  testWidgets('every step survives a small screen at 130% text', (
    tester,
  ) async {
    await start(tester, width: 320);
    await show(tester, textScale: 1.3);
    expect(find.text('Save your IQ’s details'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await withProduct();
    await tester.pump();
    await tester.tap(find.byTooltip('Hide this for now'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await kit.finish(tester);

    // A multiple-choice question has the most to fit.
    kit = await UiKit.create();
    await withProduct();
    await kit.repo.updateDetails(email: 'tom@example.com');
    await kit.repo.saveAnswer('main_use', ['commute']);
    kit.h.clock.advance(const Duration(days: 4));
    await kit.repo.saveAnswer('car_care', ['diy']);
    kit.h.clock.advance(const Duration(days: 4));
    await show(tester, textScale: 1.3);
    expect(find.text('Choose all that apply.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await kit.finish(tester);

    // And the email step.
    kit = await UiKit.create();
    await withProduct();
    for (final q in ProfileQuestions.all) {
      await kit.repo.saveAnswer(q.id, [q.options.first.id]);
    }
    kit.h.clock.advance(const Duration(days: 4));
    await show(tester, textScale: 1.3);
    expect(find.text('Add your email'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await kit.finish(tester);
  });
}

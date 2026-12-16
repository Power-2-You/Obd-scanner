import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/account/auth_service.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/presentation/account/legal_links.dart';
import 'package:my_garage_hero_iq/presentation/customer/communication_section.dart';
import 'package:my_garage_hero_iq/presentation/customer/customer_profile_screen.dart';
import 'package:my_garage_hero_iq/presentation/customer/profile_sections.dart';
import 'package:my_garage_hero_iq/presentation/customer/register_product_screen.dart';
import 'package:my_garage_hero_iq/presentation/widgets/common.dart';
import 'package:provider/provider.dart';

import '../customer/support.dart';
import 'customer_ui_support.dart';

/// Text on screen must be readable: `faint` is for decoration only.
void expectNoFaintText(WidgetTester tester) {
  for (final t in tester.widgetList<Text>(find.byType(Text))) {
    expect(
      t.style?.color,
      isNot(BrandColors.faint),
      reason: '"${t.data}" is text in the decorative colour',
    );
  }
}

void main() {
  late UiKit kit;

  Future<void> start(
    WidgetTester tester, {
    double height = 844,
    bool catalogue = true,
  }) async {
    useView(tester, height: height);
    kit = await UiKit.create(catalogue: catalogue);
  }

  group('communication preferences', () {
    Future<void> show(WidgetTester tester) =>
        kit.mount(tester, listPage(const CommunicationSection()));

    Switch emailSwitch(WidgetTester tester) =>
        tester.widgetList<Switch>(find.byType(Switch)).first;

    testWidgets('a yes under older wording shows as on and can be withdrawn '
        'straight away', (tester) async {
      await start(tester, height: 1800);
      await kit.signIn(tester);
      await kit.repo.setConsent(
        CommunicationKind.marketingEmail,
        true,
        textVersion: 0,
      );
      expect(kit.repo.consentStale(CommunicationKind.marketingEmail), isTrue);
      await show(tester);

      expect(
        emailSwitch(tester).value,
        isTrue,
        reason: 'still on at the server',
      );
      expect(find.textContaining('this is still on'), findsOneWidget);
      expect(find.text('Agree to the new wording'), findsOneWidget);

      await tester.tap(find.byType(Switch).first);
      await tester.pump();

      final record = kit.repo.consents.marketingEmail;
      expect(record.granted, isFalse);
      expect(record.textVersion, CommunicationConsentCopy.version);
      expect(emailSwitch(tester).value, isFalse);
      expect(find.text('Agree to the new wording'), findsNothing);
      expect(kit.repo.consentHistory.last.record.granted, isFalse);
      await kit.finish(tester);
    });

    testWidgets('agreeing to the new wording is a separate, optional step', (
      tester,
    ) async {
      await start(tester, height: 1800);
      await kit.signIn(tester);
      await kit.repo.setConsent(
        CommunicationKind.marketingEmail,
        true,
        textVersion: 0,
      );
      await show(tester);

      await tester.tap(find.text('Agree to the new wording'));
      await tester.pump();
      expect(kit.repo.consentStale(CommunicationKind.marketingEmail), isFalse);
      expect(
        kit.repo.consents.marketingEmail.textVersion,
        CommunicationConsentCopy.version,
      );
      expect(emailSwitch(tester).value, isTrue);
      expect(find.text('Agree to the new wording'), findsNothing);
      await kit.finish(tester);
    });

    testWidgets('a withdrawal made after a wording change is not undone by '
        'syncing, here or on another phone', (tester) async {
      await start(tester, height: 1800);
      await kit.signIn(tester);
      // The yes was given under the old wording and is already on the server.
      await kit.repo.setConsent(
        CommunicationKind.marketingEmail,
        true,
        textVersion: 0,
      );
      await kit.h.sync.syncNow();
      expect(kit.h.cloud.consentLog.single['granted'], isTrue);
      await show(tester);

      kit.h.clock.advance(const Duration(days: 2));
      await tester.tap(find.byType(Switch).first);
      await tester.pump();
      await kit.h.sync.syncNow();
      await tester.pump();

      expect(kit.h.cloud.consentLog.map((r) => r['granted']), [true, false]);
      expect(
        kit.repo.consentGranted(CommunicationKind.marketingEmail),
        isFalse,
      );
      expect(emailSwitch(tester).value, isFalse);

      final other = await Harness.create(cloud: kit.h.cloud, auth: kit.h.auth);
      await other.account.signIn('tom@example.com', 'correct-horse');
      await tester.pump();
      await tester.pump();
      await other.sync.syncNow();
      expect(
        other.customer.consentGranted(CommunicationKind.marketingEmail),
        isFalse,
      );
      other.dispose();
      await kit.finish(tester);
    });

    testWidgets('a screen reader hears the title with the switch, and the '
        'wording as a hint', (tester) async {
      await start(tester, height: 1800);
      await kit.signIn(tester);
      final handle = tester.ensureSemantics();
      await show(tester);

      final node = tester.getSemantics(
        find.bySemanticsLabel(CommunicationConsentCopy.emailTitle),
      );
      expect(node.label, CommunicationConsentCopy.emailTitle);
      expect(node.hint, contains(CommunicationConsentCopy.emailText));
      expect(node.label, isNot(contains('Send me tips')));
      handle.dispose();
      await kit.finish(tester);
    });

    testWidgets('personalised offers: with backup off, one tap turns it on', (
      tester,
    ) async {
      await start(tester, height: 1800);
      await kit.signIn(tester);
      expect(kit.h.consent.allows(ConsentKind.cloudBackup), isFalse);
      await show(tester);

      expect(find.textContaining('it has no effect yet'), findsOneWidget);
      final turnOn = find.widgetWithText(TextButton, 'Turn on backup too');
      expect(turnOn, findsOneWidget);
      expect(tester.getSize(turnOn).height, greaterThanOrEqualTo(44));

      await tester.tap(turnOn);
      await tester.pump();
      expect(kit.h.consent.allows(ConsentKind.cloudBackup), isTrue);
      expect(find.text('Turn on backup too'), findsNothing);
      expect(find.textContaining('It is on now'), findsOneWidget);
      await kit.finish(tester);
    });

    testWidgets('personalised offers: no button when backup is already on', (
      tester,
    ) async {
      await start(tester, height: 1800);
      await kit.signIn(tester);
      await kit.h.backupOn();
      await show(tester);
      expect(find.text('Turn on backup too'), findsNothing);
      await kit.finish(tester);
    });

    testWidgets('the record of when you agreed is readable text', (
      tester,
    ) async {
      await start(tester, height: 1800);
      await kit.signIn(tester);
      await kit.repo.setConsent(CommunicationKind.marketingEmail, true);
      await show(tester);

      final caption = tester.widget<Text>(find.textContaining('You agreed on'));
      expect(caption.style!.color, BrandColors.muted);
      expect(caption.style!.fontSize, greaterThanOrEqualTo(13));
      expectNoFaintText(tester);
      await kit.finish(tester);
    });

    testWidgets('a guest is told accounts are coming, in plain words', (
      tester,
    ) async {
      await start(tester, height: 1800);
      await show(tester);
      expect(find.textContaining('this build'), findsNothing);
      await kit.finish(tester);
    });

    group('in a build without accounts', () {
      /// The section as a build with no cloud backend shows it.
      Future<AccountController> showOffline(WidgetTester tester) async {
        final offline = AccountController(const OfflineAuthService());
        await kit.mount(
          tester,
          ChangeNotifierProvider<AccountController>.value(
            value: offline,
            child: listPage(const CommunicationSection()),
          ),
        );
        return offline;
      }

      const notOffered =
          'Email and text updates are not offered in this version of the '
          'app.';

      testWidgets('says plainly what is not offered and promises nothing', (
        tester,
      ) async {
        await start(tester, height: 1800);
        final offline = await showOffline(tester);
        expect(find.text(notOffered), findsOneWidget);
        expect(find.textContaining('not available'), findsNothing);
        expect(find.textContaining('yet'), findsNothing);
        expect(find.textContaining('coming soon'), findsNothing);
        // Nothing that cannot be turned on, and nothing to unsubscribe from.
        expect(find.text('Create an account'), findsNothing);
        expect(find.byType(Switch), findsNothing);
        expect(find.textContaining('unsubscribe any time'), findsNothing);
        expectNoFaintText(tester);
        await kit.finish(tester);
        offline.dispose();
      });

      testWidgets('an earlier email sign-up can still be undone, with no '
          'contradicting line', (tester) async {
        await start(tester, height: 1800);
        await kit.repo.recordLeadSubscribed(
          email: 'tom@example.com',
          source: 'shop',
        );
        final offline = await showOffline(tester);
        expect(find.text('Tips and new product news'), findsOneWidget);
        expect(find.text('Unsubscribe'), findsOneWidget);
        expect(find.text(notOffered), findsNothing);
        expect(find.textContaining('unsubscribe any time'), findsOneWidget);
        await kit.finish(tester);
        offline.dispose();
      });
    });
  });

  group('your profile', () {
    Future<void> open(WidgetTester tester) =>
        kit.mount(tester, const CustomerProfileScreen());

    testWidgets('links to the privacy policy, outside the app', (tester) async {
      await start(tester, height: 2400);
      final opened = <Uri>[];
      final before = LegalLinks.opener;
      LegalLinks.opener = (uri) async {
        opened.add(uri);
        return true;
      };
      addTearDown(() => LegalLinks.opener = before);
      await open(tester);

      await tester.ensureVisible(find.text('Privacy policy'));
      await tester.tap(find.text('Privacy policy'));
      await tester.pump();
      expect(opened.single, LegalLinks.privacy);
      await kit.finish(tester);
    });

    testWidgets('text uses readable colours', (tester) async {
      await start(tester, height: 2400);
      await open(tester);
      expectNoFaintText(tester);
      await kit.finish(tester);
    });

    testWidgets('the number pads close when you tap elsewhere', (tester) async {
      await start(tester, height: 2400);
      await open(tester);

      final postcode = find.widgetWithText(TextField, 'Postcode');
      await tester.tap(postcode);
      await tester.pump();
      expect(tester.widget<TextField>(postcode).focusNode, isNull);
      expect(FocusManager.instance.primaryFocus?.hasPrimaryFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.tap(
        find.text('Everything here is optional. Share only what you want to.'),
      );
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      await kit.finish(tester);
    });

    testWidgets('Save can be reached while the keyboard is up', (tester) async {
      await start(tester, height: 700);
      const keyboard = 300.0;
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboard * 3);
      addTearDown(tester.view.resetViewInsets);
      await open(tester);

      // Bring the mobile number box to the lower edge of the visible area,
      // then tap it: focusing it must scroll the Save button into view too.
      final phone = find.widgetWithText(TextField, 'Mobile number');
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      final box = tester.getRect(phone);
      expect(box.top, lessThan(700 - keyboard - 10));
      await tester.tapAt(Offset(box.center.dx, box.top + 10));
      await tester.pumpAndSettle();

      final save = tester.getRect(find.widgetWithText(TextButton, 'Save'));
      expect(
        save.bottom,
        lessThanOrEqualTo(700 - keyboard),
        reason: 'Save is not hidden under the keyboard',
      );
      expect(save.top, greaterThanOrEqualTo(0));
      await kit.finish(tester);
    });
  });

  group('answers', () {
    Future<void> show(WidgetTester tester) =>
        kit.mount(tester, listPage(const AnswersSection()));

    testWidgets(
      'an answer can be cleared and the question reads as unanswered',
      (tester) async {
        await start(tester, height: 1800);
        await kit.repo.saveAnswer('car_care', ['diy']);
        await show(tester);
        expect(find.text('1 of 7 answered'), findsOneWidget);

        await tester.tap(find.text('How do you look after your car?'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Clear answer'));
        await tester.pumpAndSettle();

        expect(kit.repo.answerFor('car_care'), isNull);
        expect(find.text('0 of 7 answered'), findsOneWidget);
        expect(find.text('I do most of it myself'), findsNothing);
        await kit.finish(tester);
      },
    );

    testWidgets('a multiple-choice answer can be cleared even though Save '
        'needs a choice', (tester) async {
      await start(tester, height: 1800);
      await kit.repo.saveAnswer('road_worries', ['flat_tyre', 'breakdown']);
      await show(tester);

      await tester.tap(find.text('What worries you most on the road?'));
      await tester.pumpAndSettle();
      // Un-pick everything: Save is not offered with nothing chosen ...
      await tester.tap(find.text('A flat tyre'));
      await tester.tap(find.text('Breaking down'));
      await tester.pump();
      final save = find.widgetWithText(FilledButton, 'Save');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      // ... but the answer can be taken back.
      await tester.tap(find.text('Clear answer'));
      await tester.pumpAndSettle();
      expect(kit.repo.answerFor('road_worries'), isNull);
      await kit.finish(tester);
    });

    testWidgets('there is nothing to clear until a question is answered', (
      tester,
    ) async {
      await start(tester, height: 1800);
      await show(tester);
      await tester.tap(find.text('How do you look after your car?'));
      await tester.pumpAndSettle();
      expect(find.text('Clear answer'), findsNothing);
      await kit.finish(tester);
    });

    testWidgets('a cleared question is not pushed back at you straight away', (
      tester,
    ) async {
      await start(tester, height: 1800);
      await kit.repo.registerProduct(productName: 'IQ');
      await kit.repo.updateDetails(email: 'tom@example.com');
      await kit.repo.saveAnswer('main_use', ['commute']);
      await kit.repo.clearAnswer('main_use');
      kit.h.clock.advance(const Duration(days: 4));
      // The first question was taken back on purpose, so the nudge moves on.
      expect((kit.repo.nextStep()! as dynamic).question.id, 'car_care');
      await kit.finish(tester);
    });

    testWidgets('text uses readable colours', (tester) async {
      await start(tester, height: 1800);
      await show(tester);
      expectNoFaintText(tester);
      await kit.finish(tester);
    });
  });

  group('register a product', () {
    Finder register() => find.widgetWithText(FilledButton, 'Save product');

    Future<void> open(WidgetTester tester) =>
        kit.mount(tester, const RegisterProductScreen());

    testWidgets('the button is never greyed out; tapped early it says what '
        'is missing', (tester) async {
      await start(tester, height: 1800);
      await open(tester);
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.widget<FilledButton>(register()).onPressed, isNotNull);
      await tester.tap(register());
      await tester.pump();

      final note = find.widgetWithText(
        InfoNote,
        'Choose the product you own, or choose Other and type its name.',
      );
      expect(note, findsOneWidget);
      expect(tester.widget<InfoNote>(note).live, isTrue);
      expect(kit.repo.products, isEmpty);

      // Choosing something clears the reminder.
      await tester.tap(find.text("Boost N' Inflate IQ").first);
      await tester.pump();
      expect(note, findsNothing);
      await tester.tap(register());
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      expect(kit.repo.products.single.productName, "Boost N' Inflate IQ");
      await kit.finish(tester);
    });

    testWidgets('"Other" with no name sends you to the name box', (
      tester,
    ) async {
      await start(tester, height: 1800);
      await open(tester);
      await tester.pump(const Duration(milliseconds: 50));

      await tester.ensureVisible(find.text('Other'));
      await tester.pump();
      await tester.tap(find.text('Other'));
      await tester.pump();
      await tester.tap(register());
      await tester.pump();

      expect(
        find.text('Enter the name of your product to continue.'),
        findsOneWidget,
      );
      final name = find.widgetWithText(TextField, 'Product name');
      expect(tester.widget<TextField>(name).focusNode!.hasFocus, isTrue);
      expect(kit.repo.products, isEmpty);

      await tester.enterText(name, 'My own charger');
      await tester.pump();
      expect(
        find.text('Enter the name of your product to continue.'),
        findsNothing,
      );
      await tester.tap(register());
      await tester.pumpAndSettle();
      expect(kit.repo.products.single.productName, 'My own charger');
      await kit.finish(tester);
    });

    testWidgets('without a catalogue the name box is already there', (
      tester,
    ) async {
      await start(tester, height: 1800, catalogue: false);
      await open(tester);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(register());
      await tester.pump();
      expect(
        find.text('Enter the name of your product to continue.'),
        findsOneWidget,
      );
      await kit.finish(tester);
    });

    testWidgets('the text fields close the keyboard when you tap elsewhere', (
      tester,
    ) async {
      await start(tester, height: 1800);
      await open(tester);
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.widgetWithText(TextField, 'Serial number'));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.text('Purchase details'));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      await kit.finish(tester);
    });

    testWidgets('text uses readable colours', (tester) async {
      await start(tester, height: 1800);
      await open(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expectNoFaintText(tester);
      await kit.finish(tester);
    });
  });
}

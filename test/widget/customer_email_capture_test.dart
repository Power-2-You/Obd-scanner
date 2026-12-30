import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/cloud/cloud_gateway.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/presentation/account/legal_links.dart';
import 'package:my_garage_hero_iq/presentation/customer/email_capture_card.dart';
import 'package:my_garage_hero_iq/presentation/widgets/common.dart';

import 'customer_ui_support.dart';

void main() {
  late UiKit kit;

  Future<void> start(WidgetTester tester, {double width = 390}) async {
    useView(tester, width: width);
    kit = await UiKit.create();
  }

  Future<void> show(WidgetTester tester, {double textScale = 1}) => kit.mount(
    tester,
    listPage(const EmailCaptureCard(source: 'shop')),
    textScale: textScale,
  );

  Finder subscribe() => find.widgetWithText(FilledButton, 'Subscribe');
  bool enabled(WidgetTester tester) =>
      tester.widget<FilledButton>(subscribe()).onPressed != null;

  Future<void> fill(
    WidgetTester tester,
    String email, {
    bool tick = true,
  }) async {
    await tester.enterText(find.byType(TextField), email);
    if (tick) await tester.tap(find.byType(Checkbox));
    await tester.pump();
  }

  testWidgets('shows the exact wording, with the box unticked', (tester) async {
    await start(tester);
    await show(tester);

    expect(find.text('Tips and new products'), findsOneWidget);
    expect(find.text(CommunicationConsentCopy.leadText), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    expect(
      enabled(tester),
      isTrue,
      reason: 'never greyed out without a reason',
    );
    await kit.finish(tester);
  });

  testWidgets(
    'Subscribe tapped too early says what is missing and sends nothing',
    (tester) async {
      await start(tester);
      await show(tester);

      // Nothing filled in.
      await tester.tap(subscribe());
      await tester.pump();
      expect(
        find.text('Enter your email address and tick the box to subscribe.'),
        findsOneWidget,
      );
      expect(find.text('Enter your email address'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.focusNode!.hasFocus, isTrue, reason: 'taken to the email');
      expect(
        tester
            .widget<InfoNote>(
              find.widgetWithText(
                InfoNote,
                'Enter your email address and tick the box to subscribe.',
              ),
            )
            .live,
        isTrue,
        reason: 'announced to a screen reader',
      );

      // A good email, but the box is not ticked.
      await fill(tester, 'tom@example.com', tick: false);
      expect(find.textContaining('tick the box'), findsNothing);
      await tester.tap(subscribe());
      await tester.pump();
      expect(
        find.text('Tick the box to agree, then subscribe.'),
        findsOneWidget,
      );
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);

      // Ticked, but the email is wrong.
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(find.text('Tick the box to agree, then subscribe.'), findsNothing);
      await tester.enterText(find.byType(TextField), 'not an email');
      await tester.tap(subscribe());
      await tester.pump();
      expect(
        find.text('Enter your email address to subscribe.'),
        findsOneWidget,
      );
      expect(find.text('Check this email address'), findsOneWidget);

      expect(kit.remote.sent, isEmpty, reason: 'nothing sent without consent');
      expect(kit.repo.leadSubscribed, isFalse);

      // Everything in place: it goes through.
      await fill(tester, 'tom@example.com', tick: false);
      await tester.tap(subscribe());
      await tester.pump();
      await tester.pump();
      expect(find.text('Check your inbox'), findsOneWidget);
      await kit.finish(tester);
    },
  );

  testWidgets('links to the privacy policy, opening it outside the app', (
    tester,
  ) async {
    await start(tester);
    final opened = <Uri>[];
    final before = LegalLinks.opener;
    LegalLinks.opener = (uri) async {
      opened.add(uri);
      return true;
    };
    addTearDown(() => LegalLinks.opener = before);
    await show(tester);

    await tester.tap(find.text('Privacy policy'));
    await tester.pump();
    expect(opened.single, LegalLinks.privacy);
    expect(opened.single.toString(), startsWith('https://'));
    expect(
      tester.getSize(find.widgetWithText(TextButton, 'Privacy policy')).height,
      greaterThanOrEqualTo(44),
    );
    await kit.finish(tester);
  });

  testWidgets('the keyboard goes away when you tap elsewhere', (tester) async {
    await start(tester);
    await kit.mount(
      tester,
      listPage(
        Column(
          children: const [
            EmailCaptureCard(source: 'shop'),
            Text('Elsewhere'),
          ],
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    await tester.tap(find.text('Elsewhere'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isFalse,
    );
    await kit.finish(tester);
  });

  testWidgets('a successful sign-up says to check the inbox and records it', (
    tester,
  ) async {
    await start(tester);
    await show(tester);

    await fill(tester, 'tom@example.com');
    await tester.tap(subscribe());
    await tester.pump();
    await tester.pump();

    expect(find.text('Check your inbox'), findsOneWidget);
    expect(subscribe(), findsNothing);
    final sent = kit.remote.sent.single;
    expect(sent['email'], 'tom@example.com');
    expect(sent['consent'], isTrue);
    expect(sent['source'], 'shop');
    expect(sent['consent_text_version'], CommunicationConsentCopy.version);
    expect(sent['website'], '', reason: 'the honeypot is never filled in');
    expect(kit.repo.leadSubscribed, isTrue);
    expect(kit.events, contains('lead.captured'));
    await kit.finish(tester);
  });

  testWidgets('already subscribed is friendly, not an error', (tester) async {
    await start(tester);
    kit.remote.answer = (_) =>
        const FunctionResult(200, {'ok': true, 'status': 'already_subscribed'});
    await show(tester);

    await fill(tester, 'tom@example.com');
    await tester.tap(subscribe());
    await tester.pump();
    await tester.pump();

    expect(find.text('You are already on the list'), findsOneWidget);
    await kit.finish(tester);
  });

  testWidgets('rate limited, offline and failed are calm and can be retried', (
    tester,
  ) async {
    await start(tester);
    await show(tester);
    await fill(tester, 'tom@example.com');

    Future<void> tryWith(int status, String message) async {
      kit.remote.answer = (_) => FunctionResult(status);
      await tester.tap(subscribe());
      await tester.pump();
      await tester.pump();
      expect(find.text(message), findsOneWidget);
      expect(enabled(tester), isTrue, reason: 'the person can try again');
      expect(kit.repo.leadSubscribed, isFalse);
    }

    await tryWith(
      429,
      'Too many attempts just now. Try again in a few minutes.',
    );
    await tryWith(
      0,
      'You seem to be offline. Try again when you are connected.',
    );
    await tryWith(500, 'That did not go through. Try again in a moment.');

    kit.remote.answer = (_) =>
        const FunctionResult(200, {'ok': true, 'status': 'subscribed'});
    await tester.tap(subscribe());
    await tester.pump();
    await tester.pump();
    expect(find.text('Check your inbox'), findsOneWidget);
    await kit.finish(tester);
  });

  testWidgets('renders nothing when the build has no backend', (tester) async {
    await start(tester);
    kit.remote.available = false;
    await show(tester);

    expect(find.text('Tips and new products'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await kit.finish(tester);
  });

  testWidgets('renders nothing once this phone has subscribed', (tester) async {
    await start(tester);
    await kit.repo.recordLeadSubscribed(
      email: 'tom@example.com',
      source: 'shop',
    );
    await show(tester);
    expect(find.text('Tips and new products'), findsNothing);
    await kit.finish(tester);
  });

  testWidgets('a signed-in person ticks the box and uses their account email', (
    tester,
  ) async {
    await start(tester);
    await show(tester);
    await kit.signIn(tester);

    expect(find.byType(TextField), findsNothing);
    expect(find.text('Sent to tom@example.com'), findsOneWidget);
    expect(find.text(CommunicationConsentCopy.emailText), findsOneWidget);
    expect(enabled(tester), isTrue);

    await tester.tap(subscribe());
    await tester.pump();
    expect(find.text('Tick the box to agree, then subscribe.'), findsOneWidget);
    expect(kit.repo.consentGranted(CommunicationKind.marketingEmail), isFalse);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(kit.repo.consentGranted(CommunicationKind.marketingEmail), isFalse);
    await tester.tap(subscribe());
    await tester.pump();
    await tester.pump();

    expect(find.text('You are subscribed'), findsOneWidget);
    final record = kit.repo.consents.marketingEmail;
    expect(record.granted, isTrue);
    expect(record.channel, 'shop');
    expect(record.textVersion, CommunicationConsentCopy.version);
    expect(kit.remote.sent, isEmpty, reason: 'no guest sign-up for an account');
    await kit.finish(tester);
  });

  testWidgets('a signed-in person who already chose is not asked again', (
    tester,
  ) async {
    await start(tester);
    await show(tester);
    await kit.signIn(tester);
    await kit.repo.setConsent(CommunicationKind.marketingEmail, true);
    await tester.pump();
    expect(find.text('Tips and new products'), findsNothing);

    await kit.repo.setConsent(CommunicationKind.marketingEmail, false);
    await tester.pump();
    expect(
      find.text('Tips and new products'),
      findsNothing,
      reason: 'a "no" is respected',
    );
    await kit.finish(tester);
  });

  testWidgets('fits a small screen at 130% text', (tester) async {
    await start(tester, width: 320);
    await show(tester, textScale: 1.3);
    await fill(tester, 'tom@example.com');
    expect(tester.takeException(), isNull);

    kit.remote.answer = (_) => const FunctionResult(429);
    await tester.tap(subscribe());
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    await kit.finish(tester);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/account/auth_service.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../cloud/fakes.dart';
import '../widget/app_flow_test.dart' show NoRadioGateway;

void main() {
  group('AccountController', () {
    test('sign in success and failure', () async {
      final c = AccountController(FakeAuth());
      expect(await c.signIn('a@b.co', 'nope'), isFalse);
      expect(c.error, 'Wrong email or password.');
      expect(c.signedIn, isFalse);
      expect(await c.signIn('a@b.co', 'correct-horse'), isTrue);
      expect(c.error, isNull);
      expect(c.user!.email, 'a@b.co');
      expect(c.user!.initial, 'A');
    });

    test('sign up reports when email confirmation is required', () async {
      final c = AccountController(FakeAuth(requireConfirmation: true));
      expect(await c.signUp('a@b.co', 'password1'), SignUpResult.confirmEmail);
      expect(c.signedIn, isFalse);
    });

    test('sign up surfaces a duplicate-email message', () async {
      final c = AccountController(FakeAuth());
      expect(await c.signUp('taken@b.co', 'password1'), isNull);
      expect(c.error, contains('already exists'));
    });

    test('offline build: accounts unavailable, never crashes', () async {
      final c = AccountController(const OfflineAuthService());
      expect(c.available, isFalse);
      expect(await c.signIn('a@b.co', 'password1'), isFalse);
      expect(c.error, isNotNull);
      expect(await c.signOut(), isTrue);
    });

    test('delete account signs the user out', () async {
      final auth = FakeAuth();
      final c = AccountController(auth);
      await c.signIn('a@b.co', 'correct-horse');
      expect(await c.deleteAccount(), isTrue);
      expect(auth.deleted, isTrue);
      expect(c.signedIn, isFalse);
    });
  });

  group('UI', () {
    // The test framework checks for stray timers before tear-downs run, so
    // services are disposed inside the test body.
    Future<void> finish(WidgetTester tester, AppServices s) async {
      await tester.pumpWidget(const SizedBox());
      s.dispose();
    }

    Future<AppServices> boot(WidgetTester tester, {bool cloud = true}) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      // The living backdrop animates forever; "reduce motion" lets
      // pumpAndSettle finish (and is itself behaviour worth covering).
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.reset);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final s = await AppServices.create(
        store: MemoryDocumentStore(),
        gateway: NoRadioGateway(),
        authService: cloud ? FakeAuth() : null,
        cloudGateway: cloud ? FakeCloud() : null,
      );
      await s.settings.completeOnboarding();
      await tester.pumpWidget(MghApp(services: s, showSplash: false));
      await tester.pump(const Duration(milliseconds: 500));
      return s;
    }

    testWidgets('guest can open Account and sees the sign-up offer', (
      tester,
    ) async {
      final s = await boot(tester);
      await tester.tap(find.bySemanticsLabel('Account').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Guest'), findsOneWidget);
      expect(find.text('Keep your garage safe'), findsOneWidget);
      expect(find.text('Create account'), findsOneWidget);
      await finish(tester, s);
    });

    testWidgets('create account then backup is offered but never auto-on', (
      tester,
    ) async {
      final s = await boot(tester);
      await tester.tap(find.bySemanticsLabel('Account').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.ensureVisible(find.text('Create account'));
      await tester.pump();
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'tom@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'longenough1');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(s.account.signedIn, isTrue);
      expect(find.text('Back up your garage?'), findsOneWidget);
      // Nothing is on until the user says so.
      expect(s.consent.allows(ConsentKind.cloudBackup), isFalse);
      expect(s.consent.allows(ConsentKind.usageAnalytics), isFalse);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(s.consent.allows(ConsentKind.cloudBackup), isFalse);
      // The page is still scrolled down to the sign-up button; the header
      // with the address is back at the top.
      await tester.scrollUntilVisible(
        find.text('tom@example.com'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('tom@example.com'), findsOneWidget);
      await finish(tester, s);
    });

    testWidgets('validation blocks a short password', (tester) async {
      final s = await boot(tester);
      await tester.tap(find.bySemanticsLabel('Account').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.ensureVisible(find.text('Create account'));
      await tester.pump();
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'tom@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'short');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pump();
      expect(find.text('Use at least 8 characters'), findsOneWidget);
      expect(s.account.signedIn, isFalse);
      await finish(tester, s);
    });

    testWidgets('offline build says where the data lives, in plain words', (
      tester,
    ) async {
      final s = await boot(tester, cloud: false);
      await tester.tap(find.bySemanticsLabel('Account').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Your data stays on this phone'), findsOneWidget);
      expect(find.textContaining('Deleting the app removes'), findsOneWidget);
      expect(
        find.textContaining(RegExp('coming soon', caseSensitive: false)),
        findsNothing,
      );
      expect(find.textContaining('this build'), findsNothing);
      expect(find.text('Guest'), findsNothing);
      expect(find.text('Create account'), findsNothing);
      // The rest of the page is still there.
      await tester.scrollUntilVisible(find.text('Data & privacy'), 200);
      expect(find.text('Your profile'), findsOneWidget);
      await finish(tester, s);
    });
  });
}

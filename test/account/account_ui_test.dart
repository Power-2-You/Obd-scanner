import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/account/auth_service.dart';
import 'package:my_garage_hero_iq/cloud/sync_controller.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/core/theme/app_theme.dart';
import 'package:my_garage_hero_iq/customer/account_guard.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/customer/customer_repository.dart';
import 'package:my_garage_hero_iq/customer/customer_sync.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/presentation/account/account_screen.dart';
import 'package:my_garage_hero_iq/presentation/account/auth_screen.dart';
import 'package:my_garage_hero_iq/presentation/account/consent_tiles.dart';
import 'package:my_garage_hero_iq/presentation/account/legal_links.dart';
import 'package:my_garage_hero_iq/presentation/widgets/common.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';
import 'package:provider/provider.dart';

import '../cloud/fakes.dart';
import '../customer/support.dart';
import '../widget/customer_ui_support.dart' show useView;

/// The Account screen wired the way the app wires it, with a fake server.
class _Kit {
  _Kit._({
    required this.cloud,
    required this.auth,
    required this.account,
    required this.consent,
    required this.customer,
    required this.customerSync,
    required this.sync,
  });

  final FakeCloud cloud;
  final FakeAuth auth;
  final AccountController account;
  final ConsentRepository consent;
  final CustomerRepository customer;
  final CustomerSync customerSync;
  final SyncController sync;

  static Future<_Kit> create() async {
    final store = MemoryDocumentStore();
    final cloud = FakeCloud();
    final auth = FakeAuth();
    // Sign-out and deletion go through the guard, as in the app.
    final guard = CustomerAccountGuard(auth);
    final account = AccountController(guard);
    final consent = ConsentRepository(store);
    final customer = CustomerRepository(store, clock: TestClock().call);
    await Future.wait([consent.load(), customer.load()]);
    final customerSync = CustomerSync(
      account: account,
      consent: consent,
      customer: customer,
      gateway: cloud,
      store: store,
      debounce: const Duration(hours: 1),
      settle: const Duration(hours: 1),
      backoff: const [Duration(hours: 1)],
    );
    await customerSync.load();
    guard.bind(customer: customer, sync: customerSync);
    consent.onRevokeAll(customer.withdrawAllMarketing);
    final vehicles = VehicleRepository(store);
    final history = HistoryRepository(store);
    await Future.wait([vehicles.load(), history.load()]);
    final sync = SyncController(
      account: account,
      consent: consent,
      vehicles: vehicles,
      history: history,
      gateway: cloud,
      store: store,
      debounce: const Duration(hours: 1),
    );
    return _Kit._(
      cloud: cloud,
      auth: auth,
      account: account,
      consent: consent,
      customer: customer,
      customerSync: customerSync,
      sync: sync,
    );
  }

  Widget app(Widget home) => MultiProvider(
    providers: [
      ChangeNotifierProvider<CustomerRepository>.value(value: customer),
      ChangeNotifierProvider<CustomerSync>.value(value: customerSync),
      ChangeNotifierProvider<ConsentRepository>.value(value: consent),
      ChangeNotifierProvider<AccountController>.value(value: account),
      ChangeNotifierProvider<SyncController>.value(value: sync),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: home),
  );

  Future<void> signIn(
    WidgetTester tester, [
    String email = 'tom@example.com',
  ]) async {
    await account.signIn(email, 'correct-horse');
    await tester.pump();
    await tester.pump();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    sync.dispose();
    customerSync.dispose();
    account.dispose();
  }
}

void main() {
  Future<_Kit> start(WidgetTester tester) async {
    useView(tester, height: 2000);
    return _Kit.create();
  }

  testWidgets('a guest can create an account or sign in, from plain rows', (
    tester,
  ) async {
    final kit = await start(tester);
    await tester.pumpWidget(kit.app(const AccountScreen()));
    await tester.pump();

    expect(find.text('Create account'), findsOneWidget);
    expect(find.textContaining('Optional.'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing, reason: 'nothing pushed');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.byType(AuthScreen), findsOneWidget);
    await kit.finish(tester);
  });

  testWidgets(
    'signed in, the page says who and whether the garage is backed up',
    (tester) async {
      final kit = await start(tester);
      await kit.signIn(tester);
      await tester.pumpWidget(kit.app(const AccountScreen()));
      await tester.pump();

      expect(find.text('tom@example.com'), findsOneWidget);
      expect(find.text(ConsentCopy.backupTitle), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      // Backup is off, so scanner details added now would only be saved on
      // this phone: the row does not call it registering.
      expect(find.text('Scanner warranty details'), findsOneWidget);
      expect(find.text('Register your scanner'), findsNothing);
      await kit.finish(tester);
    },
  );

  testWidgets('a build without accounts says the data stays on this phone, '
      'and promises nothing', (tester) async {
    useView(tester, height: 2000);
    final store = MemoryDocumentStore();
    final cloud = FakeCloud();
    final account = AccountController(const OfflineAuthService());
    final consent = ConsentRepository(store);
    final vehicles = VehicleRepository(store);
    final history = HistoryRepository(store);
    await Future.wait([consent.load(), vehicles.load(), history.load()]);
    final sync = SyncController(
      account: account,
      consent: consent,
      vehicles: vehicles,
      history: history,
      gateway: cloud,
      store: store,
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AccountController>.value(value: account),
          ChangeNotifierProvider<ConsentRepository>.value(value: consent),
          ChangeNotifierProvider<SyncController>.value(value: sync),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AccountScreen(),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.text('Everything stays on this phone. Export a copy any time.'),
      findsOneWidget,
    );
    expect(find.text('Made by My Garage Hero'), findsOneWidget);
    for (final word in ['coming soon', 'this build', 'switched on', 'Guest']) {
      expect(
        find.textContaining(RegExp(word, caseSensitive: false)),
        findsNothing,
        reason: word,
      );
    }
    // No account actions, and the rest of the page is there.
    expect(find.text('Create account'), findsNothing);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Sign out'), findsNothing);
    expect(find.text('Delete account'), findsNothing);
    for (final row in [
      'Your details',
      'Scanner warranty details',
      'Data & privacy',
      'Help & support',
      'Connection log',
      'Shop',
    ]) {
      expect(find.text(row), findsOneWidget, reason: row);
    }
    // Nothing on the page is drawn in the decorative-only grey.
    for (final t in tester.widgetList<Text>(find.byType(Text))) {
      expect(t.style?.color, isNot(AppColors.faint), reason: '${t.data}');
    }
    await tester.pumpWidget(const SizedBox());
    sync.dispose();
    account.dispose();
  });

  testWidgets('the offline Settings page fits at 200% text on a small phone', (
    tester,
  ) async {
    useView(tester, width: 320, height: 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final store = MemoryDocumentStore();
    final account = AccountController(const OfflineAuthService());
    final consent = ConsentRepository(store);
    final vehicles = VehicleRepository(store);
    final history = HistoryRepository(store);
    await Future.wait([consent.load(), vehicles.load(), history.load()]);
    final sync = SyncController(
      account: account,
      consent: consent,
      vehicles: vehicles,
      history: history,
      gateway: FakeCloud(),
      store: store,
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AccountController>.value(value: account),
          ChangeNotifierProvider<ConsentRepository>.value(value: consent),
          ChangeNotifierProvider<SyncController>.value(value: sync),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AccountScreen(),
        ),
      ),
    );
    await tester.pump();
    // Walk the whole list; an overflow anywhere fails the test.
    await tester.scrollUntilVisible(find.textContaining('Version'), 300);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    sync.dispose();
    account.dispose();
  });

  testWidgets('the connection log is one plainly named row', (tester) async {
    final kit = await start(tester);
    await tester.pumpWidget(kit.app(const AccountScreen()));
    await tester.pump();
    expect(find.text('Connection log'), findsOneWidget);
    expect(
      find.text('For support, if your scanner won’t connect'),
      findsOneWidget,
    );
    expect(find.text('Developer diagnostics'), findsNothing);
    await kit.finish(tester);
  });

  group('the settings button', () {
    testWidgets('the whole 44 pt square opens Settings', (tester) async {
      final kit = await start(tester);
      await tester.pumpWidget(
        kit.app(Scaffold(appBar: AppBar(actions: const [AccountButton()]))),
      );
      await tester.pump();

      final box = tester.getRect(
        find
            .descendant(
              of: find.byType(AccountButton),
              matching: find.byType(SizedBox),
            )
            .first,
      );
      expect(box.size, const Size(44, 44));

      // The corner of the square is outside the icon drawn inside it.
      await tester.tapAt(box.topLeft + const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(AccountScreen), findsOneWidget);
      await kit.finish(tester);
    });

    testWidgets('keeps its label for a screen reader', (tester) async {
      final kit = await start(tester);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        kit.app(Scaffold(appBar: AppBar(actions: const [AccountButton()]))),
      );
      await tester.pump();
      expect(find.bySemanticsLabel('Settings'), findsOneWidget);
      await kit.signIn(tester);
      expect(find.bySemanticsLabel('Settings, signed in'), findsOneWidget);
      handle.dispose();
      await kit.finish(tester);
    });
  });

  group('signing out', () {
    testWidgets('with nothing waiting it just signs out', (tester) async {
      final kit = await start(tester);
      await kit.signIn(tester);
      await tester.pumpWidget(kit.app(const AccountScreen()));
      await tester.pump();

      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Your choices have not been sent'), findsNothing);
      expect(kit.account.signedIn, isFalse);
      await kit.finish(tester);
    });

    testWidgets('says so first when a choice has not been sent', (
      tester,
    ) async {
      final kit = await start(tester);
      await kit.signIn(tester);
      await kit.customer.updateDetails(firstName: 'Tom');
      await kit.customer.setConsent(CommunicationKind.marketingEmail, true);
      kit.cloud.failing = true; // offline
      await kit.customer.setConsent(CommunicationKind.marketingEmail, false);
      await tester.pumpWidget(kit.app(const AccountScreen()));
      await tester.pump();

      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Your choices have not been sent'), findsOneWidget);
      expect(
        find.textContaining('sent the next time you sign in'),
        findsOneWidget,
      );
      expect(find.textContaining('unsubscribe link'), findsOneWidget);

      // Equal, honest choices; staying keeps the person signed in.
      await tester.tap(find.text('Stay signed in'));
      await tester.pumpAndSettle();
      expect(kit.account.signedIn, isTrue);

      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out anyway'));
      await tester.pumpAndSettle();
      expect(kit.account.signedIn, isFalse);
      expect(
        kit.customer.unsentConsentEvents('user-1'),
        hasLength(greaterThan(0)),
        reason: 'kept for this account\'s next sign-in',
      );
      await kit.finish(tester);
    });
  });

  group('deleting the account', () {
    Future<void> openAndDelete(WidgetTester tester) async {
      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      expect(find.text('Delete your account?'), findsOneWidget);
      expect(find.textContaining('turns off any marketing'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Delete account'));
      await tester.pumpAndSettle();
    }

    testWidgets('when the server cannot stop marketing nothing is deleted', (
      tester,
    ) async {
      final kit = await start(tester);
      await kit.signIn(tester);
      await kit.customer.updateDetails(firstName: 'Tom');
      await kit.consent.set(ConsentKind.cloudBackup, true);
      kit.auth.failDelete = const AccountException(
        'We could not turn off your marketing messages just now, so your '
        'account has not been deleted and your data is still here. Please try '
        'again in a moment.',
      );
      await tester.pumpWidget(kit.app(const AccountScreen()));
      await tester.pump();
      await openAndDelete(tester);

      expect(find.textContaining('has not been deleted'), findsOneWidget);
      expect(find.text('Account deleted.'), findsNothing);
      expect(kit.account.signedIn, isTrue);
      expect(kit.customer.profile.firstName, 'Tom');
      expect(kit.consent.allows(ConsentKind.cloudBackup), isTrue);
      final note = tester.widget<InfoNote>(
        find.widgetWithText(InfoNote, kit.account.error!),
      );
      expect(note.live, isTrue, reason: 'announced to a screen reader');

      kit.auth.failDelete = null;
      await openAndDelete(tester);
      expect(find.text('Account deleted.'), findsOneWidget);
      expect(kit.account.signedIn, isFalse);
      expect(kit.customer.profile.isBlank, isTrue);
      expect(kit.consent.allows(ConsentKind.cloudBackup), isFalse);
      await kit.finish(tester);
    });

    testWidgets('the backup is not wiped before the server agrees', (
      tester,
    ) async {
      final kit = await start(tester);
      await kit.signIn(tester);
      await kit.consent.set(ConsentKind.cloudBackup, true);
      kit.cloud.vehicles['v1'] = {'id': 'v1'};
      kit.auth.failDelete = const AccountException('Try again.');
      await tester.pumpWidget(kit.app(const AccountScreen()));
      await tester.pump();
      await openAndDelete(tester);
      expect(kit.cloud.vehicles, isNotEmpty);
      await kit.finish(tester);
    });
  });

  group('backup on a shared phone', () {
    testWidgets('the next account starts with backup off', (tester) async {
      final kit = await start(tester);
      await kit.signIn(tester, 'a@example.com');
      await kit.consent.set(ConsentKind.cloudBackup, true);
      await tester.pumpWidget(kit.app(const AccountScreen()));
      await tester.pump();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

      await kit.account.signOut();
      kit.auth.signedInAs('user-2', 'b@example.com');
      await tester.pump();
      await tester.pump();
      expect(find.text('b@example.com'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(kit.sync.enabled, isFalse);
      await kit.finish(tester);
    });
  });

  group('the sign-in and create-account form', () {
    Future<_Kit> open(WidgetTester tester, {bool signUp = true}) async {
      final kit = await start(tester);
      await tester.pumpWidget(kit.app(AuthScreen(startOnSignUp: signUp)));
      await tester.pump();
      return kit;
    }

    testWidgets('checks as you type and stops complaining once it is fixed', (
      tester,
    ) async {
      final kit = await open(tester);
      expect(find.text('Enter a valid email address'), findsNothing);

      await tester.enterText(find.byType(TextFormField).at(0), 'tom@');
      await tester.pump();
      expect(find.text('Enter a valid email address'), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'tom@example.com',
      );
      await tester.pump();
      expect(find.text('Enter a valid email address'), findsNothing);

      await tester.enterText(find.byType(TextFormField).at(1), 'short');
      await tester.pump();
      expect(find.text('Use at least 8 characters'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(1), 'longenough1');
      await tester.pump();
      expect(find.text('Use at least 8 characters'), findsNothing);
      await kit.finish(tester);
    });

    testWidgets('a server error is announced and goes away when you edit', (
      tester,
    ) async {
      final kit = await open(tester, signUp: false);
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'tom@example.com',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        'wrong-password',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pump();
      await tester.pump();

      final note = find.widgetWithText(InfoNote, 'Wrong email or password.');
      expect(note, findsOneWidget);
      expect(tester.widget<InfoNote>(note).live, isTrue);

      await tester.enterText(
        find.byType(TextFormField).at(1),
        'wrong-password2',
      );
      await tester.pump();
      expect(find.text('Wrong email or password.'), findsNothing);
      await kit.finish(tester);
    });

    testWidgets('create account links the terms and privacy policy and '
        'pre-ticks nothing', (tester) async {
      final kit = await open(tester);
      final opened = <Uri>[];
      final before = LegalLinks.opener;
      LegalLinks.opener = (uri) async {
        opened.add(uri);
        return true;
      };
      addTearDown(() => LegalLinks.opener = before);

      expect(
        find.text(
          'By creating an account you agree to the Terms and Privacy policy.',
        ),
        findsOneWidget,
      );
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byType(Switch), findsNothing);

      await tester.ensureVisible(find.text('Privacy policy'));
      await tester.tap(find.text('Privacy policy'));
      await tester.ensureVisible(find.text('Terms'));
      await tester.tap(find.text('Terms'));
      await tester.pump();
      expect(opened, [LegalLinks.privacy, LegalLinks.terms]);
      for (final label in ['Terms', 'Privacy policy']) {
        expect(
          tester.getSize(find.widgetWithText(TextButton, label)).height,
          greaterThanOrEqualTo(44),
        );
      }
      await kit.finish(tester);
    });

    testWidgets('signing in does not claim the user agrees to anything', (
      tester,
    ) async {
      final kit = await open(tester, signUp: false);
      expect(find.textContaining('you agree'), findsNothing);
      expect(find.text('Privacy policy'), findsNothing);
      await kit.finish(tester);
    });
  });
}

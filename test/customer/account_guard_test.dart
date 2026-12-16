import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/account/account_user.dart';
import 'package:my_garage_hero_iq/account/auth_service.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/customer/account_guard.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/customer/customer_repository.dart';
import 'package:my_garage_hero_iq/customer/customer_sync.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../cloud/fakes.dart';
import 'support.dart';

/// Records what the cloud held at the moment the account was left.
class SpyAuth implements AuthService {
  SpyAuth(this.inner, this.cloud);
  final FakeAuth inner;
  final FakeCloud cloud;
  List<Map<String, Object?>>? logAtDelete;
  List<Map<String, Object?>>? logAtSignOut;

  @override
  bool get isAvailable => inner.isAvailable;
  @override
  AccountUser? get currentUser => inner.currentUser;
  @override
  Stream<AccountUser?> get changes => inner.changes;
  @override
  Future<SignUpResult> signUp(String e, String p) => inner.signUp(e, p);
  @override
  Future<void> signIn(String e, String p) => inner.signIn(e, p);
  @override
  Future<void> sendPasswordReset(String e) => inner.sendPasswordReset(e);
  @override
  Future<void> signOut() {
    logAtSignOut = List.of(cloud.consentLog);
    return inner.signOut();
  }

  @override
  Future<void> deleteAccount({String? marketingPhone}) {
    logAtDelete = List.of(cloud.consentLog);
    return inner.deleteAccount(marketingPhone: marketingPhone);
  }
}

void main() {
  late MemoryDocumentStore store;
  late TestClock clock;
  late FakeCloud cloud;
  late FakeAuth fake;
  late SpyAuth spy;
  late CustomerAccountGuard guard;
  late AccountController account;
  late ConsentRepository consent;
  late CustomerRepository customer;
  late CustomerSync sync;

  setUp(() async {
    store = MemoryDocumentStore();
    clock = TestClock();
    cloud = FakeCloud();
    fake = FakeAuth();
    spy = SpyAuth(fake, cloud);
    guard = CustomerAccountGuard(spy);
    account = AccountController(guard);
    consent = ConsentRepository(store);
    await consent.load();
    customer = CustomerRepository(store, clock: clock.call);
    await customer.load();
    sync = CustomerSync(
      account: account,
      consent: consent,
      customer: customer,
      gateway: cloud,
      store: store,
      debounce: const Duration(hours: 1),
      settle: const Duration(hours: 1),
      backoff: const [Duration(hours: 1)],
    );
    await sync.load();
    guard.bind(customer: customer, sync: sync);
    consent.onRevokeAll(customer.withdrawAllMarketing);
    await account.signIn('tom@example.com', 'correct-horse');
    await Future<void>.delayed(Duration.zero);
    await customer.updateDetails(firstName: 'Tom');
    await customer.setConsent(CommunicationKind.marketingEmail, true);
    await sync.syncNow();
  });
  tearDown(() => sync.dispose());

  test(
    'deleting the account withdraws marketing first and tells the server',
    () async {
      clock.advance(const Duration(days: 1));
      expect(await account.deleteAccount(), isTrue);

      expect(fake.deleted, isTrue);
      expect(
        spy.logAtDelete!.map((r) => r['granted']),
        [true, false],
        reason:
            'the withdrawal was already on the server when the account went',
      );
      expect(
        cloud.functionCalls.where((c) => c.name == 'sync-customer'),
        hasLength(2),
        reason: 'Klaviyo was told about the withdrawal before deletion',
      );
      expect(
        customer.consentGranted(CommunicationKind.marketingEmail),
        isFalse,
      );
      expect(customer.unsentConsentEvents('user-1'), isEmpty);
      expect(
        customer.profile.isBlank,
        isTrue,
        reason:
            'the profile of a deleted account does not stay for the next '
            'one',
      );
      expect(customer.hasAccount, isFalse);
    },
  );

  test('the server is the authority: if our own delivery fails it still has to '
      'stop marketing, and deletion only counts when it did', () async {
    cloud.failing = true;
    expect(await account.deleteAccount(), isTrue);
    expect(fake.deleted, isTrue);
    expect(customer.profile.isBlank, isTrue);
  });

  test('the server refusing leaves everything as it was', () async {
    await customer.updateDetails(phone: '0412 345 678');
    fake.failDelete = const AccountException(
      'We could not turn off your marketing messages just now, so your '
      'account has not been deleted.',
    );
    expect(await account.deleteAccount(), isFalse);

    expect(fake.deleted, isFalse);
    expect(account.signedIn, isTrue, reason: 'still signed in');
    expect(account.error, contains('has not been deleted'));
    expect(customer.hasAccount, isTrue);
    expect(customer.profile.firstName, 'Tom', reason: 'local data is kept');
    expect(customer.profile.phone, '+61412345678');
    expect(customer.products, isEmpty);
    // Asking to delete turned the marketing choices off; that withdrawal had
    // already reached the server, so nothing is left waiting.
    expect(customer.consentGranted(CommunicationKind.marketingEmail), isFalse);
    expect(customer.unsentConsentEvents('user-1'), isEmpty);

    fake.failDelete = null;
    expect(await account.deleteAccount(), isTrue, reason: 'a retry works');
  });

  test(
    'the mobile number goes to the server only if texts were agreed to',
    () async {
      await customer.updateDetails(phone: '0412 345 678');
      expect(await account.deleteAccount(), isTrue);
      expect(fake.deletePhone, isNull, reason: 'never agreed to texts');
    },
  );

  test(
    'with text consent the number is handed over for the withdrawal',
    () async {
      await customer.updateDetails(phone: '0412 345 678');
      await customer.setConsent(CommunicationKind.marketingSms, true);
      await sync.syncNow();
      expect(await account.deleteAccount(), isTrue);
      expect(fake.deletePhone, '+61412345678');
    },
  );

  test(
    'a withdrawal that could not be sent is kept for that account',
    () async {
      clock.advance(const Duration(days: 1));
      cloud.failing = true;
      await customer.setConsent(CommunicationKind.marketingEmail, false);
      expect(
        await sync.flushBeforeLeaving(timeout: const Duration(seconds: 1)),
        isFalse,
      );
      expect(sync.hasPendingWork, isTrue);

      // Signing out is allowed (the screen warns first) ...
      expect(await account.signOut(), isTrue);
      cloud.failing = false;
      // ... somebody else uses the phone ...
      fake.signedInAs('user-2', 'sam@example.com');
      await Future<void>.delayed(Duration.zero);
      expect(customer.unsentConsentEvents('user-2'), isEmpty);
      expect(cloud.consentLog.where((r) => r['granted'] == false), isEmpty);

      // ... and when the first account returns, the withdrawal is delivered.
      fake.signedInAs('user-1', 'tom@example.com');
      await Future<void>.delayed(Duration.zero);
      await sync.syncNow();
      expect(cloud.consentLog.last['granted'], isFalse);
      expect(customer.unsentConsentEvents('user-1'), isEmpty);
      expect(
        customer.consentGranted(CommunicationKind.marketingEmail),
        isFalse,
      );
    },
  );

  test('signing out first delivers a waiting withdrawal', () async {
    clock.advance(const Duration(days: 1));
    await customer.setConsent(CommunicationKind.marketingEmail, false);
    expect(await account.signOut(), isTrue);
    expect(spy.logAtSignOut!.map((r) => r['granted']), [true, false]);
    expect(
      customer.profile.firstName,
      'Tom',
      reason: 'sign-out keeps the profile',
    );
    expect(customer.hasAccount, isFalse);
  });

  test('signing out with nothing waiting does not make any request', () async {
    final calls = cloud.functionCalls.length;
    await account.signOut();
    expect(cloud.functionCalls.length, calls);
  });

  test('"Stop all sharing" withdraws every marketing consent', () async {
    await customer.updateDetails(phone: '0412 345 678');
    await customer.setConsent(CommunicationKind.marketingSms, true);
    clock.advance(const Duration(days: 1));
    await consent.revokeAll();
    for (final k in CommunicationKind.values) {
      expect(customer.consentGranted(k), isFalse);
    }
    await sync.syncNow();
    expect(cloud.consentLog.where((r) => r['granted'] == false), hasLength(2));
  });

  test('the guard passes everything else straight through', () async {
    expect(guard.isAvailable, isTrue);
    expect(guard.currentUser!.email, 'tom@example.com');
    await guard.sendPasswordReset('tom@example.com');
  });
}

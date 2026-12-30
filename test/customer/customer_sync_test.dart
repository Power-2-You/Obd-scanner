import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/account/account_controller.dart';
import 'package:my_garage_hero_iq/cloud/cloud_gateway.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/customer/customer_repository.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/customer/customer_sync.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../cloud/fakes.dart';
import 'support.dart';

/// A backend where the profile tables (or the consent read) are broken.
class BrokenCloud extends FakeCloud {
  bool profileBroken = false;
  bool consentReadBroken = false;

  @override
  Future<Map<String, Object?>?> fetchCustomer() async {
    if (profileBroken) throw Exception('table missing');
    return super.fetchCustomer();
  }

  @override
  Future<List<Map<String, Object?>>> fetchConsentLog() async {
    if (consentReadBroken) throw Exception('read failed');
    return super.fetchConsentLog();
  }
}

void main() {
  late Harness h;
  late FakeCloud cloud;
  final opened = <Harness>[];

  Future<Harness> phone({
    FakeCloud? sharedCloud,
    FakeAuth? sharedAuth,
    MemoryDocumentStore? store,
    TestClock? clock,
  }) async {
    final p = await Harness.create(
      cloud: sharedCloud ?? cloud,
      auth: sharedAuth,
      store: store,
      clock: clock,
    );
    opened.add(p);
    return p;
  }

  setUp(() async {
    cloud = FakeCloud();
    opened.clear();
    h = await phone();
  });
  tearDown(() {
    for (final p in opened) {
      p.dispose();
    }
  });

  List<Map<String, Object?>> klaviyoCalls() => [
    for (final c in cloud.functionCalls)
      if (c.name == 'sync-customer') c.body,
  ];

  group('guests', () {
    test(
      'nothing is sent for a guest, whatever is saved or switched on',
      () async {
        await h.backupOn();
        await h.customer.updateDetails(firstName: 'Tom', postcode: '4000');
        await h.customer.saveAnswer('main_use', ['commute']);
        await h.customer.registerProduct(productName: 'Scanner');
        await h.customer.withdrawAllMarketing();
        await h.sync.syncNow();
        h.sync.requestKlaviyoSync();
        await h.sync.syncNow();

        expect(h.sync.active, isFalse);
        expect(h.sync.state, CustomerSyncState.off);
        expect(cloud.customer, isNull);
        expect(cloud.ownedProducts, isEmpty);
        expect(cloud.consentLog, isEmpty);
        expect(cloud.functionCalls, isEmpty);
      },
    );

    test(
      'a build with no backend is never active, even when signed in',
      () async {
        final store = MemoryDocumentStore();
        final auth = FakeAuth()..signedInAs('user-1', 'tom@example.com');
        final consent = ConsentRepository(store);
        final customer = CustomerRepository(store);
        await customer.load();
        final sync = CustomerSync(
          account: AccountController(auth),
          consent: consent,
          customer: customer,
          gateway: const OfflineCloudGateway(),
          store: store,
        );
        await sync.syncNow();
        expect(sync.active, isFalse);
        expect(sync.state, CustomerSyncState.off);
        sync.dispose();
      },
    );
  });

  group('signed in, account backup off', () {
    setUp(() async {
      await h.signIn();
      await h.customer.updateDetails(firstName: 'Tom', postcode: '4000');
      await h.customer.saveAnswer('main_use', ['commute']);
      await h.customer.registerProduct(productName: 'Scanner');
    });

    test('the profile and products stay on the phone', () async {
      await h.sync.syncNow();
      expect(cloud.customer, isNull);
      expect(cloud.ownedProducts, isEmpty);
      expect(cloud.functionCalls, isEmpty, reason: 'no consent, nothing to do');
    });

    test('a yes sends only the consent record and a minimal request', () async {
      await h.customer.setConsent(CommunicationKind.marketingEmail, true);
      await h.sync.syncNow();

      expect(cloud.customer, isNull);
      expect(cloud.ownedProducts, isEmpty);
      final row = cloud.consentLog.single;
      expect(row['kind'], 'marketing_email');
      expect(row['granted'], isTrue);
      expect(row['text_version'], CommunicationConsentCopy.version);
      expect(row['channel'], 'app');
      expect(row['at'], isA<String>());

      final body = klaviyoCalls().single;
      expect(body['mode'], 'minimal');
      expect(body['first_name'], 'Tom');
      expect(body.keys, isNot(contains('phone')));
      expect(
        body.keys.toSet().difference({'mode', 'first_name', 'phone'}),
        isEmpty,
      );
      expect(h.customer.unsentConsentEvents('user-1'), isEmpty);
      expect(h.sync.hasPendingWork, isFalse);
    });

    test(
      'a withdrawal always reaches the server, even with backup off',
      () async {
        await h.customer.setConsent(CommunicationKind.marketingEmail, true);
        await h.sync.syncNow();
        h.clock.advance(const Duration(days: 2));
        await h.customer.setConsent(CommunicationKind.marketingEmail, false);
        await h.sync.syncNow();

        expect(h.consent.allows(ConsentKind.cloudBackup), isFalse);
        expect(cloud.consentLog.map((r) => r['granted']), [true, false]);
        expect(klaviyoCalls(), hasLength(2));
        expect(cloud.customer, isNull);
      },
    );

    test('a withdrawal made offline is kept and delivered later', () async {
      await h.customer.setConsent(CommunicationKind.marketingEmail, true);
      await h.sync.syncNow();
      cloud.failing = true;
      h.clock.advance(const Duration(minutes: 5));
      await h.customer.setConsent(CommunicationKind.marketingEmail, false);
      await h.sync.syncNow();
      expect(h.sync.state, CustomerSyncState.error);
      expect(h.customer.unsentConsentEvents('user-1'), hasLength(1));
      expect(h.sync.hasPendingWork, isTrue);

      cloud.failing = false;
      await h.sync.syncNow();
      expect(cloud.consentLog.last['granted'], isFalse);
      expect(h.sync.hasPendingWork, isFalse);
      expect(h.sync.state, CustomerSyncState.idle);
    });

    test(
      'text consent sends the number only once text messages are involved',
      () async {
        await h.customer.updateDetails(phone: '0412 345 678');
        await h.customer.setConsent(CommunicationKind.marketingEmail, true);
        await h.sync.syncNow();
        expect(klaviyoCalls().last.keys, isNot(contains('phone')));

        await h.customer.setConsent(CommunicationKind.marketingSms, true);
        await h.sync.syncNow();
        expect(klaviyoCalls().last['phone'], '+61412345678');

        // After a withdrawal the number is still sent, so the server can find
        // the subscription to remove.
        await h.customer.setConsent(CommunicationKind.marketingSms, false);
        await h.sync.syncNow();
        expect(klaviyoCalls().last['phone'], '+61412345678');
        expect(cloud.customer, isNull, reason: 'the number is not stored');
      },
    );

    test('the first name is only sent while something is agreed to', () async {
      await h.customer.setConsent(CommunicationKind.marketingEmail, true);
      await h.sync.syncNow();
      expect(klaviyoCalls().last['first_name'], 'Tom');
      await h.customer.setConsent(CommunicationKind.marketingEmail, false);
      await h.sync.syncNow();
      expect(klaviyoCalls().last.keys, isNot(contains('first_name')));
    });

    test('repeating a sync does not repeat the records', () async {
      await h.customer.setConsent(CommunicationKind.marketingEmail, true);
      await h.sync.syncNow();
      await h.sync.syncNow();
      await h.sync.syncNow();
      expect(cloud.consentLog, hasLength(1));
      expect(klaviyoCalls(), hasLength(1));
    });

    test(
      'turning backup off later asks Klaviyo to stop using profile data',
      () async {
        await h.backupOn();
        await h.customer.setConsent(CommunicationKind.personalisedOffers, true);
        await h.sync.syncNow();
        expect(klaviyoCalls().last['mode'], 'full');
        await h.consent.set(ConsentKind.cloudBackup, false);
        await h.sync.syncNow();
        expect(klaviyoCalls().last['mode'], 'minimal');
      },
    );
  });

  group('signed in, account backup on', () {
    setUp(() async {
      await h.signIn();
      await h.backupOn();
    });

    test('uploads the profile, answers and products', () async {
      await h.customer.updateDetails(
        firstName: 'Tom',
        lastName: 'Hale',
        phone: '0412 345 678',
        state: AuState.qld,
        postcode: '4000',
      );
      await h.customer.saveAnswer('road_worries', ['flat_tyre', 'breakdown']);
      final p = await h.customer.registerProduct(
        productName: "Boost N' Inflate Pro",
        productHandle: 'boost-n-inflate-pro',
        serialNumber: 'SN1',
        purchaseDate: DateTime(2026, 9, 14),
        purchasedFrom: PurchaseSource.myGarageHero,
        orderNumber: '#1042',
      );
      await h.sync.syncNow();

      final row = cloud.customer!;
      expect(row['first_name'], 'Tom');
      expect(row['last_name'], 'Hale');
      expect(
        row['phone'],
        isNull,
        reason: 'the number is for text messages only, not for backup',
      );
      expect(row['email'], 'tom@example.com');
      expect(row['state'], 'QLD');
      expect(row['postcode'], '4000');
      expect(
        (row['answers']! as Map)['road_worries'],
        containsPair('values', ['flat_tyre', 'breakdown']),
      );
      final product = cloud.ownedProducts[p!.id]!;
      expect(product['product_handle'], 'boost-n-inflate-pro');
      expect(product['serial_number'], 'SN1');
      expect(product['purchase_date'], '2026-09-14');
      expect(product['purchased_from'], 'mygaragehero.com');
      expect(product['order_number'], '#1042');
      expect(h.sync.state, CustomerSyncState.idle);
      expect(h.sync.lastSyncedAt, isNotNull);
    });

    test(
      'the number is uploaded only while text messages are agreed to',
      () async {
        await h.customer.updateDetails(firstName: 'Tom', phone: '0412 345 678');
        await h.sync.syncNow();
        expect(cloud.customer!['phone'], isNull);

        h.clock.advance(const Duration(minutes: 1));
        await h.customer.setConsent(CommunicationKind.marketingSms, true);
        await h.customer.updateDetails(firstName: 'Tom R');
        await h.sync.syncNow();
        expect(cloud.customer!['phone'], '+61412345678');

        // Turned off: the account's copy of the number goes, and the request
        // to stop texts still carries it so the withdrawal reaches the list.
        h.clock.advance(const Duration(minutes: 1));
        await h.customer.setConsent(CommunicationKind.marketingSms, false);
        await h.sync.syncNow();
        expect(cloud.customer!['phone'], isNull);
        expect(klaviyoCalls().last['phone'], '+61412345678');
        expect(
          h.customer.profile.phone,
          '+61412345678',
          reason: 'still on the phone',
        );
      },
    );

    test('a number an older version left on the account is cleared', () async {
      await h.customer.updateDetails(firstName: 'Tom', phone: '0412 345 678');
      await h.sync.syncNow();
      cloud.customer = {...cloud.customer!, 'phone': '+61412345678'};
      await h.sync.syncNow();
      expect(cloud.customer!['phone'], isNull);
      expect(h.customer.profile.phone, '+61412345678');
    });

    test(
      'a newer copy from the account does not wipe the local number',
      () async {
        await h.customer.updateDetails(firstName: 'Tom', phone: '0412 345 678');
        await h.sync.syncNow();
        final second = await phone(sharedAuth: h.auth);
        await Future<void>.delayed(Duration.zero);
        await second.backupOn();
        second.clock.advance(const Duration(days: 1));
        await second.sync.syncNow();
        await second.customer.updateDetails(firstName: 'Thomas');
        await second.sync.syncNow();

        h.clock.advance(const Duration(days: 2));
        await h.sync.syncNow();
        expect(h.customer.profile.firstName, 'Thomas');
        expect(h.customer.profile.phone, '+61412345678');
      },
    );

    test(
      'an answer taken back stays gone, here and on another phone',
      () async {
        await h.customer.updateDetails(firstName: 'Tom');
        await h.customer.saveAnswer('main_use', ['commute']);
        await h.customer.saveAnswer('car_care', ['diy']);
        await h.sync.syncNow();

        final second = await phone(sharedAuth: h.auth);
        await Future<void>.delayed(Duration.zero);
        await second.backupOn();
        await second.sync.syncNow();
        expect(second.customer.answerFor('main_use'), isNotNull);

        h.clock.advance(const Duration(days: 1));
        expect(await h.customer.clearAnswer('main_use'), isTrue);
        await h.sync.syncNow();
        expect((cloud.customer!['answers']! as Map).keys, [
          'car_care',
        ], reason: 'the account no longer holds it');
        expect(
          h.customer.answerFor('main_use'),
          isNull,
          reason: 'not pulled back',
        );
        await h.sync.syncNow();
        expect(h.customer.answerFor('main_use'), isNull);

        await second.sync.syncNow();
        expect(second.customer.answerFor('main_use'), isNull);
        expect(second.customer.answerFor('car_care'), isNotNull);
        expect((cloud.customer!['answers']! as Map).keys, [
          'car_care',
        ], reason: 'the other phone did not put it back');
      },
    );

    test(
      'an answer given again elsewhere after being taken back is kept',
      () async {
        await h.customer.saveAnswer('main_use', ['commute']);
        await h.sync.syncNow();
        final second = await phone(sharedAuth: h.auth);
        await Future<void>.delayed(Duration.zero);
        await second.backupOn();
        await second.sync.syncNow();

        h.clock.advance(const Duration(days: 1));
        await h.customer.clearAnswer('main_use');
        await h.sync.syncNow();

        second.clock.advance(const Duration(days: 2));
        await second.customer.saveAnswer('main_use', ['work']);
        await second.sync.syncNow();
        expect(second.customer.answerFor('main_use')!.values, ['work']);

        h.clock.advance(const Duration(days: 3));
        await h.sync.syncNow();
        expect(h.customer.answerFor('main_use')!.values, ['work']);
      },
    );

    test('a blank profile creates no row', () async {
      await h.sync.syncNow();
      expect(cloud.customer, isNull);
      expect(cloud.ownedProducts, isEmpty);
    });

    test('a new phone restores the profile, products and consents', () async {
      await h.customer.updateDetails(
        firstName: 'Tom',
        postcode: '4000',
        state: AuState.vic,
      );
      await h.customer.saveAnswer('car_care', ['diy']);
      final p = await h.customer.registerProduct(productName: 'Scanner');
      await h.customer.setConsent(CommunicationKind.marketingEmail, true);
      await h.sync.syncNow();

      final second = await phone(sharedAuth: h.auth);
      expect(second.account.signedIn, isTrue);
      await Future<void>.delayed(Duration.zero);
      await second.backupOn();
      await second.sync.syncNow();

      expect(second.customer.profile.firstName, 'Tom');
      expect(second.customer.profile.state, AuState.vic);
      expect(second.customer.answerFor('car_care')!.values, ['diy']);
      expect(second.customer.products.single.id, p!.id);
      expect(
        second.customer.consentGranted(CommunicationKind.marketingEmail),
        isTrue,
      );
    });

    test('a new phone gets the consent state even with backup off', () async {
      await h.customer.setConsent(CommunicationKind.marketingEmail, true);
      await h.sync.syncNow();

      final second = await phone(sharedAuth: h.auth);
      await Future<void>.delayed(Duration.zero);
      await second.sync.syncNow();
      expect(
        second.customer.consentGranted(CommunicationKind.marketingEmail),
        isTrue,
      );
      expect(
        second.customer.profile.firstName,
        isNull,
        reason: 'profile stays put',
      );
      expect(
        klaviyoCalls(),
        hasLength(1),
        reason: 'restoring a record is not a change',
      );
    });

    test('the newer edit wins in either direction', () async {
      await h.customer.updateDetails(firstName: 'Tom');
      await h.sync.syncNow();

      final second = await phone(
        sharedAuth: h.auth,
        clock: TestClock(h.clock.now),
      );
      await Future<void>.delayed(Duration.zero);
      await second.backupOn();
      await second.sync.syncNow();
      expect(second.customer.profile.firstName, 'Tom');

      second.clock.advance(const Duration(hours: 1));
      await second.customer.updateDetails(firstName: 'Thomas');
      await second.sync.syncNow();
      expect(cloud.customer!['first_name'], 'Thomas');

      await h.sync.syncNow();
      expect(h.customer.profile.firstName, 'Thomas');

      // And an older remote copy does not overwrite a newer local edit.
      h.clock.advance(const Duration(days: 1));
      await h.customer.updateDetails(firstName: 'Tommy');
      await h.sync.syncNow();
      expect(cloud.customer!['first_name'], 'Tommy');
    });

    test('products are combined across phones and removals stick', () async {
      final a = await h.customer.registerProduct(
        productName: 'Phone one scanner',
      );
      await h.sync.syncNow();

      final second = await phone(sharedAuth: h.auth);
      await Future<void>.delayed(Duration.zero);
      await second.backupOn();
      await second.customer.registerProduct(productName: 'Phone two charger');
      await second.sync.syncNow();
      expect(second.customer.products, hasLength(2));
      await h.sync.syncNow();
      expect(h.customer.products, hasLength(2));

      await h.customer.removeProduct(a!.id);
      await h.sync.syncNow();
      expect(cloud.ownedProducts.keys, isNot(contains(a.id)));
      await second.sync.syncNow();
      expect(second.customer.products.map((p) => p.productName), [
        'Phone two charger',
      ]);
    });

    test('the newest consent record per kind wins across phones', () async {
      await h.customer.setConsent(CommunicationKind.marketingEmail, true);
      await h.sync.syncNow();

      final second = await phone(
        sharedAuth: h.auth,
        clock: TestClock(h.clock.now.add(const Duration(days: 1))),
      );
      await Future<void>.delayed(Duration.zero);
      await second.sync.syncNow();
      expect(
        second.customer.consentGranted(CommunicationKind.marketingEmail),
        isTrue,
      );
      await second.customer.setConsent(CommunicationKind.marketingEmail, false);
      await second.sync.syncNow();

      await h.sync.syncNow();
      expect(
        h.customer.consentGranted(CommunicationKind.marketingEmail),
        isFalse,
      );
      expect(cloud.consentLog.map((r) => r['granted']), [true, false]);
    });

    test(
      'Klaviyo is told in full mode and the profile is sent first',
      () async {
        await h.customer.updateDetails(firstName: 'Tom');
        await h.customer.setConsent(CommunicationKind.personalisedOffers, true);
        await h.sync.syncNow();
        expect(klaviyoCalls().single['mode'], 'full');
        expect(cloud.customer!['first_name'], 'Tom');
      },
    );

    test(
      'clearing everything wipes the account copy instead of merging it back',
      () async {
        await h.customer.updateDetails(firstName: 'Tom');
        await h.customer.registerProduct(productName: 'Scanner');
        await h.sync.syncNow();
        expect(cloud.customer, isNotNull);

        await h.customer.clearAll();
        await h.sync.syncNow();
        expect(cloud.customer, isNull);
        expect(cloud.ownedProducts, isEmpty);
        expect(h.customer.profile.firstName, isNull);
        expect(h.customer.cloudWipePending, isFalse);
      },
    );
  });

  group('Klaviyo requests', () {
    setUp(() async {
      await h.signIn();
      await h.customer.updateDetails(firstName: 'Tom');
      await h.customer.setConsent(CommunicationKind.marketingEmail, true);
    });

    test('are retried until they work and never lost', () async {
      cloud.onInvoke = (_, _) => const FunctionResult(503);
      await h.sync.syncNow();
      expect(h.sync.state, CustomerSyncState.error);
      expect(h.sync.hasPendingWork, isTrue);
      expect(cloud.consentLog, hasLength(1), reason: 'records went through');

      cloud.onInvoke = (_, _) => const FunctionResult(429);
      await h.sync.syncNow();
      expect(h.sync.hasPendingWork, isTrue);

      cloud.onInvoke = null;
      await h.sync.syncNow();
      expect(h.sync.hasPendingWork, isFalse);
      expect(h.sync.state, CustomerSyncState.idle);
    });

    test('an unreachable function counts as a failure', () async {
      cloud.onInvoke = (_, _) => FunctionResult.unreachable;
      await h.sync.syncNow();
      expect(h.sync.hasPendingWork, isTrue);
    });

    test('survive a restart', () async {
      cloud.onInvoke = (_, _) => const FunctionResult(500);
      await h.sync.syncNow();
      expect(h.sync.hasPendingWork, isTrue);

      cloud.onInvoke = null;
      final again = await phone(store: h.store, sharedAuth: h.auth);
      await Future<void>.delayed(Duration.zero);
      expect(again.sync.hasPendingWork, isTrue);
      await again.sync.syncNow();
      expect(again.sync.hasPendingWork, isFalse);
      expect(klaviyoCalls(), hasLength(2));
    });

    test('a malformed-request answer is not retried forever', () async {
      cloud.onInvoke = (_, _) => const FunctionResult(400);
      await h.sync.syncNow();
      expect(h.sync.hasPendingWork, isFalse);
    });

    test('are folded together when many changes land at once', () async {
      await h.sync.syncNow();
      final before = klaviyoCalls().length;
      await h.customer.setConsent(CommunicationKind.personalisedOffers, true);
      await h.customer.setConsent(CommunicationKind.personalisedOffers, false);
      await h.sync.syncNow();
      expect(klaviyoCalls().length, before + 1);
    });
  });

  group('one problem never holds back a withdrawal', () {
    test(
      'a broken profile table does not stop consent reaching Klaviyo',
      () async {
        final broken = BrokenCloud()..profileBroken = true;
        final p = await Harness.create(cloud: broken);
        opened.add(p);
        await p.signIn();
        await p.backupOn();
        await p.customer.setConsent(CommunicationKind.marketingEmail, true);
        await p.sync.syncNow();
        expect(broken.consentLog, hasLength(1));
        expect(broken.functionCalls, hasLength(1));
        expect(p.sync.state, CustomerSyncState.error, reason: 'still reported');
      },
    );

    test(
      'a failed consent read does not stop a withdrawal being sent',
      () async {
        final broken = BrokenCloud()..consentReadBroken = true;
        final p = await Harness.create(cloud: broken);
        opened.add(p);
        await p.signIn();
        await p.customer.setConsent(CommunicationKind.marketingEmail, true);
        await p.sync.syncNow();
        expect(broken.consentLog, hasLength(1));
        expect(p.customer.unsentConsentEvents('user-1'), isEmpty);
      },
    );

    test('Klaviyo is not told until the records are on the server', () async {
      final p = await Harness.create(cloud: cloud);
      opened.add(p);
      await p.signIn();
      await p.customer.setConsent(CommunicationKind.marketingEmail, true);
      cloud.failing = true;
      await p.sync.syncNow();
      expect(cloud.functionCalls, isEmpty);
      cloud.failing = false;
      await p.sync.syncNow();
      expect(klaviyoCalls(), hasLength(1));
    });
  });

  group('leaving an account', () {
    setUp(() async {
      await h.signIn();
      await h.customer.updateDetails(firstName: 'Tom');
      await h.customer.setConsent(CommunicationKind.marketingEmail, true);
    });

    test('flushBeforeLeaving delivers what is waiting', () async {
      expect(h.sync.hasPendingWork, isTrue);
      expect(await h.sync.flushBeforeLeaving(), isTrue);
      expect(cloud.consentLog, hasLength(1));
      expect(klaviyoCalls(), hasLength(1));
    });

    test('flushBeforeLeaving gives up quickly when offline', () async {
      cloud.failing = true;
      expect(await h.sync.flushBeforeLeaving(), isFalse);
      expect(h.sync.hasPendingWork, isTrue);
    });

    test('flushBeforeLeaving with nothing waiting returns at once', () async {
      await h.sync.syncNow();
      final calls = cloud.functionCalls.length;
      expect(await h.sync.flushBeforeLeaving(), isTrue);
      expect(cloud.functionCalls.length, calls);
    });

    test('consent records are never sent to a different account', () async {
      cloud.failing = true;
      await h.customer.setConsent(CommunicationKind.personalisedOffers, true);
      await h.sync.syncNow();
      expect(h.customer.unsentConsentEvents('user-1'), isNotEmpty);
      cloud.failing = false;

      await h.account.signOut();
      await Future<void>.delayed(Duration.zero);
      expect(h.customer.hasAccount, isFalse);

      // Someone else signs in on the same phone.
      h.auth.signedInAs('user-2', 'sam@example.com');
      await Future<void>.delayed(Duration.zero);
      await h.sync.syncNow();
      expect(cloud.consentLog, isEmpty);
      expect(h.customer.consentHistory, isEmpty);
      expect(h.customer.profile.firstName, isNull);
      expect(h.customer.email, 'sam@example.com');
    });
  });

  group('on its own (timers)', () {
    Future<Harness> fast() async {
      final p = await Harness.create(
        cloud: cloud,
        debounce: const Duration(milliseconds: 20),
      );
      opened.add(p);
      return p;
    }

    Future<void> pause([int ms = 200]) =>
        Future<void>.delayed(Duration(milliseconds: ms));

    /// Waits for [done] rather than guessing how long a busy machine needs.
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await pause(20);
      }
    }

    test('a consent change reaches the server without anyone asking', () async {
      final p = await fast();
      await p.signIn();
      await pause();
      await p.customer.updateDetails(firstName: 'Tom');
      await p.customer.setConsent(CommunicationKind.marketingEmail, true);
      await pause();
      expect(cloud.consentLog, hasLength(1));
      expect(klaviyoCalls(), hasLength(1));
      expect(p.sync.hasPendingWork, isFalse);
    });

    test('profile edits sync by themselves when backup is on', () async {
      final p = await fast();
      await p.signIn();
      await p.backupOn();
      await pause();
      await p.customer.updateDetails(firstName: 'Tom');
      await p.customer.registerProduct(productName: 'Scanner');
      await pause();
      expect(cloud.customer!['first_name'], 'Tom');
      expect(cloud.ownedProducts, hasLength(1));
    });

    test(
      'registering a product asks Klaviyo to update once marketing is on',
      () async {
        final p = await fast();
        await p.signIn();
        await p.backupOn();
        await p.customer.setConsent(CommunicationKind.personalisedOffers, true);
        await pause();
        final before = klaviyoCalls().length;
        await p.customer.registerProduct(productName: 'Scanner');
        await pause();
        expect(klaviyoCalls().length, before + 1);
        expect(klaviyoCalls().last['mode'], 'full');
      },
    );

    test(
      'registering a product tells Klaviyo nothing when nothing is agreed to',
      () async {
        final p = await fast();
        await p.signIn();
        await p.backupOn();
        await pause();
        await p.customer.registerProduct(productName: 'Scanner');
        await pause();
        expect(cloud.ownedProducts, hasLength(1));
        expect(klaviyoCalls(), isEmpty);
      },
    );

    test('a guest edit sets no timer and sends nothing', () async {
      final p = await fast();
      await p.customer.updateDetails(firstName: 'Tom');
      await p.customer.registerProduct(productName: 'Scanner');
      await pause();
      expect(cloud.functionCalls, isEmpty);
      expect(cloud.customer, isNull);
    });

    test('a failed sync retries by itself and then catches up', () async {
      final p = await fast();
      await p.signIn();
      await pause();
      cloud.failing = true;
      await p.customer.updateDetails(firstName: 'Tom');
      await p.customer.setConsent(CommunicationKind.marketingEmail, true);
      await until(() => p.sync.state == CustomerSyncState.error);
      expect(p.sync.state, CustomerSyncState.error);
      cloud.failing = false;
      await until(
        () =>
            cloud.consentLog.isNotEmpty &&
            p.sync.state == CustomerSyncState.idle,
      );
      expect(cloud.consentLog, hasLength(1));
      expect(p.sync.state, CustomerSyncState.idle);
    });
  });

  group('rows', () {
    test('map to the database column names', () {
      final p = OwnedProduct(
        id: 'p-0000001',
        productName: 'Scanner',
        registeredAt: DateTime.utc(2026, 10, 1),
        purchaseDate: DateTime(2026, 9, 14),
        purchasedFrom: PurchaseSource.gift,
      );
      final row = CustomerRows.product(p);
      expect(row.keys.toSet(), {
        'id',
        'product_handle',
        'product_name',
        'serial_number',
        'purchase_date',
        'purchased_from',
        'order_number',
        'registered_at',
        'updated_at',
      });
      expect(CustomerRows.productFrom(row)!.purchasedFrom, PurchaseSource.gift);

      final c = CustomerRows.consent(
        ConsentEvent(
          id: 'x',
          kind: CommunicationKind.marketingSms,
          record: ConsentRecord(
            granted: true,
            at: DateTime.utc(2026, 10, 1),
            textVersion: 2,
            channel: 'shop',
          ),
        ),
      );
      expect(c, {
        'kind': 'marketing_sms',
        'granted': true,
        'text_version': 2,
        'channel': 'shop',
        'at': '2026-10-01T00:00:00.000Z',
      });
      final back = CustomerRows.consentFrom(c)!;
      expect(back.kind, CommunicationKind.marketingSms);
      expect(back.record.granted, isTrue);
      expect(back.sent, isTrue);
    });

    test('unreadable rows are skipped, not fatal', () {
      expect(CustomerRows.productFrom({'id': 1}), isNull);
      expect(CustomerRows.consentFrom({'kind': 'x', 'at': 'y'}), isNull);
      expect(
        CustomerRows.profile({'answers': 'junk', 'updated_at': 5}),
        isNotNull,
      );
    });
  });
}

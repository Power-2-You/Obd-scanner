import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/customer/customer_repository.dart';
import 'package:my_garage_hero_iq/customer/profile_questions.dart';
import 'package:my_garage_hero_iq/customer/profile_step.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import 'support.dart';

void main() {
  late MemoryDocumentStore store;
  late TestClock clock;
  late RecordingSink sink;
  late CustomerRepository repo;

  Future<CustomerRepository> open() async {
    final r = CustomerRepository(
      store,
      telemetry: Telemetry(log: DiagnosticLog(), sink: sink),
      clock: clock.call,
    );
    await r.load();
    return r;
  }

  setUp(() async {
    store = MemoryDocumentStore();
    clock = TestClock();
    sink = RecordingSink();
    repo = await open();
  });

  Future<void> signIn({
    String uid = 'user-1',
    String email = 'tom@example.com',
  }) => repo.linkAccount(userId: uid, email: email);

  group('persistence', () {
    test('everything survives a restart', () async {
      await signIn();
      await repo.updateDetails(
        firstName: 'Tom',
        lastName: 'Hale',
        phone: '0412 345 678',
        state: AuState.qld,
        postcode: '4000',
      );
      await repo.saveAnswer('main_use', ['commute']);
      await repo.registerProduct(productName: 'OBD2 scanner');
      await repo.setConsent(CommunicationKind.marketingEmail, true);
      await repo.snoozeStep(const AddEmail());

      final again = await open();
      expect(again.profile.firstName, 'Tom');
      expect(again.profile.phone, '+61412345678');
      expect(again.profile.state, AuState.qld);
      expect(again.answerFor('main_use')!.values, ['commute']);
      expect(again.products.single.productName, 'OBD2 scanner');
      expect(again.consentGranted(CommunicationKind.marketingEmail), isTrue);
      expect(again.consentHistory, hasLength(1));
      expect(again.promptAllowed(), isFalse);
    });

    test('corrupt or foreign data loads as an empty profile', () async {
      for (final bad in <Object>[
        'a string',
        42,
        <Object?>[1, 2],
        {'profile': 'nope', 'events': 7, 'snoozed': 'x', 'lead': 5},
        {
          'profile': {'answers': 3},
          'events': [null, {}, 'x'],
        },
      ]) {
        await store.write('customer_profile', bad);
        final r = await open();
        expect(r.loaded, isTrue);
        expect(r.profile.isBlank, isTrue, reason: '$bad');
        expect(r.consentHistory, isEmpty);
        expect(r.leadSubscribed, isFalse);
      }
    });

    test(
      'guests can fill in the profile and nothing needs an account',
      () async {
        expect(repo.hasAccount, isFalse);
        final r = await repo.updateDetails(firstName: 'Tom');
        expect(r.saved, isTrue);
        expect(await repo.saveAnswer('car_care', ['diy']), isTrue);
        expect(await repo.registerProduct(productName: 'Scanner'), isNotNull);
        expect(repo.completeness, greaterThan(0));
      },
    );
  });

  group('details', () {
    test('invalid values save nothing and say what is wrong', () async {
      final r = await repo.updateDetails(
        firstName: 'Tom',
        phone: '123',
        postcode: '40',
        email: 'nope',
      );
      expect(r.saved, isFalse);
      expect(r.errors.keys, {
        DetailsField.phone,
        DetailsField.postcode,
        DetailsField.email,
      });
      expect(repo.profile.firstName, isNull, reason: 'all or nothing');
    });

    test('an empty string clears a field, null leaves it alone', () async {
      await repo.updateDetails(
        firstName: 'Tom',
        lastName: 'Hale',
        postcode: '4000',
      );
      await repo.updateDetails(lastName: '', postcode: '');
      expect(repo.profile.firstName, 'Tom');
      expect(repo.profile.lastName, isNull);
      expect(repo.profile.postcode, isNull);
      await repo.updateDetails(state: AuState.wa);
      await repo.updateDetails(clearState: true);
      expect(repo.profile.state, isNull);
    });

    test('saving the same values changes nothing', () async {
      await repo.updateDetails(firstName: 'Tom');
      final before = repo.profile.updatedAt;
      final revision = repo.detailsRevision;
      clock.advance(const Duration(hours: 1));
      await repo.updateDetails(firstName: 'Tom');
      expect(repo.profile.updatedAt, before);
      expect(repo.detailsRevision, revision);
    });

    test(
      'while signed in the email is the account email and cannot be edited',
      () async {
        await signIn(email: 'tom@example.com');
        expect(repo.email, 'tom@example.com');
        expect(repo.profile.email, 'tom@example.com');
        await repo.updateDetails(email: 'someone@else.com');
        expect(repo.email, 'tom@example.com');
      },
    );

    test('the number cannot change while text messages are on', () async {
      await signIn();
      await repo.updateDetails(phone: '0412 345 678');
      await repo.setConsent(CommunicationKind.marketingSms, true);
      final r = await repo.updateDetails(phone: '0499 999 999');
      expect(r.errors[DetailsField.phone], contains('text messages'));
      expect(repo.profile.phone, '+61412345678');
      await repo.setConsent(CommunicationKind.marketingSms, false);
      expect((await repo.updateDetails(phone: '0499 999 999')).saved, isTrue);
    });
  });

  group('answers', () {
    test('records valid answers, rejects unknown ones', () async {
      expect(await repo.saveAnswer('nope', ['x']), isFalse);
      expect(await repo.saveAnswer('main_use', ['not-an-option']), isFalse);
      expect(await repo.saveAnswer('main_use', []), isFalse);
      expect(
        await repo.saveAnswer('road_worries', ['flat_tyre', 'breakdown']),
        isTrue,
      );
      expect(repo.answerFor('road_worries')!.values, [
        'flat_tyre',
        'breakdown',
      ]);
      expect(repo.answeredQuestionIds, {'road_worries'});
    });

    test(
      'a single-choice question keeps one value and can be re-answered',
      () async {
        await repo.saveAnswer('car_care', ['workshop', 'diy']);
        expect(repo.answerFor('car_care')!.values, ['diy']);
        clock.advance(const Duration(days: 1));
        await repo.saveAnswer('car_care', ['mix']);
        expect(repo.answerFor('car_care')!.values, ['mix']);
        expect(repo.answerFor('car_care')!.answeredAt, clock.now);
      },
    );
  });

  group('the nudge', () {
    Future<void> registerOne() => repo.registerProduct(productName: 'Scanner');

    test('asks for a product, one question, the email, the other questions, '
        'then details', () async {
      expect(repo.nextStep(), isA<RegisterProduct>());
      await registerOne();
      clock.advance(PromptCadence.minGap);
      final first = repo.nextStep()! as AnswerQuestion;
      expect(first.question.id, ProfileQuestions.all.first.id);
      await repo.saveAnswer(first.question.id, [
        first.question.options.first.id,
      ]);
      // The email comes second, not after all seven questions.
      clock.advance(PromptCadence.minGap);
      expect(repo.nextStep(), isA<AddEmail>());
      await repo.updateDetails(email: 'tom@example.com');
      for (final q in ProfileQuestions.all.skip(1)) {
        clock.advance(PromptCadence.minGap);
        final step = repo.nextStep()!;
        expect(step, isA<AnswerQuestion>());
        expect((step as AnswerQuestion).question.id, q.id);
        await repo.saveAnswer(q.id, [q.options.first.id]);
      }
      clock.advance(PromptCadence.minGap);
      expect(repo.nextStep(), isA<CompleteDetails>());
      await repo.updateDetails(
        firstName: 'Tom',
        state: AuState.nsw,
        postcode: '2000',
      );
      expect(repo.nextStep(), isNull);
      expect(repo.completeness, 100);
    });

    test('never more than one prompt every three days', () async {
      await registerOne();
      await repo.updateDetails(email: 'tom@example.com');
      expect(repo.nextStep(), isA<AnswerQuestion>());
      await repo.saveAnswer('main_use', ['commute']);
      expect(repo.nextStep(), isNull);
      clock.advance(const Duration(days: 2, hours: 23));
      expect(repo.nextStep(), isNull);
      clock.advance(const Duration(hours: 1));
      expect((repo.nextStep()! as AnswerQuestion).question.id, 'car_care');
    });

    test('the email is asked right after the first question', () async {
      await registerOne();
      await repo.saveAnswer('main_use', ['commute']);
      clock.advance(PromptCadence.minGap);
      expect(repo.nextStep(), isA<AddEmail>());
    });

    test('skipping the first question moves on to the email', () async {
      await registerOne();
      await repo.snoozeQuestion('main_use');
      clock.advance(PromptCadence.minGap);
      expect(repo.nextStep(), isA<AddEmail>());
    });

    test(
      '"Not now" hides that step for a week and the next one waits three days',
      () async {
        await registerOne();
        await repo.updateDetails(email: 'tom@example.com');
        final first = repo.nextStep()! as AnswerQuestion;
        await repo.snoozeQuestion(first.question.id);
        expect(repo.nextStep(), isNull, reason: 'one prompt per three days');
        clock.advance(PromptCadence.minGap);
        expect((repo.nextStep()! as AnswerQuestion).question.id, 'car_care');
        clock.advance(const Duration(days: 4));
        await repo.saveAnswer('car_care', ['diy']);
        clock.advance(PromptCadence.minGap);
        // The snooze has now run out, so the skipped question is back first.
        expect((repo.nextStep()! as AnswerQuestion).question.id, 'main_use');
      },
    );

    test('snoozing the product step moves on to a question', () async {
      expect(repo.nextStep(), isA<RegisterProduct>());
      await repo.snoozeStep(const RegisterProduct());
      clock.advance(PromptCadence.minGap);
      expect(repo.nextStep(), isA<AnswerQuestion>());
      clock.advance(const Duration(days: 5));
      expect(repo.nextStep(), isA<RegisterProduct>());
    });

    test('closing the nudge hides everything for two weeks', () async {
      await repo.dismissNudge();
      clock.advance(const Duration(days: 13));
      expect(repo.nextStep(), isNull);
      expect(repo.promptAllowed(), isFalse);
      clock.advance(const Duration(days: 1));
      expect(repo.nextStep(), isNotNull);
    });

    test('one-time moments are remembered and count towards the gap', () async {
      expect(repo.hasSeenMoment('register_after_connect'), isFalse);
      await repo.markMomentSeen('register_after_connect');
      expect(repo.hasSeenMoment('register_after_connect'), isTrue);
      expect(repo.promptAllowed(), isFalse);
      clock.advance(PromptCadence.minGap);
      expect(repo.promptAllowed(), isTrue);
      expect((await open()).hasSeenMoment('register_after_connect'), isTrue);
    });

    test('a signed-in customer is never asked to add an email', () async {
      await signIn();
      await registerOne();
      for (final q in ProfileQuestions.all) {
        await repo.saveAnswer(q.id, [q.options.first.id]);
      }
      clock.advance(PromptCadence.minGap);
      expect(repo.nextStep(), isA<CompleteDetails>());
    });
  });

  group('products', () {
    test('register, edit and remove', () async {
      final p = await repo.registerProduct(
        productName: "  Boost N' Inflate Pro ",
        productHandle: 'Boost-N-Inflate-Pro',
        serialNumber: 'sn-1',
        purchaseDate: DateTime(2026, 9, 14, 17, 30),
        purchasedFrom: PurchaseSource.marketplace,
        orderNumber: '#1042',
      );
      expect(p!.productName, "Boost N' Inflate Pro");
      expect(p.productHandle, 'boost-n-inflate-pro');
      expect(p.purchaseDate, DateTime(2026, 9, 14));
      expect(p.registeredAt, clock.now);

      clock.advance(const Duration(days: 1));
      expect(
        await repo.updateProduct(p.copyWith(orderNumber: '#2000')),
        isTrue,
      );
      expect(repo.products.single.orderNumber, '#2000');
      expect(repo.products.single.updatedAt, clock.now);
      expect(repo.products.single.registeredAt, p.registeredAt);

      await repo.removeProduct(p.id);
      expect(repo.products, isEmpty);
      expect(repo.deletedProductIds, {p.id});
    });

    test(
      'rejects an empty name, a future purchase date and a bad handle',
      () async {
        expect(await repo.registerProduct(productName: '   '), isNull);
        final p = await repo.registerProduct(
          productName: 'Scanner',
          productHandle: 'Not A Handle!',
          purchaseDate: clock.now.add(const Duration(days: 30)),
        );
        expect(p!.productHandle, isNull);
        expect(p.purchaseDate, isNull);
      },
    );

    test('registering the same serial twice returns the first entry', () async {
      final a = await repo.registerProduct(
        productName: 'Scanner',
        serialNumber: 'ABC1',
      );
      final b = await repo.registerProduct(
        productName: 'Scanner',
        serialNumber: 'abc1',
      );
      expect(b!.id, a!.id);
      expect(repo.products, hasLength(1));
    });

    test('is capped', () async {
      for (var i = 0; i < CustomerRepository.maxProducts; i++) {
        expect(
          await repo.registerProduct(productName: 'Scanner $i'),
          isNotNull,
        );
      }
      expect(await repo.registerProduct(productName: 'one too many'), isNull);
    });
  });

  group('consents', () {
    test('all off by default; saying yes needs an account', () async {
      for (final k in CommunicationKind.values) {
        expect(repo.consentGranted(k), isFalse);
      }
      expect(
        await repo.setConsent(CommunicationKind.marketingEmail, true),
        ConsentOutcome.needsAccount,
      );
      expect(repo.consentHistory, isEmpty);
    });

    test('text messages need a valid number first', () async {
      await signIn();
      expect(
        await repo.setConsent(CommunicationKind.marketingSms, true),
        ConsentOutcome.needsPhone,
      );
      await repo.updateDetails(phone: '0412 345 678');
      expect(
        await repo.setConsent(CommunicationKind.marketingSms, true),
        ConsentOutcome.applied,
      );
    });

    test(
      'a yes records the wording version, the time and the channel',
      () async {
        await signIn();
        expect(
          await repo.setConsent(
            CommunicationKind.marketingEmail,
            true,
            channel: 'shop',
          ),
          ConsentOutcome.applied,
        );
        final e = repo.consentHistory.single;
        expect(e.kind, CommunicationKind.marketingEmail);
        expect(e.record.granted, isTrue);
        expect(e.record.at, clock.now);
        expect(e.record.textVersion, CommunicationConsentCopy.version);
        expect(e.record.channel, 'shop');
        expect(e.uid, 'user-1');
        expect(e.sent, isFalse);
      },
    );

    test('each kind is separate', () async {
      await signIn();
      await repo.setConsent(CommunicationKind.marketingEmail, true);
      expect(repo.consentGranted(CommunicationKind.marketingSms), isFalse);
      expect(
        repo.consentGranted(CommunicationKind.personalisedOffers),
        isFalse,
      );
    });

    test(
      'withdrawing leaves a dated record and is as easy as granting',
      () async {
        await signIn();
        await repo.setConsent(CommunicationKind.personalisedOffers, true);
        clock.advance(const Duration(days: 9));
        expect(
          await repo.setConsent(CommunicationKind.personalisedOffers, false),
          ConsentOutcome.applied,
        );
        expect(
          repo.consentGranted(CommunicationKind.personalisedOffers),
          isFalse,
        );
        final h = repo.consentHistory;
        expect(h.map((e) => e.record.granted), [true, false]);
        expect(h.last.record.at, clock.now);
        expect(repo.consents.personalisedOffers.isRecorded, isTrue);
      },
    );

    test('repeating the same choice writes nothing new', () async {
      await signIn();
      await repo.setConsent(CommunicationKind.marketingEmail, true);
      expect(
        await repo.setConsent(CommunicationKind.marketingEmail, true),
        ConsentOutcome.unchanged,
      );
      expect(
        await repo.setConsent(CommunicationKind.marketingSms, false),
        ConsentOutcome.unchanged,
      );
      expect(repo.consentHistory, hasLength(1));
    });

    test('older wording is flagged and can be re-agreed', () async {
      await signIn();
      await repo.setConsent(
        CommunicationKind.marketingEmail,
        true,
        textVersion: 0,
      );
      expect(repo.consentStale(CommunicationKind.marketingEmail), isTrue);
      expect(
        await repo.setConsent(CommunicationKind.marketingEmail, true),
        ConsentOutcome.applied,
      );
      expect(repo.consentStale(CommunicationKind.marketingEmail), isFalse);
    });

    test('withdrawAllMarketing withdraws only what is on', () async {
      await signIn();
      await repo.updateDetails(phone: '0412 345 678');
      await repo.setConsent(CommunicationKind.marketingEmail, true);
      await repo.setConsent(CommunicationKind.marketingSms, true);
      await repo.withdrawAllMarketing();
      for (final k in CommunicationKind.values) {
        expect(repo.consentGranted(k), isFalse);
      }
      expect(repo.consentHistory.where((e) => !e.record.granted), hasLength(2));
      await repo.withdrawAllMarketing();
      expect(repo.consentHistory, hasLength(4), reason: 'no duplicate records');
    });

    test(
      'withdrawing works signed out and keeps the account it belongs to',
      () async {
        await signIn();
        await repo.setConsent(CommunicationKind.marketingEmail, true);
        await repo.linkAccount(userId: null, email: null);
        await repo.withdrawAllMarketing();
        final last = repo.consentHistory.last;
        expect(last.record.granted, isFalse);
        expect(last.uid, 'user-1');
      },
    );
  });

  group('accounts', () {
    test('signing out keeps the profile', () async {
      await signIn();
      await repo.updateDetails(firstName: 'Tom');
      await repo.registerProduct(productName: 'Scanner');
      await repo.linkAccount(userId: null, email: null);
      expect(repo.hasAccount, isFalse);
      expect(repo.profile.firstName, 'Tom');
      expect(repo.products, hasLength(1));
    });

    test('a guest profile carries over into the first account', () async {
      await repo.updateDetails(firstName: 'Tom');
      await repo.registerProduct(productName: 'Scanner');
      expect(
        await repo.linkAccount(userId: 'user-1', email: 'tom@example.com'),
        isFalse,
      );
      expect(repo.profile.firstName, 'Tom');
      expect(repo.profile.email, 'tom@example.com');
    });

    test(
      'a different account starts blank, so details are never mixed up',
      () async {
        await signIn();
        await repo.updateDetails(firstName: 'Tom', phone: '0412 345 678');
        await repo.setConsent(CommunicationKind.marketingEmail, true);
        await repo.registerProduct(productName: 'Scanner');
        await repo.linkAccount(userId: null, email: null);

        final reset = await repo.linkAccount(
          userId: 'user-2',
          email: 'sam@example.com',
        );
        expect(reset, isTrue);
        expect(repo.profile.firstName, isNull);
        expect(repo.profile.phone, isNull);
        expect(repo.products, isEmpty);
        expect(repo.consentHistory, isEmpty);
        expect(repo.consentGranted(CommunicationKind.marketingEmail), isFalse);
        expect(repo.email, 'sam@example.com');
      },
    );

    test('signing back in as the same account keeps everything', () async {
      await signIn();
      await repo.updateDetails(firstName: 'Tom');
      await repo.linkAccount(userId: null, email: null);
      expect(await signIn().then((_) => repo.profile.firstName), 'Tom');
    });

    test(
      'a guest sign-up that matches the new account email carries its consent',
      () async {
        await repo.recordLeadSubscribed(
          email: 'Tom@Example.com',
          source: 'shop',
          textVersion: 1,
        );
        final at = clock.now;
        clock.advance(const Duration(days: 3));
        await signIn(email: 'tom@example.com');
        expect(repo.consentGranted(CommunicationKind.marketingEmail), isTrue);
        final e = repo.consentHistory.single;
        expect(e.record.channel, 'lead');
        expect(e.record.at, at);
        expect(e.uid, 'user-1');
      },
    );

    test('a guest sign-up for a different email is not carried over', () async {
      await repo.recordLeadSubscribed(
        email: 'other@example.com',
        source: 'shop',
      );
      await signIn(email: 'tom@example.com');
      expect(repo.consentGranted(CommunicationKind.marketingEmail), isFalse);
    });

    test('account deletion stops trying to deliver and clears the account\'s '
        'profile from the phone', () async {
      await signIn();
      await repo.updateDetails(firstName: 'Tom', phone: '0412 345 678');
      await repo.saveAnswer('main_use', ['commute']);
      await repo.registerProduct(productName: 'Scanner');
      await repo.setConsent(CommunicationKind.marketingEmail, true);
      await repo.withdrawAllMarketing();
      expect(repo.unsentConsentEvents('user-1'), hasLength(2));
      await repo.accountDeleted();
      expect(repo.unsentConsentEvents('user-1'), isEmpty);
      expect(repo.profile.isBlank, isTrue);
      expect(repo.consentHistory, isEmpty);
      expect(repo.consentGranted(CommunicationKind.marketingEmail), isFalse);
      expect(repo.hasAccount, isFalse);
      expect(repo.email, isNull);
      final again = await open();
      expect(again.profile.isBlank, isTrue, reason: 'cleared on disk too');
    });

    test(
      'the next account does not inherit a deleted account\'s profile',
      () async {
        await signIn();
        await repo.updateDetails(firstName: 'Tom', postcode: '4000');
        await repo.registerProduct(productName: 'Scanner');
        await repo.accountDeleted();
        await repo.linkAccount(userId: 'user-2', email: 'sam@example.com');
        expect(repo.profile.firstName, isNull);
        expect(repo.profile.postcode, isNull);
        expect(repo.products, isEmpty);
        expect(repo.email, 'sam@example.com');
      },
    );

    test('a guest sign-up waiting to be removed survives deletion', () async {
      await repo.recordLeadSubscribed(email: 'tom@example.com', source: 'shop');
      await signIn();
      await repo.withdrawAllMarketing();
      await repo.accountDeleted();
      expect(repo.leadUnsubscribePending, isTrue);
    });

    test(
      'a waiting withdrawal outlives another account using the phone',
      () async {
        await signIn();
        await repo.setConsent(CommunicationKind.marketingEmail, true);
        await repo.markConsentEventsSent(
          repo.unsentConsentEvents('user-1').map((e) => e.id),
        );
        clock.advance(const Duration(days: 1));
        await repo.setConsent(CommunicationKind.marketingEmail, false);
        expect(repo.unsentConsentEvents('user-1'), hasLength(1));

        // Someone else signs in on this phone before it was delivered.
        await repo.linkAccount(userId: 'user-2', email: 'sam@example.com');
        expect(repo.unsentConsentEvents('user-2'), isEmpty);
        expect(repo.consentGranted(CommunicationKind.marketingEmail), isFalse);
        expect(
          repo.exportJson()['consentHistory'],
          isEmpty,
          reason: 'the other account\'s history is not theirs to see',
        );

        // ... and it is still waiting for the first account.
        await repo.linkAccount(userId: 'user-1', email: 'tom@example.com');
        final waiting = repo.unsentConsentEvents('user-1');
        expect(waiting, hasLength(1));
        expect(waiting.single.record.granted, isFalse);
        expect(repo.consentGranted(CommunicationKind.marketingEmail), isFalse);
      },
    );

    test(
      'the number for the server is given only if texts were agreed to',
      () async {
        await signIn();
        await repo.updateDetails(phone: '0412 345 678');
        expect(
          repo.smsWithdrawalPhone,
          isNull,
          reason: 'never agreed to texts',
        );
        await repo.setConsent(CommunicationKind.marketingSms, true);
        expect(repo.smsWithdrawalPhone, '+61412345678');
        clock.advance(const Duration(days: 1));
        await repo.setConsent(CommunicationKind.marketingSms, false);
        expect(
          repo.smsWithdrawalPhone,
          '+61412345678',
          reason: 'a withdrawal still needs it',
        );
      },
    );
  });

  group('guest email sign-up memory', () {
    test('is remembered with its time and fills in a blank profile', () async {
      expect(repo.leadSubscribed, isFalse);
      await repo.recordLeadSubscribed(
        email: ' tom@example.com ',
        source: 'shop',
        firstName: 'Tom',
        unsubscribeToken: 'tok',
      );
      expect(repo.leadSubscribed, isTrue);
      expect(repo.leadSubscribedAt, clock.now);
      expect(repo.leadEmail, 'tom@example.com');
      expect(repo.profile.email, 'tom@example.com');
      expect(repo.profile.firstName, 'Tom');
      final again = await open();
      expect(again.leadSubscribed, isTrue);
      expect(again.leadUnsubscribeToken, 'tok');
    });

    test('"Stop all sharing" queues the guest unsubscribe', () async {
      await repo.recordLeadSubscribed(email: 'tom@example.com', source: 'shop');
      expect(repo.leadUnsubscribePending, isFalse);
      await repo.withdrawAllMarketing();
      expect(repo.leadUnsubscribePending, isTrue);
      await repo.clearLead();
      expect(repo.leadSubscribed, isFalse);
      expect(repo.leadUnsubscribePending, isFalse);
    });
  });

  group('clear all', () {
    test(
      'forgets the profile, withdraws consents and queues the cloud wipe',
      () async {
        await signIn();
        await repo.updateDetails(firstName: 'Tom', postcode: '4000');
        final p = await repo.registerProduct(productName: 'Scanner');
        await repo.setConsent(CommunicationKind.marketingEmail, true);
        await repo.recordLeadSubscribed(
          email: 'tom@example.com',
          source: 'shop',
        );
        await repo.clearAll();

        expect(repo.profile.firstName, isNull);
        expect(repo.products, isEmpty);
        expect(repo.deletedProductIds, {p!.id});
        expect(repo.cloudWipePending, isTrue);
        expect(repo.consentGranted(CommunicationKind.marketingEmail), isFalse);
        expect(repo.consentHistory.last.record.granted, isFalse);
        expect(
          repo.email,
          'tom@example.com',
          reason: 'still the account email',
        );
        expect(repo.leadUnsubscribePending, isTrue);
      },
    );
  });

  group('export', () {
    test('lists the profile and the consent history in plain form', () async {
      await signIn();
      await repo.updateDetails(firstName: 'Tom');
      await repo.setConsent(CommunicationKind.marketingEmail, true);
      final j = repo.exportJson();
      expect((j['profile']! as Map)['firstName'], 'Tom');
      final history = j['consentHistory']! as List;
      expect(history.single, containsPair('kind', 'marketing_email'));
      expect(history.single.toString(), isNot(contains('user-1')));
    });
  });
}

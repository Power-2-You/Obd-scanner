import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/customer/customer_merge.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/customer/profile_step.dart';

OwnedProduct product(String id, {DateTime? at, DateTime? updated}) =>
    OwnedProduct(
      id: id,
      productName: 'OBD2 scanner',
      registeredAt: at ?? DateTime(2026, 10, 1),
      updatedAt: updated,
    );

ProfileAnswer answer(String q, String v, DateTime at) =>
    ProfileAnswer(questionId: q, values: [v], answeredAt: at);

void main() {
  group('JSON round trip', () {
    test('a full profile survives encode and decode', () {
      final p = CustomerProfile(
        firstName: 'Tom',
        lastName: 'Hale',
        phone: '+61412345678',
        email: 'tom@example.com',
        state: AuState.qld,
        postcode: '4000',
        answers: {
          'main_use': answer('main_use', 'commute', DateTime(2026, 10, 2)),
        },
        products: [
          OwnedProduct(
            id: 'p-0000001',
            productHandle: 'boost-n-inflate-pro',
            productName: "Boost N' Inflate Pro",
            serialNumber: 'SN123',
            purchaseDate: DateTime(2026, 9, 14),
            purchasedFrom: PurchaseSource.myGarageHero,
            orderNumber: '#1042',
            registeredAt: DateTime(2026, 10, 1),
          ),
        ],
        consents: CommunicationConsents(
          marketingEmail: ConsentRecord(
            granted: true,
            at: DateTime(2026, 10, 3),
            textVersion: 1,
            channel: 'app',
          ),
        ),
        updatedAt: DateTime(2026, 10, 4),
      );
      final copy = CustomerProfile.fromJson(jsonDecode(jsonEncode(p.toJson())));
      expect(jsonEncode(copy.toJson()), jsonEncode(p.toJson()));
      expect(copy.state, AuState.qld);
      expect(copy.products.single.purchaseDate, DateTime(2026, 9, 14));
      expect(copy.products.single.purchasedFrom, PurchaseSource.myGarageHero);
      expect(copy.consents.marketingEmail.granted, isTrue);
      expect(copy.answers['main_use']!.values, ['commute']);
    });

    test('empty and missing data give an empty profile, never an error', () {
      for (final bad in [null, 5, 'x', <Object?>[], <String, Object?>{}]) {
        final p = CustomerProfile.fromJson(bad);
        expect(p.isBlank, isTrue, reason: '$bad');
        expect(p.completeness, 0);
      }
    });

    test('corrupt fields are dropped one by one', () {
      final p = CustomerProfile.fromJson({
        'firstName': 42,
        'lastName': '  Hale  ',
        'email': 'not an email',
        'postcode': '40',
        'state': 'ATLANTIS',
        'phone': ['x'],
        'answers': {
          'main_use': 'oops',
          'car_care': {'values': [], 'answeredAt': '2026-01-01T00:00:00Z'},
          'heard_about': {
            'values': ['social'],
            'answeredAt': 'yesterday',
          },
          'vehicle_count': {
            'values': ['one'],
            'answeredAt': '2026-01-01T00:00:00Z',
          },
        },
        'products': [
          null,
          {'id': 'a'},
          {'id': 'p1', 'productName': 'Scanner', 'purchasedFrom': 'moon'},
          {'id': 'p1', 'productName': 'duplicate id'},
        ],
        'consents': 'yes please',
        'updatedAt': 'garbage',
      });
      expect(p.firstName, isNull);
      expect(p.lastName, 'Hale');
      expect(p.email, isNull);
      expect(p.postcode, isNull);
      expect(p.state, isNull);
      expect(p.phone, isNull);
      expect(p.answers.keys, ['vehicle_count']);
      expect(p.products.single.productName, 'Scanner');
      expect(p.products.single.purchasedFrom, PurchaseSource.other);
      expect(p.consents.anyGranted, isFalse);
      expect(p.updatedAt, DateTime.fromMillisecondsSinceEpoch(0));
    });

    test('a product with a bad handle keeps its name but loses the handle', () {
      final p = OwnedProduct.fromJson({
        'id': 'p1',
        'productName': 'Scanner',
        'productHandle': 'Not A Handle!',
      })!;
      expect(p.productHandle, isNull);
      expect(p.productName, 'Scanner');
    });
  });

  group('consents', () {
    test('everything is off by default', () {
      const c = CommunicationConsents();
      for (final k in CommunicationKind.values) {
        expect(c.granted(k), isFalse, reason: k.name);
        expect(c[k].isRecorded, isFalse);
      }
      expect(c.anyGranted, isFalse);
      expect(c.anyRecorded, isFalse);
    });

    test('a withdrawal is a dated record, not an absence', () {
      final granted = ConsentRecord(
        granted: true,
        at: DateTime(2026, 10, 1),
        textVersion: 1,
        channel: 'app',
      );
      final withdrawn = ConsentRecord(
        at: DateTime(2026, 10, 9),
        textVersion: 1,
        channel: 'app',
      );
      final c = const CommunicationConsents()
          .withRecord(CommunicationKind.marketingEmail, granted)
          .withRecord(CommunicationKind.marketingEmail, withdrawn);
      expect(c.marketingEmail.granted, isFalse);
      expect(c.marketingEmail.isRecorded, isTrue);
      expect(c.marketingEmail.at, DateTime(2026, 10, 9));
      expect(c.anyGranted, isFalse);
      expect(c.anyRecorded, isTrue);
    });

    test('a "yes" without a time is not accepted as a yes', () {
      final r = ConsentRecord.fromJson({'granted': true, 'textVersion': 1});
      expect(r.granted, isFalse);
      final back = CommunicationConsents.fromJson({
        'marketing_sms': {'granted': true},
        'unknown_kind': {'granted': true, 'at': '2026-10-01T00:00:00Z'},
      });
      expect(back.anyGranted, isFalse);
    });

    test('kinds map to the wire names the database expects', () {
      expect(CommunicationKind.marketingEmail.wire, 'marketing_email');
      expect(CommunicationKind.marketingSms.wire, 'marketing_sms');
      expect(CommunicationKind.personalisedOffers.wire, 'personalised_offers');
      expect(
        CommunicationKind.fromWire('marketing_sms'),
        CommunicationKind.marketingSms,
      );
      expect(CommunicationKind.fromWire('nope'), isNull);
    });

    test('purchase sources map to the database values', () {
      expect(PurchaseSource.myGarageHero.wire, 'mygaragehero.com');
      expect(
        PurchaseSource.fromWire('another_retailer'),
        PurchaseSource.anotherRetailer,
      );
      expect(PurchaseSource.fromWire('???'), PurchaseSource.other);
    });
  });

  group('completeness', () {
    test(
      'is weighted: name 20, email 20, location 15, product 25, answers 20',
      () {
        expect(CustomerProfile.empty.completeness, 0);
        expect(const CustomerProfile(firstName: 'Tom').completeness, 20);
        expect(const CustomerProfile(email: 'a@b.co').completeness, 20);
        expect(
          const CustomerProfile(
            state: AuState.vic,
            postcode: '3000',
          ).completeness,
          15,
        );
        expect(
          const CustomerProfile(state: AuState.vic).completeness,
          0,
          reason: 'state alone is not a location',
        );
        expect(CustomerProfile(products: [product('p1')]).completeness, 25);
      },
    );

    test('answers earn a third each, up to three', () {
      CustomerProfile with_(int n) => CustomerProfile(
        answers: {
          for (var i = 0; i < n; i++)
            'q$i': answer('q$i', 'a', DateTime(2026, 10, 1)),
        },
      );
      expect(with_(1).completeness, 7);
      expect(with_(2).completeness, 13);
      expect(with_(3).completeness, 20);
      expect(with_(7).completeness, 20);
    });

    test('a finished profile is exactly 100', () {
      final p = CustomerProfile(
        firstName: 'Tom',
        email: 'tom@example.com',
        state: AuState.nsw,
        postcode: '2000',
        products: [product('p1')],
        answers: {
          for (var i = 0; i < 3; i++)
            'q$i': answer('q$i', 'a', DateTime(2026, 10, 1)),
        },
      );
      expect(p.completeness, 100);
    });
  });

  group('next best step', () {
    CustomerProfile answered(int n, {CustomerProfile? base}) =>
        (base ?? CustomerProfile.empty).copyWith(
          answers: {
            for (final id in [
              'main_use',
              'car_care',
              'road_worries',
              'weekly_distance',
              'heard_about',
              'app_wants',
              'vehicle_count',
            ].take(n))
              id: answer(id, 'x', DateTime(2026, 10, 1)),
          },
        );

    test(
      'order: product, one question, email, the other questions, details',
      () {
        var p = CustomerProfile.empty;
        expect(p.nextBestStep(), isA<RegisterProduct>());

        p = p.copyWith(products: [product('p1')]);
        final q = p.nextBestStep();
        expect(q, isA<AnswerQuestion>());
        expect((q! as AnswerQuestion).question.id, 'main_use');

        // The email is the second thing asked, not the eighth.
        p = answered(1, base: p);
        expect(p.nextBestStep(), isA<AddEmail>());

        p = p.copyWith(email: 'tom@example.com');
        expect((p.nextBestStep()! as AnswerQuestion).question.id, 'car_care');

        p = answered(7, base: p);
        expect(p.nextBestStep(), isA<CompleteDetails>());

        p = p.copyWith(firstName: 'Tom', state: AuState.qld, postcode: '4000');
        expect(p.nextBestStep(), isNull);
      },
    );

    test('a skipped first question does not hold the email back', () {
      final p = CustomerProfile(products: [product('p1')]);
      expect(p.nextBestStep(skip: {'main_use'}), isA<AddEmail>());
      expect(
        p.nextBestStep(skip: {'main_use', 'add_email'}),
        isA<AnswerQuestion>(),
      );
    });

    test(
      'answered questions never come back; skipped steps are passed over',
      () {
        final p = answered(
          2,
          base: CustomerProfile(
            products: [product('p1')],
            email: 'tom@example.com',
          ),
        );
        expect(
          ((p.nextBestStep()!) as AnswerQuestion).question.id,
          'road_worries',
        );
        final skipped =
            p.nextBestStep(skip: {'road_worries'})! as AnswerQuestion;
        expect(skipped.question.id, 'weekly_distance');
        expect(
          const CustomerProfile().nextBestStep(skip: {'register_product'}),
          isA<AnswerQuestion>(),
        );
      },
    );
  });

  group('validation', () {
    test('emails', () {
      for (final ok in [
        'a@b.co',
        'tom.hale+iq@example.com.au',
        "o'neil@x.io",
      ]) {
        expect(CustomerValidation.email(ok), isTrue, reason: ok);
      }
      for (final bad in [
        '',
        'a',
        'a@b',
        'a b@c.co',
        '@c.co',
        'a@.co',
        'a@b..co',
      ]) {
        expect(CustomerValidation.email(bad), isFalse, reason: bad);
      }
    });

    test('phones normalise to E.164', () {
      expect(CustomerValidation.phone('0412 345 678'), '+61412345678');
      expect(CustomerValidation.phone('(07) 3123 4567'), '+61731234567');
      expect(CustomerValidation.phone('+61 412 345 678'), '+61412345678');
      expect(CustomerValidation.phone('+61 0412 345 678'), '+61412345678');
      expect(CustomerValidation.phone('+1 415 555 0100'), '+14155550100');
      for (final bad in [
        '',
        '12345',
        '04123456',
        'abcdefghij',
        '0412+345678',
      ]) {
        expect(CustomerValidation.phone(bad), isNull, reason: bad);
      }
    });

    test('stored numbers read the way people write them', () {
      expect(CustomerValidation.displayPhone('+61412345678'), '0412 345 678');
      expect(CustomerValidation.displayPhone('+61731234567'), '(07) 3123 4567');
      expect(CustomerValidation.displayPhone('+14155550100'), '+14155550100');
      expect(
        CustomerValidation.phone(
          CustomerValidation.displayPhone('+61412345678'),
        ),
        '+61412345678',
        reason: 'what is shown can be typed back in',
      );
    });

    test('postcodes are exactly four digits', () {
      expect(CustomerValidation.postcode('4000'), isTrue);
      expect(CustomerValidation.postcode('400'), isFalse);
      expect(CustomerValidation.postcode('40000'), isFalse);
      expect(CustomerValidation.postcode('abcd'), isFalse);
    });

    test('names are trimmed, capped and stripped of control characters', () {
      expect(CustomerValidation.name('  Tom\n'), 'Tom');
      expect(CustomerValidation.name('   '), isNull);
      expect(CustomerValidation.name('x' * 100)!.length, 60);
    });
  });

  group('merge', () {
    final t0 = DateTime(2026, 10, 1);
    final t1 = DateTime(2026, 10, 2);
    final t2 = DateTime(2026, 10, 3);

    test('newer details win in either direction', () {
      final local = CustomerProfile(firstName: 'Old', updatedAt: t0);
      final newerRemote = CustomerProfile(firstName: 'New', updatedAt: t1);
      final a = CustomerMerge.profile(local: local, remote: newerRemote);
      expect(a.profile.firstName, 'New');
      expect(a.changedLocal, isTrue);
      expect(a.pushDetails, isFalse);

      final newerLocal = local.copyWith(firstName: 'Mine', updatedAt: t2);
      final b = CustomerMerge.profile(local: newerLocal, remote: newerRemote);
      expect(b.profile.firstName, 'Mine');
      expect(b.pushDetails, isTrue);
      expect(b.changedLocal, isFalse);
    });

    test('answers combine per question, newer answer wins', () {
      final local = CustomerProfile(
        updatedAt: t1,
        answers: {
          'main_use': answer('main_use', 'commute', t0),
          'car_care': answer('car_care', 'diy', t2),
        },
      );
      final remote = CustomerProfile(
        updatedAt: t1,
        answers: {
          'main_use': answer('main_use', 'family', t1),
          'car_care': answer('car_care', 'workshop', t1),
          'heard_about': answer('heard_about', 'friend', t0),
        },
      );
      final r = CustomerMerge.profile(local: local, remote: remote);
      expect(r.profile.answers['main_use']!.values, ['family']);
      expect(r.profile.answers['car_care']!.values, ['diy']);
      expect(r.profile.answers['heard_about']!.values, ['friend']);
      expect(r.changedLocal, isTrue);
      expect(r.pushDetails, isTrue, reason: 'the account lacks the newer diy');
    });

    test('products are the union by id; newer copy wins; deletions stay', () {
      final localOnly = product('local-1', at: t0);
      final both = product(
        'both-001',
        at: t0,
      ).copyWith(productName: 'Edited here', updatedAt: t2);
      final remoteBoth = product(
        'both-001',
        at: t0,
      ).copyWith(productName: 'Older there', updatedAt: t1);
      final remoteOnly = product('remote-1', at: t1);
      final removed = product('gone-001', at: t0);

      final r = CustomerMerge.profile(
        local: CustomerProfile(products: [localOnly, both]),
        remote: CustomerProfile.empty,
        remoteProducts: [remoteBoth, remoteOnly, removed],
        deleted: {'gone-001'},
      );
      final byId = {for (final p in r.profile.products) p.id: p};
      expect(byId.keys, {'local-1', 'both-001', 'remote-1'});
      expect(byId['both-001']!.productName, 'Edited here');
      expect(r.pushProducts.map((p) => p.id), {'local-1', 'both-001'});
      expect(r.changedLocal, isTrue);
    });

    test('no account row and nothing local means nothing to push', () {
      final r = CustomerMerge.profile(local: CustomerProfile.empty);
      expect(r.pushDetails, isFalse);
      expect(r.pushProducts, isEmpty);
      expect(r.changedLocal, isFalse);
    });

    test('consents: latest per kind wins and a tie goes to the withdrawal', () {
      ConsentEvent ev(CommunicationKind k, bool g, DateTime at) => ConsentEvent(
        id: '$k$at$g',
        kind: k,
        record: ConsentRecord(
          granted: g,
          at: at,
          textVersion: 1,
          channel: 'app',
        ),
      );
      final latest = CustomerMerge.latestPerKind([
        ev(CommunicationKind.marketingEmail, true, t0),
        ev(CommunicationKind.marketingEmail, false, t1),
        ev(CommunicationKind.marketingEmail, true, t2),
        ev(CommunicationKind.marketingSms, true, t1),
        ev(CommunicationKind.marketingSms, false, t1),
      ]);
      expect(latest[CommunicationKind.marketingEmail]!.granted, isTrue);
      expect(latest[CommunicationKind.marketingEmail]!.at, t2);
      expect(latest[CommunicationKind.marketingSms]!.granted, isFalse);
      expect(latest.containsKey(CommunicationKind.personalisedOffers), isFalse);
    });
  });
}

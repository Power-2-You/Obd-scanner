import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/cloud/cloud_gateway.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/customer/customer_repository.dart';
import 'package:my_garage_hero_iq/customer/lead_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../cloud/fakes.dart';
import 'support.dart';

void main() {
  late MemoryDocumentStore store;
  late TestClock clock;
  late RecordingSink sink;
  late CustomerRepository customer;
  late FakeLeadRemote remote;
  late LeadService lead;

  setUp(() async {
    store = MemoryDocumentStore();
    clock = TestClock();
    sink = RecordingSink();
    customer = CustomerRepository(
      store,
      telemetry: Telemetry(log: DiagnosticLog(), sink: sink),
      clock: clock.call,
    );
    await customer.load();
    remote = FakeLeadRemote();
    lead = LeadService(
      remote: remote,
      customer: customer,
      retryDelays: const [Duration(hours: 1)],
    );
  });
  tearDown(() => lead.dispose());

  group('subscribe', () {
    test('without ticked consent nothing is sent', () async {
      expect(
        (await lead.subscribe('tom@example.com')).outcome,
        LeadOutcome.invalid,
      );
      expect(
        (await lead.subscribe('tom@example.com', consent: false)).outcome,
        LeadOutcome.invalid,
      );
      expect(remote.sent, isEmpty);
      expect(customer.leadSubscribed, isFalse);
    });

    test('a bad email is rejected before any request', () async {
      for (final bad in ['', 'nope', 'a@b', 'a b@c.co']) {
        final r = await lead.subscribe(bad, consent: true);
        expect(r.outcome, LeadOutcome.invalid, reason: bad);
      }
      expect(remote.sent, isEmpty);
    });

    test(
      'sends the email, source, consent, wording version and an empty honeypot',
      () async {
        final r = await lead.subscribe(
          ' tom@example.com ',
          firstName: ' Tom ',
          source: 'shop',
          consent: true,
        );
        expect(r.outcome, LeadOutcome.subscribed);
        expect(r.ok, isTrue);
        final body = remote.sent.single;
        expect(body, {
          'email': 'tom@example.com',
          'first_name': 'Tom',
          'source': 'shop',
          'consent': true,
          'consent_text_version': CommunicationConsentCopy.version,
          'website': '',
        });
      },
    );

    test('the first name is optional', () async {
      await lead.subscribe('tom@example.com', consent: true);
      expect(remote.sent.single.keys, isNot(contains('first_name')));
    });

    test('success is remembered so the card stops asking', () async {
      await lead.subscribe('tom@example.com', source: 'shop', consent: true);
      expect(customer.leadSubscribed, isTrue);
      expect(customer.leadSubscribedAt, clock.now);
      expect(customer.leadSource, 'shop');
      expect(sink.events.where((e) => e.name == 'lead.captured'), hasLength(1));
      // And it survives a restart.
      final again = CustomerRepository(store);
      await again.load();
      expect(again.leadSubscribed, isTrue);
    });

    test('already on the list is a success and is remembered too', () async {
      remote.answer = (_) => const FunctionResult(200, {
        'ok': true,
        'status': 'already_subscribed',
      });
      final r = await lead.subscribe('tom@example.com', consent: true);
      expect(r.outcome, LeadOutcome.alreadySubscribed);
      expect(r.ok, isTrue);
      expect(customer.leadSubscribed, isTrue);
      expect(sink.names, isNot(contains('lead.captured')));
    });

    test(
      'signing up twice from the same phone does not ask the server again',
      () async {
        await lead.subscribe('tom@example.com', consent: true);
        final r = await lead.subscribe('Tom@Example.com', consent: true);
        expect(r.outcome, LeadOutcome.alreadySubscribed);
        expect(remote.sent, hasLength(1));
      },
    );

    test(
      'each server answer maps to a typed result and nothing is remembered',
      () async {
        final cases = <int, LeadOutcome>{
          0: LeadOutcome.offline,
          400: LeadOutcome.invalid,
          422: LeadOutcome.invalid,
          429: LeadOutcome.rateLimited,
          500: LeadOutcome.failed,
          502: LeadOutcome.failed,
          401: LeadOutcome.failed,
        };
        for (final e in cases.entries) {
          remote.answer = (_) => FunctionResult(e.key);
          final r = await lead.subscribe('tom@example.com', consent: true);
          expect(r.outcome, e.value, reason: '${e.key}');
          expect(r.ok, isFalse);
          expect(customer.leadSubscribed, isFalse);
        }
      },
    );

    test(
      'with no backend in the build it reports offline without sending',
      () async {
        remote.available = false;
        final r = await lead.subscribe('tom@example.com', consent: true);
        expect(r.outcome, LeadOutcome.offline);
        expect(remote.sent, isEmpty);
        expect(customer.leadSubscribed, isFalse);
      },
    );

    test(
      'a silently dropped honeypot answer still looks like success to the app',
      () async {
        // The server answers 200 {ok: true} without a status when it swallows a
        // bot submission; the app treats that as a plain success.
        remote.answer = (_) => const FunctionResult(200, {'ok': true});
        final r = await lead.subscribe('tom@example.com', consent: true);
        expect(r.outcome, LeadOutcome.subscribed);
      },
    );

    test('the gateway-backed remote calls capture-lead', () async {
      final cloud = FakeCloud();
      final r = GatewayLeadRemote(cloud);
      expect(r.isAvailable, isTrue);
      await r.send({'email': 'a@b.co'});
      expect(cloud.functionCalls.single.name, 'capture-lead');
    });
  });

  group('unsubscribe', () {
    Future<void> subscribe({String token = 'tok'}) async {
      remote.answer = (_) => FunctionResult(200, {
        'ok': true,
        'status': 'subscribed',
        'token': token,
      });
      await lead.subscribe('tom@example.com', consent: true);
      remote.sent.clear();
      remote.answer = (_) => const FunctionResult(200, {'ok': true});
    }

    test('removes the sign-up using the token from sign-up', () async {
      await subscribe();
      expect(customer.leadUnsubscribeToken, 'tok');
      expect(await lead.unsubscribe(), LeadWithdrawOutcome.unsubscribed);
      expect(remote.sent.single, {
        'action': 'unsubscribe',
        'email': 'tom@example.com',
        'token': 'tok',
        'website': '',
      });
      expect(customer.leadSubscribed, isFalse);
    });

    test('nothing to do when there was no sign-up', () async {
      expect(await lead.unsubscribe(), LeadWithdrawOutcome.nothingToDo);
      expect(remote.sent, isEmpty);
    });

    test('offline keeps the sign-up so it can be tried again', () async {
      await subscribe();
      remote.answer = (_) => FunctionResult.unreachable;
      expect(await lead.unsubscribe(), LeadWithdrawOutcome.offline);
      expect(customer.leadSubscribed, isTrue);
    });

    test('without a token the app points to the email link', () async {
      remote.answer = (_) => const FunctionResult(200, {
        'ok': true,
        'status': 'already_subscribed',
      });
      await lead.subscribe('tom@example.com', consent: true);
      expect(await lead.unsubscribe(), LeadWithdrawOutcome.useEmailLink);
      expect(remote.sent, hasLength(1), reason: 'only the sign-up was sent');
    });

    test('a refused token also points to the email link', () async {
      await subscribe();
      remote.answer = (_) => const FunctionResult(403);
      expect(await lead.unsubscribe(), LeadWithdrawOutcome.useEmailLink);
    });

    test(
      '"Stop all sharing" takes a guest sign-up off the list by itself',
      () async {
        await subscribe();
        await customer.withdrawAllMarketing();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(remote.sent.single['action'], 'unsubscribe');
        expect(customer.leadSubscribed, isFalse);
        expect(customer.leadUnsubscribePending, isFalse);
      },
    );

    test(
      'and keeps trying when offline, resuming at the next launch',
      () async {
        await subscribe();
        remote.answer = (_) => FunctionResult.unreachable;
        await customer.withdrawAllMarketing();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(customer.leadUnsubscribePending, isTrue);

        final fresh = CustomerRepository(store, clock: clock.call);
        await fresh.load();
        expect(fresh.leadUnsubscribePending, isTrue);
        remote.answer = (_) => const FunctionResult(200, {'ok': true});
        final next = LeadService(remote: remote, customer: fresh)..start();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(fresh.leadSubscribed, isFalse);
        next.dispose();
      },
    );
  });
}

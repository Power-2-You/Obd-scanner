import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/app/app.dart';
import 'package:my_garage_hero_iq/app/app_services.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/customer/customer_repository.dart';
import 'package:my_garage_hero_iq/customer/customer_sync.dart';
import 'package:my_garage_hero_iq/customer/lead_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:provider/provider.dart';

import '../cloud/fakes.dart';
import '../widget/app_flow_test.dart' show NoRadioGateway;
import 'support.dart';

void main() {
  Future<AppServices> boot({
    MemoryDocumentStore? store,
    FakeAuth? auth,
    FakeCloud? cloud,
    LeadService? lead,
  }) => AppServices.create(
    store: store ?? MemoryDocumentStore(),
    gateway: NoRadioGateway(),
    authService: auth,
    cloudGateway: cloud,
    leadService: lead,
  );

  group('AppServices', () {
    test(
      'creates the customer services, guest and offline by default',
      () async {
        final s = await boot();
        expect(s.customer.loaded, isTrue);
        expect(s.customer.hasAccount, isFalse);
        expect(s.customerSync.active, isFalse);
        expect(s.customerSync.state, CustomerSyncState.off);
        expect(
          await s.lead.subscribe('a@b.co', consent: true),
          isA<LeadResult>(),
        );
        s.dispose();
      },
    );

    test(
      'a guest with no backend can use everything and nothing is sent',
      () async {
        final s = await boot();
        await s.customer.updateDetails(firstName: 'Tom');
        await s.customer.registerProduct(productName: 'IQ');
        expect(
          (await s.lead.subscribe('tom@example.com', consent: true)).outcome,
          LeadOutcome.offline,
        );
        expect(s.customer.leadSubscribed, isFalse);
        s.dispose();
      },
    );

    test('tests can supply their own repository and lead service', () async {
      final repo = CustomerRepository(MemoryDocumentStore());
      await repo.load();
      final remote = FakeLeadRemote();
      final lead = LeadService(remote: remote, customer: repo);
      final s = await boot(lead: lead);
      expect(identical(s.lead, lead), isTrue);
      await s.lead.subscribe('a@b.co', consent: true);
      expect(remote.sent, hasLength(1));
      lead.dispose();
      s.dispose();
    });

    test('signing in links the customer profile to the account', () async {
      final cloud = FakeCloud();
      final s = await boot(auth: FakeAuth(), cloud: cloud);
      await s.customer.updateDetails(firstName: 'Tom');
      await s.account.signIn('tom@example.com', 'correct-horse');
      await Future<void>.delayed(Duration.zero);
      expect(s.customer.hasAccount, isTrue);
      expect(s.customer.email, 'tom@example.com');
      expect(
        s.customer.profile.firstName,
        'Tom',
        reason: 'a guest profile carries over',
      );
      expect(s.customerSync.active, isTrue);
      s.dispose();
    });

    test('"Stop all sharing" also withdraws every marketing consent', () async {
      final cloud = FakeCloud();
      final s = await boot(auth: FakeAuth(), cloud: cloud);
      await s.account.signIn('tom@example.com', 'correct-horse');
      await Future<void>.delayed(Duration.zero);
      await s.customer.setConsent(CommunicationKind.marketingEmail, true);
      await s.consent.revokeAll();
      expect(
        s.customer.consentGranted(CommunicationKind.marketingEmail),
        isFalse,
      );
      await s.customerSync.syncNow();
      expect(cloud.consentLog.map((r) => r['granted']), [true, false]);
      expect(
        cloud.functionCalls.where((c) => c.name == 'sync-customer'),
        isNotEmpty,
      );
      s.dispose();
    });

    test('deleting the account withdraws marketing before it goes', () async {
      final cloud = FakeCloud();
      final auth = FakeAuth();
      final s = await boot(auth: auth, cloud: cloud);
      await s.account.signIn('tom@example.com', 'correct-horse');
      await Future<void>.delayed(Duration.zero);
      await s.customer.setConsent(CommunicationKind.marketingEmail, true);
      await s.customerSync.syncNow();
      expect(await s.account.deleteAccount(), isTrue);
      expect(auth.deleted, isTrue);
      expect(cloud.consentLog.last['granted'], isFalse);
      s.dispose();
    });

    test('a restart brings the profile back', () async {
      final store = MemoryDocumentStore();
      final first = await boot(store: store);
      await first.customer.updateDetails(firstName: 'Tom', postcode: '4000');
      await first.customer.saveAnswer('car_care', ['diy']);
      first.dispose();
      final second = await boot(store: store);
      expect(second.customer.profile.firstName, 'Tom');
      expect(second.customer.answerFor('car_care')!.values, ['diy']);
      second.dispose();
    });
  });

  testWidgets('the app provides the customer services to every screen', (
    tester,
  ) async {
    final s = await boot();
    await s.settings.completeOnboarding();
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(MghApp(services: s, showSplash: false));
    await tester.pump(const Duration(milliseconds: 500));

    final context = tester.element(find.byType(MaterialApp));
    expect(
      Provider.of<CustomerRepository>(context, listen: false),
      same(s.customer),
    );
    expect(
      Provider.of<CustomerSync>(context, listen: false),
      same(s.customerSync),
    );
    expect(Provider.of<LeadService>(context, listen: false), same(s.lead));

    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });
}

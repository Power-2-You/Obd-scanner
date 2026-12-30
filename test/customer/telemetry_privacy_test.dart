import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/customer/customer_models.dart';
import 'package:my_garage_hero_iq/customer/customer_repository.dart';
import 'package:my_garage_hero_iq/customer/lead_service.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import 'support.dart';

void main() {
  late RecordingSink sink;
  late CustomerRepository repo;

  setUp(() async {
    sink = RecordingSink();
    repo = CustomerRepository(
      MemoryDocumentStore(),
      telemetry: Telemetry(log: DiagnosticLog(), sink: sink),
      clock: TestClock().call,
    );
    await repo.load();
  });

  Iterable<Map<String, Object>> propsOf(String name) =>
      sink.events.where((e) => e.name == name).map((e) => e.props);

  test('counters carry only the agreed, non-personal properties', () async {
    await repo.linkAccount(userId: 'user-1', email: 'tom.hale@example.com');
    await repo.updateDetails(
      firstName: 'Thomas',
      lastName: 'Hale-Smith',
      phone: '0412 345 678',
      postcode: '4000',
    );
    await repo.saveAnswer('road_worries', ['flat_tyre']);
    await repo.registerProduct(
      productName: "Tom's own garage charger",
      productHandle: 'boost-n-inflate-pro',
      serialNumber: 'SN-SECRET-9',
      orderNumber: '#ORDER-4242',
      source: 'moment',
    );
    await repo.registerProduct(productName: 'Something I typed in');
    await repo.setConsent(CommunicationKind.marketingEmail, true);
    await repo.setConsent(CommunicationKind.marketingSms, true);
    await repo.setConsent(CommunicationKind.marketingEmail, false);
    final lead = LeadService(remote: FakeLeadRemote(), customer: repo);
    await lead.subscribe(
      'guest.person@example.com',
      firstName: 'Guest',
      source: 'shop',
      consent: true,
    );
    lead.dispose();

    expect(propsOf('profile.question_answered').single, {'id': 'road_worries'});
    expect(propsOf('profile.details_saved').single, isEmpty);
    expect(propsOf('product.registered').toList(), [
      {'source': 'moment', 'handle': 'boost-n-inflate-pro'},
      {'source': 'profile', 'handle': 'custom'},
    ]);
    expect(propsOf('lead.captured').single, {'source': 'shop'});
    expect(propsOf('consent.marketing').toList(), [
      {'kind': 'marketing_email', 'granted': true},
      {'kind': 'marketing_sms', 'granted': true},
      {'kind': 'marketing_email', 'granted': false},
    ]);

    // Belt and braces: nothing the person typed appears anywhere.
    final everything = sink.events
        .map((e) => '${e.name} ${e.props}')
        .join('\n')
        .toLowerCase();
    for (final secret in [
      'thomas',
      'hale',
      'tom.hale',
      'example.com',
      '@',
      '0412',
      '345 678',
      '4000',
      'sn-secret',
      'order-4242',
      'garage charger',
      'something i typed',
      'guest',
    ]) {
      expect(everything, isNot(contains(secret)), reason: 'leaked "$secret"');
    }
  });

  test('every counter name is one of the agreed ones', () async {
    await repo.linkAccount(userId: 'user-1', email: 'tom@example.com');
    await repo.updateDetails(firstName: 'Tom');
    await repo.saveAnswer('main_use', ['commute']);
    await repo.registerProduct(productName: 'Scanner');
    await repo.setConsent(CommunicationKind.personalisedOffers, true);
    await repo.snoozeQuestion('car_care');
    await repo.dismissNudge();
    await repo.markMomentSeen('x');
    await repo.clearAll();
    expect(
      sink.names.toSet().difference({
        'profile.question_answered',
        'profile.details_saved',
        'product.registered',
        'lead.captured',
        'consent.marketing',
      }),
      isEmpty,
    );
  });

  test('nothing is counted when a request is refused', () async {
    await repo.updateDetails(postcode: '12');
    await repo.saveAnswer('nope', ['x']);
    await repo.registerProduct(productName: ' ');
    await repo.setConsent(CommunicationKind.marketingEmail, true);
    expect(sink.events, isEmpty);
  });
}

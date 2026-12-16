import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/cloud/cloud_telemetry_sink.dart';
import 'package:my_garage_hero_iq/core/privacy/consent_repository.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ConsentRepository', () {
    test('everything is off by default and nothing is "decided"', () async {
      final c = ConsentRepository(MemoryDocumentStore());
      await c.load();
      for (final k in ConsentKind.values) {
        expect(c.allows(k), isFalse, reason: k.name);
      }
      expect(c.decided, isFalse);
    });

    test('choices persist across launches', () async {
      final store = MemoryDocumentStore();
      final a = ConsentRepository(store);
      await a.load();
      await a.set(ConsentKind.usageAnalytics, true);
      final b = ConsentRepository(store);
      await b.load();
      expect(b.allows(ConsentKind.usageAnalytics), isTrue);
      expect(b.allows(ConsentKind.diagnosticContributions), isFalse);
      expect(b.installId, a.installId);
      expect(b.decided, isTrue);
    });

    test('a changed policy version forgets old consent', () async {
      final store = MemoryDocumentStore();
      await store.write('consent', {
        'policyVersion': 0,
        'decided': true,
        'granted': {'usageAnalytics': true},
      });
      final c = ConsentRepository(store);
      await c.load();
      expect(c.allows(ConsentKind.usageAnalytics), isFalse);
      expect(c.decided, isFalse);
    });

    test(
      'people who agreed under the first backup wording are asked again',
      () async {
        // Version 1 said backup covered "your garage and reports"; it now also
        // covers profile details, so that "yes" is not carried over.
        final store = MemoryDocumentStore();
        await store.write('consent', {
          'policyVersion': 1,
          'decided': true,
          'granted': {'usageAnalytics': true, 'cloudBackup': true},
          'backupUid': 'user-1',
        });
        final c = ConsentRepository(store);
        await c.load();
        expect(ConsentRepository.policyVersion, greaterThan(1));
        expect(c.allows(ConsentKind.cloudBackup), isFalse);
        expect(c.allows(ConsentKind.usageAnalytics), isFalse);
        expect(c.decided, isFalse);
      },
    );

    test('revokeAll turns everything off and rotates the install id', () async {
      final c = ConsentRepository(MemoryDocumentStore());
      await c.load();
      await c.setAll(analytics: true, contribute: true);
      final before = c.installId;
      await c.revokeAll();
      for (final k in ConsentKind.values) {
        expect(c.allows(k), isFalse);
      }
      expect(c.installId, isNot(before));
    });

    test('corrupt consent file means no consent', () async {
      final store = MemoryDocumentStore();
      await store.write('consent', 'garbage');
      final c = ConsentRepository(store);
      await c.load();
      expect(c.allows(ConsentKind.usageAnalytics), isFalse);
    });
  });

  group('CloudTelemetrySink', () {
    late FakeCloud cloud;
    late ConsentRepository consent;
    late CloudTelemetrySink sink;

    setUp(() async {
      cloud = FakeCloud();
      consent = ConsentRepository(MemoryDocumentStore());
      await consent.load();
      sink = CloudTelemetrySink(
        gateway: cloud,
        consent: consent,
        observeLifecycle: false,
        flushEvery: const Duration(hours: 1),
      );
    });
    tearDown(() => sink.dispose());

    test('drops everything without consent', () async {
      sink.event('app.open', const {});
      sink.error(StateError('x'), null, context: 'flutter');
      await sink.flush();
      expect(sink.queued, isEmpty);
      expect(cloud.events, isEmpty);
    });

    test('sends anonymous, redacted events once consent is given', () async {
      await consent.set(ConsentKind.usageAnalytics, true);
      sink.event('connect.success', {
        'banner': 'ELM327 v1.5 VIN 1HGCM82633A004352',
        'pids': 42,
      });
      await sink.flush();
      expect(cloud.events, hasLength(1));
      final e = cloud.events.single;
      expect(e['name'], 'connect.success');
      expect(e['install_id'], consent.installId);
      expect(e.containsKey('user_id'), isFalse);
      final props = e['props']! as Map;
      expect(props['pids'], 42);
      expect(props['banner'], isNot(contains('1HGCM82633A004352')));
    });

    test('errors are reported by type only, never message', () async {
      await consent.set(ConsentKind.usageAnalytics, true);
      sink.error(
        StateError('secret VIN 1HGCM82633A004352'),
        null,
        context: 'x',
      );
      await sink.flush();
      final props = cloud.events.single['props']! as Map;
      expect(props['type'], 'StateError');
      expect(props.toString(), isNot(contains('secret')));
    });

    test('withdrawing consent discards anything still queued', () async {
      await consent.set(ConsentKind.usageAnalytics, true);
      cloud.failing = true;
      sink.event('a', const {});
      await sink.flush();
      expect(sink.queued, hasLength(1));
      await consent.set(ConsentKind.usageAnalytics, false);
      cloud.failing = false;
      await sink.flush();
      expect(cloud.events, isEmpty);
      expect(sink.queued, isEmpty);
    });

    test('failed sends are retried, not lost', () async {
      await consent.set(ConsentKind.usageAnalytics, true);
      cloud.failing = true;
      sink.event('a', const {});
      await sink.flush();
      expect(sink.queued, hasLength(1));
      cloud.failing = false;
      await sink.flush();
      expect(cloud.events, hasLength(1));
      expect(sink.queued, isEmpty);
    });
  });
}

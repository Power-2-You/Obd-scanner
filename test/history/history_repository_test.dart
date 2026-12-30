import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

/// Store that can be told to fail writes, like a full disk.
class FlakyStore extends MemoryDocumentStore {
  bool failWrites = false;
  int writes = 0;

  @override
  Future<void> write(String key, Object json) async {
    if (failWrites) throw StateError('disk full');
    writes++;
    return super.write(key, json);
  }
}

DiagnosticReport report(String id, {int minute = 0}) => DiagnosticReport(
  id: id,
  createdAt: DateTime(2026, 1, 1, 9, minute),
  scannerName: 'OBDII',
  storedCodes: const [
    DiagnosticTroubleCode(code: 'P0301', status: DtcStatus.stored),
  ],
  faultScan: FaultScanState.complete,
);

Map<String, Object?> goodJson(String id) => report(id).toJson();

void main() {
  group('Loading tolerates one bad record', () {
    test(
      'good reports survive; the bad one is quarantined, not dropped',
      () async {
        final store = MemoryDocumentStore();
        await store.write('reports', [
          goodJson('a'),
          {'oops': 'no id, no anything'}, // throws in fromJson
          goodJson('b'),
          'not even an object',
          goodJson('c'),
        ]);
        final repo = HistoryRepository(store);
        await repo.load();

        expect(repo.reports.map((r) => r.id), ['a', 'b', 'c']);
        expect(repo.quarantinedCount, 2);
        final q = await store.read('reports_quarantine') as List;
        expect(q, hasLength(2));
        expect((q.first as Map)['item'], {'oops': 'no id, no anything'});

        // The next save must not cost the user the others.
        await repo.save(report('d', minute: 5));
        final reloaded = HistoryRepository(store);
        await reloaded.load();
        expect(reloaded.reports.map((r) => r.id).toSet(), {'a', 'b', 'c', 'd'});
      },
    );

    test(
      'files written before schemaVersion (a bare list) still load',
      () async {
        final store = MemoryDocumentStore();
        await store.write('reports', [goodJson('old')]);
        final repo = HistoryRepository(store);
        await repo.load();
        expect(repo.reports.single.id, 'old');
        expect(repo.quarantinedCount, 0);
      },
    );

    test('practice reports from older versions are dropped for good', () async {
      final store = MemoryDocumentStore();
      await store.write('reports', [
        goodJson('real'),
        {...goodJson('demo'), 'dataOrigin': 'simulated'},
        {...goodJson('unknown')}..remove('dataOrigin'),
      ]);
      final repo = HistoryRepository(store);
      await repo.load();
      expect(repo.reports.map((r) => r.id), ['real']);
      expect(repo.quarantinedCount, 0);
      final saved = await store.read('reports') as Map;
      expect(saved['items'], hasLength(1));
    });

    test('saved files carry a schemaVersion and round-trip', () async {
      final store = MemoryDocumentStore();
      final repo = HistoryRepository(store);
      await repo.save(report('x'));
      final raw = await store.read('reports') as Map;
      expect(raw['schemaVersion'], HistoryRepository.schemaVersion);
      expect((raw['items'] as List), hasLength(1));

      final again = HistoryRepository(store);
      await again.load();
      expect(again.reports.single.id, 'x');
    });

    test('an unrecognised file shape is quarantined whole', () async {
      final store = MemoryDocumentStore();
      await store.write('reports', {'surprise': true});
      final repo = HistoryRepository(store);
      await repo.load();
      expect(repo.reports, isEmpty);
      expect(await store.read('reports_quarantine'), isNotNull);
    });
  });

  group('A failed write leaves memory matching the disk', () {
    test('save rolls back and tells the caller', () async {
      final store = FlakyStore();
      final repo = HistoryRepository(store);
      await repo.save(report('kept'));

      store.failWrites = true;
      await expectLater(repo.save(report('lost')), throwsStateError);
      expect(repo.reports.map((r) => r.id), ['kept']);

      store.failWrites = false;
      final fresh = HistoryRepository(store);
      await fresh.load();
      expect(fresh.reports.map((r) => r.id), ['kept']); // same as memory
    });

    test('remove rolls back too', () async {
      final store = FlakyStore();
      final repo = HistoryRepository(store);
      await repo.save(report('a'));
      store.failWrites = true;
      await expectLater(repo.remove('a'), throwsStateError);
      expect(repo.byId('a'), isNotNull);
    });

    test('listeners are not told about a change that did not happen', () async {
      final store = FlakyStore();
      final repo = HistoryRepository(store);
      var notified = 0;
      repo.addListener(() => notified++);
      store.failWrites = true;
      await expectLater(repo.save(report('a')), throwsStateError);
      expect(notified, 0);
    });

    test('overlapping saves are applied in order', () async {
      final store = FlakyStore();
      final repo = HistoryRepository(store);
      await Future.wait([
        for (var i = 0; i < 5; i++) repo.save(report('r$i', minute: i)),
      ]);
      expect(repo.reports, hasLength(5));
      final fresh = HistoryRepository(store);
      await fresh.load();
      expect(fresh.reports, hasLength(5));
    });
  });
}

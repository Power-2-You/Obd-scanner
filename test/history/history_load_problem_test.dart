import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';
import 'package:my_garage_hero_iq/dtc/dtc.dart';
import 'package:my_garage_hero_iq/history/diagnostic_report.dart';
import 'package:my_garage_hero_iq/history/history_repository.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle_repository.dart';

/// A store whose reports file can't be opened for a while (a phone still
/// locked after a restart, say), or that sets a bad file aside.
class _Store extends MemoryDocumentStore {
  bool locked = false;
  bool setAside = false;

  @override
  Future<Object?> read(String key) async {
    if (key == 'reports') {
      if (locked) throw const FileSystemException('locked');
      if (setAside) {
        setAside = false;
        await delete(key);
        throw const StorageException('Saved data was unreadable.');
      }
    }
    return super.read(key);
  }

  /// What is on the phone, whatever the lock says.
  Future<List<String>> savedIds() async {
    final j = await super.read('reports');
    final items = j is Map ? j['items'] as List : j as List? ?? const [];
    return [for (final i in items) (i as Map)['id'] as String];
  }
}

DiagnosticReport _report(String id, {int minute = 0}) => DiagnosticReport(
  id: id,
  createdAt: DateTime(2026, 10, 27, 9, minute),
  dataOrigin: 'live',
  scannerName: 'IQ',
  storedCodes: const [
    DiagnosticTroubleCode(code: 'P0301', status: DtcStatus.stored),
  ],
  faultScan: FaultScanState.complete,
);

/// Saved reports that can't be read are never replaced by an empty list:
/// unreadable ones are set aside once and mentioned once, and a file that
/// can't be opened is left alone until it can.
void main() {
  late _Store store;

  setUp(() async {
    store = _Store();
    await store.write('reports', {
      'schemaVersion': HistoryRepository.schemaVersion,
      'items': [
        _report('b', minute: 2).toJson(),
        _report('a', minute: 1).toJson(),
      ],
    });
  });

  group('A history that can’t be opened yet', () {
    test('is never written over', () async {
      store.locked = true;
      final repo = HistoryRepository(store);
      await repo.load();
      expect(repo.loaded, isTrue);
      expect(repo.reports, isEmpty);
      expect(repo.loadProblem, LoadProblem.unreadable);
      expect(repo.hasLoadNotice, isTrue);

      await expectLater(
        repo.save(_report('c', minute: 3)),
        throwsA(isA<StorageException>()),
      );
      await expectLater(
        repo.mergeRemote([_report('d')]),
        throwsA(isA<StorageException>()),
      );
      await expectLater(repo.remove('a'), throwsA(isA<StorageException>()));
      expect(await store.savedIds(), ['b', 'a'], reason: 'untouched');
      expect(repo.reports, isEmpty);
    });

    test('is read first once it opens, so nothing is lost', () async {
      store.locked = true;
      final repo = HistoryRepository(store);
      await repo.load();
      store.locked = false;
      await repo.save(_report('c', minute: 3));
      expect(repo.reports.map((r) => r.id), ['c', 'b', 'a']);
      expect(await store.savedIds(), ['c', 'b', 'a']);
      expect(repo.loadProblem, isNull);
    });

    test('"Try again" opens it, or says it still can’t', () async {
      store.locked = true;
      final repo = HistoryRepository(store);
      await repo.load();
      var told = 0;
      repo.addListener(() => told++);
      expect(await repo.retryLoad(), isFalse);
      expect(repo.loadProblem, LoadProblem.unreadable);
      store.locked = false;
      expect(await repo.retryLoad(), isTrue);
      expect(repo.reports.map((r) => r.id), ['b', 'a']);
      expect(repo.loadProblem, isNull);
      expect(repo.hasLoadNotice, isFalse);
      expect(told, 1);
    });
  });

  test('a file the store had to set aside starts again, and says so', () async {
    store.setAside = true;
    final repo = HistoryRepository(store);
    await repo.load();
    expect(repo.reports, isEmpty);
    expect(repo.loadProblem, LoadProblem.reset);
    expect(repo.hasLoadNotice, isTrue);
    // Saving works: there is nothing left to protect.
    await repo.save(_report('c'));
    expect(await store.savedIds(), ['c']);
    repo.dismissLoadNotice();
    expect(repo.hasLoadNotice, isFalse);
  });

  test('unreadable reports are set aside once, and the rest kept', () async {
    await store.write('reports', {
      'schemaVersion': HistoryRepository.schemaVersion,
      'items': [
        _report('a').toJson(),
        {'oops': 'not a report'},
      ],
    });
    final repo = HistoryRepository(store);
    await repo.load();
    expect(repo.reports.map((r) => r.id), ['a']);
    expect(repo.quarantinedCount, 1);
    expect(repo.loadProblem, isNull);
    expect(repo.hasLoadNotice, isTrue);
    // The file was saved again without it…
    expect(await store.savedIds(), ['a']);
    // …so the next start neither sets it aside again nor mentions it.
    final again = HistoryRepository(store);
    await again.load();
    expect(again.quarantinedCount, 0);
    expect(again.hasLoadNotice, isFalse);
    expect(await store.read('reports_quarantine'), hasLength(1));
  });

  test('a file that isn’t a history at all is set aside once', () async {
    await store.write('reports', {'surprise': true});
    final repo = HistoryRepository(store);
    await repo.load();
    expect(repo.reports, isEmpty);
    expect(repo.loadProblem, LoadProblem.reset);
    expect(await store.read('reports_quarantine'), hasLength(1));
    final again = HistoryRepository(store);
    await again.load();
    expect(again.loadProblem, isNull);
    expect(again.hasLoadNotice, isFalse);
    expect(await store.read('reports_quarantine'), hasLength(1));
  });
}

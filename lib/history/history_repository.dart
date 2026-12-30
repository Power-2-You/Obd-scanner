import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../storage/document_store.dart';
import '../storage/serial_queue.dart';
import '../vehicle/vehicle_repository.dart' show LoadProblem;
import 'diagnostic_report.dart';

/// Local diagnostic history, newest first.
class HistoryRepository extends ChangeNotifier {
  HistoryRepository(this._store, {this.maxReports = 200});

  final DocumentStore _store;
  final int maxReports;
  static const _key = 'reports';
  static const _quarantineKey = 'reports_quarantine';

  /// Version of the on-disk layout. Files written before it existed are a
  /// bare list of reports and are still read.
  static const schemaVersion = 1;
  final List<DiagnosticReport> _reports = [];
  final SerialQueue _queue = SerialQueue();

  /// True once [load] has finished, whatever it found.
  bool loaded = false;

  /// Why the saved reports could not be used as they were; null when they
  /// loaded as saved (or nothing was saved yet).
  LoadProblem? loadProblem;

  /// Saved items that could not be read on the last load. They are kept in
  /// a separate file for support instead of being dropped.
  int quarantinedCount = 0;

  bool _noticeDismissed = false;

  /// Whether the app should say, once, that some saved reports could not be
  /// read (see [loadProblem] and [quarantinedCount]).
  bool get hasLoadNotice =>
      !_noticeDismissed && (loadProblem != null || quarantinedCount > 0);

  /// The person has seen [hasLoadNotice]'s message.
  void dismissLoadNotice() {
    if (_noticeDismissed) return;
    _noticeDismissed = true;
    notifyListeners();
  }

  List<DiagnosticReport> get reports => List.unmodifiable(_reports);

  List<DiagnosticReport> forVehicle(String vehicleId) =>
      _reports.where((r) => r.vehicleId == vehicleId).toList();

  DiagnosticReport? byId(String id) {
    for (final r in _reports) {
      if (r.id == id) return r;
    }
    return null;
  }

  Future<void> load() async {
    try {
      await _absorb(await _store.read(_key));
    } on StorageException {
      // The store could not read the file and has set it aside.
      _clear();
      loadProblem = LoadProblem.reset;
    } catch (_) {
      // Left as it is; [_ensureWritable] tries again before anything is
      // saved, so an intact history is never replaced by an empty one.
      _clear();
      loadProblem = LoadProblem.unreadable;
    }
    loaded = true;
    notifyListeners();
  }

  /// Tries again to open saved reports that could not be opened at load.
  /// True when they could.
  Future<bool> retryLoad() => _queue.run(() async {
    try {
      if (await _ensureWritable()) notifyListeners();
      return true;
    } on StorageException {
      return false;
    }
  });

  void _clear() {
    _reports.clear();
    quarantinedCount = 0;
  }

  /// Takes [j] (what is saved) into memory. Reports that cannot be read are
  /// set aside, once.
  Future<void> _absorb(Object? j) async {
    loadProblem = null;
    if (j == null) {
      _clear();
      return;
    }
    final List<Object?> raw;
    if (j is List) {
      raw = j; // written before schemaVersion: a bare list
    } else if (j is Map && j['items'] is List) {
      raw = j['items'] as List;
    } else {
      // Saved, but not a history: kept for support, and the history starts
      // again – written as such, so it is set aside only once.
      _clear();
      loadProblem = LoadProblem.reset;
      if (await _quarantine([j])) {
        try {
          await _persist();
        } catch (_) {}
      }
      return;
    }
    final good = <DiagnosticReport>[];
    final bad = <Object?>[];
    // Practice reports older versions could save: never shown as a car's.
    var dropped = false;
    // One unreadable record must not cost the user the others.
    for (final item in raw) {
      try {
        if (item is! Map) throw const FormatException('not an object');
        final j = Map<String, dynamic>.from(item);
        final report = DiagnosticReport.fromJson(j);
        if (DiagnosticReport.isFromCar(j)) {
          good.add(report);
        } else {
          dropped = true;
        }
      } catch (_) {
        bad.add(item);
      }
    }
    _reports
      ..clear()
      ..addAll(good);
    quarantinedCount = bad.length;
    // Saved again without them, so they are set aside only once.
    if (bad.isEmpty ? dropped : await _quarantine(bad)) {
      try {
        await _persist();
      } catch (_) {}
    }
  }

  /// Keeps [bad] in the quarantine file. False when that could not be saved.
  Future<bool> _quarantine(List<Object?> bad) async {
    try {
      final existing = await _store.read(_quarantineKey);
      await _store.write(_quarantineKey, [
        if (existing is List) ...existing,
        for (final b in bad)
          {'at': DateTime.now().toIso8601String(), 'item': b},
      ]);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Before anything is saved: reports that could not be opened at load are
  /// read again first. True when that changed what is in memory. Throws
  /// [StorageException] while they still cannot be read.
  Future<bool> _ensureWritable() async {
    if (loadProblem != LoadProblem.unreadable) return false;
    final Object? j;
    try {
      j = await _store.read(_key);
    } on StorageException {
      // Now found unreadable and set aside by the store: start again.
      _clear();
      loadProblem = LoadProblem.reset;
      return true;
    } catch (e) {
      throw StorageException(
        'Your saved reports couldn’t be opened, so nothing was changed.',
        detail: '$e',
      );
    }
    await _absorb(j);
    return true;
  }

  Future<void> _persist() => _store.write(_key, {
    'schemaVersion': schemaVersion,
    'items': _reports.map((r) => r.toJson()).toList(),
  });

  /// Applies [change] and writes it. If the write fails the in-memory list is
  /// put back, so what the app shows always matches what is on the phone, and
  /// the error is passed to the caller. Reports that could not be opened at
  /// load are read first, and nothing is written while they still can't be.
  Future<void> _commit(bool Function() change) => _queue.run(() async {
    final reloaded = await _ensureWritable();
    final before = List<DiagnosticReport>.of(_reports);
    if (!change()) {
      if (reloaded) notifyListeners();
      return;
    }
    try {
      await _persist();
    } catch (_) {
      _reports
        ..clear()
        ..addAll(before);
      if (reloaded) notifyListeners();
      rethrow;
    }
    notifyListeners();
  });

  Future<void> save(DiagnosticReport report) => _commit(() {
    _reports.removeWhere((r) => r.id == report.id);
    _reports.insert(0, report);
    while (_reports.length > maxReports) {
      _reports.removeLast();
    }
    return true;
  });

  /// Adds reports pulled from the cloud that are not on this phone yet.
  Future<void> mergeRemote(List<DiagnosticReport> remote) => _commit(() {
    var changed = false;
    for (final r in remote) {
      if (byId(r.id) == null) {
        _reports.add(r);
        changed = true;
      }
    }
    if (!changed) return false;
    _reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    while (_reports.length > maxReports) {
      _reports.removeLast();
    }
    return true;
  });

  Future<void> remove(String id) => _commit(() {
    _reports.removeWhere((r) => r.id == id);
    return true;
  });
}

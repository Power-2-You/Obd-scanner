import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/errors/app_exception.dart';
import '../storage/document_store.dart';
import '../storage/serial_queue.dart';
import 'vehicle.dart';

/// Why saved data could not be used as it was on the last load.
enum LoadProblem {
  /// The file could not be read. It was set aside for support and the data
  /// started again, empty.
  reset,

  /// The file could not be opened (for example while the phone is still
  /// locked). It is left as it is, and nothing is saved over it until it
  /// can be read.
  unreadable,
}

/// Local garage of vehicle profiles.
class VehicleRepository extends ChangeNotifier {
  VehicleRepository(this._store);

  final DocumentStore _store;
  static const _key = 'vehicles';
  static const _quarantineKey = 'vehicles_quarantine';
  static const _uuid = Uuid();

  /// Version of the on-disk layout (files without one are still read).
  static const schemaVersion = 1;

  final List<Vehicle> _vehicles = [];
  final SerialQueue _queue = SerialQueue();
  String? _activeId;

  /// True once [load] has finished, whatever it found.
  bool loaded = false;

  /// Why the saved garage could not be used as it was; null when it loaded
  /// as saved (or nothing was saved yet).
  LoadProblem? loadProblem;

  /// Saved vehicles that could not be read on the last load. They are kept in
  /// a separate file for support instead of being dropped.
  int quarantinedCount = 0;

  bool _noticeDismissed = false;

  /// Whether the garage should say, once, that some of it could not be read.
  bool get hasLoadNotice =>
      !_noticeDismissed && (loadProblem != null || quarantinedCount > 0);

  /// The person has seen [hasLoadNotice]'s message.
  void dismissLoadNotice() {
    if (_noticeDismissed) return;
    _noticeDismissed = true;
    notifyListeners();
  }

  /// Ids of the vehicles removed on this phone, oldest first (the latest
  /// [maxRemembered]). What is kept for them elsewhere – their service
  /// history – can then be removed even when that failed at the time, or the
  /// app closed in between. A vehicle that is only missing (set aside as
  /// unreadable, or in a garage that could not be read) is never in it.
  Set<String> get removedIds => Set.unmodifiable(_removedIds);
  final List<String> _removedIds = [];

  /// How many removed vehicles [removedIds] remembers.
  static const maxRemembered = 50;

  List<Vehicle> get vehicles => List.unmodifiable(_vehicles);

  Vehicle? get active {
    for (final v in _vehicles) {
      if (v.id == _activeId) return v;
    }
    return _vehicles.isEmpty ? null : _vehicles.first;
  }

  Vehicle? byId(String? id) {
    for (final v in _vehicles) {
      if (v.id == id) return v;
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
      // saved, so an intact garage is never replaced by an empty one.
      _clear();
      loadProblem = LoadProblem.unreadable;
    }
    loaded = true;
    notifyListeners();
  }

  /// Tries again to open a garage that could not be opened at load. True
  /// when it could.
  Future<bool> retryLoad() => _queue.run(() async {
    try {
      if (await _ensureWritable()) notifyListeners();
      return true;
    } on StorageException {
      return false;
    }
  });

  void _clear() {
    _vehicles.clear();
    _activeId = null;
    _removedIds.clear();
    quarantinedCount = 0;
  }

  /// Takes [j] (what is saved) into memory. Vehicles that cannot be read are
  /// set aside, once.
  Future<void> _absorb(Object? j) async {
    loadProblem = null;
    if (j == null) {
      _clear();
      return;
    }
    if (j is! Map) {
      // Saved, but not a garage: kept for support, and the garage starts
      // again.
      _clear();
      loadProblem = LoadProblem.reset;
      await _quarantine([j]);
      return;
    }
    final raw = j['items'] is List ? j['items'] as List : const [];
    final good = <Vehicle>[];
    final bad = <Object?>[];
    // One unreadable vehicle must not cost the user the others.
    for (final item in raw) {
      try {
        if (item is! Map) throw const FormatException('not an object');
        good.add(Vehicle.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {
        bad.add(item);
      }
    }
    _vehicles
      ..clear()
      ..addAll(good);
    final activeId = j['activeId'];
    _activeId = activeId is String ? activeId : null;
    final removed = j['removedIds'];
    _removedIds
      ..clear()
      ..addAll([
        if (removed is List)
          for (final id in removed)
            if (id is String) id,
      ]);
    quarantinedCount = bad.length;
    // Saved again without them, so they are set aside only once.
    if (bad.isNotEmpty && await _quarantine(bad)) {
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

  /// Before anything is saved: a garage that could not be opened at load is
  /// read again first. True when that changed what is in memory. Throws
  /// [StorageException] while it still cannot be read.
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
        'Your garage couldn’t be opened, so nothing was changed.',
        detail: '$e',
      );
    }
    await _absorb(j);
    return true;
  }

  Future<void> _persist() => _store.write(_key, {
    'schemaVersion': schemaVersion,
    'items': _vehicles.map((v) => v.toJson()).toList(),
    'activeId': _activeId,
    if (_removedIds.isNotEmpty) 'removedIds': List.of(_removedIds),
  });

  /// Applies [change] and writes it. If the write fails the in-memory garage
  /// is put back, so what the app shows always matches what is on the phone,
  /// and the error is passed to the caller.
  Future<void> _commit(bool Function() change) => _queue.run(() async {
    final reloaded = await _ensureWritable();
    final before = List<Vehicle>.of(_vehicles);
    final activeBefore = _activeId;
    final removedBefore = List.of(_removedIds);
    if (!change()) {
      if (reloaded) notifyListeners();
      return;
    }
    try {
      await _persist();
    } catch (_) {
      _vehicles
        ..clear()
        ..addAll(before);
      _activeId = activeBefore;
      _removedIds
        ..clear()
        ..addAll(removedBefore);
      if (reloaded) notifyListeners();
      rethrow;
    }
    notifyListeners();
  });

  Future<Vehicle> add({
    required String make,
    required String model,
    int? year,
    String engine = '',
    String? vin,
    String nickname = '',
  }) async {
    final now = DateTime.now();
    final v = Vehicle(
      id: _uuid.v4(),
      make: make.trim(),
      model: model.trim(),
      year: year,
      engine: engine.trim(),
      vin: (vin == null || vin.trim().isEmpty)
          ? null
          : vin.trim().toUpperCase(),
      nickname: nickname.trim(),
      createdAt: now,
      updatedAt: now,
    );
    await _commit(() {
      _vehicles.add(v);
      _activeId ??= v.id;
      return true;
    });
    return v;
  }

  Future<void> update(Vehicle v) async {
    await _commit(() {
      final i = _vehicles.indexWhere((e) => e.id == v.id);
      if (i < 0) return false;
      _vehicles[i] = v.copyWith(updatedAt: DateTime.now());
      return true;
    });
  }

  /// Removes the vehicle and remembers that it was removed ([removedIds]).
  Future<void> remove(String id) async {
    await _commit(() {
      final before = _vehicles.length;
      _vehicles.removeWhere((v) => v.id == id);
      if (_vehicles.length != before) {
        _removedIds
          ..remove(id)
          ..add(id);
        final extra = _removedIds.length - maxRemembered;
        if (extra > 0) _removedIds.removeRange(0, extra);
      }
      if (_activeId == id) {
        _activeId = _vehicles.isEmpty ? null : _vehicles.first.id;
      }
      return true;
    });
  }

  /// Applies vehicles pulled from the cloud: unknown ids are added; for known
  /// ids the newer `updatedAt` wins. A local VIN is never overwritten (VINs are
  /// not backed up). Returns the vehicles that are newer locally.
  Future<List<Vehicle>> mergeRemote(List<Vehicle> remote) async {
    final remoteIds = {for (final r in remote) r.id};
    await _commit(() {
      var changed = false;
      for (final r in remote) {
        final i = _vehicles.indexWhere((v) => v.id == r.id);
        if (i < 0) {
          _vehicles.add(r);
          _activeId ??= r.id;
          // Back from the backup: no longer a removed vehicle.
          _removedIds.remove(r.id);
          changed = true;
        } else if (r.updatedAt.isAfter(_vehicles[i].updatedAt)) {
          _vehicles[i] = Vehicle(
            id: r.id,
            make: r.make,
            model: r.model,
            year: r.year,
            engine: r.engine,
            vin: _vehicles[i].vin,
            nickname: r.nickname,
            createdAt: r.createdAt,
            updatedAt: r.updatedAt,
          );
          changed = true;
        }
      }
      return changed;
    });
    return [
      for (final v in _vehicles)
        if (!remoteIds.contains(v.id) ||
            v.updatedAt.isAfter(
              remote.firstWhere((r) => r.id == v.id).updatedAt,
            ))
          v,
    ];
  }

  Future<void> setActive(String id) async {
    await _commit(() {
      _activeId = id;
      return true;
    });
  }
}

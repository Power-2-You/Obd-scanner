import 'package:flutter/foundation.dart';

import '../../core/errors/app_exception.dart';
import '../../storage/document_store.dart';
import '../../storage/serial_queue.dart';
import 'battery_test_result.dart';

/// Battery test results, kept only on this phone (one small document in the
/// app's [DocumentStore]), newest first. Nothing here is synced or sent
/// anywhere; every result can be deleted.
///
/// Each change re-reads the document before writing it, so two stores open
/// on the same [DocumentStore] (say, a screen and a garage card) never undo
/// each other's changes. A change is never written over results that
/// couldn't be read: if the read fails, the change fails and what is on the
/// phone stays as it was.
class BatteryTestStore extends ChangeNotifier {
  BatteryTestStore(this._store, {this.maxPerVehicle = 20});

  final DocumentStore _store;

  /// Older results beyond this many per vehicle are dropped.
  final int maxPerVehicle;

  static const key = 'battery_tests';

  /// Version of the on-disk layout.
  static const schemaVersion = 1;

  final SerialQueue _queue = SerialQueue();
  List<BatteryTestResult> _items = const [];
  bool _loaded = false;
  bool _readFailed = false;
  int _unreadable = 0;
  bool _disposed = false;

  bool get loaded => _loaded;

  /// The results on the phone couldn't be read on the last load, so [all]
  /// may be missing some. Nothing is written until a read succeeds.
  bool get readFailed => _readFailed;

  /// Saved entries this version of the app couldn't read on the last load or
  /// change. They are kept as they are – never dropped – and removed only
  /// with their vehicle, by [delete] with their id, or by [clearAll].
  int get unreadable => _unreadable;

  /// Every result, newest first.
  List<BatteryTestResult> get all => _items;

  /// Results for [vehicleId] (null: taken with no vehicle saved), newest
  /// first.
  List<BatteryTestResult> list(String? vehicleId) =>
      _items.where((r) => r.vehicleId == vehicleId).toList(growable: false);

  BatteryTestResult? latest(String? vehicleId) {
    for (final r in _items) {
      if (r.vehicleId == vehicleId) return r;
    }
    return null;
  }

  BatteryTestResult? byId(String id) {
    for (final r in _items) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Reads what is on the phone. If that fails, the results already shown
  /// stay, and [readFailed] says so.
  Future<void> load() => _queue.run(() async {
    try {
      final doc = await _read();
      _items = doc.results;
      _unreadable = doc.unreadable.length;
      _readFailed = false;
    } catch (_) {
      _readFailed = true;
    }
    _loaded = true;
    _notify();
  });

  /// Adds [result] (replacing one with the same id).
  Future<void> save(BatteryTestResult result) => _commit((items) {
    items
      ..removeWhere((r) => r.id == result.id)
      ..add(result);
  });

  Future<void> delete(String id) => _commit(
    (items) => items.removeWhere((r) => r.id == id),
    dropUnreadable: (raw) => raw['id'] == id,
  );

  /// Removes every result for [vehicleId] (the vehicle was deleted) – an
  /// entry this version can't read too, when it names that vehicle.
  Future<void> removeVehicle(String vehicleId) => _commit(
    (items) => items.removeWhere((r) => r.vehicleId == vehicleId),
    dropUnreadable: (raw) => raw['vehicleId'] == vehicleId,
  );

  /// Removes what is still kept for vehicles the person removed from the
  /// garage ([removedIds], `VehicleRepository.removedIds`) – left behind when
  /// removing them failed at the time, or the app closed in between. A
  /// vehicle still in the garage ([inGarage]) is never touched, and nor is
  /// one that is merely missing (never removed). Writes nothing when there
  /// is nothing to remove.
  Future<void> removeVehicles(
    Set<String> removedIds, {
    Set<String> inGarage = const {},
  }) async {
    final gone = removedIds.difference(inGarage);
    if (gone.isEmpty) return;
    if (_unreadable == 0 && !_items.any((r) => gone.contains(r.vehicleId))) {
      return;
    }
    await _commit(
      (items) => items.removeWhere((r) => gone.contains(r.vehicleId)),
      dropUnreadable: (raw) => gone.contains(raw['vehicleId']),
    );
  }

  /// Removes every result kept on this phone.
  Future<void> clearAll() => _queue.run(() async {
    await _store.delete(key);
    _items = const [];
    _unreadable = 0;
    _readFailed = false;
    _loaded = true;
    _notify();
  });

  /// Applies [change] to what is on the phone now and writes it back, with
  /// the entries this version can't read kept as they were (less any
  /// [dropUnreadable] picks). If the read or the write fails, nothing on the
  /// phone or in memory changes and the error goes to the caller.
  Future<void> _commit(
    void Function(List<BatteryTestResult> items) change, {
    bool Function(Map<Object?, Object?> raw)? dropUnreadable,
  }) => _queue.run(() async {
    final doc = await _read();
    final items = [...doc.results];
    change(items);
    final kept = _trim(items);
    final unreadable = [
      for (final raw in doc.unreadable)
        if (dropUnreadable == null || raw is! Map || !dropUnreadable(raw)) raw,
    ];
    await _store.write(key, {
      'schemaVersion': schemaVersion,
      'items': [for (final r in kept) r.toJson(), ...unreadable],
    });
    _items = kept;
    _unreadable = unreadable.length;
    _readFailed = false;
    _loaded = true;
    _notify();
  });

  /// Newest first, at most [maxPerVehicle] per vehicle.
  List<BatteryTestResult> _trim(List<BatteryTestResult> items) {
    items.sort((a, b) => b.testedAt.compareTo(a.testedAt));
    final kept = <BatteryTestResult>[];
    final perVehicle = <String?, int>{};
    for (final r in items) {
      final n = (perVehicle[r.vehicleId] ?? 0) + 1;
      perVehicle[r.vehicleId] = n;
      if (n <= maxPerVehicle) kept.add(r);
    }
    return List.unmodifiable(kept);
  }

  /// What is on the phone: the results this version can read, and every
  /// other entry exactly as it was saved, so one unreadable entry costs the
  /// user nothing else and a later version can still read it.
  ///
  /// A file the store found corrupt has already been set aside by it, and
  /// reads as empty. Any other failure to read – or a document laid out in a
  /// way this version doesn't know – is thrown, so nothing is ever written
  /// over results that are still there.
  Future<_Document> _read() async {
    Object? j;
    try {
      j = await _store.read(key);
    } on StorageException {
      j = null;
    }
    if (j == null) return const _Document([], []);
    if (j is! Map || j['items'] is! List) {
      throw const FormatException('Battery tests saved in an unknown layout');
    }
    final results = <BatteryTestResult>[];
    final unreadable = <Object?>[];
    for (final item in j['items'] as List) {
      try {
        if (item is! Map) throw const FormatException('Not an object');
        final j = Map<String, dynamic>.from(item);
        final result = BatteryTestResult.fromJson(j);
        if (BatteryTestResult.isFromCar(j)) results.add(result);
      } catch (_) {
        unreadable.add(item);
      }
    }
    results.sort((a, b) => b.testedAt.compareTo(a.testedAt));
    return _Document(List.unmodifiable(results), unreadable);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The battery test document as read: the results this version understands
/// and the entries it doesn't, kept as saved.
class _Document {
  const _Document(this.results, this.unreadable);

  final List<BatteryTestResult> results;
  final List<Object?> unreadable;
}

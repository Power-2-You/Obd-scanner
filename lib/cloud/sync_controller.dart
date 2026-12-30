import 'dart:async';

import 'package:flutter/foundation.dart';

import '../account/account_controller.dart';
import '../core/privacy/consent_repository.dart';
import '../history/diagnostic_report.dart';
import '../history/history_repository.dart';
import '../storage/document_store.dart';
import '../vehicle/vehicle.dart';
import '../vehicle/vehicle_repository.dart';
import 'cloud_gateway.dart';

enum SyncState { off, idle, syncing, error }

/// Offline-first backup. Local files stay the source of truth; this mirrors
/// them to the signed-in user's account when cloud backup is on.
///
/// * Vehicles: last-write-wins on `updatedAt`. VINs are never uploaded.
/// * Reports: insert-only mirror.
/// * Deletions are queued locally and replayed, so removing a vehicle on one
///   phone removes it on the others.
/// * Backup is one account's choice (see [ConsentRepository.bindAccount]):
///   on a shared phone, the next account to sign in starts with it off and has
///   to switch it on itself, so nothing of the previous account's garage is
///   uploaded for them silently.
class SyncController extends ChangeNotifier {
  SyncController({
    required this.account,
    required this.consent,
    required this.vehicles,
    required this.history,
    required this.gateway,
    required this.store,
    this.debounce = const Duration(seconds: 3),
  }) {
    // Backup is one person's choice: another account on a shared phone starts
    // with it off and has to opt in themselves.
    consent.bindAccount(uid: () => account.user?.id, changes: account);
    account.addListener(_onTrigger);
    consent.addListener(_onTrigger);
    vehicles.addListener(_onLocalChange);
    history.addListener(_onLocalChange);
  }

  final AccountController account;
  final ConsentRepository consent;
  final VehicleRepository vehicles;
  final HistoryRepository history;
  final CloudGateway gateway;
  final DocumentStore store;
  final Duration debounce;

  static const _key = 'sync_state';

  SyncState state = SyncState.off;
  DateTime? lastSyncedAt;
  String? error;

  Set<String> _knownVehicleIds = {};
  Set<String> _knownReportIds = {};
  Set<String> _syncedReportIds = {};
  final Set<String> _deletedVehicles = {};
  final Set<String> _deletedReports = {};
  String? _forUser;
  Timer? _timer;
  bool _running = false;
  bool _again = false;
  bool _disposed = false;

  bool get enabled =>
      gateway.isAvailable &&
      account.signedIn &&
      consent.allows(ConsentKind.cloudBackup);

  Future<void> load() async {
    try {
      final j = await store.read(_key);
      if (j is Map) {
        _forUser = j['user'] as String?;
        lastSyncedAt = DateTime.tryParse(j['lastSyncedAt'] as String? ?? '');
        _syncedReportIds = {...?(j['syncedReports'] as List?)?.cast<String>()};
        _deletedVehicles.addAll([...?(j['deletedVehicles'] as List?)?.cast()]);
        _deletedReports.addAll([...?(j['deletedReports'] as List?)?.cast()]);
      }
    } catch (_) {}
    _snapshotIds();
    state = enabled ? SyncState.idle : SyncState.off;
  }

  void _snapshotIds() {
    _knownVehicleIds = {for (final v in vehicles.vehicles) v.id};
    _knownReportIds = {for (final r in history.reports) r.id};
  }

  Future<void> _persist() => store.write(_key, {
    'user': _forUser,
    if (lastSyncedAt != null) 'lastSyncedAt': lastSyncedAt!.toIso8601String(),
    'syncedReports': _syncedReportIds.toList(),
    'deletedVehicles': _deletedVehicles.toList(),
    'deletedReports': _deletedReports.toList(),
  });

  void _onTrigger() {
    state = enabled
        ? (_running ? SyncState.syncing : SyncState.idle)
        : SyncState.off;
    _notify();
    if (enabled) _schedule(const Duration(milliseconds: 300));
  }

  void _onLocalChange() {
    // Detect deletions by diffing ids against the last snapshot.
    final v = {for (final x in vehicles.vehicles) x.id};
    final r = {for (final x in history.reports) x.id};
    _deletedVehicles.addAll(_knownVehicleIds.difference(v));
    _deletedReports.addAll(_knownReportIds.difference(r));
    _knownVehicleIds = v;
    _knownReportIds = r;
    if (_running) return; // our own merge is writing
    if (enabled) {
      _schedule(debounce);
    } else {
      // Queued deletions are only meaningful for a signed-in, opted-in user.
      _deletedVehicles.clear();
      _deletedReports.clear();
    }
  }

  void _schedule(Duration d) {
    _timer?.cancel();
    _timer = Timer(d, () => unawaited(syncNow()));
  }

  /// Runs a full two-way sync. Safe to call repeatedly.
  Future<void> syncNow() async {
    if (!enabled) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    state = SyncState.syncing;
    error = null;
    _notify();
    try {
      final uid = account.user!.id;
      if (_forUser != uid) {
        // A different account signed in on this phone: treat everything as
        // unsynced for them and forget the previous user's bookkeeping.
        _forUser = uid;
        _syncedReportIds = {};
        _deletedVehicles.clear();
        _deletedReports.clear();
      }

      // 1. Replay queued deletions.
      if (_deletedVehicles.isNotEmpty) {
        await gateway.deleteVehicles(_deletedVehicles.toList());
        _deletedVehicles.clear();
      }
      if (_deletedReports.isNotEmpty) {
        await gateway.deleteReports(_deletedReports.toList());
        _syncedReportIds.removeAll(_deletedReports);
        _deletedReports.clear();
      }

      // 2. Pull.
      final remoteVehicles = (await gateway.fetchVehicles())
          .map(_vehicleFromRow)
          .whereType<Vehicle>()
          .toList();
      final remoteReports = (await gateway.fetchReports())
          .map(_reportFromRow)
          .whereType<DiagnosticReport>()
          .toList();
      final newerLocal = await vehicles.mergeRemote(remoteVehicles);
      await history.mergeRemote(remoteReports);
      _syncedReportIds.addAll(remoteReports.map((r) => r.id));
      _snapshotIds();

      // 3. Push.
      await gateway.upsertVehicles([
        for (final v in newerLocal) _vehicleRow(v),
      ]);
      final unsynced = [
        for (final r in history.reports)
          if (!_syncedReportIds.contains(r.id)) r,
      ];
      await gateway.upsertReports([for (final r in unsynced) _reportRow(r)]);
      _syncedReportIds.addAll(unsynced.map((r) => r.id));

      lastSyncedAt = DateTime.now();
      state = SyncState.idle;
      await _persist();
    } catch (e) {
      state = SyncState.error;
      error = 'Backup paused – we will retry when you are back online.';
      if (kDebugMode) debugPrint('sync failed: $e');
      _schedule(const Duration(minutes: 2));
    } finally {
      _running = false;
      _notify();
      if (_again) {
        _again = false;
        _schedule(const Duration(seconds: 1));
      }
    }
  }

  /// Removes everything backed up for this account (keeps local data).
  Future<void> deleteCloudCopy() async {
    await gateway.deleteMine();
    _syncedReportIds = {};
    _deletedVehicles.clear();
    _deletedReports.clear();
    await _persist();
  }

  // ---------------------------------------------------------------- mapping

  @visibleForTesting
  static Map<String, Object?> vehicleRow(Vehicle v) => _vehicleRow(v);

  static Map<String, Object?> _vehicleRow(Vehicle v) => {
    'id': v.id,
    'make': v.make,
    'model': v.model,
    'year': v.year,
    'engine': v.engine,
    'nickname': v.nickname,
    'created_at': v.createdAt.toUtc().toIso8601String(),
    'updated_at': v.updatedAt.toUtc().toIso8601String(),
  };

  static Vehicle? _vehicleFromRow(Map<String, Object?> r) {
    try {
      return Vehicle(
        id: r['id']! as String,
        make: r['make'] as String? ?? '',
        model: r['model'] as String? ?? '',
        year: (r['year'] as num?)?.toInt(),
        engine: r['engine'] as String? ?? '',
        nickname: r['nickname'] as String? ?? '',
        createdAt: DateTime.parse(r['created_at']! as String).toLocal(),
        updatedAt: DateTime.parse(r['updated_at']! as String).toLocal(),
      );
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static Map<String, Object?> reportRow(DiagnosticReport r) => _reportRow(r);

  static Map<String, Object?> _reportRow(DiagnosticReport r) => {
    'id': r.id,
    'created_at': r.createdAt.toUtc().toIso8601String(),
    'is_simulated': false,
    'code_count': r.codeCount,
    'mil_on': r.milOn,
    'data': r.toJson(),
  };

  static DiagnosticReport? _reportFromRow(Map<String, Object?> r) {
    try {
      final data = Map<String, dynamic>.from(r['data']! as Map);
      if (!DiagnosticReport.isFromCar(data)) return null;
      return DiagnosticReport.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    consent.unbindAccount();
    account.removeListener(_onTrigger);
    consent.removeListener(_onTrigger);
    vehicles.removeListener(_onLocalChange);
    history.removeListener(_onLocalChange);
    super.dispose();
  }
}

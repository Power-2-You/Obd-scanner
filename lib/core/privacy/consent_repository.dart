import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../storage/document_store.dart';

/// What the user has agreed to share. Everything defaults to OFF and nothing
/// leaves the phone until the user switches it on.
///
/// Bump [policyVersion] whenever the meaning of a category changes so users
/// are asked again.
///
/// Version history (the evidence of what each version asked):
///  * 1 – backup: "Keep your garage and reports safe in your account and sync
///    them across your phones. Only you can read them, and VINs are never
///    uploaded."
///  * 2 – backup now says it includes profile details (name, postcode,
///    products and answers); the phone number is kept only for text messages.
///  * 3 – anonymous fault data no longer says "Demo scans are never sent.":
///    the app has no practice mode any more, so every scan is of a real car.
enum ConsentKind {
  /// Anonymous app usage and scanner-compatibility events (no personal data).
  usageAnalytics,

  /// Anonymous fault codes + vehicle make/model/year from *real* scans, no
  /// VIN, no account link.
  diagnosticContributions,

  /// Back up vehicles, reports and profile details to the user's account
  /// (needs sign-in). The choice belongs to the account that made it: another
  /// account on the same phone starts with backup off.
  cloudBackup,
}

class ConsentRepository extends ChangeNotifier {
  ConsentRepository(this._store);

  static const policyVersion = 3;
  static const _key = 'consent';
  static const _uuid = Uuid();

  final DocumentStore _store;
  final Map<ConsentKind, bool> _granted = {};
  bool decided = false;
  DateTime? decidedAt;

  /// Random per-install id. Not tied to the account, the phone, or the VIN, and
  /// regenerated when the user resets their data.
  String installId = _uuid.v4();
  bool loaded = false;

  /// The account that switched backup on. A phone can be shared, so the
  /// choice is only honoured for that account (see [bindAccount]).
  String? _backupUid;
  String? Function()? _accountUid;
  Listenable? _accountChanges;
  bool _lastBackup = false;

  bool allows(ConsentKind k) {
    final granted = _granted[k] ?? false;
    if (k != ConsentKind.cloudBackup || _accountUid == null) return granted;
    // Another account (or nobody) is signed in: the choice is not theirs.
    final uid = _accountUid!();
    return granted && uid != null && uid == _backupUid;
  }

  /// Ties the backup choice to the signed-in account. [uid] says who is signed
  /// in now and [changes] fires when that may have changed. Without this the
  /// choice is a plain per-install switch.
  void bindAccount({
    required String? Function() uid,
    required Listenable changes,
  }) {
    unbindAccount();
    _accountUid = uid;
    _accountChanges = changes..addListener(_onAccountChanged);
    _lastBackup = allows(ConsentKind.cloudBackup);
    // What other objects last read as "backup on" may now be wrong.
    if (_lastBackup != (_granted[ConsentKind.cloudBackup] ?? false)) {
      notifyListeners();
    }
  }

  void unbindAccount() {
    _accountChanges?.removeListener(_onAccountChanged);
    _accountChanges = null;
    _accountUid = null;
  }

  void _onAccountChanged() {
    final now = allows(ConsentKind.cloudBackup);
    if (now == _lastBackup) return;
    _lastBackup = now;
    notifyListeners();
  }

  @override
  void dispose() {
    unbindAccount();
    super.dispose();
  }

  final List<Future<void> Function()> _revokeHooks = [];

  /// Runs [hook] whenever [revokeAll] ("Stop all sharing") is used, so other
  /// kinds of consent (for example marketing contact, held by the customer
  /// profile) are withdrawn in the same step.
  void onRevokeAll(Future<void> Function() hook) => _revokeHooks.add(hook);

  Future<void> load() async {
    try {
      final j = await _store.read(_key);
      if (j is Map) {
        installId = j['installId'] as String? ?? installId;
        if (j['policyVersion'] == policyVersion) {
          decided = j['decided'] == true;
          decidedAt = DateTime.tryParse(j['decidedAt'] as String? ?? '');
          final g = j['granted'];
          if (g is Map) {
            for (final k in ConsentKind.values) {
              _granted[k] = g[k.name] == true;
            }
          }
          final owner = j['backupUid'];
          _backupUid = owner is String && owner.isNotEmpty ? owner : null;
        }
      }
    } catch (_) {
      // Unreadable consent == no consent.
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    _lastBackup = allows(ConsentKind.cloudBackup);
    await _store.write(_key, {
      'policyVersion': policyVersion,
      'installId': installId,
      'decided': decided,
      if (decidedAt != null) 'decidedAt': decidedAt!.toIso8601String(),
      // The raw switches, not [allows]: a backup choice that belongs to an
      // account that is not signed in right now must survive for its owner.
      'granted': {
        for (final k in ConsentKind.values) k.name: _granted[k] ?? false,
      },
      if (_backupUid != null) 'backupUid': _backupUid,
    });
    notifyListeners();
  }

  Future<void> set(ConsentKind kind, bool value) async {
    _granted[kind] = value;
    if (kind == ConsentKind.cloudBackup) {
      // Remember whose choice it is; switching it off frees it for anyone.
      _backupUid = value ? _accountUid?.call() : null;
    }
    decided = true;
    decidedAt = DateTime.now();
    await _save();
  }

  /// One-tap choice from the consent prompt.
  Future<void> setAll({required bool analytics, required bool contribute}) {
    _granted[ConsentKind.usageAnalytics] = analytics;
    _granted[ConsentKind.diagnosticContributions] = contribute;
    decided = true;
    decidedAt = DateTime.now();
    return _save();
  }

  /// Withdraws every consent and rotates the install id.
  Future<void> revokeAll() async {
    for (final k in ConsentKind.values) {
      _granted[k] = false;
    }
    _backupUid = null;
    installId = _uuid.v4();
    decided = true;
    decidedAt = DateTime.now();
    await _save();
    for (final hook in _revokeHooks) {
      try {
        await hook();
      } catch (_) {
        // One hook failing must not stop the others.
      }
    }
  }
}

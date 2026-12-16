import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../core/telemetry/telemetry.dart';
import 'account_user.dart';
import 'auth_service.dart';

/// UI-facing account state: who is signed in, and whether a request is
/// running.
class AccountController extends ChangeNotifier {
  AccountController(this._auth, {this.telemetry}) {
    user = _auth.currentUser;
    _sub = _auth.changes.listen((u) {
      user = u;
      _notify();
    });
  }

  final AuthService _auth;
  final Telemetry? telemetry;
  StreamSubscription<AccountUser?>? _sub;
  bool _disposed = false;

  AccountUser? user;
  bool busy = false;
  String? error;

  bool get available => _auth.isAvailable;
  bool get signedIn => user != null;

  Future<bool> _run(Future<void> Function() job) async {
    busy = true;
    error = null;
    _notify();
    try {
      await job();
      return true;
    } on AppException catch (e) {
      error = e.userMessage;
      return false;
    } finally {
      busy = false;
      user = _auth.currentUser;
      _notify();
    }
  }

  Future<bool> signIn(String email, String password) async {
    final ok = await _run(() => _auth.signIn(email, password));
    if (ok) telemetry?.count('account.sign_in');
    return ok;
  }

  /// Returns null on failure, otherwise what happened.
  Future<SignUpResult?> signUp(String email, String password) async {
    SignUpResult? result;
    final ok = await _run(() async {
      result = await _auth.signUp(email, password);
    });
    if (ok) telemetry?.count('account.sign_up');
    return ok ? result : null;
  }

  Future<bool> signOut() async {
    final ok = await _run(_auth.signOut);
    if (ok) telemetry?.count('account.sign_out');
    return ok;
  }

  Future<bool> sendPasswordReset(String email) =>
      _run(() => _auth.sendPasswordReset(email));
  Future<bool> deleteAccount() => _run(_auth.deleteAccount);

  void clearError() {
    if (error == null) return;
    error = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    super.dispose();
  }
}

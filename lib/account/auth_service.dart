import 'dart:async';

import '../core/config/app_config.dart';
import '../core/errors/app_exception.dart';
import 'account_user.dart';

enum SignUpResult { signedIn, confirmEmail }

/// Account provider. The app never needs one: guest mode is fully functional.
abstract interface class AuthService {
  /// False when no backend is configured (offline/guest-only build).
  bool get isAvailable;
  AccountUser? get currentUser;
  Stream<AccountUser?> get changes;

  Future<SignUpResult> signUp(String email, String password);
  Future<void> signIn(String email, String password);
  Future<void> signOut();
  Future<void> sendPasswordReset(String email);

  /// Permanently deletes the account and all cloud data (server side).
  ///
  /// [marketingPhone] is the person's mobile number, passed only when they
  /// once agreed to text messages. It lets the server stop the texts even when
  /// its own copy has no number. Throws, with nothing deleted, when marketing
  /// could not be stopped.
  Future<void> deleteAccount({String? marketingPhone});
}

/// Used when no backend is configured.
class OfflineAuthService implements AuthService {
  const OfflineAuthService();

  /// The screens never offer account actions in this build; this is only
  /// a safety net, so it states the fact and promises nothing.
  static const message =
      'Accounts aren’t available – everything is kept on this phone.';
  static const _msg = AccountException(message);

  @override
  bool get isAvailable => false;
  @override
  AccountUser? get currentUser => null;
  @override
  Stream<AccountUser?> get changes => const Stream.empty();
  @override
  Future<SignUpResult> signUp(String email, String password) async =>
      throw _msg;
  @override
  Future<void> signIn(String email, String password) async => throw _msg;
  @override
  Future<void> signOut() async {}
  @override
  Future<void> sendPasswordReset(String email) async => throw _msg;
  @override
  Future<void> deleteAccount({String? marketingPhone}) async => throw _msg;
}

/// Whether [AppConfig] has what the cloud features need.
bool get cloudAvailable => AppConfig.cloudConfigured;

import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../core/errors/app_exception.dart';
import 'account_user.dart';
import 'auth_service.dart';

/// Supabase email/password accounts.
class SupabaseAuthService implements AuthService {
  SupabaseAuthService(this._client, {this.timeout = defaultTimeout});

  /// How long a sign-in or account call may take before the person is told
  /// the server took too long (instead of the system's minute-plus wait).
  static const Duration defaultTimeout = Duration(seconds: 20);

  final sb.SupabaseClient _client;
  final Duration timeout;

  sb.GoTrueClient get _auth => _client.auth;

  AccountUser? _map(sb.User? u) => u == null
      ? null
      : AccountUser(
          id: u.id,
          email: u.email ?? '',
          createdAt: DateTime.tryParse(u.createdAt),
        );

  @override
  bool get isAvailable => true;

  @override
  AccountUser? get currentUser => _map(_auth.currentUser);

  @override
  Stream<AccountUser?> get changes =>
      _auth.onAuthStateChange.map((e) => _map(e.session?.user));

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run().timeout(timeout);
    } on sb.AuthException catch (e) {
      throw AccountException(_friendly(e), detail: e.message);
    } on TimeoutException {
      throw const AccountException('The server took too long. Try again.');
    } catch (e) {
      if (e is AccountException) rethrow;
      throw AccountException(
        'Could not reach the server. Check your connection and try again.',
        detail: '$e',
      );
    }
  }

  static String _friendly(sb.AuthException e) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return 'Wrong email or password.';
    if (m.contains('already registered') || m.contains('already exists')) {
      return 'An account with that email already exists. Try signing in.';
    }
    if (m.contains('email not confirmed')) {
      return 'Confirm your email first – check your inbox for the link.';
    }
    if (m.contains('password') && m.contains('characters')) {
      return 'Choose a longer password (at least 8 characters).';
    }
    if (m.contains('rate limit') || e.statusCode == '429') {
      return 'Too many attempts. Wait a minute and try again.';
    }
    return 'Something went wrong. Please try again.';
  }

  @override
  Future<SignUpResult> signUp(String email, String password) =>
      _guard(() async {
        final r = await _auth.signUp(email: email.trim(), password: password);
        return r.session != null
            ? SignUpResult.signedIn
            : SignUpResult.confirmEmail;
      });

  @override
  Future<void> signIn(String email, String password) => _guard(
    () => _auth.signInWithPassword(email: email.trim(), password: password),
  );

  @override
  Future<void> signOut() => _guard(() => _auth.signOut());

  @override
  Future<void> sendPasswordReset(String email) =>
      _guard(() => _auth.resetPasswordForEmail(email.trim()));

  /// Asks the `delete-account` function (it reads who is asking from the
  /// sign-in token) to stop marketing and then delete the account. A 2xx
  /// answer means it is gone; anything else means nothing was deleted.
  @override
  Future<void> deleteAccount({String? marketingPhone}) => _guard(() async {
    final sb.FunctionResponse res;
    try {
      res = await _client.functions.invoke(
        'delete-account',
        body: marketingPhone == null ? null : {'phone': marketingPhone},
      );
    } on sb.FunctionException catch (e) {
      throw deleteFailure(e.status, e.details);
    }
    if (res.status < 200 || res.status >= 300) {
      throw deleteFailure(res.status, res.data);
    }
    // The account no longer exists, so only the local session is left to
    // remove. A hiccup here must not turn a deletion into an error.
    try {
      await _auth.signOut(scope: sb.SignOutScope.local);
    } catch (_) {}
  });

  /// What to tell the person when deletion did not happen. [details] is what
  /// the function answered with.
  static AccountException deleteFailure(int status, Object? details) {
    final marketing =
        details is Map && details['error'] == 'marketing_withdrawal_failed';
    if (status == 502 && marketing) {
      return const AccountException(
        'We could not turn off your marketing messages just now, so your '
        'account has not been deleted and your data is still here. Please try '
        'again in a moment.',
        detail: 'marketing_withdrawal_failed',
      );
    }
    if (status == 401) {
      return const AccountException(
        'Please sign in again, then try deleting your account.',
        detail: 'unauthorised',
      );
    }
    if (status == 0) {
      return const AccountException(
        'Could not reach the server. Check your connection and try again.',
      );
    }
    return AccountException(
      'We could not delete your account just now. Please try again or '
      'contact support.',
      detail: 'delete-account $status',
    );
  }
}

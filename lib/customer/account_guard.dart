import '../account/account_user.dart';
import '../account/auth_service.dart';
import 'customer_repository.dart';
import 'customer_sync.dart';

/// Wraps the real [AuthService] so that leaving an account never leaves a
/// marketing consent behind on the server:
///
///  * Before sign-out, any consent record still waiting on this phone is sent
///    (best effort, a few seconds at most). Whatever could not be sent stays
///    queued under this account and goes out the next time it signs in, even if
///    someone else signs in on this phone in between. The Account screen tells
///    the person first (see `CustomerSync.hasPendingWork`).
///  * Before account deletion, every marketing consent is withdrawn and that
///    withdrawal is sent, so Klaviyo stops emailing and texting. The server is
///    the authority though: it stops marketing itself (using the mobile number
///    handed to it when text messages were agreed to) and refuses to delete
///    anything if it could not, so a deletion that returns normally means the
///    marketing is stopped. When it refuses, the account, the signed-in state
///    and everything on this phone are left as they were.
///
/// Everything else passes straight through.
class CustomerAccountGuard implements AuthService {
  CustomerAccountGuard(this._inner);

  final AuthService _inner;
  CustomerRepository? _customer;
  CustomerSync? _sync;

  /// Connects the guard once the customer services exist. Until then it is a
  /// plain pass-through.
  void bind({
    required CustomerRepository customer,
    required CustomerSync sync,
  }) {
    _customer = customer;
    _sync = sync;
  }

  @override
  bool get isAvailable => _inner.isAvailable;
  @override
  AccountUser? get currentUser => _inner.currentUser;
  @override
  Stream<AccountUser?> get changes => _inner.changes;

  @override
  Future<SignUpResult> signUp(String email, String password) =>
      _inner.signUp(email, password);
  @override
  Future<void> signIn(String email, String password) =>
      _inner.signIn(email, password);
  @override
  Future<void> sendPasswordReset(String email) =>
      _inner.sendPasswordReset(email);

  @override
  Future<void> signOut() async {
    await _sync?.flushBeforeLeaving();
    await _inner.signOut();
  }

  @override
  Future<void> deleteAccount({String? marketingPhone}) async {
    final customer = _customer;
    var phone = marketingPhone;
    if (customer != null) {
      phone ??= customer.smsWithdrawalPhone;
      await customer.withdrawAllMarketing();
      // Best effort: if this does not get through, the server still has to
      // stop the marketing before it deletes (and says so if it cannot).
      await _sync?.flushBeforeLeaving();
    }
    // Throws when nothing was deleted.
    await _inner.deleteAccount(marketingPhone: phone);
    await customer?.accountDeleted();
  }
}

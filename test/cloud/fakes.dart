import 'dart:async';

import 'package:my_garage_hero_iq/account/account_user.dart';
import 'package:my_garage_hero_iq/account/auth_service.dart';
import 'package:my_garage_hero_iq/cloud/cloud_gateway.dart';
import 'package:my_garage_hero_iq/core/errors/app_exception.dart';

class FakeCloud implements CloudGateway {
  final events = <Map<String, Object?>>[];
  final contributions = <Map<String, Object?>>[];
  final vehicles = <String, Map<String, Object?>>{};
  final reports = <String, Map<String, Object?>>{};

  /// The signed-in user's customer row, owned products and consent log.
  Map<String, Object?>? customer;
  final ownedProducts = <String, Map<String, Object?>>{};
  final consentLog = <Map<String, Object?>>[];

  /// Every edge function call, in order.
  final functionCalls = <({String name, Map<String, Object?> body})>[];

  /// Answers edge function calls; defaults to `200 {ok: true}`.
  FunctionResult Function(String name, Map<String, Object?> body)? onInvoke;
  bool failing = false;

  void _check() {
    if (failing) throw Exception('offline');
  }

  @override
  bool get isAvailable => true;
  @override
  Future<void> insertEvents(List<Map<String, Object?>> rows) async {
    _check();
    events.addAll(rows);
  }

  @override
  Future<void> insertContribution(Map<String, Object?> row) async {
    _check();
    contributions.add(row);
  }

  @override
  Future<List<Map<String, Object?>>> fetchVehicles() async {
    _check();
    return vehicles.values.toList();
  }

  @override
  Future<void> upsertVehicles(List<Map<String, Object?>> rows) async {
    _check();
    for (final r in rows) {
      vehicles[r['id']! as String] = r;
    }
  }

  @override
  Future<void> deleteVehicles(List<String> ids) async {
    _check();
    ids.forEach(vehicles.remove);
  }

  @override
  Future<List<Map<String, Object?>>> fetchReports() async {
    _check();
    return reports.values.toList();
  }

  @override
  Future<void> upsertReports(List<Map<String, Object?>> rows) async {
    _check();
    for (final r in rows) {
      reports[r['id']! as String] = r;
    }
  }

  @override
  Future<void> deleteReports(List<String> ids) async {
    _check();
    ids.forEach(reports.remove);
  }

  @override
  Future<Map<String, Object?>?> fetchCustomer() async {
    _check();
    return customer;
  }

  @override
  Future<void> upsertCustomer(Map<String, Object?> row) async {
    _check();
    customer = {...?customer, ...row};
  }

  @override
  Future<List<Map<String, Object?>>> fetchOwnedProducts() async {
    _check();
    return ownedProducts.values.toList();
  }

  @override
  Future<void> upsertOwnedProducts(List<Map<String, Object?>> rows) async {
    _check();
    for (final r in rows) {
      ownedProducts[r['id']! as String] = r;
    }
  }

  @override
  Future<void> deleteOwnedProducts(List<String> ids) async {
    _check();
    ids.forEach(ownedProducts.remove);
  }

  @override
  Future<void> deleteCustomerData() async {
    _check();
    customer = null;
    ownedProducts.clear();
  }

  @override
  Future<List<Map<String, Object?>>> fetchConsentLog() async {
    _check();
    return List.of(consentLog);
  }

  @override
  Future<void> appendConsentLog(List<Map<String, Object?>> rows) async {
    _check();
    for (final r in rows) {
      final duplicate = consentLog.any(
        (e) =>
            e['kind'] == r['kind'] &&
            e['at'] == r['at'] &&
            e['granted'] == r['granted'],
      );
      if (!duplicate) consentLog.add(r);
    }
  }

  @override
  Future<FunctionResult> invokeFunction(
    String name,
    Map<String, Object?> body,
  ) async {
    if (failing) return FunctionResult.unreachable;
    functionCalls.add((name: name, body: body));
    return onInvoke?.call(name, body) ??
        const FunctionResult(200, {'ok': true});
  }

  @override
  Future<Map<String, Object?>> exportMine() async => {
    'vehicles': vehicles.values.toList(),
    'reports': reports.values.toList(),
    'customer': customer,
    'owned_products': ownedProducts.values.toList(),
    'consent_log': List.of(consentLog),
  };

  @override
  Future<void> deleteMine() async {
    vehicles.clear();
    reports.clear();
    customer = null;
    ownedProducts.clear();
  }
}

class FakeAuth implements AuthService {
  FakeAuth({this.requireConfirmation = false, this.userId = 'user-1'});
  final bool requireConfirmation;
  final String userId;
  AccountUser? _user;
  final _ctl = StreamController<AccountUser?>.broadcast();
  bool deleted = false;

  @override
  bool get isAvailable => true;
  @override
  AccountUser? get currentUser => _user;
  @override
  Stream<AccountUser?> get changes => _ctl.stream;

  void _set(AccountUser? u) {
    _user = u;
    _ctl.add(u);
  }

  /// Signs a user in directly (for tests that need a second account).
  void signedInAs(String id, String email) =>
      _set(AccountUser(id: id, email: email));

  @override
  Future<SignUpResult> signUp(String email, String password) async {
    if (email.startsWith('taken')) {
      throw const AccountException(
        'An account with that email already exists.',
      );
    }
    if (requireConfirmation) return SignUpResult.confirmEmail;
    _set(AccountUser(id: userId, email: email));
    return SignUpResult.signedIn;
  }

  @override
  Future<void> signIn(String email, String password) async {
    if (password != 'correct-horse') {
      throw const AccountException('Wrong email or password.');
    }
    _set(AccountUser(id: userId, email: email));
  }

  @override
  Future<void> signOut() async => _set(null);
  @override
  Future<void> sendPasswordReset(String email) async {}

  /// When set, the next [deleteAccount] fails with it and deletes nothing (the
  /// server's 502 "could not stop marketing" answer, for example).
  AccountException? failDelete;

  /// The mobile number the last [deleteAccount] was given.
  String? deletePhone;

  @override
  Future<void> deleteAccount({String? marketingPhone}) async {
    deletePhone = marketingPhone;
    final failure = failDelete;
    if (failure != null) throw failure;
    deleted = true;
    _set(null);
  }
}

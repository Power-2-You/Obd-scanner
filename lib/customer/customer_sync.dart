import 'dart:async';

import 'package:flutter/foundation.dart';

import '../account/account_controller.dart';
import '../cloud/cloud_gateway.dart';
import '../core/privacy/consent_repository.dart';
import '../storage/document_store.dart';
import 'customer_merge.dart';
import 'customer_models.dart';
import 'customer_repository.dart';

enum CustomerSyncState { off, idle, syncing, error }

/// How the models map to the Supabase tables in
/// `backend/supabase/migrations/20261026010000_customer_profile.sql`.
abstract final class CustomerRows {
  static String _iso(DateTime d) => d.toUtc().toIso8601String();

  /// The account's copy of the profile. The phone number is part of it only
  /// while the person has agreed to text messages: that is the one thing it is
  /// for (see the migration), so backup alone never uploads it.
  static Map<String, Object?> customer(CustomerProfile p, {String? email}) => {
    'first_name': p.firstName,
    'last_name': p.lastName,
    'phone': p.phone != null && p.consents.marketingSms.granted
        ? CustomerValidation.phone(p.phone!)
        : null,
    'email': (email ?? p.email)?.toLowerCase(),
    'state': p.state?.code,
    'postcode': p.postcode,
    'answers': {
      for (final a in p.answers.values)
        a.questionId: {'values': a.values, 'answered_at': _iso(a.answeredAt)},
    },
    'updated_at': _iso(p.updatedAt),
  };

  /// Details and answers only; products and consents come from their own
  /// tables.
  static CustomerProfile? profile(Map<String, Object?> r) {
    try {
      final answers = <String, ProfileAnswer>{};
      final raw = r['answers'];
      if (raw is Map) {
        for (final e in raw.entries) {
          final v = e.value;
          if (v is! Map) continue;
          final a = ProfileAnswer.fromJson({
            'values': v['values'],
            'answeredAt': v['answered_at'],
          }, questionId: '${e.key}');
          if (a != null) answers[a.questionId] = a;
        }
      }
      return CustomerProfile.fromJson({
        'firstName': r['first_name'],
        'lastName': r['last_name'],
        'phone': r['phone'],
        'email': r['email'],
        'state': r['state'],
        'postcode': r['postcode'],
        'updatedAt': r['updated_at'],
      }).copyWith(answers: answers);
    } catch (_) {
      return null;
    }
  }

  static Map<String, Object?> product(OwnedProduct p) {
    final d = p.purchaseDate;
    return {
      'id': p.id,
      'product_handle': p.productHandle,
      'product_name': p.productName,
      'serial_number': p.serialNumber,
      'purchase_date': d == null
          ? null
          : '${d.year.toString().padLeft(4, '0')}-'
                '${d.month.toString().padLeft(2, '0')}-'
                '${d.day.toString().padLeft(2, '0')}',
      'purchased_from': p.purchasedFrom.wire,
      'order_number': p.orderNumber,
      'registered_at': _iso(p.registeredAt),
      'updated_at': _iso(p.updatedAt),
    };
  }

  static OwnedProduct? productFrom(Map<String, Object?> r) =>
      OwnedProduct.fromJson({
        'id': r['id'],
        'productHandle': r['product_handle'],
        'productName': r['product_name'],
        'serialNumber': r['serial_number'],
        'purchaseDate': r['purchase_date'],
        'purchasedFrom': r['purchased_from'],
        'orderNumber': r['order_number'],
        'registeredAt': r['registered_at'],
        'updatedAt': r['updated_at'],
      });

  static Map<String, Object?> consent(ConsentEvent e) => {
    'kind': e.kind.wire,
    'granted': e.record.granted,
    'text_version': e.record.textVersion < 1 ? 1 : e.record.textVersion,
    'channel': e.record.channel.isEmpty ? 'app' : e.record.channel,
    'at': _iso(e.record.at!),
  };

  static ConsentEvent? consentFrom(Map<String, Object?> r, {String? uid}) {
    final kind = CommunicationKind.fromWire(r['kind']);
    final at = r['at'] is String ? DateTime.tryParse(r['at']! as String) : null;
    if (kind == null || at == null) return null;
    return ConsentEvent(
      id: 'remote-${kind.wire}-${at.microsecondsSinceEpoch}',
      kind: kind,
      record: ConsentRecord(
        granted: r['granted'] == true,
        at: at.toLocal(),
        textVersion: (r['text_version'] as num?)?.toInt() ?? 0,
        channel: r['channel'] is String ? r['channel']! as String : '',
      ),
      uid: uid,
      sent: true,
    );
  }
}

/// Keeps the customer's profile and consent records in step with their
/// account, and tells Klaviyo (through the `sync-customer` edge function)
/// when consent changes.
///
/// What leaves the phone, and when:
///
///  * Guests: nothing. (Email sign-ups go through `LeadService`.)
///  * Signed in, account backup OFF: only communication-consent records, plus
///    (inside the `sync-customer` request, never stored on the server) the
///    first name and, if text messages were ever agreed to, the phone number,
///    so a yes can be honoured and a withdrawal always reaches the server.
///  * Signed in, account backup ON: also the profile and registered products,
///    merged both ways (see `CustomerMerge`). The phone number is left out
///    unless text messages were agreed to.
///
/// Everything is offline-first: failures are retried with backoff and never
/// block the UI.
class CustomerSync extends ChangeNotifier {
  CustomerSync({
    required this.account,
    required this.consent,
    required this.customer,
    required this.gateway,
    required this.store,
    this.debounce = const Duration(seconds: 3),
    this.settle = const Duration(milliseconds: 300),
    this.backoff = const [
      Duration(seconds: 5),
      Duration(seconds: 30),
      Duration(minutes: 2),
      Duration(minutes: 10),
      Duration(hours: 1),
    ],
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _backup = consent.allows(ConsentKind.cloudBackup);
    _detailsRev = customer.detailsRevision;
    _productRev = customer.productRevision;
    _consentRev = customer.consentRevision;
    account.addListener(_onAccount);
    consent.addListener(_onConsent);
    customer.addListener(_onCustomer);
    _onAccount();
  }

  final AccountController account;
  final ConsentRepository consent;
  final CustomerRepository customer;
  final CloudGateway gateway;
  final DocumentStore store;

  /// Wait after a local edit before syncing, so typing is not a request.
  final Duration debounce;

  /// Wait after a sign-in or a consent change before syncing. Short, because
  /// those should reach the server promptly.
  final Duration settle;

  /// Delays between retries; the last one repeats.
  final List<Duration> backoff;
  final DateTime Function() _clock;

  static const _key = 'customer_sync';
  static const _klaviyoFunction = 'sync-customer';

  CustomerSyncState state = CustomerSyncState.off;
  DateTime? lastSyncedAt;
  String? error;

  String? _linkedUid;
  bool _backup = false;
  int _detailsRev = 0;
  int _productRev = 0;
  int _consentRev = 0;
  bool _applying = false;

  // A request to tell Klaviyo is "open" while requested != done.
  int _klaviyoRequested = 0;
  int _klaviyoDone = 0;

  int _failures = 0;
  Timer? _timer;
  DateTime? _dueAt;
  Future<void>? _current;
  bool _again = false;
  bool _disposed = false;

  /// Signed in on a build that has a backend.
  bool get active => gateway.isAvailable && account.signedIn;

  /// The profile and products sync too (account backup is on).
  bool get profileSyncEnabled =>
      active && consent.allows(ConsentKind.cloudBackup);

  /// Something is waiting to reach the server.
  bool get hasPendingWork {
    final uid = account.user?.id;
    if (uid == null) return false;
    return _klaviyoDirty || customer.unsentConsentEvents(uid).isNotEmpty;
  }

  bool get _klaviyoDirty => _klaviyoRequested != _klaviyoDone;

  // ------------------------------------------------------------------- load --

  Future<void> load() async {
    try {
      final j = await store.read(_key);
      if (j is Map) {
        lastSyncedAt = DateTime.tryParse(j['lastSyncedAt'] as String? ?? '')
            ?.toLocal();
        if (j['klaviyoDirty'] == true && j['user'] == account.user?.id) {
          _klaviyoRequested = 1;
          _klaviyoDone = 0;
        }
      }
    } catch (_) {}
    _updateState();
  }

  Future<void> _persist() async {
    try {
      await store.write(_key, {
        'user': account.user?.id,
        'klaviyoDirty': _klaviyoDirty,
        if (lastSyncedAt != null)
          'lastSyncedAt': lastSyncedAt!.toUtc().toIso8601String(),
      });
    } catch (_) {}
  }

  // --------------------------------------------------------------- triggers --

  void _onAccount() {
    final uid = account.user?.id;
    if (uid == _linkedUid) {
      _updateState();
      return;
    }
    _linkedUid = uid;
    unawaited(_linked());
  }

  Future<void> _linked() async {
    final user = account.user;
    final reset = await customer.linkAccount(
      userId: user?.id,
      email: user?.email,
    );
    if (reset) {
      _klaviyoRequested = _klaviyoDone = 0;
      _failures = 0;
      await _persist();
    }
    _syncRevisions();
    _updateState();
    if (active) _schedule(settle);
  }

  void _onConsent() {
    final backup = consent.allows(ConsentKind.cloudBackup);
    if (backup == _backup) return;
    _backup = backup;
    _updateState();
    if (!active) return;
    // Switching backup off must also stop personalised data being used.
    if (!backup && customer.consents.anyRecorded) requestKlaviyoSync();
    _schedule(settle);
  }

  void _onCustomer() {
    if (_applying) return;
    final details = customer.detailsRevision != _detailsRev;
    final products = customer.productRevision != _productRev;
    final consents = customer.consentRevision != _consentRev;
    _syncRevisions();
    if (!active || !(details || products || consents)) return;
    if (consents) {
      // Consent changes go first, immediately.
      _schedule(settle);
    } else {
      if (customer.consents.anyGranted) _markKlaviyo();
      if (profileSyncEnabled || customer.consents.anyGranted) {
        _schedule(debounce);
      }
    }
  }

  void _syncRevisions() {
    _detailsRev = customer.detailsRevision;
    _productRev = customer.productRevision;
    _consentRev = customer.consentRevision;
  }

  void _updateState() {
    final next = !active
        ? CustomerSyncState.off
        : (_current != null
              ? CustomerSyncState.syncing
              : (error != null
                    ? CustomerSyncState.error
                    : CustomerSyncState.idle));
    if (next == state) return;
    state = next;
    _notify();
  }

  void _schedule(Duration d) {
    final due = _clock().add(d);
    if (_timer != null && _dueAt != null && !_dueAt!.isAfter(due)) return;
    _timer?.cancel();
    _dueAt = due;
    _timer = Timer(d, () {
      _timer = null;
      _dueAt = null;
      unawaited(syncNow());
    });
  }

  /// Asks Klaviyo to be told about this customer's current consent and
  /// profile. Returns immediately; retries with backoff until it works.
  void requestKlaviyoSync() {
    _markKlaviyo();
    if (active) _schedule(settle);
  }

  void _markKlaviyo() {
    _klaviyoRequested++;
    unawaited(_persist());
  }

  // ------------------------------------------------------------------- sync --

  /// Does everything that is waiting: consent records first, then the profile
  /// (if backup is on), then Klaviyo. Safe to call repeatedly; overlapping
  /// calls are folded into one more run.
  Future<void> syncNow() {
    if (!active) return Future.value();
    final running = _current;
    if (running != null) {
      _again = true;
      return running;
    }
    final run = _run().whenComplete(() {
      _current = null;
      if (_again) {
        _again = false;
        _schedule(settle);
      }
      _updateState();
      _notify();
    });
    _current = run;
    _updateState();
    return run;
  }

  Future<void> _run() async {
    final uid = account.user?.id;
    if (uid == null) return;
    // Each step runs even if an earlier one failed, so a problem with (say)
    // the profile table can never hold back a consent withdrawal.
    Object? problem;
    var recordsDelivered = true;
    try {
      await _pushConsents(uid);
    } catch (e) {
      problem ??= e;
      recordsDelivered = false;
    }
    try {
      await _pullConsents(uid);
    } catch (e) {
      problem ??= e;
    }
    if (profileSyncEnabled) {
      try {
        await _syncProfile();
      } catch (e) {
        problem ??= e;
      }
    }
    if (_klaviyoDirty && recordsDelivered) {
      try {
        await _tellKlaviyo();
      } catch (e) {
        problem ??= e;
      }
    }

    if (problem == null) {
      lastSyncedAt = _clock();
      error = null;
      _failures = 0;
      await _persist();
    } else {
      error = 'Your details will sync when you are back online.';
      _failures++;
      _schedule(backoff[(_failures - 1).clamp(0, backoff.length - 1)]);
      if (kDebugMode) {
        debugPrint('customer sync failed: ${problem.runtimeType}');
      }
    }
  }

  Future<void> _pullConsents(String uid) async {
    final rows = await gateway.fetchConsentLog();
    final events = [
      for (final r in rows) ?CustomerRows.consentFrom(r, uid: uid),
    ];
    _applying = true;
    Future<void> merged;
    try {
      merged = customer.mergeRemoteConsents(events);
    } finally {
      _applying = false;
    }
    await merged;
    _syncRevisions();
  }

  Future<void> _pushConsents(String uid) async {
    final unsent = customer.unsentConsentEvents(uid);
    if (unsent.isEmpty) return;
    await gateway.appendConsentLog([
      for (final e in unsent) CustomerRows.consent(e),
    ]);
    // The server now has new records, so Klaviyo has to hear about them.
    _klaviyoRequested++;
    await _persist();
    await customer.markConsentEventsSent(unsent.map((e) => e.id));
  }

  Future<void> _syncProfile() async {
    if (customer.cloudWipePending) {
      await gateway.deleteCustomerData();
      await customer.ackProductDeletes(customer.deletedProductIds);
      await customer.ackCloudWipe();
    }
    final deleted = customer.deletedProductIds;
    if (deleted.isNotEmpty) {
      await gateway.deleteOwnedProducts(deleted.toList());
      await customer.ackProductDeletes(deleted);
    }

    final row = await gateway.fetchCustomer();
    final remoteProducts = [
      for (final r in await gateway.fetchOwnedProducts())
        ?CustomerRows.productFrom(r),
    ];

    _applying = true;
    final CustomerMergeResult result;
    try {
      result = customer.mergeRemote(
        remote: row == null ? null : CustomerRows.profile(row),
        remoteProducts: remoteProducts,
      );
    } finally {
      _applying = false;
    }
    _syncRevisions();

    // A number saved by an earlier version, or kept after text messages were
    // turned off, is cleared from the account's copy.
    final staleNumber =
        row?['phone'] != null && !customer.consents.marketingSms.granted;
    if (result.pushDetails || staleNumber) {
      await gateway.upsertCustomer(
        CustomerRows.customer(result.profile, email: customer.email),
      );
    }
    if (result.pushProducts.isNotEmpty) {
      await gateway.upsertOwnedProducts([
        for (final p in result.pushProducts) CustomerRows.product(p),
      ]);
    }
    await customer.setSyncedProducts(result.profile.products.map((p) => p.id));
    await customer.settleAnswers(result.profile.answers.values);
  }

  Future<void> _tellKlaviyo() async {
    final started = _klaviyoRequested;
    final res = await gateway.invokeFunction(_klaviyoFunction, _klaviyoBody());
    if (!res.ok && res.status != 400 && res.status != 422) {
      // Offline, rate limited, not deployed yet, signed out for a moment…
      // keep the request open and try again.
      throw StateError('sync-customer ${res.status}');
    }
    // Accepted, or refused as malformed (retrying would not help).
    _klaviyoDone = started;
    await _persist();
  }

  /// What the edge function is told besides who is asking (which it reads
  /// from the sign-in token). In `full` mode it reads the profile from the
  /// account; in `minimal` mode it only has what is here.
  Map<String, Object?> _klaviyoBody() {
    final p = customer.profile;
    final c = customer.consents;
    final phone = CustomerValidation.phone(p.phone ?? '');
    return {
      'mode': profileSyncEnabled ? 'full' : 'minimal',
      if (c.anyGranted && p.hasName) 'first_name': p.firstName,
      if (c.marketingSms.isRecorded && phone != null) 'phone': phone,
    };
  }

  /// Before signing out or deleting the account: gets pending consent records
  /// and the Klaviyo update to the server, waiting at most [timeout].
  /// Returns true when nothing is left waiting.
  Future<bool> flushBeforeLeaving({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (!active || !hasPendingWork) return true;
    try {
      await _flush().timeout(timeout);
    } catch (_) {}
    return !hasPendingWork;
  }

  Future<void> _flush() async {
    for (var i = 0; i < 3 && hasPendingWork; i++) {
      final running = _current;
      if (running != null) {
        await running;
        if (!hasPendingWork) return;
      }
      await syncNow();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    account.removeListener(_onAccount);
    consent.removeListener(_onConsent);
    customer.removeListener(_onCustomer);
    super.dispose();
  }
}

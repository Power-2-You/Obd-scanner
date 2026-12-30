import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/telemetry/telemetry.dart';
import '../storage/document_store.dart';
import 'customer_merge.dart';
import 'customer_models.dart';
import 'profile_questions.dart';
import 'profile_step.dart';

/// What happened when a communication consent was changed.
enum ConsentOutcome {
  /// A new record was written.
  applied,

  /// Already in that state; nothing written.
  unchanged,

  /// Marketing consent is recorded against an account, so it needs sign-in.
  needsAccount,

  /// Email marketing needs an email address.
  needsEmail,

  /// Text messages need a valid mobile number first.
  needsPhone,
}

enum DetailsField { firstName, lastName, phone, email, postcode }

/// The result of saving details. Nothing is saved when [errors] is not empty.
class DetailsResult {
  const DetailsResult(this.errors);
  final Map<DetailsField, String> errors;
  bool get saved => errors.isEmpty;
}

/// The customer's profile, kept on the phone first.
///
/// Nothing here leaves the phone by itself: [CustomerSync] sends the profile
/// only for a signed-in person who has switched on account backup, and sends
/// consent records only for the account that made them. Guests can fill in
/// everything locally and nothing is uploaded.
class CustomerRepository extends ChangeNotifier {
  CustomerRepository(this._store, {this.telemetry, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const _key = 'customer_profile';
  static const _uuid = Uuid();
  static const maxProducts = 20;
  static const _maxEvents = 200;
  static const _maxDeleted = 200;

  final DocumentStore _store;
  final Telemetry? telemetry;
  final DateTime Function() _clock;

  CustomerProfile _profile = CustomerProfile.empty;
  final List<ConsentEvent> _events = [];
  final Map<String, DateTime> _snoozedUntil = {};
  final Set<String> _moments = {};
  final Set<String> _deletedProducts = {};
  final Set<String> _syncedProducts = {};

  // Answers taken back on this phone (with when) that the account may still
  // hold, and the answers the account held at the last sync (with their
  // time). Together they let a retracted answer stay retracted across phones.
  final Map<String, DateTime> _clearedAnswers = {};
  final Map<String, DateTime> _syncedAnswers = {};
  DateTime? _lastPromptAt;
  DateTime? _nudgeHiddenUntil;
  bool _cloudWipePending = false;

  // The account this phone's profile and consent state belong to.
  String? _ownerUid;
  String? _accountUserId;
  String? _accountEmail;

  _Lead? _lead;
  bool _leadUnsubscribePending = false;

  bool loaded = false;
  Future<void> _writes = Future.value();

  /// Bumped on every change of that kind, so [CustomerSync] can tell what
  /// changed without being handed a payload.
  int detailsRevision = 0;
  int productRevision = 0;
  int consentRevision = 0;

  DateTime _now() => _clock();

  // ------------------------------------------------------------------ reads --

  /// The profile as stored. Its `email` is the account email while signed in.
  CustomerProfile get profile => _profile;
  List<OwnedProduct> get products => List.unmodifiable(_profile.products);
  CommunicationConsents get consents => _profile.consents;
  Set<String> get answeredQuestionIds => _profile.answers.keys.toSet();
  ProfileAnswer? answerFor(String questionId) => _profile.answers[questionId];

  /// The signed-in account, or null for a guest.
  String? get accountUserId => _accountUserId;
  String? get accountEmail => _accountEmail;
  bool get hasAccount => _accountUserId != null;

  /// The email we hold: the account email while signed in, otherwise what the
  /// person typed.
  String? get email => _accountEmail ?? _profile.email;

  /// Progress from 0 to 100 (see [CustomerProfile.completeness]).
  int get completeness => _profile.copyWith(email: email).completeness;

  bool consentGranted(CommunicationKind kind) =>
      _profile.consents.granted(kind);

  /// Granted under older wording than is current. Ask again before relying
  /// on it.
  bool consentStale(CommunicationKind kind) {
    final r = _profile.consents[kind];
    return r.granted && r.textVersion < CommunicationConsentCopy.version;
  }

  /// Every consent decision made on or restored to this phone, oldest first:
  /// the audit trail behind [consents].
  List<ConsentEvent> get consentHistory => List.unmodifiable(_events);

  /// True when a guest has already subscribed from this phone, so the sign-up
  /// card should stop asking.
  bool get leadSubscribed => _lead != null;
  DateTime? get leadSubscribedAt => _lead?.at;
  String? get leadEmail => _lead?.email;
  String? get leadSource => _lead?.source;
  String? get leadUnsubscribeToken => _lead?.token;
  bool get leadUnsubscribePending => _leadUnsubscribePending;

  /// The mobile number to give the server when the account is deleted, and
  /// only if the person ever agreed to text messages: it is how a withdrawal
  /// still reaches the text list when the server holds no number.
  String? get smsWithdrawalPhone => _profile.consents.marketingSms.isRecorded
      ? CustomerValidation.phone(_profile.phone ?? '')
      : null;

  /// A person's data in a form they can read, for "Export my data". Holds
  /// nothing secret: no tokens, no account id, no passwords.
  Map<String, Object?> exportJson() => {
    'profile': _profile.copyWith(email: email).toJson(),
    'consentHistory': [
      for (final e in _events)
        if (e.uid == null || e.uid == (_accountUserId ?? _ownerUid))
          {
            'kind': e.kind.wire,
            'granted': e.record.granted,
            'at': e.record.at?.toUtc().toIso8601String(),
            'textVersion': e.record.textVersion,
            'channel': e.record.channel,
          },
    ],
    if (_lead != null)
      'emailSignUp': {
        'email': _lead!.email,
        'source': _lead!.source,
        'at': _lead!.at.toUtc().toIso8601String(),
      },
  };

  // ------------------------------------------------------------ load / save --

  Future<void> load() async {
    try {
      final j = await _store.read(_key);
      if (j is Map) _restore(j);
    } catch (_) {
      // Unreadable profile: start empty rather than crash.
    }
    loaded = true;
    notifyListeners();
  }

  void _restore(Map j) {
    _profile = CustomerProfile.fromJson(j['profile']);
    _events
      ..clear()
      ..addAll([
        if (j['events'] is List)
          for (final e in j['events'] as List) ?ConsentEvent.fromJson(e),
      ]);
    _snoozedUntil.clear();
    if (j['snoozed'] is Map) {
      for (final e in (j['snoozed'] as Map).entries) {
        final t = e.value is String
            ? DateTime.tryParse(e.value as String)
            : null;
        if (t != null) _snoozedUntil['${e.key}'] = t.toLocal();
      }
    }
    _moments
      ..clear()
      ..addAll([
        if (j['moments'] is List)
          for (final m in j['moments'] as List)
            if (m is String && m.isNotEmpty) m,
      ]);
    _deletedProducts
      ..clear()
      ..addAll([
        if (j['deletedProducts'] is List)
          for (final m in j['deletedProducts'] as List)
            if (m is String && m.isNotEmpty) m,
      ]);
    _syncedProducts
      ..clear()
      ..addAll([
        if (j['syncedProducts'] is List)
          for (final m in j['syncedProducts'] as List)
            if (m is String && m.isNotEmpty) m,
      ]);
    _readDates(j['clearedAnswers'], _clearedAnswers);
    _readDates(j['syncedAnswers'], _syncedAnswers);
    _lastPromptAt = _readDate(j['lastPromptAt']);
    _nudgeHiddenUntil = _readDate(j['nudgeHiddenUntil']);
    _cloudWipePending = j['cloudWipePending'] == true;
    _ownerUid = j['owner'] is String ? j['owner'] as String : null;
    _lead = _Lead.fromJson(j['lead']);
    _leadUnsubscribePending =
        _lead != null && j['leadUnsubscribePending'] == true;
  }

  static DateTime? _readDate(Object? v) =>
      v is String ? DateTime.tryParse(v)?.toLocal() : null;

  static void _readDates(Object? v, Map<String, DateTime> into) {
    into.clear();
    if (v is! Map) return;
    for (final e in v.entries) {
      final t = _readDate(e.value);
      if (t != null) into['${e.key}'] = t;
    }
  }

  static Map<String, String> _writeDates(Map<String, DateTime> from) => {
    for (final e in from.entries) e.key: e.value.toUtc().toIso8601String(),
  };

  Map<String, Object?> _toJson() => {
    'v': 1,
    'profile': _profile.toJson(),
    'events': [for (final e in _events) e.toJson()],
    'snoozed': {
      for (final e in _snoozedUntil.entries)
        e.key: e.value.toUtc().toIso8601String(),
    },
    'moments': _moments.toList(),
    'deletedProducts': _deletedProducts.toList(),
    'syncedProducts': _syncedProducts.toList(),
    'clearedAnswers': _writeDates(_clearedAnswers),
    'syncedAnswers': _writeDates(_syncedAnswers),
    if (_lastPromptAt != null)
      'lastPromptAt': _lastPromptAt!.toUtc().toIso8601String(),
    if (_nudgeHiddenUntil != null)
      'nudgeHiddenUntil': _nudgeHiddenUntil!.toUtc().toIso8601String(),
    'cloudWipePending': _cloudWipePending,
    if (_ownerUid != null) 'owner': _ownerUid,
    if (_lead != null) 'lead': _lead!.toJson(),
    'leadUnsubscribePending': _leadUnsubscribePending,
  };

  /// Notifies listeners straight away, then writes (writes never overlap).
  Future<void> _commit() {
    notifyListeners();
    final snapshot = _toJson();
    _writes = _writes.then((_) async {
      try {
        await _store.write(_key, snapshot);
      } catch (e) {
        if (kDebugMode) debugPrint('customer profile not saved: $e');
      }
    });
    return _writes;
  }

  // ---------------------------------------------------------------- details --

  /// Saves what the person typed. For each text field: null leaves it alone,
  /// an empty string clears it. Nothing is saved if any value is invalid; the
  /// result says which.
  ///
  /// While signed in the email is the account email and [email] is ignored.
  Future<DetailsResult> updateDetails({
    String? firstName,
    String? lastName,
    String? phone,
    String? email,
    AuState? state,
    bool clearState = false,
    String? postcode,
  }) async {
    final errors = <DetailsField, String>{};
    var next = _profile;

    if (firstName != null) {
      next = next.copyWith(firstName: CustomerValidation.name(firstName));
    }
    if (lastName != null) {
      next = next.copyWith(lastName: CustomerValidation.name(lastName));
    }
    if (phone != null) {
      final raw = phone.trim();
      final normal = CustomerValidation.phone(raw);
      if (raw.isNotEmpty && normal == null) {
        errors[DetailsField.phone] = 'Check this number';
      } else if (normal != _profile.phone &&
          _profile.consents.granted(CommunicationKind.marketingSms)) {
        errors[DetailsField.phone] =
            'Turn off text messages before changing your number';
      } else {
        next = next.copyWith(phone: normal);
      }
    }
    if (email != null && _accountEmail == null) {
      final raw = email.trim();
      if (raw.isNotEmpty && !CustomerValidation.email(raw)) {
        errors[DetailsField.email] = 'Check this email address';
      } else {
        next = next.copyWith(email: raw.isEmpty ? null : raw);
      }
    }
    if (postcode != null) {
      final raw = postcode.trim();
      if (raw.isNotEmpty && !CustomerValidation.postcode(raw)) {
        errors[DetailsField.postcode] = 'Enter a 4-digit postcode';
      } else {
        next = next.copyWith(postcode: raw.isEmpty ? null : raw);
      }
    }
    if (clearState) {
      next = next.copyWith(state: null);
    } else if (state != null) {
      next = next.copyWith(state: state);
    }

    if (errors.isNotEmpty) return DetailsResult(errors);
    if (_sameDetails(_profile, next)) return const DetailsResult({});

    _profile = next.copyWith(updatedAt: _now());
    detailsRevision++;
    telemetry?.count('profile.details_saved');
    await _commit();
    return const DetailsResult({});
  }

  static bool _sameDetails(CustomerProfile a, CustomerProfile b) =>
      a.firstName == b.firstName &&
      a.lastName == b.lastName &&
      a.phone == b.phone &&
      a.email == b.email &&
      a.state == b.state &&
      a.postcode == b.postcode;

  // ---------------------------------------------------------------- answers --

  /// Records an answer to one question. Unknown questions and options are
  /// rejected (returns false). A single-choice question keeps one value.
  Future<bool> saveAnswer(String questionId, List<String> values) async {
    final q = ProfileQuestions.byId(questionId);
    if (q == null) return false;
    final clean = q.clean(values);
    if (clean.isEmpty) return false;
    final now = _now();
    _profile = _profile.copyWith(
      answers: {
        ..._profile.answers,
        q.id: ProfileAnswer(questionId: q.id, values: clean, answeredAt: now),
      },
      updatedAt: now,
    );
    _snoozedUntil.remove(q.id);
    _clearedAnswers.remove(q.id);
    _lastPromptAt = now;
    detailsRevision++;
    telemetry?.count('profile.question_answered', {'id': q.id});
    await _commit();
    return true;
  }

  /// Takes an answer back. The question reads as unanswered again (nothing is
  /// stored in its place) and is not offered by the nudge for a week, like a
  /// "Not now". Returns false when there was no answer.
  Future<bool> clearAnswer(String questionId) async {
    if (!_profile.answers.containsKey(questionId)) return false;
    final now = _now();
    _profile = _profile.copyWith(
      answers: {..._profile.answers}..remove(questionId),
      updatedAt: now,
    );
    _clearedAnswers[questionId] = now;
    _snoozedUntil[questionId] = now.add(PromptCadence.snooze);
    detailsRevision++;
    await _commit();
    return true;
  }

  /// "Not now" on a question: it is not asked again for a week.
  Future<void> snoozeQuestion(String questionId) async {
    if (ProfileQuestions.byId(questionId) == null) return;
    await snoozeStep(AnswerQuestion(ProfileQuestions.byId(questionId)!));
  }

  // --------------------------------------------------------------- products --

  /// Adds a product the person owns. Returns null when the name is empty or
  /// the limit of [maxProducts] is reached. Registering the same serial number
  /// twice returns the existing entry.
  ///
  /// [source] is where it happened (`profile`, `moment`, `shop` …) and is the
  /// only free-form thing that goes into telemetry, alongside the catalogue
  /// handle. Names, serials and order numbers never do.
  Future<OwnedProduct?> registerProduct({
    required String productName,
    String? productHandle,
    String? serialNumber,
    DateTime? purchaseDate,
    PurchaseSource purchasedFrom = PurchaseSource.other,
    String? orderNumber,
    String source = 'profile',
  }) async {
    final name = CustomerValidation.name(
      productName,
      max: CustomerValidation.maxProductName,
    );
    if (name == null || _profile.products.length >= maxProducts) return null;
    final serial = serialNumber == null
        ? null
        : CustomerValidation.name(
            serialNumber,
            max: CustomerValidation.maxSerial,
          );
    if (serial != null) {
      for (final p in _profile.products) {
        if (p.serialNumber?.toLowerCase() == serial.toLowerCase()) return p;
      }
    }
    final now = _now();
    final product = OwnedProduct(
      id: _uuid.v4(),
      productName: name,
      productHandle: _cleanHandle(productHandle),
      serialNumber: serial,
      purchaseDate: _cleanDate(purchaseDate, now),
      purchasedFrom: purchasedFrom,
      orderNumber: orderNumber == null
          ? null
          : CustomerValidation.name(
              orderNumber,
              max: CustomerValidation.maxOrderNumber,
            ),
      registeredAt: now,
    );
    _profile = _profile.copyWith(products: [..._profile.products, product]);
    productRevision++;
    telemetry?.count('product.registered', {
      'source': _cleanChannel(source, fallback: 'profile'),
      'handle': product.productHandle ?? 'custom',
    });
    await _commit();
    return product;
  }

  /// Saves edits to a product already in the list (matched by id).
  Future<bool> updateProduct(OwnedProduct edited) async {
    final i = _profile.products.indexWhere((p) => p.id == edited.id);
    if (i < 0) return false;
    final name = CustomerValidation.name(
      edited.productName,
      max: CustomerValidation.maxProductName,
    );
    if (name == null) return false;
    final now = _now();
    final clean = edited.copyWith(
      productName: name,
      productHandle: _cleanHandle(edited.productHandle),
      serialNumber: edited.serialNumber == null
          ? null
          : CustomerValidation.name(
              edited.serialNumber!,
              max: CustomerValidation.maxSerial,
            ),
      orderNumber: edited.orderNumber == null
          ? null
          : CustomerValidation.name(
              edited.orderNumber!,
              max: CustomerValidation.maxOrderNumber,
            ),
      purchaseDate: _cleanDate(edited.purchaseDate, now),
      updatedAt: now,
    );
    final list = [..._profile.products]..[i] = clean;
    _profile = _profile.copyWith(products: list);
    productRevision++;
    await _commit();
    return true;
  }

  Future<void> removeProduct(String id) async {
    if (!_profile.products.any((p) => p.id == id)) return;
    _profile = _profile.copyWith(
      products: [
        for (final p in _profile.products)
          if (p.id != id) p,
      ],
    );
    _rememberDeleted([id]);
    _syncedProducts.remove(id);
    productRevision++;
    await _commit();
  }

  static String? _cleanHandle(String? h) {
    final t = h?.trim().toLowerCase();
    return t != null && CustomerValidation.handle(t) ? t : null;
  }

  static DateTime? _cleanDate(DateTime? d, DateTime now) {
    if (d == null) return null;
    final day = DateTime(d.year, d.month, d.day);
    final today = DateTime(now.year, now.month, now.day);
    return day.isAfter(today) || day.year < 2000 ? null : day;
  }

  void _rememberDeleted(Iterable<String> ids) {
    _deletedProducts.addAll(ids);
    while (_deletedProducts.length > _maxDeleted) {
      _deletedProducts.remove(_deletedProducts.first);
    }
  }

  // --------------------------------------------------------------- consents --

  /// Records the person's choice for one kind of contact, with the wording
  /// version, the time and where they chose. Both a yes and a no leave a
  /// record.
  ///
  /// Saying yes needs an account (the choice is held against it), an email
  /// for email marketing and a valid mobile number for text messages;
  /// otherwise nothing is written and the outcome says what is missing.
  /// Saying no always works, signed in or not.
  Future<ConsentOutcome> setConsent(
    CommunicationKind kind,
    bool granted, {
    String channel = 'app',
    int? textVersion,
  }) async {
    final version = textVersion ?? CommunicationConsentCopy.version;
    final current = _profile.consents[kind];
    if (granted) {
      if (_accountUserId == null) return ConsentOutcome.needsAccount;
      if (kind == CommunicationKind.marketingEmail && email == null) {
        return ConsentOutcome.needsEmail;
      }
      if (kind == CommunicationKind.marketingSms &&
          CustomerValidation.phone(_profile.phone ?? '') == null) {
        return ConsentOutcome.needsPhone;
      }
      if (current.granted && current.textVersion >= version) {
        return ConsentOutcome.unchanged;
      }
    } else if (!current.granted) {
      return ConsentOutcome.unchanged;
    }
    _record(kind, granted, channel: channel, textVersion: version);
    if (!granted && kind == CommunicationKind.marketingEmail) {
      _forgetLeadIfSameEmail();
    }
    await _commit();
    return ConsentOutcome.applied;
  }

  void _record(
    CommunicationKind kind,
    bool granted, {
    required String channel,
    required int textVersion,
    DateTime? at,
  }) {
    final record = ConsentRecord(
      granted: granted,
      at: at ?? _now(),
      textVersion: textVersion,
      channel: _cleanChannel(channel, fallback: 'app'),
    );
    _profile = _profile.copyWith(
      consents: _profile.consents.withRecord(kind, record),
    );
    _events.add(
      ConsentEvent(
        id: _uuid.v4(),
        kind: kind,
        record: record,
        uid: _accountUserId ?? _ownerUid,
      ),
    );
    _trimEvents();
    consentRevision++;
    telemetry?.count('consent.marketing', {
      'kind': kind.wire,
      'granted': granted,
    });
  }

  void _trimEvents() {
    while (_events.length > _maxEvents) {
      final i = _events.indexWhere((e) => e.sent);
      _events.removeAt(i < 0 ? 0 : i);
    }
  }

  /// "Stop all sharing": withdraws every communication consent that is on and
  /// asks for a guest email sign-up from this phone to be removed too. Safe to
  /// call at any time.
  Future<void> withdrawAllMarketing() async {
    var changed = false;
    for (final kind in CommunicationKind.values) {
      if (!_profile.consents.granted(kind)) continue;
      _record(
        kind,
        false,
        channel: 'app',
        textVersion: CommunicationConsentCopy.version,
      );
      changed = true;
    }
    if (_lead != null && !_leadUnsubscribePending) {
      _leadUnsubscribePending = true;
      changed = true;
    }
    if (changed) await _commit();
  }

  static String _cleanChannel(String c, {required String fallback}) {
    final t = c.trim().toLowerCase();
    return RegExp(r'^[a-z][a-z0-9_:-]{0,31}$').hasMatch(t) ? t : fallback;
  }

  // ------------------------------------------------------------- the nudge --

  /// The one thing to ask next, or null when there is nothing to ask right
  /// now. Honours the cadence: at most one prompt every three days, a "Not
  /// now" hides that step for a week, answered questions never come back, and
  /// a closed nudge stays closed for two weeks.
  ProfileStep? nextStep({DateTime? now}) {
    final t = now ?? _now();
    if (!loaded || !promptAllowed(now: t)) return null;
    final skip = <String>{
      for (final e in _snoozedUntil.entries)
        if (t.isBefore(e.value)) e.key,
    };
    return _profile.copyWith(email: email).nextBestStep(skip: skip);
  }

  /// False while the last prompt was under three days ago or the nudge has
  /// been closed. Anything that wants to interrupt (a bottom sheet, a card)
  /// should check this first.
  bool promptAllowed({DateTime? now}) {
    final t = now ?? _now();
    if (_nudgeHiddenUntil != null && t.isBefore(_nudgeHiddenUntil!)) {
      return false;
    }
    return PromptCadence.allowed(_lastPromptAt, t);
  }

  /// "Not now" on [step]: it is not offered again for a week, and nothing
  /// else is offered for three days.
  Future<void> snoozeStep(ProfileStep step) {
    final now = _now();
    _snoozedUntil[step.key] = now.add(PromptCadence.snooze);
    _lastPromptAt = now;
    return _commit();
  }

  /// Closes the nudge card entirely for two weeks.
  Future<void> dismissNudge() {
    final now = _now();
    _nudgeHiddenUntil = now.add(PromptCadence.dismiss);
    _lastPromptAt = now;
    return _commit();
  }

  bool hasSeenMoment(String id) => _moments.contains(id);

  /// Records that a one-time prompt (for example "Register your scanner?" after the
  /// first real connection) has been shown, so it never repeats and counts
  /// towards the three-day gap.
  Future<void> markMomentSeen(String id) {
    _moments.add(id);
    _lastPromptAt = _now();
    return _commit();
  }

  // ---------------------------------------------------------------- account --

  /// Tells the repository which account is signed in (null for a guest). Done
  /// by [CustomerSync]; screens do not call it.
  ///
  /// Signing out keeps the profile. Signing in as a DIFFERENT account from the
  /// one this profile belongs to starts a blank profile, so one person's
  /// details and consents can never be attributed to another. Returns true
  /// when that reset happened.
  Future<bool> linkAccount({required String? userId, required String? email}) {
    var reset = false;
    final clean = email != null && CustomerValidation.email(email)
        ? email.trim()
        : null;
    if (userId == _accountUserId && clean == _accountEmail) {
      return Future.value(false);
    }
    if (userId != null) {
      if (_ownerUid != null && _ownerUid != userId) {
        _resetForNewOwner();
        _reapplyPendingWithdrawals(userId);
        reset = true;
      }
      _ownerUid = userId;
      _accountUserId = userId;
      _accountEmail = clean;
      if (clean != null && _profile.email != clean) {
        _profile = _profile.copyWith(email: clean);
      }
      _adoptLeadConsent();
    } else {
      _accountUserId = null;
      _accountEmail = null;
    }
    return _commit().then((_) => reset);
  }

  void _resetForNewOwner() {
    // A withdrawal that has not reached the server belongs to the account that
    // made it, not to whoever uses the phone next. Keep it (it is only ever
    // sent to that account) so a withdrawal is never lost on a shared phone.
    final pending = [
      for (final e in _events)
        if (!e.sent && !e.record.granted && e.uid != null) e,
    ];
    _profile = CustomerProfile.empty;
    _events
      ..clear()
      ..addAll(pending);
    _snoozedUntil.clear();
    _moments.clear();
    _deletedProducts.clear();
    _syncedProducts.clear();
    _clearedAnswers.clear();
    _syncedAnswers.clear();
    _lastPromptAt = null;
    _nudgeHiddenUntil = null;
    _cloudWipePending = false;
    _lead = null;
    _leadUnsubscribePending = false;
    detailsRevision++;
    productRevision++;
    consentRevision++;
  }

  /// Shows [uid]'s own waiting withdrawals as the current state again, so a
  /// withdrawal never looks switched on while it is on its way.
  void _reapplyPendingWithdrawals(String uid) {
    var consents = _profile.consents;
    for (final e in _events) {
      if (!e.sent &&
          e.uid == uid &&
          CustomerMerge.supersedes(e.record, consents[e.kind])) {
        consents = consents.withRecord(e.kind, e.record);
      }
    }
    _profile = _profile.copyWith(consents: consents);
  }

  /// A guest who subscribed by email and later signs up with that same email
  /// already gave a recorded, ticked consent. Carry it across so the account
  /// shows the truth, using the original time and wording version.
  void _adoptLeadConsent() {
    final lead = _lead;
    if (lead == null || _accountEmail == null || _accountUserId == null) return;
    if (_accountEmail!.toLowerCase() != lead.email.toLowerCase()) return;
    final current = _profile.consents.marketingEmail;
    if (current.isRecorded && !lead.at.isAfter(current.at!)) return;
    _record(
      CommunicationKind.marketingEmail,
      true,
      channel: 'lead',
      textVersion: lead.textVersion,
      at: lead.at,
    );
  }

  void _forgetLeadIfSameEmail() {
    final lead = _lead;
    if (lead != null && lead.email.toLowerCase() == email?.toLowerCase()) {
      _lead = null;
      _leadUnsubscribePending = false;
    }
  }

  /// The account was deleted on the server: its data and consent records are
  /// gone there, so nothing is left to deliver. The profile kept on this phone
  /// goes too, so it can never be taken up by the next account (or a guest)
  /// on this phone. A guest email sign-up is separate and is left alone.
  Future<void> accountDeleted() {
    final gone = _ownerUid;
    _events.removeWhere((e) => e.uid == null || e.uid == gone);
    _profile = CustomerProfile.empty;
    _snoozedUntil.clear();
    _deletedProducts.clear();
    _syncedProducts.clear();
    _clearedAnswers.clear();
    _syncedAnswers.clear();
    _cloudWipePending = false;
    _ownerUid = null;
    _accountUserId = null;
    _accountEmail = null;
    detailsRevision++;
    productRevision++;
    consentRevision++;
    return _commit();
  }

  // ------------------------------------------------------------------ leads --

  /// A guest ticked the box and subscribed. Remembered so the card stops
  /// asking; the email is kept so the person can unsubscribe from here.
  Future<void> recordLeadSubscribed({
    required String email,
    required String source,
    String? firstName,
    int? textVersion,
    String? unsubscribeToken,
    bool countCapture = true,
  }) {
    final now = _now();
    _lead = _Lead(
      email: email.trim(),
      source: _cleanChannel(source, fallback: 'app'),
      at: now,
      textVersion: textVersion ?? CommunicationConsentCopy.version,
      token: unsubscribeToken,
    );
    _leadUnsubscribePending = false;
    var next = _profile;
    if (!next.hasEmail && _accountEmail == null) {
      next = next.copyWith(email: email.trim());
    }
    final name = firstName == null ? null : CustomerValidation.name(firstName);
    if (!next.hasName && name != null) next = next.copyWith(firstName: name);
    if (!identical(next, _profile)) {
      _profile = next.copyWith(updatedAt: now);
      detailsRevision++;
    }
    if (countCapture) {
      telemetry?.count('lead.captured', {
        'source': _cleanChannel(source, fallback: 'app'),
      });
    }
    return _commit();
  }

  /// Forgets the guest sign-up (after it has been removed on the server).
  Future<void> clearLead() {
    _lead = null;
    _leadUnsubscribePending = false;
    return _commit();
  }

  /// The guest sign-up could not be removed from the app (no token, for
  /// example). Stops retrying; the unsubscribe link in each email still works.
  Future<void> giveUpLeadUnsubscribe() {
    _leadUnsubscribePending = false;
    return _commit();
  }

  // ------------------------------------------------------- hooks for the sync --

  /// Consent records made under [uid] that the server has not confirmed.
  List<ConsentEvent> unsentConsentEvents(String uid) => [
    for (final e in _events)
      if (!e.sent && e.uid == uid) e,
  ];

  Future<void> markConsentEventsSent(Iterable<String> ids) {
    final done = ids.toSet();
    for (var i = 0; i < _events.length; i++) {
      if (done.contains(_events[i].id)) {
        _events[i] = _events[i].copyWith(sent: true);
      }
    }
    return _commit();
  }

  /// Applies consent records from the account (latest per kind wins). Records
  /// already known are left alone.
  Future<void> mergeRemoteConsents(Iterable<ConsentEvent> remote) {
    final latest = CustomerMerge.latestPerKind(remote);
    var consents = _profile.consents;
    var changed = false;
    for (final e in latest.entries) {
      if (CustomerMerge.supersedes(e.value, consents[e.key])) {
        consents = consents.withRecord(e.key, e.value);
        _events.add(
          ConsentEvent(
            id: _uuid.v4(),
            kind: e.key,
            record: e.value,
            uid: _accountUserId,
            sent: true,
          ),
        );
        changed = true;
      }
    }
    if (!changed) return Future.value();
    _profile = _profile.copyWith(consents: consents);
    _trimEvents();
    consentRevision++;
    return _commit();
  }

  /// Merges the account's copy of the profile into this phone's. Returns what
  /// has to be pushed back so the account catches up.
  CustomerMergeResult mergeRemote({
    CustomerProfile? remote,
    List<OwnedProduct> remoteProducts = const [],
  }) {
    final result = CustomerMerge.profile(
      local: _profile,
      remote: remote,
      remoteProducts: remoteProducts,
      deleted: _deletedProducts,
      syncedIds: _syncedProducts,
      clearedAnswers: _clearedAnswers,
      syncedAnswers: _syncedAnswers,
    );
    if (result.changedLocal) {
      _profile = result.profile.copyWith(
        email: _accountEmail ?? result.profile.email,
      );
      detailsRevision++;
      productRevision++;
      unawaited(_commit());
    }
    return result;
  }

  Set<String> get deletedProductIds => Set.unmodifiable(_deletedProducts);

  /// Records which products the account now holds, so a product that later
  /// disappears from the account is recognised as removed on another phone.
  Future<void> setSyncedProducts(Iterable<String> ids) {
    _syncedProducts
      ..clear()
      ..addAll(ids);
    return _commit();
  }

  /// Records the answers the account now holds. Anything taken back on this
  /// phone has reached it by now, so it no longer needs guarding.
  Future<void> settleAnswers(Iterable<ProfileAnswer> held) {
    _syncedAnswers
      ..clear()
      ..addEntries(held.map((a) => MapEntry(a.questionId, a.answeredAt)));
    _clearedAnswers.clear();
    return _commit();
  }

  Future<void> ackProductDeletes(Iterable<String> ids) {
    _deletedProducts.removeAll(ids);
    return _commit();
  }

  /// True after [clearAll]: the account's copy must be deleted, not merged
  /// back in.
  bool get cloudWipePending => _cloudWipePending;

  Future<void> ackCloudWipe() {
    _cloudWipePending = false;
    return _commit();
  }

  // -------------------------------------------------------------- clear all --

  /// Forgets everything on this phone: details, answers, products, snoozes and
  /// the email sign-up. Marketing consents are withdrawn first (so the server
  /// hears), and the account's copy of the profile is queued for deletion.
  Future<void> clearAll() async {
    for (final kind in CommunicationKind.values) {
      if (!_profile.consents.granted(kind)) continue;
      _record(
        kind,
        false,
        channel: 'app',
        textVersion: CommunicationConsentCopy.version,
      );
    }
    _rememberDeleted(_profile.products.map((p) => p.id));
    _syncedProducts.clear();
    _clearedAnswers.clear();
    _syncedAnswers.clear();
    _profile = CustomerProfile.empty.copyWith(
      email: _accountEmail,
      consents: _profile.consents,
    );
    _snoozedUntil.clear();
    _moments.clear();
    _lastPromptAt = null;
    _nudgeHiddenUntil = null;
    _cloudWipePending = true;
    if (_lead != null) _leadUnsubscribePending = true;
    detailsRevision++;
    productRevision++;
    await _commit();
  }
}

class _Lead {
  const _Lead({
    required this.email,
    required this.source,
    required this.at,
    required this.textVersion,
    this.token,
  });

  final String email;
  final String source;
  final DateTime at;
  final int textVersion;
  final String? token;

  Map<String, Object?> toJson() => {
    'email': email,
    'source': source,
    'at': at.toUtc().toIso8601String(),
    'textVersion': textVersion,
    if (token != null) 'token': token,
  };

  static _Lead? fromJson(Object? j) {
    if (j is! Map) return null;
    final email = j['email'];
    final at = j['at'] is String ? DateTime.tryParse(j['at'] as String) : null;
    if (email is! String || !CustomerValidation.email(email) || at == null) {
      return null;
    }
    return _Lead(
      email: email,
      source: j['source'] is String ? j['source'] as String : 'app',
      at: at.toLocal(),
      textVersion: (j['textVersion'] as num?)?.toInt() ?? 1,
      token: j['token'] is String ? j['token'] as String : null,
    );
  }
}

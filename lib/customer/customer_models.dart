import 'package:flutter/foundation.dart';

import '../core/privacy/communication_consent.dart';
import 'profile_questions.dart';
import 'profile_step.dart';

export '../core/privacy/communication_consent.dart'
    show CommunicationKind, CommunicationConsentCopy;

// ----------------------------------------------------------------- parsing --

DateTime? _dt(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

String? _text(Object? v, {int max = 120}) {
  if (v is! String) return null;
  final t = v.trim();
  if (t.isEmpty) return null;
  return t.length > max ? t.substring(0, max) : t;
}

String _iso(DateTime d) => d.toUtc().toIso8601String();

String _dateOnly(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime? _date(Object? v) {
  final d = v is String ? DateTime.tryParse(v) : null;
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

// -------------------------------------------------------------- validation --

/// Rules for what a person can type. The screens use these for inline hints;
/// the repository applies them again, so bad data can never be stored.
abstract final class CustomerValidation {
  static const maxName = 60;
  static const maxProductName = 120;
  static const maxSerial = 64;
  static const maxOrderNumber = 40;

  static final _email = RegExp(
    r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@"
    r'[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?'
    r'(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$',
  );
  static final _postcode = RegExp(r'^[0-9]{4}$');
  static final _handle = RegExp(r'^[a-z0-9][a-z0-9_-]{0,99}$');

  static bool email(String v) {
    final t = v.trim();
    return t.length <= 254 && t.indexOf('@') <= 64 && _email.hasMatch(t);
  }

  static bool postcode(String v) => _postcode.hasMatch(v.trim());

  /// A product handle from the shop catalogue (lower-case slug).
  static bool handle(String v) => _handle.hasMatch(v);

  /// Digits only in E.164 form (`+61412345678`), or null when [raw] does not
  /// look like a phone number. Accepts Australian numbers written with a
  /// leading 0 (`0412 345 678`) and international numbers with a leading `+`.
  static String? phone(String raw) {
    final s = raw.trim();
    if (s.isEmpty || RegExp(r'[^0-9+\s().-]').hasMatch(s)) return null;
    if (s.lastIndexOf('+') > 0) return null;
    var digits = s.replaceAll(RegExp(r'[^0-9]'), '');
    if (s.startsWith('+')) {
      if (digits.startsWith('610')) digits = '61${digits.substring(3)}';
      if (digits.length < 8 || digits.length > 15 || digits.startsWith('0')) {
        return null;
      }
      return '+$digits';
    }
    if (digits.length == 10 && digits.startsWith('0')) {
      return '+61${digits.substring(1)}';
    }
    return null;
  }

  /// How to show a stored number to the person: Australian numbers the way
  /// they are written locally (`0412 345 678`, `(07) 3123 4567`), anything
  /// else as stored.
  static String displayPhone(String e164) {
    final m = RegExp(r'^\+61([2-9])(\d{8})$').firstMatch(e164);
    if (m == null) return e164;
    final area = m.group(1)!;
    final rest = m.group(2)!;
    if (area == '4') {
      return '0$area${rest.substring(0, 2)} ${rest.substring(2, 5)} ${rest.substring(5)}';
    }
    return '(0$area) ${rest.substring(0, 4)} ${rest.substring(4)}';
  }

  /// A trimmed name of at most [max] characters with no control characters,
  /// or null when empty.
  static String? name(String raw, {int max = maxName}) {
    final t = raw.replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), ' ').trim();
    if (t.isEmpty) return null;
    return t.length > max ? t.substring(0, max).trim() : t;
  }
}

// ------------------------------------------------------------------ enums --

/// Australian state or territory.
enum AuState {
  nsw('NSW', 'New South Wales'),
  vic('VIC', 'Victoria'),
  qld('QLD', 'Queensland'),
  wa('WA', 'Western Australia'),
  sa('SA', 'South Australia'),
  tas('TAS', 'Tasmania'),
  act('ACT', 'Australian Capital Territory'),
  nt('NT', 'Northern Territory');

  const AuState(this.code, this.label);

  /// Short form, e.g. `NSW`. This is what is stored and sent.
  final String code;
  final String label;

  static AuState? fromCode(Object? v) {
    final c = v is String ? v.trim().toUpperCase() : null;
    for (final s in values) {
      if (s.code == c) return s;
    }
    return null;
  }
}

/// Where a product was bought.
enum PurchaseSource {
  myGarageHero('mygaragehero.com', 'mygaragehero.com'),
  anotherRetailer('another_retailer', 'Another retailer'),
  marketplace('marketplace', 'An online marketplace'),
  gift('gift', 'It was a gift'),
  other('other', 'Somewhere else');

  const PurchaseSource(this.wire, this.label);
  final String wire;
  final String label;

  static PurchaseSource fromWire(Object? v) {
    for (final s in values) {
      if (s.wire == v) return s;
    }
    return PurchaseSource.other;
  }
}

// ---------------------------------------------------------------- consents --

/// One recorded decision for one kind of contact.
///
/// A grant needs evidence: [granted] is only true when it also has a time. The
/// default ([notAsked]) is "not granted".
@immutable
class ConsentRecord {
  const ConsentRecord({
    this.granted = false,
    this.at,
    this.textVersion = 0,
    this.channel = '',
  });

  /// The person has not been asked, or has not said yes.
  static const notAsked = ConsentRecord();

  final bool granted;

  /// When the person made the choice. Null only for [notAsked].
  final DateTime? at;

  /// [CommunicationConsentCopy.version] shown when they chose.
  final int textVersion;

  /// Where they chose: `app`, `shop`, `lead` …
  final String channel;

  bool get isRecorded => at != null;

  Map<String, Object?> toJson() => {
    'granted': granted,
    if (at != null) 'at': _iso(at!),
    'textVersion': textVersion,
    'channel': channel,
  };

  factory ConsentRecord.fromJson(Object? j) {
    if (j is! Map) return notAsked;
    final at = _dt(j['at']);
    return ConsentRecord(
      // A "yes" without a time is no evidence of a yes.
      granted: j['granted'] == true && at != null,
      at: at,
      textVersion: (j['textVersion'] as num?)?.toInt() ?? 0,
      channel: _text(j['channel'], max: 32) ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ConsentRecord &&
      other.granted == granted &&
      other.at == at &&
      other.textVersion == textVersion &&
      other.channel == channel;

  @override
  int get hashCode => Object.hash(granted, at, textVersion, channel);
}

/// The latest decision for each kind of contact. All off by default.
@immutable
class CommunicationConsents {
  const CommunicationConsents({
    this.marketingEmail = ConsentRecord.notAsked,
    this.marketingSms = ConsentRecord.notAsked,
    this.personalisedOffers = ConsentRecord.notAsked,
  });

  final ConsentRecord marketingEmail;
  final ConsentRecord marketingSms;
  final ConsentRecord personalisedOffers;

  ConsentRecord operator [](CommunicationKind k) => switch (k) {
    CommunicationKind.marketingEmail => marketingEmail,
    CommunicationKind.marketingSms => marketingSms,
    CommunicationKind.personalisedOffers => personalisedOffers,
  };

  bool granted(CommunicationKind k) => this[k].granted;

  bool get anyGranted => CommunicationKind.values.any(granted);

  /// True once the person has made any decision, yes or no.
  bool get anyRecorded =>
      CommunicationKind.values.any((k) => this[k].isRecorded);

  CommunicationConsents withRecord(CommunicationKind k, ConsentRecord r) =>
      CommunicationConsents(
        marketingEmail: k == CommunicationKind.marketingEmail
            ? r
            : marketingEmail,
        marketingSms: k == CommunicationKind.marketingSms ? r : marketingSms,
        personalisedOffers: k == CommunicationKind.personalisedOffers
            ? r
            : personalisedOffers,
      );

  Map<String, Object?> toJson() => {
    for (final k in CommunicationKind.values) k.wire: this[k].toJson(),
  };

  factory CommunicationConsents.fromJson(Object? j) {
    if (j is! Map) return const CommunicationConsents();
    return CommunicationConsents(
      marketingEmail: ConsentRecord.fromJson(
        j[CommunicationKind.marketingEmail.wire],
      ),
      marketingSms: ConsentRecord.fromJson(
        j[CommunicationKind.marketingSms.wire],
      ),
      personalisedOffers: ConsentRecord.fromJson(
        j[CommunicationKind.personalisedOffers.wire],
      ),
    );
  }
}

/// One entry in the append-only consent history. Grants and withdrawals both
/// leave a record, so what was agreed, when and where can always be shown.
@immutable
class ConsentEvent {
  const ConsentEvent({
    required this.id,
    required this.kind,
    required this.record,
    this.uid,
    this.sent = false,
  });

  /// Local id, only used to mark the event as delivered.
  final String id;
  final CommunicationKind kind;
  final ConsentRecord record;

  /// The account the choice was made under. Events are only ever sent to the
  /// account that made them.
  final String? uid;

  /// True once the server has the record.
  final bool sent;

  ConsentEvent copyWith({bool? sent}) => ConsentEvent(
    id: id,
    kind: kind,
    record: record,
    uid: uid,
    sent: sent ?? this.sent,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.wire,
    ...record.toJson(),
    if (uid != null) 'uid': uid,
    'sent': sent,
  };

  static ConsentEvent? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = CommunicationKind.fromWire(j['kind']);
    final id = _text(j['id'], max: 64);
    final record = ConsentRecord.fromJson(j);
    if (kind == null || id == null || !record.isRecorded) return null;
    return ConsentEvent(
      id: id,
      kind: kind,
      record: record,
      uid: _text(j['uid'], max: 64),
      sent: j['sent'] == true,
    );
  }
}

// ------------------------------------------------------------------ answers --

@immutable
class ProfileAnswer {
  const ProfileAnswer({
    required this.questionId,
    required this.values,
    required this.answeredAt,
  });

  final String questionId;
  final List<String> values;
  final DateTime answeredAt;

  Map<String, Object?> toJson() => {
    'questionId': questionId,
    'values': values,
    'answeredAt': _iso(answeredAt),
  };

  static ProfileAnswer? fromJson(Object? j, {String? questionId}) {
    if (j is! Map) return null;
    final id = _text(j['questionId'], max: 48) ?? questionId;
    final values = j['values'] is List
        ? [
            for (final v in j['values'] as List)
              if (_text(v, max: 48) != null) _text(v, max: 48)!,
          ]
        : const <String>[];
    final at = _dt(j['answeredAt']);
    if (id == null || values.isEmpty || at == null) return null;
    return ProfileAnswer(
      questionId: id,
      values: values.take(10).toList(),
      answeredAt: at,
    );
  }
}

// ----------------------------------------------------------------- products --

@immutable
class OwnedProduct {
  const OwnedProduct({
    required this.id,
    required this.productName,
    required this.registeredAt,
    this.productHandle,
    this.serialNumber,
    this.purchaseDate,
    this.purchasedFrom = PurchaseSource.other,
    this.orderNumber,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? registeredAt;

  final String id;

  /// Shop catalogue handle when the product was picked from the shop.
  final String? productHandle;

  /// What the person calls it. Free text is allowed.
  final String productName;
  final String? serialNumber;

  /// Date only (time is midnight).
  final DateTime? purchaseDate;
  final PurchaseSource purchasedFrom;
  final String? orderNumber;
  final DateTime registeredAt;
  final DateTime updatedAt;

  OwnedProduct copyWith({
    Object? productHandle = _keep,
    String? productName,
    Object? serialNumber = _keep,
    Object? purchaseDate = _keep,
    PurchaseSource? purchasedFrom,
    Object? orderNumber = _keep,
    DateTime? updatedAt,
  }) => OwnedProduct(
    id: id,
    productHandle: identical(productHandle, _keep)
        ? this.productHandle
        : productHandle as String?,
    productName: productName ?? this.productName,
    serialNumber: identical(serialNumber, _keep)
        ? this.serialNumber
        : serialNumber as String?,
    purchaseDate: identical(purchaseDate, _keep)
        ? this.purchaseDate
        : purchaseDate as DateTime?,
    purchasedFrom: purchasedFrom ?? this.purchasedFrom,
    orderNumber: identical(orderNumber, _keep)
        ? this.orderNumber
        : orderNumber as String?,
    registeredAt: registeredAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    if (productHandle != null) 'productHandle': productHandle,
    'productName': productName,
    if (serialNumber != null) 'serialNumber': serialNumber,
    if (purchaseDate != null) 'purchaseDate': _dateOnly(purchaseDate!),
    'purchasedFrom': purchasedFrom.wire,
    if (orderNumber != null) 'orderNumber': orderNumber,
    'registeredAt': _iso(registeredAt),
    'updatedAt': _iso(updatedAt),
  };

  static OwnedProduct? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = _text(j['id'], max: 64);
    final name = _text(
      j['productName'],
      max: CustomerValidation.maxProductName,
    );
    if (id == null || name == null) return null;
    final handle = _text(j['productHandle'], max: 100);
    final registeredAt = _dt(j['registeredAt']) ?? DateTime.now();
    return OwnedProduct(
      id: id,
      productHandle: handle != null && CustomerValidation.handle(handle)
          ? handle
          : null,
      productName: name,
      serialNumber: _text(j['serialNumber'], max: CustomerValidation.maxSerial),
      purchaseDate: _date(j['purchaseDate']),
      purchasedFrom: PurchaseSource.fromWire(j['purchasedFrom']),
      orderNumber: _text(
        j['orderNumber'],
        max: CustomerValidation.maxOrderNumber,
      ),
      registeredAt: registeredAt,
      updatedAt: _dt(j['updatedAt']) ?? registeredAt,
    );
  }
}

const Object _keep = Object();

// ------------------------------------------------------------------ profile --

/// Everything the app knows about the customer. Every field is optional, and
/// the app works fully without any of it.
@immutable
class CustomerProfile {
  const CustomerProfile({
    this.firstName,
    this.lastName,
    this.phone,
    this.email,
    this.state,
    this.postcode,
    this.answers = const {},
    this.products = const [],
    this.consents = const CommunicationConsents(),
    this._updatedAt,
  });

  static const empty = CustomerProfile();

  final String? firstName;
  final String? lastName;
  final String? phone;

  /// For a signed-in customer this mirrors the account email.
  final String? email;
  final AuState? state;
  final String? postcode;
  final Map<String, ProfileAnswer> answers;
  final List<OwnedProduct> products;
  final CommunicationConsents consents;

  /// When the details or answers last changed. Epoch for a blank profile.
  DateTime get updatedAt =>
      _updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
  final DateTime? _updatedAt;

  // ---- completeness --------------------------------------------------------

  bool get hasName => (firstName ?? '').isNotEmpty;
  bool get hasEmail => (email ?? '').isNotEmpty;
  bool get hasLocation => state != null && (postcode ?? '').isNotEmpty;
  bool get hasProduct => products.isNotEmpty;
  int get answeredCount => answers.length;

  /// True when there is nothing in the profile worth keeping or sending.
  bool get isBlank =>
      !hasName &&
      (lastName ?? '').isEmpty &&
      (phone ?? '').isEmpty &&
      !hasEmail &&
      state == null &&
      (postcode ?? '').isEmpty &&
      answers.isEmpty &&
      products.isEmpty;

  static const _nameWeight = 20;
  static const _emailWeight = 20;
  static const _locationWeight = 15;
  static const _productWeight = 25;
  static const _answersWeight = 20;

  /// Progress from 0 to 100: name 20, email 20, state and postcode 15, at
  /// least one product 25, and three answers 20 (earned a third at a time).
  int get completeness {
    var score = 0;
    if (hasName) score += _nameWeight;
    if (hasEmail) score += _emailWeight;
    if (hasLocation) score += _locationWeight;
    if (hasProduct) score += _productWeight;
    final n = answeredCount > 3 ? 3 : answeredCount;
    score += (_answersWeight * n / 3).round();
    return score;
  }

  /// The most useful thing to ask next, ignoring how recently the person was
  /// asked (the repository adds that). Order: register a product, the first
  /// question (a practical one about the car), add an email, the rest of the
  /// questions, finish name and location. The email comes second so it is not
  /// held up behind questions that only help us, not the person. Steps in
  /// [skip] are passed over; null means there is nothing left to ask.
  ProfileStep? nextBestStep({Set<String> skip = const {}}) {
    if (!hasProduct && !skip.contains(const RegisterProduct().key)) {
      return const RegisterProduct();
    }
    final first = ProfileQuestions.all.first;
    if (!answers.containsKey(first.id) && !skip.contains(first.id)) {
      return AnswerQuestion(first);
    }
    if (!hasEmail && !skip.contains(const AddEmail().key)) {
      return const AddEmail();
    }
    for (final q in ProfileQuestions.all) {
      if (answers.containsKey(q.id) || skip.contains(q.id)) continue;
      return AnswerQuestion(q);
    }
    if ((!hasName || !hasLocation) &&
        !skip.contains(const CompleteDetails().key)) {
      return const CompleteDetails();
    }
    return null;
  }

  CustomerProfile copyWith({
    Object? firstName = _keep,
    Object? lastName = _keep,
    Object? phone = _keep,
    Object? email = _keep,
    Object? state = _keep,
    Object? postcode = _keep,
    Map<String, ProfileAnswer>? answers,
    List<OwnedProduct>? products,
    CommunicationConsents? consents,
    DateTime? updatedAt,
  }) => CustomerProfile(
    firstName: identical(firstName, _keep)
        ? this.firstName
        : firstName as String?,
    lastName: identical(lastName, _keep) ? this.lastName : lastName as String?,
    phone: identical(phone, _keep) ? this.phone : phone as String?,
    email: identical(email, _keep) ? this.email : email as String?,
    state: identical(state, _keep) ? this.state : state as AuState?,
    postcode: identical(postcode, _keep) ? this.postcode : postcode as String?,
    answers: answers ?? this.answers,
    products: products ?? this.products,
    consents: consents ?? this.consents,
    updatedAt: updatedAt ?? _updatedAt,
  );

  Map<String, Object?> toJson() => {
    if (firstName != null) 'firstName': firstName,
    if (lastName != null) 'lastName': lastName,
    if (phone != null) 'phone': phone,
    if (email != null) 'email': email,
    if (state != null) 'state': state!.code,
    if (postcode != null) 'postcode': postcode,
    'answers': {for (final a in answers.values) a.questionId: a.toJson()},
    'products': [for (final p in products) p.toJson()],
    'consents': consents.toJson(),
    if (_updatedAt != null) 'updatedAt': _iso(_updatedAt),
  };

  /// Tolerant: anything missing or malformed is dropped, never thrown.
  factory CustomerProfile.fromJson(Object? j) {
    if (j is! Map) return empty;
    final answers = <String, ProfileAnswer>{};
    final rawAnswers = j['answers'];
    if (rawAnswers is Map) {
      for (final e in rawAnswers.entries) {
        final a = ProfileAnswer.fromJson(e.value, questionId: '${e.key}');
        if (a != null) answers[a.questionId] = a;
      }
    }
    final products = <OwnedProduct>[];
    final seen = <String>{};
    if (j['products'] is List) {
      for (final raw in j['products'] as List) {
        final p = OwnedProduct.fromJson(raw);
        if (p != null && seen.add(p.id)) products.add(p);
      }
    }
    final email = _text(j['email'], max: 254);
    final phone = _text(j['phone'], max: 24);
    final postcode = _text(j['postcode'], max: 4);
    return CustomerProfile(
      firstName: _text(j['firstName'], max: CustomerValidation.maxName),
      lastName: _text(j['lastName'], max: CustomerValidation.maxName),
      phone: phone,
      email: email != null && CustomerValidation.email(email) ? email : null,
      state: AuState.fromCode(j['state']),
      postcode: postcode != null && CustomerValidation.postcode(postcode)
          ? postcode
          : null,
      answers: answers,
      products: products,
      consents: CommunicationConsents.fromJson(j['consents']),
      updatedAt: _dt(j['updatedAt']),
    );
  }
}

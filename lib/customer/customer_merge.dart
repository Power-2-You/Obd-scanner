import 'customer_models.dart';

/// What came out of merging this phone's profile with the account's copy.
class CustomerMergeResult {
  const CustomerMergeResult({
    required this.profile,
    required this.pushDetails,
    required this.pushProducts,
    required this.changedLocal,
  });

  /// The merged profile (this phone's consents are carried over untouched).
  final CustomerProfile profile;

  /// The account's copy of the details and answers is behind and should be
  /// overwritten with [profile].
  final bool pushDetails;

  /// Products the account does not have, or has an older version of.
  final List<OwnedProduct> pushProducts;

  /// Something from the account changed this phone's profile.
  final bool changedLocal;
}

/// How a phone and an account settle differences. Pure functions so the rules
/// are easy to test:
///
///  * Details (name, contact, location): the newer `updatedAt` wins.
///  * Answers: combined per question; the newer answer wins. An answer taken
///    back on this phone stays gone (unless the account has a newer one), and
///    one taken back on another phone (it was synced before, now gone) is
///    removed here too, unless it was answered again since.
///  * Products: combined by id; for the same id the newer `updatedAt` wins.
///    Anything the person removed on this phone stays removed, and anything
///    removed on another phone (it was synced before, now gone) is removed
///    here too.
///  * Consents: the latest record per kind wins; on a tie, withdrawal wins.
abstract final class CustomerMerge {
  static CustomerMergeResult profile({
    required CustomerProfile local,
    CustomerProfile? remote,
    List<OwnedProduct> remoteProducts = const [],
    Set<String> deleted = const {},
    Set<String> syncedIds = const {},
    Map<String, DateTime> clearedAnswers = const {},
    Map<String, DateTime> syncedAnswers = const {},
  }) {
    var merged = local;
    var pushDetails = false;
    var changed = false;

    // ---- details ----
    if (remote == null) {
      pushDetails = _hasDetailsOrAnswers(local);
    } else if (remote.updatedAt.isAfter(local.updatedAt)) {
      merged = merged.copyWith(
        firstName: remote.firstName,
        lastName: remote.lastName,
        // The account only holds a number while text messages are agreed to.
        phone: remote.phone ?? local.phone,
        email: remote.email ?? local.email,
        state: remote.state,
        postcode: remote.postcode,
        updatedAt: remote.updatedAt,
      );
      changed = !_sameDetails(local, merged);
    } else if (local.updatedAt.isAfter(remote.updatedAt)) {
      pushDetails = true;
    }

    // ---- answers ----
    if (remote != null) {
      final answers = {...merged.answers};
      var answersChanged = false;
      for (final r in remote.answers.values) {
        final clearedAt = clearedAnswers[r.questionId];
        if (clearedAt != null && !r.answeredAt.isAfter(clearedAt)) continue;
        final l = answers[r.questionId];
        if (l == null || r.answeredAt.isAfter(l.answeredAt)) {
          answers[r.questionId] = r;
          answersChanged = true;
        }
      }
      for (final id in answers.keys.toList()) {
        final syncedAt = syncedAnswers[id];
        if (!remote.answers.containsKey(id) &&
            syncedAt != null &&
            answers[id]!.answeredAt.isAtSameMomentAs(syncedAt)) {
          answers.remove(id);
          answersChanged = true;
        }
      }
      if (answersChanged) {
        merged = merged.copyWith(answers: answers);
        changed = true;
      }
      final behind =
          answers.length != remote.answers.length ||
          answers.values.any((a) {
            final r = remote.answers[a.questionId];
            return r == null || !_sameAnswer(a, r);
          });
      pushDetails = pushDetails || behind;
    }

    // ---- products ----
    final byId = {for (final p in merged.products) p.id: p};
    final remoteIds = {for (final p in remoteProducts) p.id};
    final push = <OwnedProduct>[];
    for (final r in remoteProducts) {
      if (deleted.contains(r.id)) continue;
      final l = byId[r.id];
      if (l == null) {
        byId[r.id] = r;
        changed = true;
      } else if (r.updatedAt.isAfter(l.updatedAt)) {
        byId[r.id] = r;
        changed = true;
      } else if (l.updatedAt.isAfter(r.updatedAt)) {
        push.add(l);
      }
    }
    for (final l in merged.products) {
      if (remoteIds.contains(l.id)) continue;
      if (syncedIds.contains(l.id)) {
        // The account had it once and no longer does: removed elsewhere.
        byId.remove(l.id);
        changed = true;
      } else {
        push.add(l);
      }
    }
    final products = byId.values.toList()
      ..sort((a, b) => a.registeredAt.compareTo(b.registeredAt));
    merged = merged.copyWith(products: products);

    return CustomerMergeResult(
      profile: merged,
      pushDetails: pushDetails,
      pushProducts: push,
      changedLocal: changed,
    );
  }

  /// The latest record for each kind among [events], ties going to withdrawal.
  static Map<CommunicationKind, ConsentRecord> latestPerKind(
    Iterable<ConsentEvent> events,
  ) {
    final out = <CommunicationKind, ConsentRecord>{};
    for (final e in events) {
      final current = out[e.kind];
      if (current == null || supersedes(e.record, current)) {
        out[e.kind] = e.record;
      }
    }
    return out;
  }

  /// True when [candidate] should replace [current]: it is newer, or the same
  /// moment and it is the withdrawal.
  static bool supersedes(ConsentRecord candidate, ConsentRecord current) {
    final a = candidate.at;
    final b = current.at;
    if (a == null) return false;
    if (b == null) return true;
    if (a.isAfter(b)) return true;
    return a.isAtSameMomentAs(b) && current.granted && !candidate.granted;
  }

  // The email alone does not count: it just mirrors the account's.
  static bool _hasDetailsOrAnswers(CustomerProfile p) =>
      p.hasName ||
      (p.lastName ?? '').isNotEmpty ||
      (p.phone ?? '').isNotEmpty ||
      p.state != null ||
      (p.postcode ?? '').isNotEmpty ||
      p.answers.isNotEmpty;

  static bool _sameDetails(CustomerProfile a, CustomerProfile b) =>
      a.firstName == b.firstName &&
      a.lastName == b.lastName &&
      a.phone == b.phone &&
      a.email == b.email &&
      a.state == b.state &&
      a.postcode == b.postcode;

  static bool _sameAnswer(ProfileAnswer a, ProfileAnswer b) =>
      a.answeredAt.isAtSameMomentAs(b.answeredAt) &&
      a.values.length == b.values.length &&
      a.values.every(b.values.contains);
}

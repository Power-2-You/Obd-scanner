import 'package:flutter/foundation.dart';

import '../../mechanic/fault_format.dart';
import '../../dtc/cleared_history.dart';
import '../../obd/readiness.dart';

/// What the used-car check concludes.
enum UsedCarVerdict {
  /// A since-cleared counter is low, or several self-tests haven't finished
  /// and the car reports no counters: the codes may have been cleared
  /// recently.
  recentlyCleared,

  /// The counters say the codes were cleared a long time ago, yet several
  /// self-tests still haven't finished.
  testsUnfinished,

  /// The counters are high and the self-tests have (nearly all) finished.
  noSign,

  /// The car doesn't report enough to say either way.
  cantTell,
}

/// Combines readiness and the "since codes were cleared" counters into one
/// verdict for someone looking at a used car. Clearing the fault codes also
/// resets the counters and the self-tests, so a fault can stay hidden for a
/// while after a clear – sometimes that's done just before a sale, but far
/// more often it's a battery change or a repair. The wording is hedged for
/// that reason: the car can show that its codes were cleared, never who
/// cleared them or why.
///
/// Permanent codes (mode 0A) add one more signal, shown beside the verdict
/// rather than changing it. The car keeps them until its own self-tests
/// confirm the fault is fixed, and clearing the codes doesn't remove them –
/// so they show a recent fault even if the codes were cleared. There is no
/// threshold to tune: one permanent code is enough, because the car keeps one
/// only while a confirmed emissions fault is still waiting to be proven
/// fixed. A permanent code with no stored or pending code to match outlived
/// a clear. "None" is only said when the car answered; a car that didn't
/// report them is "not reported".
///
/// Every threshold and rule lives here, in one place, and is covered by
/// test/widget/readiness_test.dart and test/dtc/permanent_codes_test.dart.
@immutable
class UsedCarCheck {
  const UsedCarCheck._({
    required this.verdict,
    required this.codes,
    this.distanceKm,
    this.warmUps,
    this.minutes,
    this.supported,
    this.notReady,
    this.permanent,
    this.unmatchedPermanent = const [],
  });

  /// Less distance than this since the clear counts as recent. Most
  /// self-tests need a few hundred kilometres of mixed driving to finish, so
  /// a car this close to a clear can't vouch for itself yet.
  static const double recentDistanceKm = 150;

  /// Fewer engine warm-ups than this since the clear counts as recent. A
  /// warm-up is a drive long enough for the coolant to rise at least 22 °C
  /// to above 70 °C – roughly one trip from a cold start.
  static const int recentWarmUps = 10;

  /// Used only when the car reports neither distance nor warm-ups: less
  /// engine running time than this since the clear counts as recent (about
  /// what 150 km of mixed driving takes).
  static const int recentRunMinutes = 240;

  /// This many unfinished self-tests or more is what a recent clear looks
  /// like. One on its own is common – the evaporative test can take a week.
  static const int manyNotReady = 2;

  /// [readiness] is the monitor status to judge by; [sinceCleared] what the
  /// car reported about the time since its codes were cleared; [codes] how
  /// many fault codes the scan found, as the Faults tab lists them
  /// (permanent ones included). [permanent] is the permanent codes the
  /// car reported (empty: it reported none; null: it didn't report them),
  /// and [listed] the codes the scan also read as stored or pending. Missing
  /// data is never filled in.
  factory UsedCarCheck.evaluate({
    MonitorStatus? readiness,
    ClearedHistory? sinceCleared,
    int codes = 0,
    List<String>? permanent,
    Iterable<String> listed = const [],
  }) {
    final distance = sinceCleared?.distanceKm;
    final warmUps = sinceCleared?.warmUps;
    // Running time only decides when neither distance nor warm-ups is known.
    final minutes = distance == null && warmUps == null
        ? sinceCleared?.minutes
        : null;
    final fitted = readiness?.supportedMonitors.length ?? 0;
    final known = readiness != null && readiness.hasReadiness && fitted > 0;
    final notReady = known ? readiness.notReadyCount : null;

    final hasCounters = distance != null || warmUps != null || minutes != null;
    final countersRecent =
        (distance != null && distance < recentDistanceKm) ||
        (warmUps != null && warmUps < recentWarmUps) ||
        (minutes != null && minutes < recentRunMinutes);
    final manyUnfinished = notReady != null && notReady >= manyNotReady;

    final UsedCarVerdict verdict;
    if (countersRecent) {
      verdict = UsedCarVerdict.recentlyCleared;
    } else if (hasCounters) {
      verdict = manyUnfinished
          ? UsedCarVerdict.testsUnfinished
          : UsedCarVerdict.noSign;
    } else {
      verdict = manyUnfinished
          ? UsedCarVerdict.recentlyCleared
          : UsedCarVerdict.cantTell;
    }
    final held = permanent?.toSet().toList(growable: false);
    final also = listed.toSet();
    return UsedCarCheck._(
      verdict: verdict,
      codes: codes,
      distanceKm: distance,
      warmUps: warmUps,
      minutes: minutes,
      supported: known ? fitted : null,
      notReady: notReady,
      permanent: held,
      unmatchedPermanent: [
        for (final c in held ?? const <String>[])
          if (!also.contains(c)) c,
      ],
    );
  }

  final UsedCarVerdict verdict;

  /// Fault codes the scan found, permanent ones included.
  final int codes;

  /// The counters the verdict rests on; null when not reported (or, for
  /// [minutes], not needed).
  final double? distanceKm;
  final int? warmUps;
  final int? minutes;

  /// Self-tests the car has, and how many haven't finished; both null when
  /// readiness is unknown.
  final int? supported;
  final int? notReady;

  /// Permanent codes the car reported, once each; empty when it reported
  /// none, null when it didn't report them (or they couldn't be read).
  final List<String>? permanent;

  /// The permanent codes with no stored or pending code to match: they
  /// outlived a clear.
  final List<String> unmatchedPermanent;

  bool get hasPermanent => permanent?.isNotEmpty ?? false;

  /// The verdict, or a permanent code, calls for a closer look.
  bool get isCaution =>
      verdict == UsedCarVerdict.recentlyCleared ||
      verdict == UsedCarVerdict.testsUnfinished ||
      hasPermanent;

  /// The permanent-code fact: "P0420", "P0420 and P0171", "None" or "Not
  /// reported by this car".
  String get permanentValue => switch (permanent) {
    null => 'Not reported by this car',
    final p when p.isEmpty => 'None',
    final p => _and(p),
  };

  /// What the permanent codes mean for a buyer, hedged; null when the car
  /// reported none or didn't report them.
  String? get permanentSummary {
    final all = permanent;
    if (all == null || all.isEmpty) return null;
    const stay =
        'Permanent codes stay until the car’s own self-tests confirm the '
        'fault is fixed';
    final held = unmatchedPermanent;
    if (held.isEmpty) {
      // Each one is also listed above as stored or pending.
      return all.length == 1
          ? '${all.single} is also kept as a permanent code. $stay, so '
                'clearing the codes wouldn’t hide it.'
          : '${_and(all)} are also kept as permanent codes. $stay, so '
                'clearing the codes wouldn’t hide them.';
    }
    final kept = held.length == 1
        ? 'a permanent code, ${held.single}, with no stored code to match'
        : '${held.length} permanent codes, ${_and(held)}, with no stored '
              'codes to match';
    return 'Your car keeps $kept. $stay, so '
        '${held.length == 1 ? 'it shows' : 'they show'} a recent fault even '
        'though the codes were cleared. That doesn’t prove the fault is '
        'still there: a repair may not have been checked by the car yet.';
  }

  String get title => switch (verdict) {
    UsedCarVerdict.recentlyCleared => 'Codes may have been cleared recently',
    UsedCarVerdict.testsUnfinished => 'Some self-tests haven’t finished',
    UsedCarVerdict.noSign => 'No sign of recent clearing',
    UsedCarVerdict.cantTell => 'Can’t tell when the codes were last cleared',
  };

  /// What the car reported, in a sentence or three.
  String get summary {
    final counters = _counters;
    const since = 'since its codes were last cleared';
    switch (verdict) {
      case UsedCarVerdict.recentlyCleared:
        final String facts;
        if (counters == null) {
          facts =
              '${_capitalise(_unfinished)} – what you’d expect for a few days '
              'after the codes are cleared. Your car doesn’t report how far '
              'it’s been driven since then.';
        } else {
          final tests = switch (notReady) {
            null => '',
            0 => ', though $_finished',
            _ => ', and $_unfinished',
          };
          facts = 'Your car reports $counters $since$tests.';
        }
        return '$facts That’s also normal after a battery change or a '
            'repair, so it isn’t proof of a problem.';
      case UsedCarVerdict.testsUnfinished:
        return 'Your car reports $counters $since, but $_unfinished. A test '
            'that stays unfinished that long can point to a fault in that '
            'system – worth having checked.';
      case UsedCarVerdict.noSign:
        final tests = notReady == null
            ? '. It didn’t report its self-tests, so this rests on those '
                  'counters alone'
            : ', and $_finished';
        return 'Your car reports $counters $since$tests.';
      case UsedCarVerdict.cantTell:
        if (notReady == null) {
          return 'Your car didn’t report its self-tests or how far it’s been '
              'driven $since, so there’s no way to tell when that was.';
        }
        final after = notReady == 0
            ? ', which usually takes several drives after a clear'
            : '';
        return 'Your car doesn’t report how far it’s been driven $since, so '
            'there’s no way to tell when that was. '
            '${_capitalise(_finished)}$after.';
    }
  }

  /// Questions worth putting to a seller, most useful first.
  List<String> get askTheSeller => [
    // Permanent codes with nothing stored or pending to match have their own
    // question, next.
    if (codes > unmatchedPermanent.length)
      'What’s been done about the fault codes listed above?',
    if (unmatchedPermanent case [final one])
      'Was the fault behind $one repaired, and has the car been driven '
          'enough since for its self-tests to confirm it?'
    else if (unmatchedPermanent.isNotEmpty)
      'Were the faults behind ${_and(unmatchedPermanent)} repaired, and has '
          'the car been driven enough since for its self-tests to confirm '
          'them?',
    ...switch (verdict) {
      UsedCarVerdict.recentlyCleared || UsedCarVerdict.cantTell => [
        'When were the fault codes last cleared, and why?',
        'Has the battery been changed, or any repairs done, in the last few '
            'weeks?',
        if (verdict == UsedCarVerdict.recentlyCleared)
          'Can I scan it again after it’s been driven for a few more days?',
      ],
      UsedCarVerdict.testsUnfinished => [
        'Has the check-engine light come on lately?',
        'Have there been any recent repairs to the engine or exhaust?',
        'Is there a recent roadworthy or pre-purchase inspection report?',
      ],
      UsedCarVerdict.noSign => const <String>[],
    },
  ];

  /// Shown under every verdict.
  static const String limits =
      'This only covers what the engine computer reports. A pre-purchase '
      'inspection is still worth having.';

  /// "1,204 km and 41 warm-ups", or the running time when the car reports
  /// neither; null when it reports no counters at all.
  String? get _counters {
    final parts = [
      if (distanceKm case final d?) FaultFormat.distance(d),
      if (warmUps case final w?) FaultFormat.warmUpsPhrase(w),
    ];
    if (parts.isEmpty) {
      final m = minutes;
      return m == null ? null : '${FaultFormat.minutes(m)} of engine running';
    }
    return parts.join(' and ');
  }

  /// "all 7 of its self-tests have finished", "6 of its 7 self-tests have
  /// finished".
  String get _finished {
    final n = supported ?? 0, open = notReady ?? 0;
    if (open == 0) {
      return n == 1
          ? 'its one self-test has finished'
          : 'all $n of its self-tests have finished';
    }
    return '${n - open} of its $n self-tests '
        '${n - open == 1 ? 'has' : 'have'} finished';
  }

  /// "4 of its 8 self-tests haven't finished" (or "still haven't" when the
  /// clear was long ago).
  String get _unfinished {
    final n = supported ?? 0, open = notReady ?? 0;
    final still = verdict == UsedCarVerdict.testsUnfinished ? 'still ' : '';
    return '$open of its $n self-tests $still'
        '${open == 1 ? 'hasn’t' : 'haven’t'} finished';
  }

  static String _capitalise(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// "P0420", "P0420 and P0171", "P0420, P0171 and P0300".
  static String _and(List<String> items) => items.length <= 1
      ? items.join()
      : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
}

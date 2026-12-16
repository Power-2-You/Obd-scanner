import 'package:flutter/foundation.dart';

import '../dtc/cleared_history.dart';
import '../obd/metric_catalog.dart';
import 'battery/battery_thresholds.dart';

enum HealthLevel { good, fair, attention, unknown }

enum FactorStatus { ok, warn, bad, info }

@immutable
class HealthFactor {
  const HealthFactor(this.label, this.detail, this.status);
  final String label;
  final String detail;
  final FactorStatus status;
}

/// Readings the score is built from. Null means "the vehicle did not report
/// it" – such inputs are skipped, never guessed.
///
/// The dashboard and reports build these the same way
/// (`ReportBuilder.healthInputs` and `ReportBuilder.savedHealthInputs`), so
/// the two never disagree.
@immutable
class HealthInputs {
  const HealthInputs({
    this.milOn,
    this.storedCodes,
    this.pendingCodes,
    this.reportedCodes,
    this.permanentOnly,
    this.selfTests,
    this.selfTestsUnfinished,
    this.clearedKm,
    this.coolantC,
    this.rpm,
    this.batteryV,
  });

  /// The check-engine light, from the car's monitor status (PID 01).
  final bool? milOn;

  /// Codes a fault scan read. Null when no scan has read them: then nothing
  /// is said about them – never "none".
  final int? storedCodes;
  final int? pendingCodes;

  /// How many stored codes the car's monitor status (PID 01) reports, which
  /// it gives without a scan. Only used while [storedCodes] is unknown.
  final int? reportedCodes;

  /// Permanent codes (mode 0A) the car keeps that a scan didn't also read as
  /// stored or pending: cleared, but not yet proven fixed by the car's own
  /// self-tests. Null when they weren't read; empty when the car keeps none.
  final List<String>? permanentOnly;

  /// How many emissions self-tests (readiness monitors) the car has, and
  /// how many of them haven't finished. Null when readiness wasn't read.
  final int? selfTests;
  final int? selfTestsUnfinished;

  /// Distance driven since the codes were last cleared (PID 31), when the
  /// car reports it.
  final double? clearedKm;

  final double? coolantC;
  final double? rpm;

  /// Control-module voltage, or the scanner's own port voltage as a fallback.
  final double? batteryV;

  @override
  bool operator ==(Object other) =>
      other is HealthInputs &&
      other.milOn == milOn &&
      other.storedCodes == storedCodes &&
      other.pendingCodes == pendingCodes &&
      other.reportedCodes == reportedCodes &&
      listEquals(other.permanentOnly, permanentOnly) &&
      other.selfTests == selfTests &&
      other.selfTestsUnfinished == selfTestsUnfinished &&
      other.clearedKm == clearedKm &&
      other.coolantC == coolantC &&
      other.rpm == rpm &&
      other.batteryV == batteryV;

  @override
  int get hashCode => Object.hash(
    milOn,
    storedCodes,
    pendingCodes,
    reportedCodes,
    permanentOnly == null ? null : Object.hashAll(permanentOnly!),
    selfTests,
    selfTestsUnfinished,
    clearedKm,
    coolantC,
    rpm,
    batteryV,
  );
}

@immutable
class HealthScore {
  const HealthScore({
    required this.score,
    required this.level,
    required this.factors,
    required this.checks,
  });

  /// Null when there is not enough real data to say anything.
  final int? score;
  final HealthLevel level;
  final List<HealthFactor> factors;

  /// How many independent checks contributed.
  final int checks;

  String get headline => switch (level) {
    HealthLevel.good => 'Looking healthy',
    HealthLevel.fair => 'Worth a closer look',
    HealthLevel.attention => 'Needs attention',
    HealthLevel.unknown => 'Not enough data yet',
  };

  /// What one permanent code nothing else covers costs: enough on its own
  /// to take a car below "Looking healthy". Each more adds 4, up to 24.
  static const int permanentPenalty = 16;

  /// Codes cleared less than this far back count as a recent clear (the
  /// used-car check's line): most self-tests haven't had the chance to run.
  static const double recentClearKm = ClearedHistory.recentDistanceKm;

  /// A simple, transparent heuristic – not a diagnosis. Every deduction is
  /// listed in [factors] so the user can see exactly why.
  static HealthScore compute(HealthInputs i) {
    var penalty = 0;
    var checks = 0;
    final factors = <HealthFactor>[];

    // Trouble codes. Only a scan reads them; before one, the check-engine
    // light and the count the car reports are all there is, and nothing is
    // said about codes nobody has read.
    final stored = i.storedCodes;
    if (stored != null) {
      checks++;
      final pending = i.pendingCodes;
      if (i.milOn == true) penalty += 25;
      penalty += (stored * 10).clamp(0, 30);
      penalty += ((pending ?? 0) * 4).clamp(0, 12);
      if (i.milOn == true || stored > 0) {
        factors.add(
          HealthFactor(
            'Fault codes',
            [
              if (i.milOn == true) 'Check-engine light is on',
              if (stored > 0) '$stored stored',
              if (pending != null && pending > 0) '$pending pending',
            ].join(' · '),
            FactorStatus.bad,
          ),
        );
      } else if (pending != null && pending > 0) {
        factors.add(
          HealthFactor(
            'Fault codes',
            '$pending pending – seen once, not confirmed',
            FactorStatus.warn,
          ),
        );
      } else if (pending == null) {
        // Pending codes not read: never a tick for what wasn't checked.
        factors.add(
          const HealthFactor(
            'Fault codes',
            'No stored codes – pending codes not read',
            FactorStatus.info,
          ),
        );
      } else {
        factors.add(
          const HealthFactor(
            'Fault codes',
            'No stored or pending codes',
            FactorStatus.ok,
          ),
        );
      }
    } else if (i.milOn != null || i.reportedCodes != null) {
      checks++;
      final reported = i.reportedCodes ?? 0;
      if (i.milOn == true) penalty += 25;
      penalty += (reported * 10).clamp(0, 30);
      if (i.milOn == true || reported > 0) {
        final found = [
          if (i.milOn == true) 'Check-engine light on',
          if (reported > 0)
            '$reported stored ${reported == 1 ? 'code' : 'codes'} reported',
        ].join(' · ');
        factors.add(
          HealthFactor(
            'Fault codes',
            reported > 0
                ? '$found – scan to read them'
                : '$found – codes not read yet',
            FactorStatus.bad,
          ),
        );
      } else {
        // Only what was read: the light, else the count the car gave.
        factors.add(
          HealthFactor(
            'Fault codes',
            i.milOn == false
                ? 'Light off – scan to read stored and pending codes'
                : '0 stored codes reported – scan to read stored and '
                      'pending codes',
            FactorStatus.info,
          ),
        );
      }
    } else {
      factors.add(
        const HealthFactor(
          'Fault codes',
          'Not scanned yet – run a scan for a fuller picture',
          FactorStatus.info,
        ),
      );
    }

    // A permanent code nothing else covers is a fault that was cleared but
    // not yet proven fixed – what a clear before a sale leaves behind. It is
    // part of the scan's check, and enough to stop the car looking healthy.
    final kept = i.permanentOnly ?? const <String>[];
    if (kept.isNotEmpty) {
      penalty += (permanentPenalty + 4 * (kept.length - 1)).clamp(0, 24);
      final n = kept.length;
      factors.add(
        HealthFactor(
          'Permanent codes',
          '${n == 1 ? '1 permanent code' : '$n permanent codes'} '
              '(${kept.join(', ')}) – cleared, but not yet proven fixed',
          FactorStatus.warn,
        ),
      );
    }

    // Self-tests still to finish aren't a fault, so they cost nothing – but
    // after a recent clear they are why "no codes" can't be the whole story.
    final tests = i.selfTests, waiting = i.selfTestsUnfinished;
    if (tests != null && tests > 0 && waiting != null && waiting > 0) {
      final km = i.clearedKm;
      final recent = km != null && km >= 0 && km < recentClearKm;
      final unfinished = '$waiting of $tests self-tests unfinished';
      factors.add(
        HealthFactor(
          'Self-tests',
          recent
              ? 'Codes cleared ${km < 1 ? 'less than 1 km' : '${km.floor()} km'} '
                    'ago · $unfinished'
              : '$unfinished – they finish as you drive',
          FactorStatus.info,
        ),
      );
    }

    final running = MetricCatalog.isEngineRunning(i.rpm);

    // Coolant temperature, judged by the same limits as the dashboard.
    final t = i.coolantC;
    if (t != null) {
      checks++;
      final limits = MetricCatalog.forKey('coolant_temp');
      if (t > (limits?.alertAbove ?? 115)) {
        penalty += 30;
        factors.add(
          HealthFactor(
            'Coolant',
            '${t.round()}°C – very hot, stop safely and let it cool',
            FactorStatus.bad,
          ),
        );
      } else if (t > (limits?.cautionAbove ?? 110)) {
        penalty += 10;
        factors.add(
          HealthFactor(
            'Coolant',
            '${t.round()}°C – running hot',
            FactorStatus.warn,
          ),
        );
      } else if (t < 60 && running == true) {
        factors.add(
          HealthFactor(
            'Coolant',
            '${t.round()}°C – still warming up',
            FactorStatus.info,
          ),
        );
      } else {
        factors.add(
          HealthFactor('Coolant', '${t.round()}°C – normal', FactorStatus.ok),
        );
      }
    }

    // Battery and charging, by the battery test's own lines (see
    // VoltageLevel). With the engine state unknown, only what is abnormal
    // either way counts against the score.
    final v = i.batteryV;
    if (v != null && v.isFinite) {
      checks++;
      final label = running == true ? 'Charging' : 'Battery';
      final vs = formatVolts(v);
      switch (VoltageLevel.of(v, engineRunning: running)) {
        case VoltageLevel.veryLow:
          penalty += running == true ? 25 : 20;
          factors.add(
            HealthFactor(label, switch (running) {
              true => '$vs – not charging',
              false => '$vs – flat',
              null => '$vs – very low',
            }, FactorStatus.bad),
          );
        case VoltageLevel.low:
          penalty += running == true ? 10 : 8;
          factors.add(
            HealthFactor(
              label,
              running == true
                  ? '$vs – low for a running engine'
                  : '$vs – on the low side',
              FactorStatus.warn,
            ),
          );
        case VoltageLevel.high:
          penalty += 20;
          factors.add(
            HealthFactor(label, '$vs – unusually high', FactorStatus.bad),
          );
        case VoltageLevel.normal:
          factors.add(
            HealthFactor(label, switch (running) {
              true => '$vs – healthy',
              false => '$vs – good',
              null => '$vs – normal',
            }, FactorStatus.ok),
          );
      }
    }

    if (checks < 2) {
      return HealthScore(
        score: null,
        level: HealthLevel.unknown,
        factors: factors,
        checks: checks,
      );
    }
    final score = (100 - penalty).clamp(0, 100);
    final level = score >= 85
        ? HealthLevel.good
        : score >= 65
        ? HealthLevel.fair
        : HealthLevel.attention;
    return HealthScore(
      score: score,
      level: level,
      factors: factors,
      checks: checks,
    );
  }
}

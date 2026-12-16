import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'battery_test_result.dart';
import 'battery_thresholds.dart';

/// How a check came out. Unknown is never "all clear": it means the reading
/// could not be judged (surface charge, a start too quick to catch …).
enum BatteryStatus {
  good,
  caution,
  alert,
  unknown;

  /// Spoken and written with the colour, so colour is never the only signal.
  String get word => switch (this) {
    good => 'Good',
    caution => 'Worth a look',
    alert => 'Needs attention',
    unknown => 'Not judged',
  };
}

/// One check's verdict: a status, a short title and a calm explanation.
@immutable
class StepVerdict {
  const StepVerdict(this.status, this.title, this.detail);

  final BatteryStatus status;

  /// "Fully charged", "Strong start".
  final String title;

  /// One or two sentences: what the reading means.
  final String detail;
}

/// The whole test in a few lines: the headline, what to do next and whether
/// a jump starter is worth keeping handy.
@immutable
class BatterySummary {
  const BatterySummary({
    required this.status,
    required this.headline,
    required this.nextSteps,
    required this.suggestJumpStarter,
    this.battery,
    this.charging,
  });

  /// The most serious status of all the checks.
  final BatteryStatus status;

  /// The battery checks (resting, starting) and charging checks (idle,
  /// under load) on their own; null when none of them ran.
  final BatteryStatus? battery;
  final BatteryStatus? charging;
  final String headline;
  final List<String> nextSteps;

  /// The battery looks low or weak, or the engine did not start.
  final bool suggestJumpStarter;
}

/// Turns readings into plain-English results. Every threshold comes from
/// [BatteryThresholds]; the wording keeps them typical, never a diagnosis.
class BatteryAssessment {
  const BatteryAssessment._();

  static const restingLabel = 'Resting voltage';
  static const crankLabel = 'Starting';
  static const chargingLabel = 'Charging at idle';
  static const loadLabel = 'Under load';

  /// What a voltage test can and cannot tell. Shown with every result.
  static const limits =
      'A voltage test is a guide, not a load test. It can spot a flat '
      'battery, a weak start or a charging problem, but only a load test at '
      'a battery or auto shop can confirm a battery’s health. The scanner’s '
      'reading can differ from a multimeter by a tenth of a volt or two, and '
      'it reads several times a second while starting, so the true lowest '
      'point can be a little lower than shown.';

  /// The calm tie-in to the jump starter, shown when the battery looks low
  /// or weak.
  static const jumpStarterTip =
      "Keep your Boost N' Inflate IQ charged – it can jump-start this car.";

  /// Added to a resting verdict measured while the car answered: its
  /// ignition was on, and its modules were drawing current.
  static const ignitionOnNote =
      'Measured with the ignition on, so it may read 0.1–0.3 V low.';

  // ------------------------------------------------------------ steps --

  static StepVerdict resting(RestingReading r) {
    final band = ChargeBand.of(r.volts);
    final ran = r.minutesSinceRunning;
    final ranText = ran == null
        ? ''
        : ran <= 1
        ? 'Your engine was running moments before this reading'
        : 'Your engine was running about $ran minutes before this reading';
    final readsHigh = ran == null
        ? ''
        : ' $ranText, so it may read a little high.';
    final mayBeLower = ran == null
        ? ''
        : ' $ranText, so the true charge may be lower still.';
    final mayReadHigh = ran == null
        ? ''
        : ' $ranText, which can make it read a little high.';
    final ignition = r.ignitionOn ? ' $ignitionOnNote' : '';
    return switch (band) {
      ChargeBand.full => StepVerdict(
        BatteryStatus.good,
        'Fully charged',
        'About 100 % charged – typical of a healthy battery at rest.'
            '$readsHigh$ignition',
      ),
      ChargeBand.threeQuarters => StepVerdict(
        BatteryStatus.good,
        'Well charged',
        'About 75 % charged. Fine for everyday use; a long drive or a '
            'battery charger would top it up.$readsHigh$ignition',
      ),
      // With the ignition on, a well-charged battery can read this low, so
      // this reading alone doesn't call it low.
      ChargeBand.half when r.ignitionOn => StepVerdict(
        BatteryStatus.unknown,
        'Half charged or more',
        'About 50 % charged as measured. With the ignition on a battery '
            'reads about 0.1–0.3 V low, so it may be better charged than '
            'this – switch the ignition fully off and measure again for a '
            'true reading.$mayReadHigh',
      ),
      ChargeBand.half => StepVerdict(
        BatteryStatus.caution,
        'Half charged',
        'About 50 % charged. A battery left this low wears out sooner – '
            'give it a full charge.$mayBeLower',
      ),
      ChargeBand.quarter => StepVerdict(
        BatteryStatus.caution,
        'Low',
        'About 25 % charged or less. It may struggle to start the car, '
            'especially on a cold morning – charge it soon.'
            '$mayBeLower$ignition',
      ),
      ChargeBand.flat => StepVerdict(
        BatteryStatus.alert,
        'Flat',
        'Discharged – the car may not start. Charge the battery fully, and '
            'have it tested if it goes flat again.$ignition',
      ),
      ChargeBand.surfaceCharge => StepVerdict(
        BatteryStatus.unknown,
        'Reads high',
        'Higher than a battery at rest – usually surface charge from a '
            'recent drive or charger. For a true reading, test again after '
            'the car has sat for a few hours.$ignition',
      ),
    };
  }

  static StepVerdict crank(CrankReading r) {
    final low = formatVolts(r.lowest);
    final band = CrankBand.of(r.lowest);
    if (!r.dipSeen) {
      return StepVerdict(
        BatteryStatus.unknown,
        'Too quick to measure',
        'The engine started before the scanner caught the lowest voltage '
            '(the lowest it saw was $low). A quick start is usually a good '
            'sign, but this test couldn’t measure it.',
      );
    }
    final started = r.started;
    if (started == null) {
      // The dip itself was measured, so a weak one is still weak; whether
      // the engine then ran is left open.
      return band == CrankBand.weak
          ? StepVerdict(
              BatteryStatus.alert,
              'Weak',
              'The lowest was $low. Dropping below 9.6 V while starting is '
                  'typical of a weak or ageing battery, or one low on '
                  'charge. The scanner couldn’t tell whether the engine '
                  'started: the car wasn’t answering and the voltage stayed '
                  'under 13 V.',
            )
          : StepVerdict(
              BatteryStatus.unknown,
              'Couldn’t confirm the start',
              'The voltage dipped to $low as the engine cranked, but the car '
                  'wasn’t answering and the voltage stayed under 13 V, so '
                  'the scanner couldn’t tell whether it started.',
            );
    }
    if (!started) {
      return band == CrankBand.weak
          ? StepVerdict(
              BatteryStatus.alert,
              'Didn’t start – weak',
              'The voltage dropped to $low and the engine didn’t start. The '
                  'battery may be too weak or flat to start it.',
            )
          : StepVerdict(
              BatteryStatus.unknown,
              'Didn’t start',
              'The voltage held up at $low but the engine didn’t start, so '
                  'the battery may not be the cause.',
            );
    }
    final noRise = r.startedByRpm
        ? ' The voltage stayed under 13 V after starting – the charging '
              'check looks at this.'
        : '';
    return switch (band) {
      CrankBand.good => StepVerdict(
        BatteryStatus.good,
        'Strong start',
        'The lowest was $low – staying above 10 V while starting is typical '
            'of a healthy battery.$noRise',
      ),
      CrankBand.fair => StepVerdict(
        BatteryStatus.caution,
        'A little weak',
        'The lowest was $low, just under the typical 10 V. The battery is '
            'coping, but it may be ageing or low on charge.$noRise',
      ),
      CrankBand.weak => StepVerdict(
        BatteryStatus.alert,
        'Weak',
        'The lowest was $low. Dropping below 9.6 V while starting is typical '
            'of a weak or ageing battery, or one low on charge.$noRise',
      ),
    };
  }

  static StepVerdict charging(ChargingReading r) {
    final band = ChargingBand.of(r.volts);
    final unsure =
        r.idleRpm == null &&
            (band == ChargingBand.notCharging ||
                band == ChargingBand.notChargingNow)
        ? ' If the engine wasn’t running, start it and test again.'
        : '';
    return switch (band) {
      ChargingBand.normal => const StepVerdict(
        BatteryStatus.good,
        'Charging normally',
        '13.5–14.8 V at idle is typical of a healthy alternator.',
      ),
      ChargingBand.high => const StepVerdict(
        BatteryStatus.caution,
        'A little high',
        'Just above the typical 14.8 V. This can be normal in cold weather '
            'or with some AGM batteries; if it stays this high, have the '
            'charging system checked.',
      ),
      ChargingBand.overCharging => const StepVerdict(
        BatteryStatus.alert,
        'Over-charging',
        'Above 15 V. Too much voltage shortens battery life – have the '
            'charging system (the voltage regulator) checked soon.',
      ),
      ChargingBand.low => const StepVerdict(
        BatteryStatus.caution,
        'On the low side',
        'Below the typical 13.5 V. This can be normal for smart alternators, '
            'which charge in bursts – test again after a drive.',
      ),
      ChargingBand.notChargingNow => StepVerdict(
        BatteryStatus.caution,
        'Not charging right now',
        'This can be normal for smart alternators, which rest when the '
            'battery is full. Test again after a 20-minute drive; if it stays '
            'under 13 V, have the charging system checked.$unsure',
      ),
      ChargingBand.notCharging => StepVerdict(
        BatteryStatus.alert,
        'Not charging',
        'Below the battery’s own voltage, so the battery is running the car '
            'on its own. Have the alternator and its drive belt checked '
            'soon.$unsure',
      ),
    };
  }

  static StepVerdict load(LoadReading r) => switch (LoadBand.of(r.volts)) {
    LoadBand.holding => const StepVerdict(
      BatteryStatus.good,
      'Holding up well',
      'Stayed above 13 V with the lights, fan and demister on.',
    ),
    LoadBand.overCharging => const StepVerdict(
      BatteryStatus.alert,
      'Over-charging',
      'Above 15 V – have the charging system (the voltage regulator) '
          'checked soon.',
    ),
    LoadBand.low => const StepVerdict(
      BatteryStatus.caution,
      'Only just keeping up',
      'Dropped under 13 V with the lights, fan and demister on. Some cars do '
          'this at idle; if it stays this low after a drive, have the '
          'charging system checked.',
    ),
    LoadBand.notKeepingUp => const StepVerdict(
      BatteryStatus.alert,
      'Not keeping up',
      'Dropped below the battery’s own voltage, so the battery is helping '
          'run the lights and fan. Have the charging system checked.',
    ),
  };

  // ---------------------------------------------------------- summary --

  /// The most serious of [all]; unknown only when nothing else is known;
  /// null when [all] holds nothing.
  static BatteryStatus? worst(Iterable<BatteryStatus?> all) {
    final s = all.whereType<BatteryStatus>().toSet();
    if (s.isEmpty) return null;
    for (final level in const [
      BatteryStatus.alert,
      BatteryStatus.caution,
      BatteryStatus.good,
    ]) {
      if (s.contains(level)) return level;
    }
    return BatteryStatus.unknown;
  }

  static BatterySummary summarise(BatteryTestResult r) {
    final rest = r.resting == null ? null : resting(r.resting!);
    final start = r.crank == null ? null : crank(r.crank!);
    final idle = r.charging == null ? null : charging(r.charging!);
    final loaded = r.load == null ? null : load(r.load!);
    final restBand = r.resting == null ? null : ChargeBand.of(r.resting!.volts);
    final idleBand = r.charging == null
        ? null
        : ChargingBand.of(r.charging!.volts);
    final loadBand = r.load == null ? null : LoadBand.of(r.load!.volts);
    // Only a start the car itself denied: one that couldn't be confirmed
    // is never reported as a failed start.
    final noStart =
        r.crank != null && r.crank!.dipSeen && r.crank!.started == false;
    final crankWeak = start?.status == BatteryStatus.alert;
    final crankFair = start?.status == BatteryStatus.caution;
    // With the ignition on a well-charged battery can read half charged, so
    // that reading alone doesn't call the battery low.
    final halfWithIgnition =
        restBand == ChargeBand.half && r.resting!.ignitionOn;
    final lowCharge =
        (restBand == ChargeBand.half && !halfWithIgnition) ||
        restBand == ChargeBand.quarter;
    // Nothing showed the engine running for the charging checks: no start
    // was confirmed and the car didn't report its speed. A low reading then
    // only means "not charging" if the engine was running.
    final engineUnsure =
        r.crank?.started != true && r.charging?.idleRpm == null;

    final battery = worst([rest?.status, start?.status]);
    final chargingStatus = worst([idle?.status, loaded?.status]);
    final overall = worst([battery, chargingStatus]) ?? BatteryStatus.unknown;

    final String headline;
    if (crankWeak) {
      headline = noStart
          ? 'Your battery couldn’t start the engine'
          : 'Your battery looks weak';
    } else if (restBand == ChargeBand.flat) {
      headline = 'Your battery is flat';
    } else if (idleBand == ChargingBand.overCharging ||
        loadBand == LoadBand.overCharging) {
      headline = 'Your car may be over-charging';
    } else if (idleBand == ChargingBand.notCharging) {
      headline = engineUnsure
          ? 'Your car may not be charging the battery'
          : 'Your car isn’t charging the battery';
    } else if (loadBand == LoadBand.notKeepingUp) {
      headline = engineUnsure
          ? 'Charging may not be keeping up'
          : 'Charging isn’t keeping up';
    } else if (crankFair) {
      headline = 'Your battery is a little weak';
    } else if (lowCharge) {
      headline = 'Your battery is low on charge';
    } else if (idleBand == ChargingBand.low ||
        idleBand == ChargingBand.notChargingNow ||
        loadBand == LoadBand.low) {
      headline = 'Charging is on the low side';
    } else if (idleBand == ChargingBand.high) {
      headline = 'Charging is a little high';
    } else if (noStart) {
      headline = 'The engine didn’t start';
    } else if (battery == BatteryStatus.good &&
        chargingStatus == BatteryStatus.good) {
      headline = 'Battery and charging look healthy';
    } else if (battery == BatteryStatus.good) {
      headline = 'Your battery looks healthy';
    } else if (chargingStatus == BatteryStatus.good) {
      headline = 'Charging looks healthy';
    } else {
      headline = 'Not enough to judge this time';
    }

    // A low charge alone can make a start weak, so charging comes first.
    final lowOrFlat = lowCharge || restBand == ChargeBand.flat;
    final steps = <String>[];
    if (crankWeak && noStart) {
      steps.add(
        'Jump-start the car, then have the battery load-tested at a battery '
        'or auto shop.',
      );
    }
    if (restBand == ChargeBand.flat) {
      steps.add(
        'Charge the battery fully with a battery charger, then test again. '
        'If it goes flat again within a few days, have it load-tested.',
      );
    } else if (lowCharge) {
      steps.add(
        'Give the battery a full charge – a drive of 30 minutes or more, or '
        'a battery charger – then test again.',
      );
    }
    if (crankWeak && !noStart) {
      steps.add(
        lowOrFlat
            ? 'If starting is still weak after a full charge, have the '
                  'battery load-tested at a battery or auto shop.'
            : 'Have the battery load-tested at a battery or auto shop.',
      );
    }
    if (crankFair) {
      steps.add(
        lowOrFlat
            ? 'If starting is still a little weak after a full charge, '
                  'consider a load test at a battery or auto shop.'
            : 'Consider a load test at a battery or auto shop – an ageing '
                  'battery often gives up on the first cold morning.',
      );
    }
    if (noStart && !crankWeak) {
      steps.add(
        'If the engine cranked normally but didn’t start, the battery '
        'probably isn’t the cause – have a mechanic look at it.',
      );
    }
    if (idleBand == ChargingBand.notCharging) {
      steps.add(
        engineUnsure
            ? 'If the engine was running for the charging check, have the '
                  'alternator and its drive belt checked by a mechanic soon.'
            : 'Have the alternator and its drive belt checked by a mechanic '
                  'soon.',
      );
    } else if (idleBand == ChargingBand.overCharging ||
        loadBand == LoadBand.overCharging) {
      steps.add(
        'Have the charging system checked soon – over-charging shortens '
        'battery life.',
      );
    } else if (idleBand == ChargingBand.low ||
        idleBand == ChargingBand.notChargingNow) {
      steps.add(
        'Test the charging again after a 20-minute drive. If it’s still '
        'under 13 V, have the charging system checked.',
      );
    } else if (idleBand == ChargingBand.high) {
      steps.add(
        'If charging stays above 14.8 V, have the charging system checked.',
      );
    }
    if (loadBand == LoadBand.notKeepingUp &&
        idleBand != ChargingBand.notCharging) {
      steps.add(
        engineUnsure
            ? 'If the engine was running with the lights and fan on, have '
                  'the charging system checked – it isn’t keeping up with '
                  'them.'
            : 'Have the charging system checked – it isn’t keeping up with '
                  'the lights and fan.',
      );
    } else if (loadBand == LoadBand.low &&
        idleBand != ChargingBand.low &&
        idleBand != ChargingBand.notChargingNow) {
      steps.add(
        'Test under load again after a drive. If it still drops under 13 V, '
        'have the charging system checked.',
      );
    }
    if (restBand == ChargeBand.surfaceCharge) {
      steps.add(
        'For a true resting reading, test again after the car has sat for a '
        'few hours.',
      );
    } else if (halfWithIgnition) {
      steps.add(
        'For a true resting reading, switch the ignition fully off – take '
        'the key out, or press the start button until the dashboard goes '
        'dark – and test again.',
      );
    }
    if (steps.isEmpty) {
      steps.add(
        overall == BatteryStatus.good
            ? 'Nothing to do now. Test again every few months, and before a '
                  'long trip.'
            : 'Run the test again another time to fill in the checks that '
                  'couldn’t be judged.',
      );
    }

    return BatterySummary(
      status: overall,
      battery: battery,
      charging: chargingStatus,
      headline: headline,
      nextSteps: List.unmodifiable(steps),
      suggestJumpStarter:
          battery == BatteryStatus.caution ||
          battery == BatteryStatus.alert ||
          noStart,
    );
  }

  // ------------------------------------------------------------ share --

  /// A plain-text copy of [r] for the share sheet.
  static String shareText(BatteryTestResult r) {
    final s = summarise(r);
    final b = StringBuffer();
    final car = r.vehicleName;
    b.writeln(
      car == null || car.isEmpty
          ? 'Battery & charging test'
          : 'Battery & charging test – $car',
    );
    // A no-break space keeps "AM"/"PM" with its time if a message wraps.
    b.writeln(DateFormat('EEEE d MMMM yyyy, h:mm\u00a0a').format(r.testedAt));
    if (r.simulated) {
      b.writeln(
        'SIMULATED – from the app’s built-in demo scanner, not a real '
        'vehicle.',
      );
    }
    b
      ..writeln()
      ..writeln(s.headline)
      ..writeln();
    void line(String label, String value, StepVerdict v) =>
        b.writeln('$label: $value – ${v.title}. ${v.detail}');
    final rest = r.resting, start = r.crank, idle = r.charging, ld = r.load;
    if (rest != null) {
      line(
        '$restingLabel (engine off)',
        formatVolts(rest.volts),
        resting(rest),
      );
    }
    if (start != null) {
      line(crankLabel, 'lowest ${formatVolts(start.lowest)}', crank(start));
    }
    if (idle != null) {
      line(chargingLabel, formatVolts(idle.volts), charging(idle));
    }
    if (ld != null) line(loadLabel, formatVolts(ld.volts), load(ld));
    b
      ..writeln()
      ..writeln('Next steps');
    for (final (i, step) in s.nextSteps.indexed) {
      b.writeln('${i + 1}. $step');
    }
    b
      ..writeln()
      ..writeln(
        'Measured with My Garage Hero IQ at the car’s diagnostic port. '
        '$limits',
      );
    return b.toString().trimRight();
  }
}

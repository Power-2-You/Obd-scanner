/// Typical voltages for a 12-volt lead-acid or AGM car battery and its
/// charging system – every battery voltage line in the app, in one place.
/// The battery test judges its steps by them, and the dashboard's health
/// score, its voltage readings (the metric catalogue) and the Shop's
/// suggestion all judge a live voltage by them through [VoltageLevel], so
/// no two screens disagree about the same reading.
///
/// These are the figures battery makers and battery shops commonly quote.
/// They are a guide, not a specification: temperature, battery type and the
/// car's own wiring all shift them a little, and a scanner's voltage reading
/// can differ from a multimeter by a tenth of a volt or two. Results built
/// on them are always worded as "typical", never as a measured diagnosis.
class BatteryThresholds {
  const BatteryThresholds._();

  // ---------------------------------------------- resting (engine off) --

  /// At or above: fully charged (about 100 %).
  static const double restingFull = 12.6;

  /// At or above: about 75 % charged.
  static const double resting75 = 12.4;

  /// At or above: about 50 % charged.
  static const double resting50 = 12.2;

  /// About 25 % charged. Readings from [restingFlat] up to [resting50] are
  /// reported as "about 25 % or less".
  static const double resting25 = 12.0;

  /// Below: discharged (flat).
  static const double restingFlat = 11.9;

  /// Above: not at rest – surface charge left by a recent drive or charger.
  static const double restingSurfaceCharge = 13.0;

  /// At or above: something is charging the battery right now (the engine
  /// is running or a charger is connected), so it cannot be judged at rest.
  static const double restingCharging = 13.4;

  // -------------------------------------------------- starting (crank) --

  /// Lowest voltage while starting at or above this: a strong start.
  static const double crankGood = 10.0;

  /// Lowest voltage while starting below this: weak. In between: a little
  /// weak.
  static const double crankWeak = 9.6;

  /// A starter motor pulls a 12-volt system below this. A smaller dip means
  /// the scanner did not catch the crank (or nobody turned the key).
  static const double crankDipBelow = 11.6;

  /// …or this far below the voltage when the button was tapped.
  static const double crankDipDrop = 1.0;

  /// Rising to this after the dip: the engine is running and the alternator
  /// has started charging.
  static const double engineStarted = 13.0;

  // -------------------------------------------- charging (engine idling) --

  /// The typical charging band at idle.
  static const double chargingMin = 13.5;
  static const double chargingMax = 14.8;

  /// Above: over-charging.
  static const double overCharging = 15.0;

  /// Below: not charging right now. Cars with smart charging rest the
  /// alternator at times and can sit here (12.6–13.2 V), so this alone is
  /// never called a fault.
  static const double notCharging = 13.0;

  /// Below the battery's own resting voltage: the battery, not the
  /// alternator, is running the car.
  static const double discharging = 12.6;

  // ------------------------------------------------ under load (idling) --

  /// With the headlights, heater fan and rear demister on, at or above this
  /// the charging system is keeping up.
  static const double loadGood = 13.0;

  /// Below: the battery is helping supply the load.
  static const double loadLow = 12.6;
}

/// [v] to the nearest 0.1 V – the scanner's own resolution – so a value is
/// judged exactly as it is shown.
double roundVolts(double v) => (v * 10 + 1e-6).roundToDouble() / 10;

/// "12.6 V".
String formatVolts(double v) => '${roundVolts(v).toStringAsFixed(1)} V';

/// How charged a battery is, judged from its resting voltage.
enum ChargeBand {
  full(100),
  threeQuarters(75),
  half(50),
  quarter(25),
  flat(0),

  /// Above a resting battery's range: surface charge from a recent drive or
  /// charge, so the charge cannot be judged.
  surfaceCharge(null);

  const ChargeBand(this.percent);

  /// Approximate state of charge; null when it cannot be judged.
  final int? percent;

  static ChargeBand of(double volts) {
    final v = roundVolts(volts);
    if (v > BatteryThresholds.restingSurfaceCharge) return surfaceCharge;
    if (v >= BatteryThresholds.restingFull) return full;
    if (v >= BatteryThresholds.resting75) return threeQuarters;
    if (v >= BatteryThresholds.resting50) return half;
    if (v >= BatteryThresholds.restingFlat) return quarter;
    return flat;
  }
}

/// How well the battery held up while starting, judged from the lowest
/// voltage seen.
enum CrankBand {
  good,
  fair,
  weak;

  static CrankBand of(double lowest) {
    final v = roundVolts(lowest);
    if (v >= BatteryThresholds.crankGood) return good;
    if (v >= BatteryThresholds.crankWeak) return fair;
    return weak;
  }
}

/// What the voltage at idle says about charging.
enum ChargingBand {
  overCharging,
  high,
  normal,

  /// 13.0–13.5 V: below typical; often normal for smart alternators.
  low,

  /// 12.6–13.0 V: not charging right now; can be normal for smart
  /// alternators, so re-test after a drive rather than call it a fault.
  notChargingNow,

  /// Below 12.6 V: the battery is running the car.
  notCharging;

  static ChargingBand of(double volts) {
    final v = roundVolts(volts);
    if (v > BatteryThresholds.overCharging) return overCharging;
    if (v > BatteryThresholds.chargingMax) return high;
    if (v >= BatteryThresholds.chargingMin) return normal;
    if (v >= BatteryThresholds.notCharging) return low;
    if (v >= BatteryThresholds.discharging) return notChargingNow;
    return notCharging;
  }
}

/// What the voltage at idle with lights, fan and demister on says.
enum LoadBand {
  overCharging,
  holding,
  low,
  notKeepingUp;

  static LoadBand of(double volts) {
    final v = roundVolts(volts);
    if (v > BatteryThresholds.overCharging) return overCharging;
    if (v >= BatteryThresholds.loadGood) return holding;
    if (v >= BatteryThresholds.loadLow) return low;
    return notKeepingUp;
  }
}

/// What a live battery voltage says – the one rule the dashboard's health
/// score, its voltage readings and the Shop's suggestion share, drawn on
/// the battery test's own lines.
///
/// The battery test's steps are a little more particular. Parked at idle it
/// also calls 13.0–13.5 V "on the low side" and 14.8–15.0 V "a little
/// high"; a car being driven often sits there for a while (smart
/// alternators, cold mornings), so a live reading there is left alone.
enum VoltageLevel {
  /// Engine off: flat, under [BatteryThresholds.restingFlat]. Running: not
  /// charging, under the battery's own voltage
  /// ([BatteryThresholds.discharging]).
  veryLow,

  /// Engine off: under about 75 % charged ([BatteryThresholds.resting75]).
  /// Running: not charging right now ([BatteryThresholds.notCharging]).
  low,

  normal,

  /// Over [BatteryThresholds.overCharging], whatever the engine is doing.
  high;

  bool get isLow => this == veryLow || this == low;

  /// Judges [volts] as it is shown, to 0.1 V. With [engineRunning] null
  /// (not known) only what is abnormal either way is flagged, by the
  /// engine-off lines: a reading under them is low whether the battery is
  /// resting or the engine is running.
  static VoltageLevel of(double volts, {bool? engineRunning}) {
    final v = roundVolts(volts);
    if (v > BatteryThresholds.overCharging) return high;
    final (veryLowBelow, lowBelow) = engineRunning == true
        ? (BatteryThresholds.discharging, BatteryThresholds.notCharging)
        : (BatteryThresholds.restingFlat, BatteryThresholds.resting75);
    if (v < veryLowBelow) return veryLow;
    if (v < lowBelow) return low;
    return normal;
  }
}

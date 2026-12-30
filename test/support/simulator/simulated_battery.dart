import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_controller.dart';

/// How a demo car's 12-volt battery and alternator behave in the app's guided
/// battery test.
@immutable
class SimulatedBatteryProfile {
  const SimulatedBatteryProfile({
    required this.restingVolts,
    required this.crankVolts,
    required this.chargingVolts,
    this.ignitionDrop = 0.25,
    this.crankTime = const Duration(milliseconds: 1200),
    this.loadDrop = 0.25,
  });

  /// A healthy battery and alternator: 12.72 V at rest – about 12.6 V with
  /// the ignition on – a dip to about 10.3 V while starting, then about
  /// 14.1 V charging.
  static const healthy = SimulatedBatteryProfile(
    restingVolts: 12.72,
    crankVolts: 10.3,
    chargingVolts: 14.1,
    ignitionDrop: 0.12,
  );

  /// An ageing battery on a high-kilometre car: low at rest (about 12.2 V
  /// with the ignition on), a deep dip and a slow crank. The alternator is
  /// fine.
  static const tired = SimulatedBatteryProfile(
    restingVolts: 12.38,
    crankVolts: 9.35,
    chargingVolts: 14.0,
    ignitionDrop: 0.2,
    crankTime: Duration(milliseconds: 2300),
    loadDrop: 0.4,
  );

  /// A turbo-diesel's bigger battery turning a high-compression engine:
  /// about 12.7 V with the ignition on.
  static const diesel = SimulatedBatteryProfile(
    restingVolts: 12.82,
    crankVolts: 10.25,
    chargingVolts: 14.3,
    ignitionDrop: 0.12,
    crankTime: Duration(milliseconds: 1500),
  );

  /// At rest with the engine and the ignition off.
  final double restingVolts;

  /// Typical voltage while the starter motor turns.
  final double crankVolts;

  /// At idle once the alternator has settled.
  final double chargingVolts;

  /// How far the battery reads under [restingVolts] with the ignition on
  /// and the engine off: the car's computers and fuel pump draw current.
  final double ignitionDrop;

  /// How long the starter turns before the engine fires.
  final Duration crankTime;

  /// Drop at idle with the headlights, fan and rear demister on.
  final double loadDrop;
}

/// The demo car's 12-volt system while the app's guided battery test drives
/// it. A real driver switches the engine off, starts it and turns the lights
/// on by hand; the demo car acts out each of those when the test asks, and
/// its voltage then follows from the time since that moment – so the
/// readings the scanner reports come from the car's timeline, never from the
/// app.
///
/// Values are smooth functions of time (no randomness), so tests are exact.
class SimulatedBatteryTest implements BatteryTestDriver {
  SimulatedBatteryTest({
    required this.profile,
    required DateTime Function() clock,
    required bool engineRunning,
    this.ignitionOn = false,
    this.onEnd,
  }) : _clock = clock,
       _wasRunning = engineRunning,
       _since = clock();

  final SimulatedBatteryProfile profile;
  final DateTime Function() _clock;

  /// The car keeps its ignition on while the engine is off – it is still
  /// answering the scanner – so at rest the battery reads
  /// [SimulatedBatteryProfile.ignitionDrop] under its resting voltage, as a
  /// real car does. False for a car that is switched off: then only the
  /// moment before starting draws that current.
  final bool ignitionOn;

  /// Hands the car back when the test is over.
  final void Function(SimulatedBatteryTest test)? onEnd;

  @override
  void end() => onEnd?.call(this);

  /// Between the app's "starting the engine now" and the driver turning the
  /// key.
  static const keyDelay = Duration(milliseconds: 1500);

  /// The engine was running (the scenario's drive) when the test began.
  bool _wasRunning;

  /// When the driver was asked to start the engine; null until then.
  DateTime? _keyAt;
  bool _loads = false;
  DateTime? _loadsAt;
  final DateTime _since;

  /// The driver switches the engine off; the demo battery has rested.
  @override
  void switchEngineOff() {
    _keyAt = null;
    _wasRunning = false;
  }

  /// The driver starts the engine a moment from now ([keyDelay]).
  @override
  void startEngine() => _keyAt = _clock();

  /// The driver makes sure the engine is idling (it starts at once if not).
  @override
  void ensureRunning() {
    if (engineRunning) return;
    _keyAt = _clock().subtract(keyDelay + profile.crankTime * 4);
  }

  /// Headlights, heater fan and rear demister on or off.
  @override
  void setLoads(bool on) {
    _loads = on;
    _loadsAt = on ? _clock() : null;
  }

  double _seconds(DateTime from) =>
      _clock().difference(from).inMicroseconds / 1e6;

  /// Seconds since the driver was asked to start the engine.
  double? get _t => _keyAt == null ? null : _seconds(_keyAt!);

  double get _keyDelay => keyDelay.inMicroseconds / 1e6;
  double get _crankTime => profile.crankTime.inMicroseconds / 1e6;

  /// Seconds since the engine fired, or null when it is not running.
  double? get _runningFor {
    final t = _t;
    if (t == null) return _wasRunning ? 60 + _seconds(_since) : null;
    final r = t - _keyDelay - _crankTime;
    return r >= 0 ? r : null;
  }

  bool get _cranking {
    final t = _t;
    return t != null && t >= _keyDelay && t < _keyDelay + _crankTime;
  }

  bool get engineRunning => _runningFor != null;

  /// Engine speed: still, turning on the starter, or a fast idle settling.
  double get rpm {
    final t = _t;
    if (_cranking) return 220 + 30 * math.sin(2 * math.pi * 9 * t!);
    final r = _runningFor;
    if (r == null) return 0;
    return 760 + 140 * math.exp(-r / 4) + 12 * math.sin(r * 1.7);
  }

  /// Voltage at the battery terminals – what the scanner reads at the port.
  double get terminalVolts {
    final p = profile;
    final t = _t;
    if (_cranking) {
      final c = t! - _keyDelay;
      // The starter's inrush, then compression pulses at about 9 per second.
      if (c < 0.12) return p.crankVolts - 0.15;
      return p.crankVolts + 0.1 * math.sin(2 * math.pi * 9 * c);
    }
    final r = _runningFor;
    if (r == null) {
      // At rest: the ignition's draw while the car answers the scanner, or
      // while waiting to crank; nothing with the car switched off.
      final waiting = t != null && t < _keyDelay;
      return p.restingVolts -
          (ignitionOn || waiting ? p.ignitionDrop : 0) +
          0.004 * math.sin(_seconds(_since) * 1.3);
    }
    // The alternator picks up, overshoots a little while it replaces what
    // starting took, then settles.
    var v = r < 0.5
        ? p.crankVolts + 0.6 + (p.chargingVolts - p.crankVolts - 0.35) * r / 0.5
        : p.chargingVolts +
              0.25 * math.exp(-(r - 0.5) / 2.5) +
              0.03 * math.sin(r * 2.1);
    if (_loads) {
      final since = _seconds(_loadsAt!);
      v -= p.loadDrop + 0.5 * math.exp(-since / 0.4);
    }
    return v;
  }
}

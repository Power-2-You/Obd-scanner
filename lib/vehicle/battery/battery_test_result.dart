import 'package:flutter/foundation.dart';

/// Where a voltage came from.
enum VoltageSource {
  /// Measured by the scanner itself at the diagnostic port (`ATRV`) – the
  /// battery feed, available even with the ignition off.
  port,

  /// Reported by the engine computer (OBD-II PID 42, control module
  /// voltage) – only while the car is answering.
  module;

  static VoltageSource parse(Object? s) =>
      s == module.name ? module : VoltageSource.port;
}

/// One voltage reading, timed from the start of its step.
@immutable
class VoltageSample {
  const VoltageSample(this.at, this.volts);

  final Duration at;
  final double volts;

  List<num> toJson() => [at.inMilliseconds, (volts * 100).round()];

  static VoltageSample? fromJson(Object? j) {
    if (j is! List || j.length < 2) return null;
    final ms = j[0], cv = j[1];
    if (ms is! num || cv is! num) return null;
    return VoltageSample(Duration(milliseconds: ms.toInt()), cv / 100);
  }

  @override
  bool operator ==(Object other) =>
      other is VoltageSample && other.at == at && other.volts == volts;

  @override
  int get hashCode => Object.hash(at, volts);
}

double? _volts(Object? v) => v is num ? v.toDouble() : null;
int? _int(Object? v) => v is num ? v.toInt() : null;
Duration? _ms(Object? v) => v is num ? Duration(milliseconds: v.toInt()) : null;

/// What one step of the test measured.
@immutable
sealed class StepReading {
  const StepReading();
}

/// Step 1: the battery at rest, engine off.
class RestingReading extends StepReading {
  const RestingReading({
    required this.volts,
    required this.source,
    required this.samples,
    this.minutesSinceRunning,
    this.ignitionOn = false,
  });

  /// Middle (median) reading, to 0.1 V.
  final double volts;
  final VoltageSource source;

  /// Readings taken.
  final int samples;

  /// Minutes between the engine last being seen running and this reading,
  /// when the app saw it recently – a reading soon after a drive reads high.
  final int? minutesSinceRunning;

  /// The car answered while this was measured, so its ignition was on and
  /// its modules were drawing current: a battery reads about 0.1–0.3 V lower
  /// like that than truly at rest.
  final bool ignitionOn;

  Map<String, Object?> toJson() => {
    'volts': volts,
    'source': source.name,
    'samples': samples,
    'minutesSinceRunning': ?minutesSinceRunning,
    if (ignitionOn) 'ignitionOn': true,
  };

  static RestingReading? fromJson(Object? j) {
    if (j is! Map) return null;
    final v = _volts(j['volts']);
    if (v == null) return null;
    return RestingReading(
      volts: v,
      source: VoltageSource.parse(j['source']),
      samples: _int(j['samples']) ?? 0,
      minutesSinceRunning: _int(j['minutesSinceRunning']),
      ignitionOn: j['ignitionOn'] == true,
    );
  }
}

/// Step 2: starting the engine.
class CrankReading extends StepReading {
  const CrankReading({
    required this.lowest,
    required this.dipSeen,
    required this.started,
    required this.samples,
    this.before,
    this.lowestAt,
    this.crankTime,
    this.startedByRpm = false,
    this.trace = const [],
  });

  /// The first reading after the button – ignition on, before cranking.
  final double? before;

  /// Lowest reading, to 0.1 V. The real lowest point can be a little lower
  /// than any reading the scanner caught.
  final double lowest;
  final Duration? lowestAt;

  /// The voltage dropped the way a starter motor pulls it.
  final bool dipSeen;

  /// Whether the engine started: true when the voltage rose past 13 V, or
  /// the engine reported running speed ([startedByRpm]); false when the car
  /// reported it wasn't running. Null when neither could be seen – the car
  /// wasn't answering and the voltage stayed under 13 V – so the start was
  /// never confirmed either way.
  final bool? started;
  final bool startedByRpm;

  /// From the start of the dip to the voltage rising past 13 V.
  final Duration? crankTime;

  /// The readings, thinned to at most [traceLimit] (the lowest is kept).
  final List<VoltageSample> trace;
  final int samples;

  static const traceLimit = 90;

  Map<String, Object?> toJson() => {
    'before': ?before,
    'lowest': lowest,
    'lowestAtMs': ?lowestAt?.inMilliseconds,
    'dipSeen': dipSeen,
    // Left out when the start couldn't be confirmed; results saved before
    // that was possible always say true or false.
    'started': ?started,
    if (startedByRpm) 'startedByRpm': true,
    'crankTimeMs': ?crankTime?.inMilliseconds,
    'samples': samples,
    'trace': [for (final s in trace) s.toJson()],
  };

  static CrankReading? fromJson(Object? j) {
    if (j is! Map) return null;
    final lowest = _volts(j['lowest']);
    if (lowest == null) return null;
    final raw = j['trace'];
    return CrankReading(
      before: _volts(j['before']),
      lowest: lowest,
      lowestAt: _ms(j['lowestAtMs']),
      dipSeen: j['dipSeen'] == true,
      started: switch (j['started']) {
        final bool b => b,
        _ => null,
      },
      startedByRpm: j['startedByRpm'] == true,
      crankTime: _ms(j['crankTimeMs']),
      samples: _int(j['samples']) ?? 0,
      trace: [
        if (raw is List)
          for (final s in raw) ?VoltageSample.fromJson(s),
      ],
    );
  }

  /// [samples] thinned to at most [limit] points, keeping the lowest reading
  /// of each stretch so the dip survives.
  static List<VoltageSample> thin(
    List<VoltageSample> samples, {
    int limit = traceLimit,
  }) {
    if (samples.length <= limit) return List.unmodifiable(samples);
    final out = <VoltageSample>[];
    for (var b = 0; b < limit; b++) {
      final from = b * samples.length ~/ limit;
      final to = (b + 1) * samples.length ~/ limit;
      var pick = samples[from];
      for (var i = from + 1; i < to; i++) {
        if (samples[i].volts < pick.volts) pick = samples[i];
      }
      out.add(pick);
    }
    return List.unmodifiable(out);
  }
}

/// Step 3: charging at idle, everything else off.
class ChargingReading extends StepReading {
  const ChargingReading({
    required this.volts,
    required this.source,
    required this.samples,
    this.portVolts,
    this.moduleVolts,
    this.idleRpm,
  });

  /// Middle reading of [source], to 0.1 V – the one judged.
  final double volts;
  final VoltageSource source;
  final int samples;

  /// Middle readings from each source, when read.
  final double? portVolts;
  final double? moduleVolts;

  /// Engine speed when the step began, when the car reports it.
  final double? idleRpm;

  Map<String, Object?> toJson() => {
    'volts': volts,
    'source': source.name,
    'samples': samples,
    'portVolts': ?portVolts,
    'moduleVolts': ?moduleVolts,
    'idleRpm': ?idleRpm,
  };

  static ChargingReading? fromJson(Object? j) {
    if (j is! Map) return null;
    final v = _volts(j['volts']);
    if (v == null) return null;
    return ChargingReading(
      volts: v,
      source: VoltageSource.parse(j['source']),
      samples: _int(j['samples']) ?? 0,
      portVolts: _volts(j['portVolts']),
      moduleVolts: _volts(j['moduleVolts']),
      idleRpm: _volts(j['idleRpm']),
    );
  }
}

/// Step 4 (optional): charging at idle with the headlights, heater fan and
/// rear demister on.
class LoadReading extends StepReading {
  const LoadReading({
    required this.volts,
    required this.source,
    required this.samples,
  });

  final double volts;
  final VoltageSource source;
  final int samples;

  Map<String, Object?> toJson() => {
    'volts': volts,
    'source': source.name,
    'samples': samples,
  };

  static LoadReading? fromJson(Object? j) {
    if (j is! Map) return null;
    final v = _volts(j['volts']);
    if (v == null) return null;
    return LoadReading(
      volts: v,
      source: VoltageSource.parse(j['source']),
      samples: _int(j['samples']) ?? 0,
    );
  }
}

/// One battery and charging test, as kept on the phone. Steps that were
/// skipped are null.
@immutable
class BatteryTestResult {
  const BatteryTestResult({
    required this.id,
    required this.testedAt,
    this.vehicleId,
    this.vehicleName,
    this.resting,
    this.crank,
    this.charging,
    this.load,
  });

  final String id;
  final DateTime testedAt;

  /// The garage vehicle it was taken on, if any, and its name at the time.
  final String? vehicleId;
  final String? vehicleName;

  final RestingReading? resting;
  final CrankReading? crank;
  final ChargingReading? charging;
  final LoadReading? load;

  bool get isEmpty =>
      resting == null && crank == null && charging == null && load == null;

  Map<String, Object?> toJson() => {
    'id': id,
    'testedAt': testedAt.toIso8601String(),
    'simulated': false,
    'vehicleId': ?vehicleId,
    'vehicleName': ?vehicleName,
    'resting': ?resting?.toJson(),
    'crank': ?crank?.toJson(),
    'charging': ?charging?.toJson(),
    'load': ?load?.toJson(),
  };

  /// Whether saved result [j] was measured on a car. Older versions could
  /// also save practice results; anything not clearly from a car is left out.
  static bool isFromCar(Map<String, dynamic> j) => j['simulated'] == false;

  /// Throws [FormatException] when the essentials are missing.
  factory BatteryTestResult.fromJson(Map<String, dynamic> j) {
    final id = j['id'];
    final at = DateTime.tryParse(j['testedAt'] as String? ?? '');
    if (id is! String || id.isEmpty || at == null) {
      throw const FormatException('Not a battery test result');
    }
    return BatteryTestResult(
      id: id,
      testedAt: at,
      vehicleId: j['vehicleId'] as String?,
      vehicleName: j['vehicleName'] as String?,
      resting: RestingReading.fromJson(j['resting']),
      crank: CrankReading.fromJson(j['crank']),
      charging: ChargingReading.fromJson(j['charging']),
      load: LoadReading.fromJson(j['load']),
    );
  }
}

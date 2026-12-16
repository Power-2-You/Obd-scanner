import 'package:flutter/foundation.dart';

/// Reads the current value of a metric by its key (`speed`, `maf`,
/// `fuel_type`…), in the units of `PidDefinition`. It must return null for
/// anything that is not a current, real reading – unsupported, not read yet
/// or stale – so nothing here is ever built on an old or invented number.
/// Enumerated readings such as `fuel_type` are returned as their SAE J1979
/// code.
typedef MetricReader = double? Function(String key);

/// A value the app works out from other real readings, with an honest
/// account of where it came from.
@immutable
class DerivedValue {
  const DerivedValue({
    required this.key,
    required this.value,
    required this.unit,
    required this.decimals,
    required this.estimated,
    required this.source,
    this.unavailableReason,
    this.fromVehicle = false,
  });

  /// Metric key, matching `MetricCatalog`, e.g. `fuel_economy`.
  final String key;

  /// Null when it cannot be worked out right now; see [unavailableReason].
  final double? value;
  final String unit;
  final int decimals;

  /// True when the value rests on assumptions (fuel use estimated from
  /// airflow), so it must be shown as an estimate. False for exact arithmetic
  /// on the vehicle's own readings – label those as calculated. Always false
  /// when there is no [value].
  final bool estimated;

  /// Where the value comes from, in plain English, e.g. "From the engine's
  /// fuel-rate reading". For an unavailable value, how it would be worked
  /// out.
  final String source;

  /// Why there is no value, in plain English. Set exactly when [value] is
  /// null.
  final String? unavailableReason;

  /// The value is one of the vehicle's own readings passed straight through
  /// (fuel flow when the engine reports its fuel rate), not something the
  /// app worked out: it is neither calculated nor estimated, and a screen
  /// already showing that reading need not show it twice. False when there
  /// is no [value].
  final bool fromVehicle;

  bool get hasValue => value != null;
}

/// Honest calculations from current real readings. Nothing is filled in:
/// when an input is missing the result has no value and says why.
class DerivedMetrics {
  const DerivedMetrics._();

  /// Keys of every derived metric, in display order.
  static const List<String> keys = [
    'boost_pressure',
    'fuel_flow',
    'fuel_economy',
    'engine_torque',
    'engine_power',
  ];

  /// SAE J1979 fuel type codes for petrol: petrol, bi-fuel running on
  /// petrol, hybrid petrol. Only these get an airflow-based fuel estimate.
  static const Set<int> petrolFuelTypes = {1, 9, 17};

  /// Diesel, hybrid diesel, bi-fuel running on diesel.
  static const Set<int> dieselFuelTypes = {4, 19, 23};

  /// Stoichiometric air–fuel ratio of petrol, by mass.
  static const double petrolAirFuelRatio = 14.7;

  /// Density of petrol, in grams per litre.
  static const double petrolGramsPerLitre = 745;

  /// Below this speed fuel economy is not shown (it would be meaningless).
  static const double economyMinSpeedKmh = 5;

  /// kW = Nm × rpm ÷ 9549 (that is, 60 000 ÷ 2π).
  static const double powerConstant = 9549;

  static const String _fromFuelRate = 'From the engine’s fuel-rate reading';
  static const String _fromAirflow =
      'Estimated from airflow – petrol engines only';

  /// Every derived metric, keyed as in [keys].
  static Map<String, DerivedValue> all(MetricReader r, {int? fuelTypeCode}) {
    final flow = fuelFlow(r, fuelTypeCode: fuelTypeCode);
    final torque = engineTorque(r);
    return {
      'boost_pressure': boost(r),
      'fuel_flow': flow,
      'fuel_economy': _economy(r, flow),
      'engine_torque': torque,
      'engine_power': _power(r, torque),
    };
  }

  /// The derived metric [key], or null when [key] is not one of [keys].
  static DerivedValue? forKey(
    String key,
    MetricReader r, {
    int? fuelTypeCode,
  }) => switch (key) {
    'boost_pressure' => boost(r),
    'fuel_flow' => fuelFlow(r, fuelTypeCode: fuelTypeCode),
    'fuel_economy' => fuelEconomy(r, fuelTypeCode: fuelTypeCode),
    'engine_torque' => engineTorque(r),
    'engine_power' => enginePower(r),
    _ => null,
  };

  /// Boost (kPa): intake manifold pressure minus barometric pressure; below
  /// zero is vacuum. Only when the vehicle reports both – outside air
  /// pressure is never assumed.
  static DerivedValue boost(MetricReader r) {
    final map = _read(r, 'intake_map');
    final baro = _read(r, 'baro_pressure');
    return DerivedValue(
      key: 'boost_pressure',
      value: map != null && baro != null ? map - baro : null,
      unit: 'kPa',
      decimals: 0,
      estimated: false,
      source:
          'Intake pressure minus barometric pressure – below zero is vacuum, '
          'above zero is boost',
      unavailableReason: switch ((map, baro)) {
        (null, null) =>
          'Needs current intake manifold and barometric pressure readings.',
        (null, _) => 'Needs a current intake manifold pressure reading.',
        (_, null) => 'Needs a current barometric pressure reading.',
        _ => null,
      },
    );
  }

  /// Fuel flow (L/h). The engine's own fuel rate when it reports one;
  /// otherwise, for petrol engines only, an estimate from airflow:
  /// `maf ÷ (14.7 × commanded lambda, or 1 if not reported) ÷ 745 × 3600`.
  ///
  /// The fuel type is the vehicle's `fuel_type` reading or, when there is
  /// none, [fuelTypeCode] (an SAE J1979 code, e.g. remembered from earlier
  /// in the connection). Diesel or unknown engines without a fuel rate get
  /// no value: diesels run with varying excess air, so airflow says nothing
  /// reliable about their fuel use.
  static DerivedValue fuelFlow(MetricReader r, {int? fuelTypeCode}) {
    DerivedValue result({
      double? value,
      bool estimated = false,
      bool fromVehicle = false,
      required String source,
      String? reason,
    }) => DerivedValue(
      key: 'fuel_flow',
      value: value,
      unit: 'L/h',
      decimals: 1,
      estimated: estimated,
      source: source,
      unavailableReason: reason,
      fromVehicle: fromVehicle,
    );

    // The engine's own reading, passed straight through.
    final rate = _read(r, 'fuel_rate');
    if (rate != null) {
      return result(value: rate, fromVehicle: true, source: _fromFuelRate);
    }

    final type = _fuelType(r, fuelTypeCode);
    if (type == null || !petrolFuelTypes.contains(type)) {
      return result(
        source: '$_fromFuelRate, or estimated from airflow on petrol engines',
        reason: type == null
            ? 'Shown when the engine reports its fuel rate. It can also be '
                  'estimated from airflow on petrol engines, but your vehicle '
                  'hasn’t said which fuel it uses.'
            : dieselFuelTypes.contains(type)
            ? 'Shown only when the engine reports its fuel rate. Diesels run '
                  'with varying amounts of extra air, so fuel use can’t be '
                  'estimated from airflow.'
            : 'Shown only when the engine reports its fuel rate. Estimating '
                  'it from airflow only works for petrol engines.',
      );
    }

    final maf = _read(r, 'maf');
    if (maf == null) {
      return result(
        source: _fromAirflow,
        reason: 'Needs a current airflow (MAF) reading to estimate fuel use.',
      );
    }
    final lambda = _read(r, 'commanded_lambda');
    final airPerFuel =
        petrolAirFuelRatio * (lambda != null && lambda > 0 ? lambda : 1);
    return result(
      value: maf / airPerFuel / petrolGramsPerLitre * 3600,
      estimated: true,
      source: _fromAirflow,
    );
  }

  /// Instant fuel economy (L/100 km): fuel flow ÷ speed × 100, only at
  /// [economyMinSpeedKmh] or faster. An estimate whenever the flow is.
  static DerivedValue fuelEconomy(MetricReader r, {int? fuelTypeCode}) =>
      _economy(r, fuelFlow(r, fuelTypeCode: fuelTypeCode));

  static DerivedValue _economy(MetricReader r, DerivedValue flow) {
    final speed = _read(r, 'speed');
    final f = flow.value;
    final value = f != null && speed != null && speed >= economyMinSpeedKmh
        ? f / speed * 100
        : null;
    final minSpeed = '${economyMinSpeedKmh.round()} km/h';
    String? reason;
    if (value == null) {
      if (f == null) {
        reason = flow.unavailableReason ?? 'Needs a current fuel flow value.';
      } else if (speed == null) {
        reason = 'Needs a current speed reading.';
      } else if (f < 0.05) {
        reason = 'Shown once you’re moving at $minSpeed or more.';
      } else if (speed < 1) {
        reason =
            'Shown when moving – idling uses about '
            '${f.toStringAsFixed(1)} L/h.';
      } else {
        reason =
            'Shown from $minSpeed – right now the engine is using about '
            '${f.toStringAsFixed(1)} L/h.';
      }
    }
    return DerivedValue(
      key: 'fuel_economy',
      value: value,
      unit: 'L/100 km',
      decimals: 1,
      estimated: value != null && flow.estimated,
      source: flow.estimated
          ? 'Estimated from airflow and speed – petrol engines only'
          : flow.hasValue
          ? 'From the engine’s fuel-rate reading and speed'
          : 'Fuel flow divided by speed',
      unavailableReason: reason,
    );
  }

  /// Engine torque (Nm): actual torque (%) ÷ 100 × reference torque. No
  /// value during engine braking (actual torque below zero).
  static DerivedValue engineTorque(MetricReader r) {
    final actual = _read(r, 'actual_torque');
    final reference = _read(r, 'reference_torque');
    final value = actual != null && reference != null && actual >= 0
        ? actual / 100 * reference
        : null;
    return DerivedValue(
      key: 'engine_torque',
      value: value,
      unit: 'Nm',
      decimals: 0,
      estimated: false,
      source: 'From the engine’s actual and reference torque',
      unavailableReason: value != null
          ? null
          : switch ((actual, reference)) {
              (null, null) =>
                'Needs the engine’s actual and reference torque, which your '
                    'vehicle isn’t reporting right now.',
              (null, _) => 'Needs a current actual torque reading.',
              (_, null) =>
                'Needs the engine’s reference torque, which your vehicle '
                    'hasn’t reported.',
              _ =>
                'The engine isn’t producing torque right now – the wheels are '
                    'turning it (engine braking).',
            },
    );
  }

  /// Engine power (kW): engine torque × rpm ÷ [powerConstant].
  static DerivedValue enginePower(MetricReader r) => _power(r, engineTorque(r));

  static DerivedValue _power(MetricReader r, DerivedValue torque) {
    final rpm = _read(r, 'rpm');
    final t = torque.value;
    final value = t != null && rpm != null ? t * rpm / powerConstant : null;
    return DerivedValue(
      key: 'engine_power',
      value: value,
      unit: 'kW',
      decimals: 0,
      estimated: value != null && torque.estimated,
      source: 'Engine torque × engine speed',
      unavailableReason: value != null
          ? null
          : t == null
          ? torque.unavailableReason
          : 'Needs a current engine speed (rpm) reading.',
    );
  }

  /// The vehicle's own fuel type code, else [fallback]. Code 0 means "not
  /// available" and counts as unknown.
  static int? _fuelType(MetricReader r, int? fallback) {
    final reported = _read(r, 'fuel_type')?.round();
    if (reported != null && reported > 0) return reported;
    return fallback != null && fallback > 0 ? fallback : null;
  }

  /// A finite reading, or null.
  static double? _read(MetricReader r, String key) {
    final v = r(key);
    return v != null && v.isFinite ? v : null;
  }
}

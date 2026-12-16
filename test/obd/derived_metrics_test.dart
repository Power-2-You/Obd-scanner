import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/derived_metrics.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart';

MetricReader reader(Map<String, double> readings) =>
    (key) => readings[key];

void main() {
  group('Boost', () {
    test('intake pressure minus barometric pressure', () {
      final b = DerivedMetrics.boost(
        reader({'intake_map': 160, 'baro_pressure': 100}),
      );
      expect(b.value, 60);
      expect(b.unit, 'kPa');
      expect(b.estimated, isFalse);
      expect(b.unavailableReason, isNull);
    });

    test('below zero is vacuum, and the source says so', () {
      // A warm idle at sea level: 30 kPa in the manifold, 101 kPa outside.
      final b = DerivedMetrics.boost(
        reader({'intake_map': 30, 'baro_pressure': 101}),
      );
      expect(b.value, -71);
      expect(b.source, contains('below zero is vacuum'));
    });

    test('never assumes outside air pressure', () {
      final b = DerivedMetrics.boost(reader({'intake_map': 160}));
      expect(b.value, isNull);
      expect(b.hasValue, isFalse);
      expect(b.unavailableReason, contains('barometric'));
      expect(
        DerivedMetrics.boost(reader({'baro_pressure': 100})).unavailableReason,
        contains('intake manifold'),
      );
      expect(DerivedMetrics.boost(reader({})).unavailableReason, isNotNull);
    });
  });

  group('Fuel flow', () {
    test('uses the engine’s fuel rate as is when reported', () {
      final f = DerivedMetrics.fuelFlow(
        reader({'fuel_rate': 2.4, 'maf': 10, 'fuel_type': 4}),
      );
      expect(f.value, 2.4);
      expect(f.estimated, isFalse);
      expect(f.source, 'From the engine’s fuel-rate reading');
      expect(f.unit, 'L/h');
    });

    test('estimates from airflow on a petrol engine', () {
      // 10 g/s ÷ 14.7 ÷ 745 g/L × 3600 s/h = 36000 ÷ 10951.5 = 3.2872 L/h.
      final f = DerivedMetrics.fuelFlow(reader({'maf': 10, 'fuel_type': 1}));
      expect(f.value, closeTo(3.2872, 0.0001));
      expect(f.estimated, isTrue);
      expect(f.source, 'Estimated from airflow – petrol engines only');
      expect(f.unavailableReason, isNull);
    });

    test('uses the commanded lambda when reported', () {
      // Running rich at λ 0.9: 36000 ÷ (14.7 × 0.9 × 745) = 3.6525 L/h.
      final f = DerivedMetrics.fuelFlow(
        reader({'maf': 10, 'commanded_lambda': 0.9, 'fuel_type': 1}),
      );
      expect(f.value, closeTo(3.6525, 0.0001));
    });

    test('takes the fuel type from the caller when the car has not said', () {
      // Hybrid petrol (17), e.g. remembered from earlier in the connection.
      final f = DerivedMetrics.fuelFlow(reader({'maf': 2.9}), fuelTypeCode: 17);
      // 2.9 × 3600 ÷ 10951.5 = 0.9533 L/h.
      expect(f.value, closeTo(0.9533, 0.0001));
      expect(f.estimated, isTrue);
      // Bi-fuel running on petrol counts too.
      expect(
        DerivedMetrics.fuelFlow(reader({'maf': 2.9}), fuelTypeCode: 9).value,
        isNotNull,
      );
    });

    test('the car’s own fuel type wins over the caller’s', () {
      final f = DerivedMetrics.fuelFlow(
        reader({'maf': 10, 'fuel_type': 4}),
        fuelTypeCode: 1,
      );
      expect(f.value, isNull);
    });

    test('is never estimated for a diesel', () {
      final f = DerivedMetrics.fuelFlow(reader({'maf': 30, 'fuel_type': 4}));
      expect(f.value, isNull);
      expect(f.estimated, isFalse);
      expect(f.unavailableReason, contains('Diesels'));
    });

    test('is not estimated when the fuel type is unknown', () {
      for (final r in [
        reader({'maf': 10}),
        reader({'maf': 10, 'fuel_type': 0}), // 0 = not available
      ]) {
        final f = DerivedMetrics.fuelFlow(r);
        expect(f.value, isNull);
        expect(f.unavailableReason, contains('hasn’t said which fuel'));
      }
    });

    test('is not estimated for other fuels such as LPG', () {
      final f = DerivedMetrics.fuelFlow(reader({'maf': 10, 'fuel_type': 5}));
      expect(f.value, isNull);
      expect(f.unavailableReason, contains('only works for petrol'));
    });

    test('needs a current airflow reading to estimate', () {
      final f = DerivedMetrics.fuelFlow(reader({'fuel_type': 1}));
      expect(f.value, isNull);
      expect(f.unavailableReason, contains('airflow (MAF)'));
    });

    test('ignores numbers that are not real readings', () {
      final f = DerivedMetrics.fuelFlow(
        reader({'fuel_rate': double.nan, 'maf': 10, 'fuel_type': 1}),
      );
      expect(f.estimated, isTrue, reason: 'NaN fuel rate is not a reading');
    });
  });

  group('Fuel economy', () {
    test('fuel rate ÷ speed × 100', () {
      // 6 L/h at 60 km/h = 0.1 L/km = 10 L/100 km.
      final e = DerivedMetrics.fuelEconomy(
        reader({'fuel_rate': 6, 'speed': 60}),
      );
      expect(e.value, closeTo(10, 1e-9));
      expect(e.unit, 'L/100 km');
      expect(e.estimated, isFalse);
      expect(e.source, contains('fuel-rate reading'));
    });

    test('is an estimate when the flow is', () {
      // 25 g/s → 90000 ÷ 10951.5 = 8.2180 L/h; at 80 km/h = 10.2726.
      final e = DerivedMetrics.fuelEconomy(
        reader({'maf': 25, 'speed': 80, 'fuel_type': 1}),
      );
      expect(e.value, closeTo(10.2726, 0.0001));
      expect(e.estimated, isTrue);
      expect(e.source, contains('Estimated'));
    });

    test('is shown from 5 km/h', () {
      final e = DerivedMetrics.fuelEconomy(
        reader({'fuel_rate': 1, 'speed': 5}),
      );
      expect(e.value, closeTo(20, 1e-9));
    });

    test('says what idling uses instead of a meaningless number', () {
      final e = DerivedMetrics.fuelEconomy(
        reader({'fuel_rate': 0.8, 'speed': 0}),
      );
      expect(e.value, isNull);
      expect(e.estimated, isFalse);
      expect(
        e.unavailableReason,
        'Shown when moving – idling uses about 0.8 L/h.',
      );
    });

    test('below 5 km/h but rolling, says what the engine is using', () {
      final e = DerivedMetrics.fuelEconomy(
        reader({'fuel_rate': 1.24, 'speed': 3}),
      );
      expect(e.value, isNull);
      expect(e.unavailableReason, contains('about 1.2 L/h'));
    });

    test('engine off and stopped: just waits for movement', () {
      final e = DerivedMetrics.fuelEconomy(
        reader({'fuel_rate': 0, 'speed': 0}),
      );
      expect(
        e.unavailableReason,
        'Shown once you’re moving at 5 km/h or more.',
      );
    });

    test('passes on why fuel flow is unavailable', () {
      final e = DerivedMetrics.fuelEconomy(
        reader({'maf': 30, 'speed': 90, 'fuel_type': 4}),
      );
      expect(e.value, isNull);
      expect(e.unavailableReason, contains('Diesels'));
    });

    test('needs a current speed', () {
      final e = DerivedMetrics.fuelEconomy(reader({'fuel_rate': 6}));
      expect(e.value, isNull);
      expect(e.unavailableReason, 'Needs a current speed reading.');
    });
  });

  group('Torque and power', () {
    test('torque = actual % × reference ÷ 100', () {
      final t = DerivedMetrics.engineTorque(
        reader({'actual_torque': 50, 'reference_torque': 400}),
      );
      expect(t.value, 200);
      expect(t.unit, 'Nm');
      expect(t.estimated, isFalse);
    });

    test('power = torque × rpm ÷ 9549', () {
      // 200 Nm × 3000 rpm ÷ 9549 = 62.83 kW.
      final p = DerivedMetrics.enginePower(
        reader({'actual_torque': 50, 'reference_torque': 400, 'rpm': 3000}),
      );
      expect(p.value, closeTo(62.83, 0.01));
      expect(p.unit, 'kW');
    });

    test('nothing during engine braking', () {
      final r = reader({
        'actual_torque': -12,
        'reference_torque': 400,
        'rpm': 2500,
      });
      final t = DerivedMetrics.engineTorque(r);
      expect(t.value, isNull);
      expect(t.unavailableReason, contains('engine braking'));
      final p = DerivedMetrics.enginePower(r);
      expect(p.value, isNull);
      expect(p.unavailableReason, contains('engine braking'));
    });

    test('needs both torque figures', () {
      expect(
        DerivedMetrics.engineTorque(reader({'actual_torque': 50}))
            .unavailableReason,
        contains('reference torque'),
      );
      expect(
        DerivedMetrics.engineTorque(reader({'reference_torque': 400}))
            .unavailableReason,
        contains('actual torque'),
      );
      expect(DerivedMetrics.engineTorque(reader({})).value, isNull);
    });

    test('power needs a current engine speed', () {
      final p = DerivedMetrics.enginePower(
        reader({'actual_torque': 50, 'reference_torque': 400}),
      );
      expect(p.value, isNull);
      expect(p.unavailableReason, contains('engine speed'));
    });
  });

  group('All', () {
    final full = reader({
      'intake_map': 150,
      'baro_pressure': 100,
      'maf': 25,
      'speed': 80,
      'rpm': 2200,
      'actual_torque': 40,
      'reference_torque': 350,
      'fuel_type': 1,
    });

    test('returns every derived metric, matching forKey', () {
      final all = DerivedMetrics.all(full);
      expect(all.keys, DerivedMetrics.keys);
      for (final key in DerivedMetrics.keys) {
        final v = all[key]!;
        expect(v.key, key);
        expect(v.value, DerivedMetrics.forKey(key, full)!.value, reason: key);
        expect(v.hasValue, isTrue, reason: key);
        expect(v.unavailableReason, isNull, reason: key);
        expect(v.source.trim(), isNotEmpty, reason: key);
      }
      expect(DerivedMetrics.forKey('speed', full), isNull);
    });

    test('a value or a reason, never both or neither', () {
      for (final r in [
        full,
        reader({}),
        reader({'speed': 2}),
      ]) {
        for (final v in DerivedMetrics.all(r).values) {
          expect(v.hasValue, v.unavailableReason == null, reason: v.key);
          if (!v.hasValue) expect(v.estimated, isFalse, reason: v.key);
        }
      }
    });

    test('units and decimals match the catalogue, which marks them '
        'calculated', () {
      for (final v in DerivedMetrics.all(full).values) {
        final info = MetricCatalog.forKey(v.key)!;
        expect(v.unit, info.unit, reason: v.key);
        expect(v.decimals, info.decimals, reason: v.key);
        expect(info.calculated, isTrue, reason: v.key);
      }
    });

    test('passes the fuel type through', () {
      final noType = reader({'maf': 25, 'speed': 80});
      expect(DerivedMetrics.all(noType)['fuel_economy']!.value, isNull);
      expect(
        DerivedMetrics.all(noType, fuelTypeCode: 1)['fuel_economy']!.value,
        closeTo(10.2726, 0.0001),
      );
    });
  });
}

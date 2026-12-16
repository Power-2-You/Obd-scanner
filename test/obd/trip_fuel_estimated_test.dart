import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/history/report_sections.dart';
import 'package:my_garage_hero_iq/obd/derived_metrics.dart';
import 'package:my_garage_hero_iq/obd/trip_computer.dart';

/// Stands in for the live-data controller.
class _Source extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// The trip records whether any of its fuel came from the airflow estimate,
/// sample by sample, so a report can badge it honestly long after the
/// readings themselves are gone.
void main() {
  late _Source source;
  late Map<String, double> readings;
  late DateTime now;
  late Object? session;
  late TripComputer trip;

  setUp(() {
    source = _Source();
    readings = {};
    now = DateTime(2026, 10, 27, 8);
    session = 'connection 1';
    trip = TripComputer(
      source: source,
      read: (key) => readings[key],
      sessionKey: () => session,
      fuelTypeCode: () => 1, // petrol
      clock: () => now,
    );
  });
  tearDown(() => trip.dispose());

  void drive(int seconds) {
    source.ping();
    for (var i = 0; i < seconds; i++) {
      now = now.add(const Duration(seconds: 1));
      source.ping();
    }
  }

  test('the engine’s own fuel rate: measured, not estimated', () {
    readings.addAll({'speed': 60, 'rpm': 2000, 'fuel_rate': 6, 'maf': 20});
    drive(60);
    expect(trip.trip.fuelUsedL, greaterThan(0));
    expect(trip.trip.fuelEstimated, isFalse);
  });

  test('airflow only, on petrol: estimated', () {
    readings.addAll({'speed': 60, 'rpm': 2000, 'maf': 20});
    drive(60);
    expect(trip.trip.fuelUsedL, greaterThan(0));
    expect(trip.trip.fuelEstimated, isTrue);
  });

  test('any stretch from airflow makes the whole figure an estimate', () {
    readings.addAll({'speed': 60, 'rpm': 2000, 'fuel_rate': 6, 'maf': 20});
    drive(30);
    expect(trip.trip.fuelEstimated, isFalse);
    readings.remove('fuel_rate'); // the engine stops reporting it
    drive(30);
    expect(trip.trip.fuelEstimated, isTrue);
    readings['fuel_rate'] = 6; // and starts again: still partly estimated
    drive(30);
    expect(trip.trip.fuelEstimated, isTrue);
  });

  test('no fuel figure at all: not called an estimate', () {
    readings.addAll({'speed': 60, 'rpm': 2000}); // no fuel source
    drive(30);
    expect(trip.trip.fuelUsedL, isNull);
    expect(trip.trip.fuelEstimated, isFalse);
    expect(TripSummary.of(trip.trip)!.fuelEstimated, isNull);
  });

  test('a new trip starts with a clean record', () {
    readings.addAll({'speed': 60, 'rpm': 2000, 'maf': 20});
    drive(30);
    expect(trip.trip.fuelEstimated, isTrue);
    readings
      ..remove('maf')
      ..['fuel_rate'] = 6;
    trip.reset();
    drive(30);
    expect(trip.trip.fuelEstimated, isFalse, reason: 'after reset');
    readings
      ..remove('fuel_rate')
      ..['maf'] = 20;
    drive(10);
    expect(trip.trip.fuelEstimated, isTrue);
    session = 'connection 2'; // a new connection: a new trip
    readings
      ..remove('maf')
      ..['fuel_rate'] = 6;
    drive(30);
    expect(trip.trip.fuelEstimated, isFalse, reason: 'new connection');
  });

  group('Fuel flow that is just the engine’s fuel rate', () {
    double? Function(String) reader(Map<String, double> values) =>
        (key) => values[key];

    test('is passed through, marked as the vehicle’s own', () {
      final flow = DerivedMetrics.fuelFlow(
        reader({'fuel_rate': 1.4, 'maf': 9}),
        fuelTypeCode: 1,
      );
      expect(flow.value, 1.4);
      expect(flow.fromVehicle, isTrue);
      expect(flow.estimated, isFalse);
    });

    test('the airflow estimate is the app’s own work', () {
      final flow = DerivedMetrics.fuelFlow(reader({'maf': 9}), fuelTypeCode: 1);
      expect(flow.value, isNotNull);
      expect(flow.fromVehicle, isFalse);
      expect(flow.estimated, isTrue);
    });

    test('no value is never the vehicle’s', () {
      final flow = DerivedMetrics.fuelFlow(reader({}), fuelTypeCode: 4);
      expect(flow.value, isNull);
      expect(flow.fromVehicle, isFalse);
      // Economy worked out from the fuel rate is still calculated.
      final economy = DerivedMetrics.fuelEconomy(
        reader({'fuel_rate': 6, 'speed': 60}),
        fuelTypeCode: 4,
      );
      expect(economy.value, closeTo(10, 1e-9));
      expect(economy.fromVehicle, isFalse);
    });
  });
}

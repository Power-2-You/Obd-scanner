import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/obd/metric_catalog.dart';
import 'package:my_garage_hero_iq/obd/trip_computer.dart';

/// Stands in for the live-data controller.
class _Source extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// A trip computer on a fake clock, with readings the test sets directly.
class _Rig {
  _Rig() {
    trip = TripComputer(
      source: source,
      read: (key) {
        reads++;
        return readings[key];
      },
      sessionKey: () => session,
      fuelTypeCode: () => fuelType,
      clock: () => now,
    )..addListener(() => notifications++);
  }

  final source = _Source();
  final readings = <String, double>{};
  late final TripComputer trip;
  DateTime now = DateTime(2026, 10, 26, 8);
  Object? session = 'connection 1';
  int? fuelType;
  int notifications = 0;
  int reads = 0;

  TripSnapshot get snap => trip.trip;

  /// Moves the clock on and lets the computer sample.
  void tick([Duration d = const Duration(seconds: 1)]) {
    now = now.add(d);
    source.ping();
  }

  /// One sample now, then one a second for [seconds] seconds.
  void drive(int seconds) {
    source.ping();
    for (var i = 0; i < seconds; i++) {
      tick();
    }
  }

  void dispose() => trip.dispose();
}

void main() {
  late _Rig rig;
  setUp(() => rig = _Rig());
  tearDown(() => rig.dispose());

  test('nothing is recorded until there is a real reading', () {
    rig.drive(5);
    expect(rig.snap.hasData, isFalse);
    expect(rig.snap.startedAt, isNull);
    expect(rig.trip.valueByKey('trip_distance'), isNull);
    expect(rig.notifications, 0);

    rig.readings['speed'] = 36;
    rig.tick();
    expect(rig.snap.hasData, isTrue);
    expect(rig.snap.startedAt, rig.now);
    expect(rig.snap.duration, Duration.zero);
  });

  test('steady speed: distance, times, averages and fuel', () {
    rig.readings.addAll({'speed': 60, 'rpm': 2000, 'fuel_rate': 6});
    final start = rig.now;
    rig.drive(120);
    final t = rig.snap;
    // 60 km/h for two minutes = 2 km; 6 L/h for two minutes = 0.2 L.
    expect(t.startedAt, start);
    expect(t.duration, const Duration(minutes: 2));
    expect(t.movingTime, const Duration(minutes: 2));
    expect(t.idleTime, Duration.zero);
    expect(t.gapTime, Duration.zero);
    expect(t.distancePartial, isFalse);
    expect(t.distanceKm, closeTo(2, 1e-9));
    expect(t.avgSpeedKmh, closeTo(60, 1e-9));
    expect(t.maxSpeedKmh, 60);
    expect(t.maxRpm, 2000);
    expect(t.fuelUsedL, closeTo(0.2, 1e-9));
    expect(t.fuelPartial, isFalse);
    expect(t.avgEconomyL100, closeTo(10, 1e-6));
    expect(t.lastSampleAt, rig.now);
  });

  test('the trapezoid rule follows a steady acceleration exactly', () {
    // 0 to 72 km/h over 10 s: average 36 km/h, so 100 m.
    for (var i = 0; i <= 10; i++) {
      rig.readings['speed'] = 7.2 * i;
      i == 0 ? rig.source.ping() : rig.tick();
    }
    expect(rig.snap.distanceKm, closeTo(0.1, 1e-9));
    expect(rig.snap.maxSpeedKmh, closeTo(72, 1e-9));
  });

  test('a gap longer than 10 s is not filled in', () {
    rig.readings['speed'] = 36; // 10 m/s
    rig.drive(10); // 100 m
    rig.tick(const Duration(seconds: 15)); // gap: nothing added
    for (var i = 0; i < 5; i++) {
      rig.tick(); // 50 m
    }
    final t = rig.snap;
    expect(t.distanceKm, closeTo(0.15, 1e-9));
    expect(t.gapTime, const Duration(seconds: 15));
    expect(t.distancePartial, isTrue);
    expect(t.movingTime, const Duration(seconds: 15));
    expect(t.duration, const Duration(seconds: 30));
  });

  test('a gap of exactly 10 s is still bridged', () {
    rig.readings['speed'] = 36;
    rig.source.ping();
    rig.tick(const Duration(seconds: 10));
    expect(rig.snap.distanceKm, closeTo(0.1, 1e-9));
    expect(rig.snap.gapTime, Duration.zero);
  });

  test('a missing speed breaks the integration', () {
    rig.readings.addAll({'speed': 36, 'rpm': 1500});
    rig.source.ping();
    rig.readings.remove('speed');
    rig.tick();
    rig.readings['speed'] = 36;
    rig.tick();
    expect(rig.snap.distanceKm, 0, reason: 'neither side of the gap counts');
    expect(rig.snap.gapTime, const Duration(seconds: 2));
    rig.tick();
    expect(rig.snap.distanceKm, closeTo(0.01, 1e-9));
  });

  test('idle time is the engine running at a standstill', () {
    rig.readings.addAll({'speed': 0, 'rpm': 800, 'fuel_rate': 0.8});
    rig.drive(60);
    rig.readings['rpm'] = 0; // engine switched off
    rig.readings['fuel_rate'] = 0;
    for (var i = 0; i < 30; i++) {
      rig.tick();
    }
    final t = rig.snap;
    // The interval in which the engine stopped is not idling either.
    expect(t.idleTime, const Duration(seconds: 60));
    expect(t.movingTime, Duration.zero);
    expect(t.duration, const Duration(seconds: 90));
    expect(t.distanceKm, 0);
    expect(t.avgSpeedKmh, isNull, reason: 'never moved');
    // 0.8 L/h for a minute, then half of the next second: 0.8 ÷ 60 + tail.
    expect(t.fuelUsedL, closeTo(0.8 / 60 + 0.4 / 3600, 1e-9));
    expect(t.avgEconomyL100, isNull, reason: 'under 1 km');
  });

  test('fuel is marked partial when fuel flow drops out, and economy only '
      'uses stretches where both were recorded', () {
    rig.readings.addAll({'speed': 72, 'fuel_rate': 7.2}); // 20 m/s
    rig.drive(100); // 2 km, 0.2 L
    rig.readings.remove('fuel_rate');
    for (var i = 0; i < 100; i++) {
      rig.tick(); // another 2 km, fuel unknown
    }
    final t = rig.snap;
    expect(t.distanceKm, closeTo(4, 1e-9));
    expect(t.fuelUsedL, closeTo(0.2, 1e-9));
    expect(t.fuelPartial, isTrue);
    // 0.2 L over the 2 km where fuel was known – not 0.2 L over 4 km.
    expect(t.avgEconomyL100, closeTo(10, 1e-6));
  });

  test('no fuel source at all: fuel is unknown, not zero', () {
    rig.readings['speed'] = 60;
    rig.drive(120); // 2 km
    final t = rig.snap;
    expect(t.fuelUsedL, isNull);
    expect(t.fuelPartial, isFalse);
    expect(t.avgEconomyL100, isNull);
    expect(rig.trip.valueByKey('trip_fuel_used'), isNull);
  });

  test('petrol fuel use is estimated from airflow', () {
    rig.fuelType = 1;
    rig.readings.addAll({'speed': 60, 'maf': 10});
    rig.drive(120);
    // 3.2872 L/h (see derived_metrics_test) for two minutes over 2 km.
    expect(rig.snap.fuelUsedL, closeTo(3.2872 / 30, 1e-5));
    expect(rig.snap.avgEconomyL100, closeTo(3.2872 / 60 * 100, 1e-3));
    expect(rig.snap.fuelPartial, isFalse);
  });

  test('a new connection starts a new trip', () {
    rig.readings.addAll({'speed': 50, 'rpm': 1800});
    rig.drive(30);
    expect(rig.snap.distanceKm, greaterThan(0));
    final before = rig.notifications;

    rig.session = 'connection 2';
    rig.readings['speed'] = 20;
    rig.tick();
    final t = rig.snap;
    expect(t.startedAt, rig.now);
    expect(t.distanceKm, 0);
    expect(t.duration, Duration.zero);
    expect(t.maxSpeedKmh, 20, reason: 'the old top speed is gone');
    expect(rig.notifications, greaterThan(before));
  });

  test('while disconnected the trip is kept, and the gap is not bridged', () {
    rig.readings['speed'] = 36;
    rig.drive(5); // 50 m
    final kept = rig.snap;

    rig.session = null;
    rig.tick(const Duration(seconds: 2));
    expect(rig.snap, same(kept), reason: 'nothing sampled while disconnected');

    rig.session = 'connection 1'; // the same connection again
    rig.tick(); // 3 s since the last sample, but across a disconnection
    expect(rig.snap.distanceKm, closeTo(0.05, 1e-9));
    expect(rig.snap.gapTime, const Duration(seconds: 3));
    rig.tick();
    expect(rig.snap.distanceKm, closeTo(0.06, 1e-9));
  });

  test('reset starts again on the same connection', () {
    rig.readings['speed'] = 36;
    rig.drive(10);
    final before = rig.notifications;
    rig.trip.reset();
    expect(rig.snap.hasData, isFalse);
    expect(rig.snap.distanceKm, 0);
    expect(rig.notifications, before + 1);

    rig.tick();
    expect(rig.snap.startedAt, rig.now);
    rig.tick();
    expect(rig.snap.distanceKm, closeTo(0.01, 1e-9));
  });

  test('samples at most every 200 ms', () {
    rig.readings['speed'] = 36;
    rig.source.ping();
    expect(rig.notifications, 1);
    rig.tick(const Duration(milliseconds: 100));
    rig.tick(const Duration(milliseconds: 99));
    expect(rig.notifications, 1, reason: 'too soon');
    rig.tick(const Duration(milliseconds: 1)); // 200 ms after the first
    expect(rig.notifications, 2);
    // 36 km/h for 0.2 s = 2 m.
    expect(rig.snap.distanceKm, closeTo(0.002, 1e-12));
  });

  test('a clock that steps back is skipped, never negative', () {
    rig.readings['speed'] = 36;
    rig.drive(3);
    rig.tick(const Duration(seconds: -10));
    expect(rig.snap.distanceKm, closeTo(0.03, 1e-9));
    expect(rig.snap.duration.isNegative, isFalse);
  });

  test('valueByKey answers every trip key in the catalogue', () {
    rig.readings.addAll({'speed': 0, 'rpm': 800, 'fuel_rate': 0.8});
    rig.drive(10);
    rig.readings.addAll({'speed': 90, 'rpm': 2400, 'fuel_rate': 7});
    rig.drive(60);
    final keys = MetricCatalog.inCategory(MetricCategory.trip)
        .map((m) => m.key);
    expect(keys, isNotEmpty);
    for (final key in keys) {
      expect(rig.trip.valueByKey(key), isNotNull, reason: key);
    }
    // 10 s idling + 60 s driving (the second drive's opening ping lands on
    // the same instant as the last sample, so the throttle skips it).
    expect(rig.trip.valueByKey('trip_duration'), 70);
    expect(rig.trip.valueByKey('trip_idle_time'), 10);
    expect(rig.trip.valueByKey('trip_max_rpm'), 2400);
    expect(rig.trip.valueByKey('speed'), isNull);
  });

  test('dispose stops listening', () {
    final rig = _Rig()..readings['speed'] = 36;
    rig.dispose();
    final reads = rig.reads;
    rig.source.ping();
    expect(rig.reads, reads);
  });
}

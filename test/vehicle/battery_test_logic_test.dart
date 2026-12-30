import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';

import '../support/simulator/simulated_transport.dart';

import 'package:my_garage_hero_iq/vehicle/battery/battery_assessment.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_controller.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_store.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_thresholds.dart';
import 'package:my_garage_hero_iq/vehicle/vehicle.dart';

import '../obd/test_support.dart';

/// A clock that runs [factor] times faster than real time, so a 15-second
/// window takes a fraction of that in a test while the simulated car and the
/// test still share one timeline.
DateTime Function() fastClock([int factor = 4]) {
  final sw = Stopwatch()..start();
  final t0 = DateTime(2026, 3, 1, 9);
  return () => t0.add(sw.elapsed * factor);
}

Future<void> until(bool Function() ok, {int ms = 8000}) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('condition not met in ${ms}ms');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// A demo connection with live data on it.
class Rig {
  Rig._(this.connection, this.live, this.store);

  final ConnectionController connection;
  final LiveDataController live;
  final BatteryTestStore store;

  static Future<Rig> connect(
    SimulationScenario scenario, {
    bool polling = true,
  }) async {
    final log = DiagnosticLog();
    final c = ConnectionController(
      gateway: NullGateway(),
      settings: SettingsRepository(MemoryDocumentStore()),
      log: log,
      telemetry: Telemetry(log: log),
    );
    await c.connectSimulated(scenario);
    final settings = SettingsRepository(MemoryDocumentStore())
      ..pollingIntervalMs = 100;
    final live = LiveDataController(
      connection: c,
      settings: settings,
      log: DiagnosticLog(),
    );
    final rig = Rig._(c, live, BatteryTestStore(MemoryDocumentStore()));
    if (polling && c.isReady) {
      live.start();
      await until(() => live.cycles > 0);
    }
    return rig;
  }

  SimulatedVehicle get car =>
      (connection.transport! as SimulatedTransport).device.vehicle;

  BatteryTestController controller({Vehicle? vehicle}) => BatteryTestController(
    connection: connection,
    live: live,
    store: store,
    vehicle: () => vehicle,
    clock: fastClock(),
    restingWindow: const Duration(seconds: 2),
    chargingWindow: const Duration(seconds: 3),
    loadWindow: const Duration(seconds: 3),
    samplePace: const Duration(milliseconds: 10),
  );

  Future<void> close() async {
    live
      ..stop()
      ..dispose();
    await connection.disconnect();
    store.dispose();
  }
}

final _ute = Vehicle(
  id: 'ute-1',
  make: 'Toyota',
  model: 'HiLux',
  year: 2019,
  nickname: 'Work ute',
  createdAt: DateTime(2024),
  updatedAt: DateTime(2024),
);

void main() {
  group('Thresholds (typical 12 V lead-acid / AGM)', () {
    test('resting voltage gives the charge band', () {
      expect(ChargeBand.of(12.72), ChargeBand.full);
      expect(ChargeBand.of(12.6), ChargeBand.full);
      expect(ChargeBand.of(12.55), ChargeBand.full, reason: 'shown as 12.6');
      expect(ChargeBand.of(12.5), ChargeBand.threeQuarters);
      expect(ChargeBand.of(12.4), ChargeBand.threeQuarters);
      expect(ChargeBand.of(12.3), ChargeBand.half);
      expect(ChargeBand.of(12.2), ChargeBand.half);
      expect(ChargeBand.of(12.1), ChargeBand.quarter);
      expect(ChargeBand.of(12.0), ChargeBand.quarter);
      expect(ChargeBand.of(11.9), ChargeBand.quarter);
      expect(ChargeBand.of(11.8), ChargeBand.flat);
      expect(ChargeBand.of(10.4), ChargeBand.flat);
      expect(ChargeBand.of(13.0), ChargeBand.full, reason: 'an AGM at rest');
      expect(ChargeBand.of(13.1), ChargeBand.surfaceCharge);
      expect(ChargeBand.full.percent, 100);
      expect(ChargeBand.quarter.percent, 25);
      expect(ChargeBand.surfaceCharge.percent, isNull);
    });

    test('lowest voltage while starting', () {
      expect(CrankBand.of(10.6), CrankBand.good);
      expect(CrankBand.of(10.0), CrankBand.good);
      expect(CrankBand.of(9.9), CrankBand.fair);
      expect(CrankBand.of(9.6), CrankBand.fair);
      expect(CrankBand.of(9.5), CrankBand.weak);
      expect(CrankBand.of(7.2), CrankBand.weak);
    });

    test('charging at idle, including smart alternators', () {
      expect(ChargingBand.of(15.3), ChargingBand.overCharging);
      expect(ChargingBand.of(15.0), ChargingBand.high);
      expect(ChargingBand.of(14.9), ChargingBand.high);
      expect(ChargingBand.of(14.8), ChargingBand.normal);
      expect(ChargingBand.of(14.1), ChargingBand.normal);
      expect(ChargingBand.of(13.5), ChargingBand.normal);
      expect(ChargingBand.of(13.4), ChargingBand.low);
      expect(ChargingBand.of(13.0), ChargingBand.low);
      expect(ChargingBand.of(12.9), ChargingBand.notChargingNow);
      expect(ChargingBand.of(12.6), ChargingBand.notChargingNow);
      expect(ChargingBand.of(12.5), ChargingBand.notCharging);
    });

    test('under load', () {
      expect(LoadBand.of(15.2), LoadBand.overCharging);
      expect(LoadBand.of(13.8), LoadBand.holding);
      expect(LoadBand.of(13.0), LoadBand.holding);
      expect(LoadBand.of(12.9), LoadBand.low);
      expect(LoadBand.of(12.6), LoadBand.low);
      expect(LoadBand.of(12.4), LoadBand.notKeepingUp);
    });

    test('volts are judged exactly as they are shown', () {
      expect(roundVolts(12.55), 12.6);
      expect(roundVolts(12.549), 12.5);
      expect(formatVolts(14.06), '14.1 V');
      expect(formatVolts(9.95), '10.0 V');
    });
  });

  group('Verdicts say what a reading means, calmly', () {
    StepVerdict rest(double v, {int? ranAgo}) => BatteryAssessment.resting(
      RestingReading(
        volts: v,
        source: VoltageSource.port,
        samples: 10,
        minutesSinceRunning: ranAgo,
      ),
    );

    test('resting bands', () {
      expect(rest(12.6).status, BatteryStatus.good);
      expect(rest(12.6).title, 'Fully charged');
      expect(rest(12.4).detail, contains('75 %'));
      expect(rest(12.2).status, BatteryStatus.caution);
      expect(rest(12.0).detail, contains('25 %'));
      expect(rest(11.7).status, BatteryStatus.alert);
      expect(rest(13.2).status, BatteryStatus.unknown, reason: 'not all clear');
      expect(rest(13.2).detail, contains('surface charge'));
    });

    test('a reading soon after a drive says it may read high', () {
      expect(rest(12.7, ranAgo: 4).detail, contains('about 4 minutes'));
      expect(rest(12.7, ranAgo: 4).detail, contains('read a little high'));
      expect(rest(12.7, ranAgo: 0).detail, contains('moments before'));
      expect(rest(12.2, ranAgo: 3).detail, contains('lower still'));
    });

    StepVerdict crank(
      double lowest, {
      bool dip = true,
      bool started = true,
      bool byRpm = false,
    }) => BatteryAssessment.crank(
      CrankReading(
        lowest: lowest,
        dipSeen: dip,
        started: started,
        startedByRpm: byRpm,
        samples: 40,
      ),
    );

    test('starting bands and the honest edge cases', () {
      expect(crank(10.3).title, 'Strong start');
      expect(crank(9.8).status, BatteryStatus.caution);
      expect(crank(9.2).status, BatteryStatus.alert);
      expect(crank(12.1, dip: false).status, BatteryStatus.unknown);
      expect(crank(12.1, dip: false).title, 'Too quick to measure');
      expect(crank(9.1, started: false).status, BatteryStatus.alert);
      expect(crank(10.5, started: false).status, BatteryStatus.unknown);
      expect(crank(10.4, byRpm: true).detail, contains('under 13 V'));
    });

    StepVerdict idle(double v, {double? rpm = 760}) =>
        BatteryAssessment.charging(
          ChargingReading(
            volts: v,
            source: VoltageSource.port,
            samples: 30,
            idleRpm: rpm,
          ),
        );

    test('smart alternators are never called faulty', () {
      for (final v in [12.6, 12.8, 13.0, 13.2]) {
        final verdict = idle(v);
        expect(verdict.status, BatteryStatus.caution, reason: '$v V');
        expect(verdict.detail, contains('smart alternators'));
        expect(verdict.detail.toLowerCase(), isNot(contains('faulty')));
      }
      expect(idle(12.4).status, BatteryStatus.alert);
      expect(idle(14.1).title, 'Charging normally');
      expect(idle(15.2).title, 'Over-charging');
      expect(idle(12.8, rpm: null).detail, contains('wasn’t running'));
    });

    test('under load', () {
      LoadReading l(double v) =>
          LoadReading(volts: v, source: VoltageSource.port, samples: 20);
      expect(BatteryAssessment.load(l(13.8)).status, BatteryStatus.good);
      expect(BatteryAssessment.load(l(12.8)).status, BatteryStatus.caution);
      expect(BatteryAssessment.load(l(12.3)).status, BatteryStatus.alert);
    });
  });

  group('Summary and next steps', () {
    BatteryTestResult result({
      double? rest,
      double? lowest,
      bool started = true,
      double? idle,
      double? loaded,
    }) => BatteryTestResult(
      id: 'r',
      testedAt: DateTime(2026, 10, 26, 15, 41),
      vehicleName: 'Work ute',
      resting: rest == null
          ? null
          : RestingReading(
              volts: rest,
              source: VoltageSource.port,
              samples: 12,
            ),
      crank: lowest == null
          ? null
          : CrankReading(
              lowest: lowest,
              dipSeen: true,
              started: started,
              samples: 60,
            ),
      charging: idle == null
          ? null
          : ChargingReading(
              volts: idle,
              source: VoltageSource.port,
              samples: 40,
              idleRpm: 760,
            ),
      load: loaded == null
          ? null
          : LoadReading(volts: loaded, source: VoltageSource.port, samples: 40),
    );

    test('all healthy', () {
      final s = BatteryAssessment.summarise(
        result(rest: 12.6, lowest: 10.3, idle: 14.1, loaded: 13.8),
      );
      expect(s.status, BatteryStatus.good);
      expect(s.headline, 'Battery and charging look healthy');
      expect(s.suggestJumpStarter, isFalse);
      expect(s.nextSteps.single, contains('Nothing to do now'));
    });

    test('a weak battery: load test, and the jump starter', () {
      final s = BatteryAssessment.summarise(
        result(rest: 12.2, lowest: 9.3, idle: 14.0),
      );
      expect(s.status, BatteryStatus.alert);
      expect(s.battery, BatteryStatus.alert);
      expect(s.charging, BatteryStatus.good);
      expect(s.headline, 'Your battery looks weak');
      // Low on charge too, so charge first, then load-test if still weak.
      expect(s.nextSteps.first, contains('full charge'));
      expect(s.nextSteps.last, contains('still weak after a full charge'));
      expect(s.suggestJumpStarter, isTrue);
      final strong = BatteryAssessment.summarise(
        result(rest: 12.6, lowest: 9.3, idle: 14.0),
      );
      expect(
        strong.nextSteps.single,
        'Have the battery load-tested at a battery or auto shop.',
      );
    });

    test('the jump-starter tie-in is calm: no prices, no hard sell', () {
      const tip = BatteryAssessment.jumpStarterTip;
      expect(
        tip,
        "Keep your Boost N' Inflate IQ charged – it can jump-start "
        'this car.',
      );
      expect(tip, isNot(contains(r'$')));
      expect(tip, isNot(contains('!')));
    });

    test('a car that would not start', () {
      final s = BatteryAssessment.summarise(
        result(rest: 11.8, lowest: 8.9, started: false),
      );
      expect(s.headline, 'Your battery couldn’t start the engine');
      expect(s.nextSteps.first, startsWith('Jump-start the car'));
      expect(s.suggestJumpStarter, isTrue);
    });

    test('smart-alternator charging asks for a re-test, not a repair', () {
      final s = BatteryAssessment.summarise(
        result(rest: 12.6, lowest: 10.4, idle: 12.9),
      );
      expect(s.headline, 'Charging is on the low side');
      expect(s.nextSteps.single, contains('after a 20-minute drive'));
      expect(s.suggestJumpStarter, isFalse);
    });

    test('over-charging and not charging', () {
      expect(
        BatteryAssessment.summarise(result(idle: 15.4)).headline,
        'Your car may be over-charging',
      );
      final none = BatteryAssessment.summarise(result(idle: 12.3));
      expect(none.headline, 'Your car isn’t charging the battery');
      expect(none.nextSteps.single, contains('alternator'));
    });

    test('nothing judged is never "all clear"', () {
      final s = BatteryAssessment.summarise(result(rest: 13.2));
      expect(s.status, BatteryStatus.unknown);
      expect(s.headline, 'Not enough to judge this time');
      expect(s.nextSteps.single, contains('sat for a few hours'));
    });

    test('share text is plain, labelled and complete', () {
      final r = result(rest: 12.6, lowest: 10.3, idle: 14.1, loaded: 13.8);
      final text = BatteryAssessment.shareText(r);
      expect(text, startsWith('Battery & charging test – Work ute'));
      expect(text, contains('Resting voltage (engine off): 12.6 V'));
      expect(text, contains('Starting: lowest 10.3 V – Strong start'));
      expect(text, contains('Charging at idle: 14.1 V'));
      expect(text, contains('Under load: 13.8 V'));
      expect(text, contains('not a load test'));
    });
  });

  group('Results are kept on the phone, per vehicle', () {
    BatteryTestResult r(String id, String? vehicle, DateTime at) =>
        BatteryTestResult(
          id: id,
          testedAt: at,
          vehicleId: vehicle,
          resting: const RestingReading(
            volts: 12.6,
            source: VoltageSource.port,
            samples: 8,
          ),
          crank: CrankReading(
            lowest: 10.3,
            dipSeen: true,
            started: true,
            samples: 3,
            crankTime: const Duration(milliseconds: 1200),
            trace: const [
              VoltageSample(Duration.zero, 12.4),
              VoltageSample(Duration(milliseconds: 300), 10.3),
              VoltageSample(Duration(milliseconds: 900), 14.2),
            ],
          ),
        );

    test('practice results from older versions are never shown', () async {
      final disk = MemoryDocumentStore();
      final store = BatteryTestStore(disk);
      await store.load();
      await store.save(r('real', 'a', DateTime(2026, 1, 1)));
      final doc = await disk.read(BatteryTestStore.key) as Map;
      final item = Map<String, dynamic>.from((doc['items'] as List).single);
      await disk.write(BatteryTestStore.key, {
        ...doc,
        'items': [
          item,
          {...item, 'id': 'demo', 'simulated': true},
        ],
      });
      final again = BatteryTestStore(disk);
      await again.load();
      expect(again.all.map((x) => x.id), ['real']);
    });

    test('save, list, latest, delete – and a round trip', () async {
      final disk = MemoryDocumentStore();
      final store = BatteryTestStore(disk);
      await store.load();
      expect(store.latest('a'), isNull);
      await store.save(r('1', 'a', DateTime(2026, 1, 1)));
      await store.save(r('2', 'a', DateTime(2026, 2, 1)));
      await store.save(r('3', 'b', DateTime(2026, 3, 1)));
      await store.save(r('4', null, DateTime(2026, 4, 1)));
      expect(store.list('a').map((x) => x.id), ['2', '1']);
      expect(store.latest('a')!.id, '2');
      expect(store.latest(null)!.id, '4');

      final again = BatteryTestStore(disk);
      await again.load();
      final back = again.byId('2')!;
      expect(back.resting!.volts, 12.6);
      expect(back.crank!.trace.map((s) => s.volts), [12.4, 10.3, 14.2]);
      expect(back.crank!.crankTime, const Duration(milliseconds: 1200));

      await store.delete('2');
      expect(store.list('a').map((x) => x.id), ['1']);
      await store.removeVehicle('a');
      expect(store.list('a'), isEmpty);
      expect(store.all.map((x) => x.id), ['4', '3']);
      await store.clearAll();
      expect(store.all, isEmpty);
      expect(await disk.read(BatteryTestStore.key), isNull);
    });

    test('two stores on one phone never undo each other', () async {
      final disk = MemoryDocumentStore();
      final a = BatteryTestStore(disk), b = BatteryTestStore(disk);
      await a.load();
      await b.load();
      await a.save(r('1', 'v', DateTime(2026, 1, 1)));
      await b.save(r('2', 'v', DateTime(2026, 1, 2)));
      await a.load();
      expect(a.list('v').map((x) => x.id), ['2', '1']);
    });

    test('keeps the newest per vehicle and skips unreadable entries', () async {
      final disk = MemoryDocumentStore();
      await disk.write(BatteryTestStore.key, {
        'schemaVersion': 1,
        'items': [
          'junk',
          {'id': 'no date'},
          r('ok', 'v', DateTime(2026, 5, 1)).toJson(),
        ],
      });
      final store = BatteryTestStore(disk, maxPerVehicle: 2);
      await store.load();
      expect(store.all.map((x) => x.id), ['ok']);
      await store.save(r('n1', 'v', DateTime(2026, 6, 1)));
      await store.save(r('n2', 'v', DateTime(2026, 7, 1)));
      expect(store.list('v').map((x) => x.id), ['n2', 'n1']);
    });

    test('a long crank trace is thinned but keeps its lowest point', () {
      final many = [
        for (var i = 0; i < 400; i++)
          VoltageSample(Duration(milliseconds: i * 40), i == 137 ? 9.1 : 12.0),
      ];
      final thin = CrankReading.thin(many);
      expect(thin.length, CrankReading.traceLimit);
      expect(thin.map((s) => s.volts), contains(9.1));
    });
  });

  group('The demo car acts out a believable battery test', () {
    test('rest 12.6, a dip near 10.3 V, then about 14.1 V charging', () {
      var now = DateTime(2026, 1, 1);
      final car = SimulatedVehicle.forScenario(
        SimulationScenario.healthyDriving,
        clock: () => now,
      );
      final normal = car.batteryVoltage;
      final test = car.beginBatteryTest(clock: () => now);
      expect(car.rpm, greaterThan(600), reason: 'idling until switched off');
      expect(car.speed, 0, reason: 'parked for the test');

      // The car still answers the scanner, so its ignition is on and its
      // computers draw a little: 12.72 V at rest reads about 12.6 V.
      test.switchEngineOff();
      expect(car.batteryVoltage, closeTo(12.6, 0.01), reason: 'ignition on');
      expect(car.rpm, 0);

      test.startEngine();
      now = now.add(const Duration(milliseconds: 500));
      expect(car.batteryVoltage, closeTo(12.6, 0.01), reason: 'ignition on');
      final dip = <double>[];
      for (var ms = 1500; ms < 2700; ms += 20) {
        now = DateTime(2026, 1, 1).add(Duration(milliseconds: ms));
        dip.add(car.batteryVoltage);
        expect(car.rpm, inInclusiveRange(150, 300));
      }
      expect(dip.reduce((a, b) => a < b ? a : b), closeTo(10.15, 0.01));
      expect(dip.every((v) => v < 10.45), isTrue);

      now = DateTime(2026, 1, 1).add(const Duration(seconds: 15));
      expect(car.batteryVoltage, closeTo(14.1, 0.06));
      expect(car.moduleVoltage, closeTo(car.batteryVoltage + 0.1, 1e-9));
      expect(car.rpm, inInclusiveRange(700, 900));

      test.setLoads(true);
      now = now.add(const Duration(seconds: 5));
      expect(car.batteryVoltage, closeTo(13.85, 0.06));

      car.endBatteryTest();
      expect(
        car.batteryVoltage,
        closeTo(normal, 0.2),
        reason: 'back to normal',
      );
    });

    test('the check-engine car has a tired battery', () {
      final car = SimulatedVehicle.forScenario(SimulationScenario.checkEngine);
      expect(car.batteryProfile, SimulatedBatteryProfile.tired);
      expect(
        CrankBand.of(SimulatedBatteryProfile.tired.crankVolts),
        CrankBand.weak,
      );
    });
  });

  group('The test runs on the demo scanner', () {
    test('full flow: resting, starting, charging, load – saved, and live '
        'data handed back', () async {
      final rig = await Rig.connect(SimulationScenario.healthyDriving);
      addTearDown(rig.close);
      final t = rig.controller(vehicle: _ute);
      addTearDown(t.dispose);
      expect(rig.live.polling, isTrue);

      t.begin();
      expect(t.step, BatteryTestStep.resting);
      expect(rig.live.polling, isFalse, reason: 'paused for the test');
      expect(rig.car.batteryTest, isNotNull);

      await t.measure();
      expect(t.issue, isNull);
      expect(t.state, BatteryStepState.done);
      expect(t.resting!.volts, 12.6);
      expect(t.resting!.source, VoltageSource.port);
      expect(ChargeBand.of(t.resting!.volts), ChargeBand.full);

      t.next();
      expect(t.step, BatteryTestStep.cranking);
      await t.measure();
      final crank = t.crank!;
      expect(crank.dipSeen, isTrue);
      expect(crank.started, isTrue);
      expect(crank.startedByRpm, isFalse);
      expect(crank.lowest, inInclusiveRange(10.1, 10.4));
      // The ignition was already on: the start begins from the resting step's
      // voltage.
      expect(crank.before, closeTo(12.6, 0.11));
      expect(crank.crankTime, isNotNull);
      expect(CrankBand.of(crank.lowest), CrankBand.good);
      expect(t.samples.last.volts, greaterThan(13.5));

      t.next();
      await t.measure();
      expect(t.charging!.volts, closeTo(14.15, 0.15));
      expect(t.charging!.moduleVolts, closeTo(14.25, 0.15));
      expect(t.charging!.idleRpm, greaterThan(700));

      t.next();
      await t.measure();
      expect(t.load!.volts, closeTo(13.85, 0.2));

      t.next();
      await until(() => t.step == BatteryTestStep.results);
      await until(() => rig.store.all.isNotEmpty);
      final saved = rig.store.latest('ute-1')!;
      expect(saved.vehicleName, 'Work ute');
      expect(saved.crank!.trace, isNotEmpty);
      expect(t.saveFailed, isFalse);
      expect(rig.live.polling, isTrue, reason: 'live data handed back');
      expect(rig.car.batteryTest, isNull, reason: 'the demo car is released');
      expect(
        BatteryAssessment.summarise(saved).headline,
        'Battery and charging look healthy',
      );
    });

    test('cancel at any step hands live data back', () async {
      final rig = await Rig.connect(SimulationScenario.healthyDriving);
      addTearDown(rig.close);
      final t = rig.controller();
      addTearDown(t.dispose);
      t.begin();
      final measuring = t.measure();
      await until(() => t.samples.isNotEmpty);
      expect(rig.live.polling, isFalse);
      t.cancel();
      await measuring;
      expect(t.step, BatteryTestStep.intro);
      expect(t.resting, isNull);
      expect(rig.live.polling, isTrue);
      expect(rig.car.batteryTest, isNull);
      expect(rig.store.all, isEmpty, reason: 'a cancelled test is not kept');
    });

    test('leaving the screen mid-test hands live data back', () async {
      final rig = await Rig.connect(SimulationScenario.healthyDriving);
      addTearDown(rig.close);
      final t = rig.controller();
      t.begin();
      unawaited(t.measure());
      await until(() => t.samples.isNotEmpty);
      t.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(rig.live.polling, isTrue);
      expect(rig.car.batteryTest, isNull);
    });

    test('polling that was off stays off', () async {
      final rig = await Rig.connect(
        SimulationScenario.healthyDriving,
        polling: false,
      );
      addTearDown(rig.close);
      final t = rig.controller();
      addTearDown(t.dispose);
      t.begin();
      await t.measure();
      t.cancel();
      expect(rig.live.polling, isFalse);
    });

    test('losing the scanner mid-test stops it calmly', () async {
      final rig = await Rig.connect(SimulationScenario.healthyDriving);
      addTearDown(rig.close);
      final t = rig.controller();
      addTearDown(t.dispose);
      t.begin();
      await t.measure();
      t.next();
      final cranking = t.measure();
      await until(() => t.samples.length >= 2);
      await rig.connection.transport!.close(); // the link drops
      await cranking;
      expect(t.issue, BatteryTestIssue.scannerLost);
      expect(t.resting, isNotNull, reason: 'what was measured is kept');
      expect(t.crank, isNull);
      expect(rig.live.polling, isFalse, reason: 'nothing to poll');
      expect(rig.car.batteryTest, isNull);

      // The resting reading can still be seen and kept.
      final r = await t.finish();
      expect(r!.resting, isNotNull);
      expect(t.step, BatteryTestStep.results);
    });

    test(
      'ignition off: the scanner still reads the battery at the port',
      () async {
        final rig = await Rig.connect(SimulationScenario.ignitionOff);
        addTearDown(rig.close);
        expect(rig.connection.phase, ConnectionPhase.noVehicle);
        final t = rig.controller();
        addTearDown(t.dispose);
        expect(t.canStart, isTrue);
        expect(t.vehicleAnswering, isFalse);
        t.begin();
        await t.measure();
        expect(t.issue, isNull);
        // Switched off, so nothing draws on it: its true resting voltage.
        expect(t.resting!.volts, 12.7);
        expect(t.resting!.ignitionOn, isFalse);
        t.next();
        await t.measure();
        expect(t.crank!.started, isTrue, reason: 'seen in the voltage alone');
        t.next();
        await t.measure();
        expect(t.charging!.source, VoltageSource.port);
        expect(t.charging!.moduleVolts, isNull);
        expect(t.charging!.idleRpm, isNull);
      },
    );

    test('a running engine is caught at the resting step', () async {
      final rig = await Rig.connect(SimulationScenario.healthyDriving);
      addTearDown(rig.close);
      final t = rig.controller();
      addTearDown(t.dispose);
      t.begin();
      // A real car (no demo driver): the engine keeps running.
      rig.car.endBatteryTest();
      rig.car.beginBatteryTest(clock: t.clock);
      await t.measure();
      expect(t.issue, BatteryTestIssue.engineRunning);
      expect(t.resting, isNull);
      expect(t.state, BatteryStepState.ready, reason: 'measure again or skip');
    });

    test('the tired battery reads weak', () async {
      final rig = await Rig.connect(SimulationScenario.checkEngine);
      addTearDown(rig.close);
      final t = rig.controller();
      addTearDown(t.dispose);
      t.begin();
      await t.measure();
      expect(ChargeBand.of(t.resting!.volts), ChargeBand.half);
      t.next();
      await t.measure();
      expect(CrankBand.of(t.crank!.lowest), CrankBand.weak);
      t
        ..next()
        ..skip(); // straight past charging
      expect(t.step, BatteryTestStep.load);
      expect(t.crank, isNotNull);
      final r = await t.finish();
      final s = BatteryAssessment.summarise(r!);
      expect(s.headline, 'Your battery looks weak');
      expect(s.suggestJumpStarter, isTrue);
    });

    test('without a scanner the test cannot start', () {
      final log = DiagnosticLog();
      final c = ConnectionController(
        gateway: NullGateway(),
        settings: SettingsRepository(MemoryDocumentStore()),
        log: log,
        telemetry: Telemetry(log: log),
      );
      final live = LiveDataController(
        connection: c,
        settings: SettingsRepository(MemoryDocumentStore()),
        log: log,
      );
      final t = BatteryTestController(connection: c, live: live);
      expect(t.canStart, isFalse);
      t.begin();
      expect(t.step, BatteryTestStep.intro);
      t.dispose();
      live.dispose();
    });
  });

  test('the module voltage PID is what the car answers with', () {
    expect(Pids.moduleVoltage, 0x42);
  });
}

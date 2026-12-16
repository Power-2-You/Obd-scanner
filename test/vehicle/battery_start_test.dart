import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/dtc/fault_scan_controller.dart';
import 'package:my_garage_hero_iq/obd/elm327_session.dart';
import 'package:my_garage_hero_iq/obd/live_data_controller.dart';
import 'package:my_garage_hero_iq/obd/pids.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_assessment.dart';
import 'package:my_garage_hero_iq/vehicle/battery/battery_test_controller.dart';

import '../obd/test_support.dart';
import 'battery_test_logic_test.dart' show Rig, fastClock;

BatteryTestController _controller(Rig rig, {FaultScanController? faults}) =>
    BatteryTestController(
      connection: rig.connection,
      live: rig.live,
      store: rig.store,
      faults: faults,
      clock: fastClock(),
      restingWindow: const Duration(seconds: 2),
      chargingWindow: const Duration(seconds: 3),
      loadWindow: const Duration(seconds: 3),
      samplePace: const Duration(milliseconds: 10),
    );

/// Puts a battery with [profile] in the demo car and plays its driver: the
/// test, not the controller, switches off and starts the engine – as on a
/// real car, where the app can only ask.
SimulatedBatteryTest _drive(
  Rig rig,
  BatteryTestController t,
  SimulatedBatteryProfile profile, {
  bool running = false,
}) {
  final car = rig.car..endBatteryTest();
  final battery = SimulatedBatteryTest(
    profile: profile,
    clock: t.clock,
    engineRunning: running,
  );
  car.batteryTest = battery;
  addTearDown(() {
    if (identical(car.batteryTest, battery)) car.endBatteryTest();
  });
  return battery;
}

/// A real scanner (scripted) in [phase]: by default, connected while the
/// car's ignition was off, so the car wasn't answering.
Future<(BatteryTestController, ScriptedElm, Elm327Session)> _scanner(
  Map<String, List<String?>> replies, {
  ConnectionPhase phase = ConnectionPhase.noVehicle,
  Duration wake = const Duration(seconds: 2),
  Duration resting = const Duration(seconds: 3),
}) async {
  final elm = ScriptedElm({...handshake(), ...replies});
  final s = await readySession(
    elm,
    timeout: const Duration(milliseconds: 300),
    resync: const Duration(milliseconds: 20),
  );
  final c = readyConnection(s)..phase = phase;
  final live = LiveDataController(
    connection: c,
    settings: SettingsRepository(MemoryDocumentStore()),
    log: DiagnosticLog(),
  );
  addTearDown(live.dispose);
  final t = BatteryTestController(
    connection: c,
    live: live,
    restingWindow: resting,
    crankWindow: const Duration(seconds: 1),
    chargingWindow: const Duration(milliseconds: 600),
    samplePace: const Duration(milliseconds: 50),
    carWakeTimeout: wake,
  );
  addTearDown(t.dispose);
  return (t, elm, s);
}

// Ignition on, the starter's dip, then an alternator that stays under 13 V.
const _underThirteen = ['12.6V\r\r>', '12.4V\r\r>', '10.3V\r\r>', '12.6V\r\r>'];
final _idle = canReply([0x41, 0x0C, 0x0C, 0xE4]); // 825 rpm
final _stopped = canReply([0x41, 0x0C, 0x00, 0x00]); // 0 rpm

void main() {
  group('Ignition off when the test began', () {
    test('an alternator that stays under 13 V: the start is "couldn’t '
        'confirm", never "didn’t start"', () async {
      final rig = await Rig.connect(SimulationScenario.ignitionOff);
      addTearDown(rig.close);
      final t = _controller(rig);
      addTearDown(t.dispose);
      t.begin();
      final car = _drive(
        rig,
        t,
        const SimulatedBatteryProfile(
          restingVolts: 12.62,
          crankVolts: 10.3,
          chargingVolts: 12.6,
        ),
      );
      await t.measure();
      expect(t.resting!.ignitionOn, isFalse, reason: 'the car wasn’t awake');
      t.next();
      car.startEngine();
      await t.measure();
      expect(t.issue, isNull);
      expect(car.engineRunning, isTrue, reason: 'the car really is running');
      final crank = t.crank!;
      expect(crank.dipSeen, isTrue);
      expect(crank.started, isNull);
      final verdict = BatteryAssessment.crank(crank);
      expect(verdict.status, BatteryStatus.unknown);
      expect(verdict.title, 'Couldn’t confirm the start');
      // The car was asked directly – the connection was left alone, so the
      // test carried on.
      expect(
        rig.connection.session!.channel.history.map((e) => e.command),
        contains('010C'),
      );
      expect(rig.connection.phase, ConnectionPhase.noVehicle);

      t.next();
      await t.measure();
      expect(t.charging!.idleRpm, isNull);
      final r = (await t.finish())!;
      final s = BatteryAssessment.summarise(r);
      expect(s.headline, 'Charging is on the low side');
      for (final line in [s.headline, ...s.nextSteps]) {
        expect(line, isNot(contains('couldn’t start')));
        expect(line, isNot(contains('didn’t start')));
        expect(line, isNot(contains('Jump-start')));
      }
      expect(s.suggestJumpStarter, isFalse);
    });

    test('a weak dip is reported as weak, with no jump-start for an engine '
        'that is running', () async {
      final rig = await Rig.connect(SimulationScenario.ignitionOff);
      addTearDown(rig.close);
      final t = _controller(rig);
      addTearDown(t.dispose);
      t
        ..begin()
        ..next();
      final car = _drive(
        rig,
        t,
        const SimulatedBatteryProfile(
          restingVolts: 12.62,
          crankVolts: 9.3,
          chargingVolts: 12.6,
        ),
      );
      car.startEngine();
      await t.measure();
      expect(t.crank!.started, isNull);
      expect(BatteryAssessment.crank(t.crank!).title, 'Weak');
      final s = BatteryAssessment.summarise((await t.finish())!);
      expect(s.headline, 'Your battery looks weak');
      expect(s.nextSteps.join(' '), isNot(contains('Jump-start')));
      expect(s.nextSteps.join(' '), contains('load-tested'));
    });

    test('a car that answers once the key is turned confirms the start, and '
        'is asked again later', () async {
      final (t, elm, _) = await _scanner({
        'ATRV': _underThirteen,
        '010C': [_idle],
      });
      t
        ..begin()
        ..next();
      await t.measure();
      expect(t.crank!.started, isTrue);
      expect(t.crank!.startedByRpm, isTrue);
      expect(elm.written, isNot(contains('0100')), reason: 'not re-detected');
      t.next();
      await t.measure();
      expect(t.charging!.idleRpm, 825);
    });

    test(
      'a car that still doesn’t answer leaves the start unconfirmed',
      () async {
        final (t, _, _) = await _scanner({
          'ATRV': _underThirteen,
          '010C': ['SEARCHING...\rUNABLE TO CONNECT\r\r>'],
        });
        t
          ..begin()
          ..next();
        await t.measure();
        expect(t.issue, isNull);
        expect(t.crank!.started, isNull);
        t.next();
        await t.measure();
        expect(t.charging!.idleRpm, isNull, reason: 'not asked again');
      },
    );

    test('the scanner’s protocol search gets its own, longer wait', () async {
      final (t, _, s) = await _scanner({
        'ATRV': _underThirteen,
        '010C': [null],
      }, wake: const Duration(milliseconds: 700));
      t
        ..begin()
        ..next();
      await t.measure();
      expect(t.crank!.started, isNull);
      expect(t.confirmingStart, isFalse);
      expect(
        s.log.entries.any(
          (e) => e.message.contains('Timeout after 700 ms waiting for 010C'),
        ),
        isTrue,
      );
    });

    test(
      'no dip and no start: the car is not woken, the step asks again',
      () async {
        final (t, elm, _) = await _scanner({
          'ATRV': ['12.6V\r\r>'],
          '010C': [_idle],
        });
        t
          ..begin()
          ..next();
        await t.measure();
        expect(t.issue, BatteryTestIssue.noStartSeen);
        expect(elm.written, isNot(contains('010C')));
      },
    );
  });

  group('A car that answered when the test began', () {
    test('if it stops answering after the start, the start is unconfirmed – '
        'not "didn’t start"', () async {
      final (t, _, s) = await _scanner({
        'ATRV': _underThirteen,
        '010C': [_stopped, null],
      }, phase: ConnectionPhase.ready);
      s.supported = const SupportedPids({Pids.rpm});
      t
        ..begin()
        ..next();
      await t.measure();
      expect(t.crank!.started, isNull);
    });

    test('if it says the engine isn’t running, it didn’t start', () async {
      final (t, _, s) = await _scanner({
        'ATRV': _underThirteen,
        '010C': [_stopped],
      }, phase: ConnectionPhase.ready);
      s.supported = const SupportedPids({Pids.rpm});
      t
        ..begin()
        ..next();
      await t.measure();
      expect(t.crank!.started, isFalse);
      expect(BatteryAssessment.crank(t.crank!).title, 'Didn’t start');
    });

    // The resting step asks for the ignition fully off, so a car that
    // answered when the scanner connected may now take a while to say
    // nothing. Here it never answers: each request waits out its timeout.
    test('switched off since then, it is slow to say nothing – and the '
        'resting readings still get their whole window', () async {
      final (t, _, s) = await _scanner(
        {
          'ATRV': ['12.6V\r\r>'],
          '010C': [null],
        },
        phase: ConnectionPhase.ready,
        resting: const Duration(milliseconds: 300),
      );
      s.supported = const SupportedPids({Pids.rpm});
      t.begin();
      await t.measure();
      expect(t.issue, isNull, reason: 'not "no readings"');
      expect(t.resting!.volts, 12.6);
      expect(t.resting!.samples, greaterThan(1));
      expect(t.resting!.ignitionOn, isFalse, reason: 'the car didn’t answer');
    });

    test('slow to answer before the start, the scanner still watches for '
        'the whole window', () async {
      final (t, _, s) = await _scanner({
        'ATRV': _underThirteen,
        // Asked before the start: no answer, then no answer to the retry.
        // Asked after it: the engine idling.
        '010C': [null, null, _idle],
      }, phase: ConnectionPhase.ready);
      s.supported = const SupportedPids({Pids.rpm});
      t
        ..begin()
        ..next();
      await t.measure();
      expect(t.issue, isNull);
      expect(t.crank!.dipSeen, isTrue);
      expect(t.crank!.started, isTrue);
      expect(t.crank!.startedByRpm, isTrue);
      // The 1-second window, less the first reply – not the ~0.4 s left
      // after two unanswered requests.
      final watched = t.samples.last.at - t.samples.first.at;
      expect(watched, greaterThan(const Duration(milliseconds: 700)));
    });
  });

  group('A battery resting at 13 V or more can still be tested', () {
    Future<void> startsFine(
      SimulationScenario scenario,
      SimulatedBatteryProfile profile, {
      required bool ignitionOn,
    }) async {
      final rig = await Rig.connect(scenario);
      addTearDown(rig.close);
      final t = _controller(rig);
      addTearDown(t.dispose);
      t.begin();
      final car = _drive(rig, t, profile);
      await t.measure();
      expect(t.issue, isNull);
      // Whatever the ignition takes off it, the battery still reads 13 V or
      // more at rest – where the starting step used to refuse it.
      expect(t.resting!.volts, greaterThanOrEqualTo(13.0));
      expect(t.resting!.ignitionOn, ignitionOn);
      t.next();
      car.startEngine();
      await t.measure();
      expect(t.issue, isNull, reason: 'the engine was off');
      expect(t.crank!.dipSeen, isTrue);
      expect(t.crank!.started, isTrue);
    }

    test('an AGM battery at 13.0 V, no ignition drop', () async {
      await startsFine(
        SimulationScenario.healthyDriving,
        const SimulatedBatteryProfile(
          restingVolts: 13.02,
          crankVolts: 10.3,
          chargingVolts: 14.1,
          ignitionDrop: 0,
        ),
        ignitionOn: true,
      );
    });

    test('surface charge at 13.3 V after a drive', () async {
      await startsFine(
        SimulationScenario.healthyDriving,
        const SimulatedBatteryProfile(
          restingVolts: 13.32,
          crankVolts: 10.3,
          chargingVolts: 14.1,
        ),
        ignitionOn: true,
      );
    });

    test('surface charge at 13.3 V with the car not answering', () async {
      await startsFine(
        SimulationScenario.ignitionOff,
        const SimulatedBatteryProfile(
          restingVolts: 13.32,
          crankVolts: 10.3,
          chargingVolts: 14.1,
          ignitionDrop: 0,
        ),
        ignitionOn: false,
      );
    });
  });

  group('An engine already running when the button is tapped', () {
    Future<BatteryTestController> crankWhileRunning(
      SimulationScenario scenario,
      SimulatedBatteryProfile profile,
    ) async {
      final rig = await Rig.connect(scenario);
      addTearDown(rig.close);
      final t = _controller(rig);
      addTearDown(t.dispose);
      t
        ..begin()
        ..next();
      _drive(rig, t, profile, running: true);
      await t.measure();
      return t;
    }

    test('the car says so at once', () async {
      final t = await crankWhileRunning(
        SimulationScenario.healthyDriving,
        SimulatedBatteryProfile.healthy,
      );
      expect(t.issue, BatteryTestIssue.engineRunning);
      expect(t.samples, isEmpty, reason: 'caught before sampling');
    });

    test(
      'without the car, a voltage held where only charging keeps it',
      () async {
        final t = await crankWhileRunning(
          SimulationScenario.ignitionOff,
          SimulatedBatteryProfile.healthy,
        );
        expect(t.issue, BatteryTestIssue.engineRunning);
        final held = t.samples.last.at - t.samples.first.at;
        expect(held, greaterThanOrEqualTo(BatteryTestController.runningHold));
        expect(held, lessThan(const Duration(seconds: 5)));
      },
    );

    test('without the car, a smart alternator under 13.4 V is not called '
        'running – the step just asks again', () async {
      final t = await crankWhileRunning(
        SimulationScenario.ignitionOff,
        const SimulatedBatteryProfile(
          restingVolts: 12.62,
          crankVolts: 10.3,
          chargingVolts: 13.2,
        ),
      );
      expect(t.issue, BatteryTestIssue.noStartSeen);
    });
  });

  test('a resting reading taken while the car answers says the ignition was '
      'on', () async {
    final rig = await Rig.connect(SimulationScenario.healthyDriving);
    addTearDown(rig.close);
    final t = _controller(rig);
    addTearDown(t.dispose);
    t.begin();
    await t.measure();
    expect(t.resting!.ignitionOn, isTrue);
    expect(
      BatteryAssessment.resting(t.resting!).detail,
      contains(BatteryAssessment.ignitionOnNote),
    );
  });

  test('a fault scan in progress is left to finish first', () async {
    final rig = await Rig.connect(SimulationScenario.checkEngine);
    addTearDown(rig.close);
    final log = DiagnosticLog();
    final faults = FaultScanController(
      connection: rig.connection,
      telemetry: Telemetry(log: log),
    );
    addTearDown(faults.dispose);
    final t = _controller(rig, faults: faults);
    addTearDown(t.dispose);
    var told = 0;
    t.addListener(() => told++);

    final scan = faults.scan();
    expect(t.canStart, isFalse);
    expect(t.waitingForScan, isTrue);
    t.begin();
    expect(t.step, BatteryTestStep.intro);
    await scan;
    expect(told, greaterThan(0), reason: 'the screen hears the scan end');
    expect(t.waitingForScan, isFalse);
    expect(t.canStart, isTrue);

    t.begin();
    final again = faults.scan();
    await t.measure();
    expect(t.state, BatteryStepState.ready, reason: 'nothing measured yet');
    expect(t.samples, isEmpty);
    await again;
    await t.measure();
    expect(t.resting, isNotNull);
  });
}

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/errors/app_exception.dart';
import '../../device/connection_controller.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../obd/elm327_session.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/metric_catalog.dart';
import '../../obd/obd_protocol.dart';
import '../../obd/parsing/elm_reply.dart';
import '../../obd/parsing/frame_parser.dart';
import '../../obd/pids.dart';
import '../../transport/simulated/simulated_transport.dart';
import '../../transport/simulated/simulated_vehicle.dart';
import '../vehicle.dart';
import 'battery_test_result.dart';
import 'battery_test_store.dart';
import 'battery_thresholds.dart';

export 'battery_test_result.dart';

/// The guided test, in order.
enum BatteryTestStep {
  intro,
  resting,
  cranking,
  charging,
  load,
  results;

  /// The steps that measure something.
  static const measuring = [resting, cranking, charging, load];

  /// 1-based position among [measuring]; null for intro and results.
  int? get number {
    final i = measuring.indexOf(this);
    return i < 0 ? null : i + 1;
  }

  bool get isMeasuring => number != null;
}

/// Where the current step is.
enum BatteryStepState { ready, measuring, done }

/// Why a step gave no result. Each has a calm way forward: measure again or
/// skip – except [scannerLost], which stops the test.
enum BatteryTestIssue {
  /// Resting or starting: the engine (or a charger) is already running.
  /// Starting says so only when the car reports the engine running, or the
  /// voltage holds where a charging system keeps it, with no dip.
  engineRunning,

  /// Charging or under load: the engine is not running.
  engineNotRunning,

  /// Starting: no dip and no start within the window.
  noStartSeen,

  /// The scanner gave no voltage at all.
  noReadings,

  /// The scanner disconnected or stopped answering: the test has stopped.
  scannerLost,
}

/// Runs the guided battery and charging test: resting voltage (engine
/// off), the dip while starting, charging at idle and, optionally, charging
/// under load.
///
/// Read-only throughout: it only asks the scanner for its own voltage
/// (`ATRV`, which works even when the car is not answering) and, while the
/// car answers, for engine speed and control module voltage. Live polling is
/// paused for the whole test so the scanner is free to sample quickly, and
/// is always handed back – on results, cancel, a lost link or leaving the
/// screen. A fault scan in progress is left to finish first.
///
/// With the demo scanner the simulated car acts out what a driver would do
/// (switch off, start, lights on), so its readings follow a believable
/// sequence produced by the simulator, never by this class.
class BatteryTestController extends ChangeNotifier {
  BatteryTestController({
    required this.connection,
    required this.live,
    this.faults,
    this.store,
    this.vehicle,
    this.engineLastRunning,
    DateTime Function()? clock,
    this.restingWindow = const Duration(seconds: 3),
    this.crankWindow = const Duration(seconds: 15),
    this.chargingWindow = const Duration(seconds: 10),
    this.loadWindow = const Duration(seconds: 10),
    this.samplePace = const Duration(milliseconds: 250),
    this.crankPace = const Duration(milliseconds: 15),
    this.crankReplyTimeout = const Duration(milliseconds: 500),
    this.carWakeTimeout = const Duration(seconds: 10),
  }) : clock = clock ?? DateTime.now {
    connection.addListener(_onConnection);
    faults?.addListener(_notify);
  }

  final ConnectionController connection;
  final LiveDataController live;

  /// The app's fault scan, when there is one. It shares the scanner, so the
  /// test waits for a scan in progress to finish rather than queue its
  /// voltage readings between the scan's slower requests.
  final FaultScanController? faults;

  /// Where finished results are kept; none in some tests.
  final BatteryTestStore? store;

  /// The garage vehicle a finished result belongs to.
  final Vehicle? Function()? vehicle;

  /// When the app last saw the engine running (wall clock), if it did. A
  /// resting reading soon after reads high from surface charge.
  final DateTime? Function()? engineLastRunning;

  /// Times the measuring windows (and the demo car's timeline). Results are
  /// dated by the wall clock.
  final DateTime Function() clock;

  final Duration restingWindow;

  /// Longest the starting step watches for; it ends sooner once the engine
  /// has started.
  final Duration crankWindow;
  final Duration chargingWindow;
  final Duration loadWindow;

  /// Gap between readings while resting, charging and under load.
  final Duration samplePace;

  /// Gap between readings while starting: as fast as the scanner allows.
  final Duration crankPace;

  /// Longest wait for each voltage reply while starting. The scanner
  /// answers `ATRV` from its own pin in well under this, so one reply lost
  /// in the dip costs about this long – not the channel's usual few seconds,
  /// which would hide most of the dip.
  final Duration crankReplyTimeout;

  /// Longest wait for a car that wasn't answering when the test began to
  /// say whether its engine is running. The scanner hasn't talked to it
  /// yet, so the first request sets off its search for the car's protocol,
  /// which can take several seconds.
  final Duration carWakeTimeout;

  /// Watch this long after the engine starts, to see it settle.
  static const afterStart = Duration(milliseconds: 1500);

  /// Starting, without the car's word: a voltage held where a charging
  /// system keeps it ([BatteryThresholds.restingCharging] and up) this long,
  /// with no dip, means the engine was already running.
  static const runningHold = Duration(seconds: 3);

  /// An engine seen running within this long makes a resting reading
  /// "soon after a drive".
  static const recentRun = Duration(minutes: 30);

  /// Voltage requests in a row that may time out before the scanner counts
  /// as lost.
  static const maxMisses = 3;

  BatteryTestStep step = BatteryTestStep.intro;
  BatteryStepState state = BatteryStepState.ready;
  BatteryTestIssue? issue;

  RestingReading? resting;
  CrankReading? crank;
  ChargingReading? charging;
  LoadReading? load;

  /// The finished test, once [step] is results.
  BatteryTestResult? result;

  /// The finished result could not be kept on the phone.
  bool saveFailed = false;

  // ------------------------------------------- the step being measured --

  final List<VoltageSample> _samples = [];

  /// Readings of the step being (or last) measured, oldest first.
  late final List<VoltageSample> samples = UnmodifiableListView(_samples);

  /// Latest control module voltage from the car, while measuring.
  double? moduleVolts;

  /// Starting: lowest reading so far (to 0.1 V).
  double? lowest;

  /// Starting: when the voltage showed the engine running.
  Duration? startedAt;

  /// Starting: the voltage didn't show whether the engine started, so the
  /// car is being asked.
  bool confirmingStart = false;
  DateTime? _measureStart;

  int _run = 0;
  int _misses = 0;
  bool _disposed = false;
  bool _holdingPolling = false;
  bool _resumePolling = false;
  bool _simulated = false;

  /// Whether the car answered when last asked during this test; null until
  /// it is asked.
  bool? _carAnswered;
  Elm327Session? _session;
  SimulatedVehicle? _demoCar;
  SimulatedBatteryTest? _demo;

  /// The scanner is linked, set up and free, so the test can run. The car
  /// itself need not answer: the scanner reads the battery at the port.
  bool get canStart => _usable && !_disposed && !scanInProgress;

  /// A fault scan is using the scanner; the test waits for it to finish.
  bool get scanInProgress => faults?.scanning ?? false;

  /// The test could run but for a fault scan in progress.
  bool get waitingForScan => _usable && !_disposed && scanInProgress;

  bool get _usable =>
      connection.session != null &&
      (connection.phase == ConnectionPhase.ready ||
          connection.phase == ConnectionPhase.noVehicle);

  /// The car answers OBD requests (engine speed, its own voltage).
  bool get vehicleAnswering => connection.phase == ConnectionPhase.ready;

  /// The car may be asked: it answered when the scanner connected, or it
  /// has answered since, during this test.
  bool get _carMayAnswer => vehicleAnswering || _carAnswered == true;

  /// The test is using the demo scanner.
  bool get isSimulated =>
      step == BatteryTestStep.intro ? connection.isSimulated : _simulated;

  bool get inProgress => step.isMeasuring;
  bool get measuring => state == BatteryStepState.measuring;

  bool get hasReadings =>
      resting != null || crank != null || charging != null || load != null;

  double? get latestVolts => _samples.isEmpty ? null : _samples.last.volts;

  /// How long the current step measures for (at most, when starting).
  Duration get window => switch (step) {
    BatteryTestStep.resting => restingWindow,
    BatteryTestStep.cranking => crankWindow,
    BatteryTestStep.charging => chargingWindow,
    BatteryTestStep.load => loadWindow,
    _ => Duration.zero,
  };

  Duration get elapsed {
    final t = _measureStart;
    if (t == null || !measuring) return Duration.zero;
    final e = clock().difference(t);
    return e > window ? window : e;
  }

  // ------------------------------------------------------------ flow --

  /// Starts a new test at the resting step. Live polling pauses until the
  /// test ends.
  void begin() {
    if (!canStart || inProgress) return;
    _run++;
    _clearReadings();
    _session = connection.session;
    _simulated = connection.isSimulated;
    _carAnswered = null;
    _holdPolling();
    final t = connection.transport;
    if (t is SimulatedTransport) {
      _demoCar = t.device.vehicle;
      _demo = _demoCar!.beginBatteryTest(clock: clock);
    }
    step = BatteryTestStep.resting;
    state = BatteryStepState.ready;
    issue = null;
    _notify();
  }

  /// Measures the current step (again, if it was measured before). Waits
  /// for a fault scan in progress: nothing happens until it has finished.
  Future<void> measure() async {
    if (!inProgress || measuring || _disposed || scanInProgress) return;
    if (issue == BatteryTestIssue.scannerLost) return;
    final s = connection.session;
    if (s == null || !_usable || !identical(s, _session)) {
      _lost();
      return;
    }
    final run = ++_run;
    _holdPolling();
    _clearStep(step);
    issue = null;
    state = BatteryStepState.measuring;
    _measureStart = clock();
    _notify();
    try {
      switch (step) {
        case BatteryTestStep.resting:
          await _measureResting(run, s);
        case BatteryTestStep.cranking:
          await _measureCrank(run, s);
        case BatteryTestStep.charging:
          await _measureCharging(run, s);
        case BatteryTestStep.load:
          await _measureLoad(run, s);
        case BatteryTestStep.intro:
        case BatteryTestStep.results:
          break;
      }
    } on _ScannerLost {
      if (_current(run)) _lost();
    }
  }

  /// On to the next step; after the last one, the results.
  void next() {
    if (!inProgress || measuring) return;
    if (issue == BatteryTestIssue.scannerLost) return;
    switch (step) {
      case BatteryTestStep.resting:
        _go(BatteryTestStep.cranking);
      case BatteryTestStep.cranking:
        _go(BatteryTestStep.charging);
      case BatteryTestStep.charging:
        _go(BatteryTestStep.load);
      case BatteryTestStep.load:
        unawaited(finish());
      case BatteryTestStep.intro:
      case BatteryTestStep.results:
        break;
    }
  }

  /// Leaves the current step without a reading and moves on. A reading
  /// already taken is kept.
  void skip() {
    if (!inProgress || measuring) return;
    if (state != BatteryStepState.done) _clearStep(step);
    issue = null;
    next();
  }

  /// Ends the test and shows the results of the steps measured so far, which
  /// are kept on the phone. With nothing measured it simply goes back to the
  /// start.
  Future<BatteryTestResult?> finish() async {
    if (!inProgress || measuring) return null;
    _run++;
    _endDemo();
    _releasePolling();
    if (!hasReadings) {
      _toIntro();
      return null;
    }
    final v = vehicle?.call();
    final r = BatteryTestResult(
      id: const Uuid().v4(),
      testedAt: DateTime.now(),
      simulated: _simulated,
      vehicleId: v?.id,
      vehicleName: v?.displayName,
      resting: resting,
      crank: crank,
      charging: charging,
      load: load,
    );
    result = r;
    saveFailed = false;
    step = BatteryTestStep.results;
    state = BatteryStepState.done;
    issue = null;
    _notify();
    final s = store;
    if (s != null) {
      try {
        await s.save(r);
      } catch (_) {
        saveFailed = true;
        _notify();
      }
    }
    return r;
  }

  /// Stops the test without keeping anything, and hands live data back.
  void cancel() {
    if (step == BatteryTestStep.intro) return;
    _run++;
    _endDemo();
    _releasePolling();
    _toIntro();
  }

  /// From the results back to the start.
  void done() => _toIntro();

  // ------------------------------------------------------------ steps --

  Future<void> _measureResting(int run, Elm327Session s) async {
    // The demo driver does what the screen asked: engine off, rested.
    _demo?.switchEngineOff();
    final rpm = await _pid(s, Pids.rpm);
    if (!_current(run)) return;
    if (rpm != null && rpm > MetricCatalog.runningRpm) {
      return _finishStep(issue: BatteryTestIssue.engineRunning);
    }
    // The step asks for the ignition off, and a car switched off since the
    // scanner connected can take a while to say nothing: that wait never
    // costs the readings their window.
    _restartWindow();
    final got = await _collect(run, s, restingWindow);
    if (got == null) return;
    final v = got.volts;
    if (v == null) return _finishStep(issue: BatteryTestIssue.noReadings);
    // Only a running engine or a charger holds a battery this high.
    if (v >= BatteryThresholds.restingCharging) {
      return _finishStep(issue: BatteryTestIssue.engineRunning);
    }
    resting = RestingReading(
      volts: v,
      source: got.source,
      samples: got.count,
      minutesSinceRunning: _minutesSinceRunning(),
      // The car answered, so its ignition was on and its modules drawing
      // current: the battery reads a little under its true resting voltage.
      ignitionOn: rpm != null,
    );
    _finishStep();
  }

  Future<void> _measureCrank(int run, Elm327Session s) async {
    _demo?.startEngine();
    // While the car answers, ask it first: a running engine is caught at
    // once, and one it reports off lets a battery resting at 13 V or more
    // (an AGM battery, a recent drive) through. A car that went quiet for
    // the resting check isn't asked, as waiting on it could miss the dip.
    var engineOff = false;
    if (_carMayAnswer && _carAnswered != false) {
      final rpm = await _pid(s, Pids.rpm);
      if (!_current(run)) return;
      if (rpm != null && rpm > MetricCatalog.runningRpm) {
        return _finishStep(issue: BatteryTestIssue.engineRunning);
      }
      engineOff = rpm != null;
      // A slow answer never shortens the watch for the dip.
      _restartWindow();
    }
    final start = _measureStart!;
    double? before;
    var low = double.infinity;
    Duration? lowAt, dipAt, upAt, highSince;
    var dip = false;
    while (_current(run)) {
      final at = clock().difference(start);
      if (at >= crankWindow) break;
      if (upAt != null && at - upAt >= afterStart) break;
      final v = await _port(s, timeout: crankReplyTimeout);
      if (!_current(run)) return;
      if (v != null) {
        final t = clock().difference(start);
        _add(v, t);
        final first = before ??= v;
        if (!engineOff && !dip && upAt == null) {
          // Without the car's word, only a voltage held where a charging
          // system keeps it, with no dip, means the engine (or a charger)
          // was already running. Anything lower – up to the 13.4 V the
          // resting check still accepts – keeps being watched for the dip.
          if (first >= BatteryThresholds.restingCharging &&
              v >= BatteryThresholds.restingCharging) {
            highSince ??= t;
            if (t - highSince >= runningHold) {
              return _finishStep(issue: BatteryTestIssue.engineRunning);
            }
          } else {
            highSince = null;
          }
        }
        if (v < low) {
          low = v;
          lowAt = t;
          lowest = roundVolts(v);
        }
        if (!dip &&
            (v < BatteryThresholds.crankDipBelow ||
                v <= first - BatteryThresholds.crankDipDrop)) {
          dip = true;
          dipAt = t;
        }
        if (upAt == null &&
            v >= BatteryThresholds.engineStarted &&
            (dip || first < BatteryThresholds.engineStarted)) {
          upAt = t;
          startedAt = t;
          _notify();
        }
      }
      await _pace(crankPace);
    }
    if (!_current(run)) return;
    if (_samples.isEmpty) {
      return _finishStep(issue: BatteryTestIssue.noReadings);
    }
    // Null until something shows it either way: never "didn't start" just
    // because nothing answered.
    bool? started = upAt != null ? true : null;
    var byRpm = false;
    // Smart alternators – and failed ones, which this test is here to
    // catch – can keep the voltage under 13 V, so ask the car. One that
    // wasn't answering when the test began is asked directly once the dip
    // shows its ignition came on.
    if (upAt == null && (_carMayAnswer || dip)) {
      confirmingStart = true;
      _notify();
      final double? rpm;
      try {
        rpm = _carMayAnswer ? await _pid(s, Pids.rpm) : await _wakeCar(s);
      } finally {
        confirmingStart = false;
      }
      if (!_current(run)) return;
      if (rpm != null) started = byRpm = rpm > MetricCatalog.runningRpm;
    }
    if (!dip && started != true) {
      return _finishStep(issue: BatteryTestIssue.noStartSeen);
    }
    crank = CrankReading(
      before: before,
      lowest: roundVolts(low),
      lowestAt: lowAt,
      dipSeen: dip,
      started: started,
      startedByRpm: byRpm,
      crankTime: dipAt != null && upAt != null ? upAt - dipAt : null,
      samples: _samples.length,
      trace: CrankReading.thin(_samples),
    );
    _finishStep();
  }

  Future<void> _measureCharging(int run, Elm327Session s) async {
    _demo?.ensureRunning();
    final rpm = await _pid(s, Pids.rpm);
    if (!_current(run)) return;
    if (rpm != null && rpm <= MetricCatalog.runningRpm) {
      return _finishStep(issue: BatteryTestIssue.engineNotRunning);
    }
    final got = await _collect(run, s, chargingWindow);
    if (got == null) return;
    final v = got.volts;
    if (v == null) return _finishStep(issue: BatteryTestIssue.noReadings);
    charging = ChargingReading(
      volts: v,
      source: got.source,
      samples: got.count,
      portVolts: _middle(got.port),
      moduleVolts: _middle(got.module),
      idleRpm: rpm,
    );
    _finishStep();
  }

  Future<void> _measureLoad(int run, Elm327Session s) async {
    _demo
      ?..ensureRunning()
      ..setLoads(true);
    final rpm = await _pid(s, Pids.rpm);
    if (!_current(run)) return;
    if (rpm != null && rpm <= MetricCatalog.runningRpm) {
      return _finishStep(issue: BatteryTestIssue.engineNotRunning);
    }
    final got = await _collect(run, s, loadWindow);
    if (got == null) return;
    final v = got.volts;
    if (v == null) return _finishStep(issue: BatteryTestIssue.noReadings);
    load = LoadReading(volts: v, source: got.source, samples: got.count);
    _finishStep();
  }

  /// Reads the port voltage every [samplePace] for [window] and, while the
  /// car answers, its own voltage every other time. Null if the run was
  /// stopped.
  Future<_Readings?> _collect(int run, Elm327Session s, Duration window) async {
    final port = <double>[];
    final module = <double>[];
    final askCar = vehicleAnswering && s.supported.supports(Pids.moduleVoltage);
    final end = _measureStart!.add(window);
    var i = 0;
    while (clock().isBefore(end)) {
      final v = await _port(s);
      if (!_current(run)) return null;
      if (v != null) {
        port.add(v);
        _add(v);
      }
      if (askCar && (i++).isEven) {
        final m = await _pid(s, Pids.moduleVoltage);
        if (!_current(run)) return null;
        if (m != null) {
          module.add(m);
          moduleVolts = m;
          if (port.isEmpty) _add(m);
        }
      }
      await _pace(samplePace);
      if (!_current(run)) return null;
    }
    return _Readings(port, module);
  }

  // ------------------------------------------------------ the scanner --

  /// The scanner's own voltage reading, waiting at most [timeout] (the
  /// channel's default when null). Null when it did not give one; a dropped
  /// link or [maxMisses] silences in a row stop the test.
  Future<double?> _port(Elm327Session s, {Duration? timeout}) async {
    try {
      final v = await s.readAdapterVoltage(timeout: timeout);
      _misses = 0;
      return v;
    } on TransportException {
      throw const _ScannerLost();
    } on ObdException catch (e) {
      if (e.failure == ObdFailure.timeout && ++_misses < maxMisses) {
        return null;
      }
      throw const _ScannerLost();
    }
  }

  /// A live value from the car, only while it may answer and [pid] is
  /// supported. A car that has answered during this test, though it wasn't
  /// answering when the scanner connected, is asked for anything not known
  /// to be unsupported – nothing was discovered about it then. Remembers
  /// whether the car answered.
  Future<double?> _pid(Elm327Session s, int pid) async {
    final allowed = vehicleAnswering
        ? s.supported.supports(pid)
        : _carAnswered == true &&
              !(s.supported.knows(pid) && !s.supported.supports(pid));
    if (!allowed) return null;
    try {
      final r = await s.readPid(pid);
      // A rejection is still an answer: the car is awake.
      _carAnswered =
          r.status == ReadingStatus.live ||
          r.status == ReadingStatus.unsupported;
      return r.hasValue ? r.value : null;
    } on TransportException {
      throw const _ScannerLost();
    } on ObdException catch (e) {
      if (e.failure == ObdFailure.timeout) {
        _carAnswered = false;
        return null;
      }
      throw const _ScannerLost();
    }
  }

  /// Engine speed from a car that wasn't answering when the test began, now
  /// that its ignition has come on to start it. The scanner hasn't talked to
  /// it yet, so this request sets off the scanner's search for the car's
  /// protocol, and waits up to [carWakeTimeout] for it. Null when the car
  /// still doesn't answer; once it does, later steps ask it too.
  Future<double?> _wakeCar(Elm327Session s) async {
    final ElmReply reply;
    try {
      reply = await s.channel.send(
        '010C',
        timeout: carWakeTimeout,
        accept: (r) => _answersRpm(r, s.protocol),
      );
    } on TransportException {
      throw const _ScannerLost();
    } on ObdException catch (e) {
      if (e.failure == ObdFailure.timeout) {
        _carAnswered = false;
        return null;
      }
      throw const _ScannerLost();
    }
    final rpm = _rpmIn(reply, s.protocol);
    _carAnswered = rpm != null;
    return rpm;
  }

  /// Whether [reply] answers an engine-speed request – or can't be judged,
  /// so the caller sees it rather than wait for a timeout.
  static bool _answersRpm(ElmReply reply, ObdProtocol protocol) {
    final messages = FrameParser.parse(reply.lines, protocol).messages;
    if (messages.isEmpty) return true;
    return messages.any(
      (m) =>
          m.data.length > 1 &&
          ((m.data[0] == 0x41 && m.data[1] == Pids.rpm) ||
              (m.data[0] == 0x7F && m.data[1] == 0x01)),
    );
  }

  /// Engine speed from a reply to `010C`, preferring the engine module;
  /// null when no module gave it.
  static double? _rpmIn(ElmReply reply, ObdProtocol protocol) {
    if (!reply.isOk) return null;
    final def = Pids.all[Pids.rpm]!;
    final frames = [
      for (final m in FrameParser.parse(reply.lines, protocol).messages)
        if (!m.partial &&
            m.data.length >= 2 + def.dataBytes &&
            m.data[0] == 0x41 &&
            m.data[1] == Pids.rpm)
          m,
    ]..sort((a, b) => _engineFirst(a).compareTo(_engineFirst(b)));
    if (frames.isEmpty) return null;
    return def.decode(frames.first.data.sublist(2, 2 + def.dataBytes));
  }

  static int _engineFirst(ObdMessage m) =>
      m.ecu == 0x7E8 || m.ecu == 0x10 ? 0 : 1;

  // ---------------------------------------------------------- helpers --

  bool _current(int run) => run == _run && !_disposed;

  Future<void> _pace(Duration d) => Future<void>.delayed(d);

  void _add(double volts, [Duration? at]) {
    _samples.add(
      VoltageSample(at ?? clock().difference(_measureStart!), volts),
    );
    _notify();
  }

  /// Starts the step's measuring window (and its countdown) afresh, once the
  /// car has been asked whatever the step needs from it first.
  void _restartWindow() {
    _measureStart = clock();
    _notify();
  }

  void _finishStep({BatteryTestIssue? issue}) {
    this.issue = issue;
    state = issue == null ? BatteryStepState.done : BatteryStepState.ready;
    _notify();
  }

  void _go(BatteryTestStep next) {
    step = next;
    state = BatteryStepState.ready;
    issue = null;
    _samples.clear();
    moduleVolts = null;
    lowest = null;
    startedAt = null;
    confirmingStart = false;
    _notify();
  }

  void _clearStep(BatteryTestStep s) {
    switch (s) {
      case BatteryTestStep.resting:
        resting = null;
      case BatteryTestStep.cranking:
        crank = null;
      case BatteryTestStep.charging:
        charging = null;
      case BatteryTestStep.load:
        load = null;
      case BatteryTestStep.intro:
      case BatteryTestStep.results:
        break;
    }
    _samples.clear();
    moduleVolts = null;
    lowest = null;
    startedAt = null;
    confirmingStart = false;
    _misses = 0;
  }

  void _clearReadings() {
    for (final s in BatteryTestStep.measuring) {
      _clearStep(s);
    }
    result = null;
    saveFailed = false;
  }

  void _toIntro() {
    _clearReadings();
    step = BatteryTestStep.intro;
    state = BatteryStepState.ready;
    issue = null;
    _session = null;
    _notify();
  }

  void _lost() {
    _run++;
    _endDemo();
    _releasePolling();
    issue = BatteryTestIssue.scannerLost;
    state = BatteryStepState.ready;
    _notify();
  }

  int? _minutesSinceRunning() {
    final t = engineLastRunning?.call();
    if (t == null) return null;
    final ago = DateTime.now().difference(t);
    if (ago > recentRun) return null;
    return math.max(0, ago.inMinutes);
  }

  void _onConnection() {
    if (_disposed) return;
    if (inProgress &&
        issue != BatteryTestIssue.scannerLost &&
        (!_usable || !identical(connection.session, _session))) {
      _lost();
      return;
    }
    _notify();
  }

  /// Pauses live polling for the test, remembering whether to restart it.
  void _holdPolling() {
    if (!_holdingPolling) {
      _holdingPolling = true;
      _resumePolling = false;
    }
    if (live.polling) {
      _resumePolling = true;
      live.stop();
    }
  }

  /// Hands live polling back, restarting it if the test paused it. [later]
  /// waits a microtask (used while the widget tree is being torn down).
  void _releasePolling({bool later = false}) {
    if (!_holdingPolling) return;
    _holdingPolling = false;
    if (!_resumePolling) return;
    _resumePolling = false;
    void resume() {
      if (connection.isReady && !live.polling) live.start();
    }

    later ? scheduleMicrotask(resume) : resume();
  }

  void _endDemo() {
    final car = _demoCar;
    if (car != null && identical(car.batteryTest, _demo)) car.endBatteryTest();
    _demoCar = null;
    _demo = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _run++;
    connection.removeListener(_onConnection);
    faults?.removeListener(_notify);
    _endDemo();
    _releasePolling(later: true);
    super.dispose();
  }
}

/// The middle value of [values] (not empty).
double median(List<double> values) {
  final s = [...values]..sort();
  final n = s.length;
  return n.isOdd ? s[n ~/ 2] : (s[n ~/ 2 - 1] + s[n ~/ 2]) / 2;
}

double? _middle(List<double> values) =>
    values.isEmpty ? null : roundVolts(median(values));

/// One step's readings from the scanner (port) and the car (module).
class _Readings {
  const _Readings(this.port, this.module);

  final List<double> port;
  final List<double> module;

  /// The scanner's own reading is judged when there is one: it is the
  /// battery feed itself, and works whether or not the car answers.
  VoltageSource get source =>
      port.isNotEmpty ? VoltageSource.port : VoltageSource.module;
  int get count => port.isNotEmpty ? port.length : module.length;

  /// Middle reading of [source], to 0.1 V; null with no readings at all.
  double? get volts => _middle(port.isNotEmpty ? port : module);
}

/// The scanner stopped answering or the link dropped.
class _ScannerLost implements Exception {
  const _ScannerLost();
}

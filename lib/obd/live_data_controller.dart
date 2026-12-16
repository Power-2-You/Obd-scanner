import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../core/settings/settings_repository.dart';
import '../core/telemetry/diagnostic_log.dart';
import '../device/connection_controller.dart';
import 'elm327_session.dart';
import 'live_stats.dart';
import 'pids.dart';
import 'poll_scheduler.dart';

export 'live_stats.dart';

/// Polls the vehicle's live parameters while the dashboard is active.
///
/// Every parameter the vehicle supports is read, at a pace set by its
/// [PidTier] (see [PollScheduler]): fast-moving values every cycle, slower
/// ones spread over several cycles, fixed facts once per connection. When
/// a cycle takes longer than the chosen interval, the dials ([dialPids])
/// are read again between the slower parameters so they keep to that rate.
/// Each reading is only "fresh" for [maxAgeFor] its parameter, so a value
/// that stops updating is never shown as live.
class LiveDataController extends ChangeNotifier {
  LiveDataController({
    required this.connection,
    required this.settings,
    required this.log,
    this.maxReadingAge = const Duration(seconds: 10),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    connection.addListener(_onConnectionChanged);
  }

  final ConnectionController connection;
  final SettingsRepository settings;
  final DiagnosticLog log;

  /// A realtime reading older than this is no longer treated as current: it
  /// is not shown as a live value and is left out of reports and AI
  /// requests. Parameters read less often get longer (see [maxAgeFor]).
  final Duration maxReadingAge;
  final DateTime Function() _clock;

  static const List<int> intervalsMs = [500, 1000, 2000, 5000];
  static const int historyLength = 60;

  /// Most samples kept per parameter in [series].
  static const int seriesCapacity = 600;

  /// How far back [series] reaches.
  static const Duration seriesWindow = Duration(minutes: 10);

  /// Requests in a row that may go unanswered before live data pauses.
  static const int maxConsecutiveFailures = 3;

  /// The cockpit's dials: engine speed and road speed.
  static const List<int> dialPids = [Pids.rpm, Pids.speed];

  /// Slower parameters read, at the least, between two readings of the
  /// dials within a cycle, so the dials never crowd out everything else.
  static const int minReadsBetweenDials = 4;

  /// How long once-per-connection facts count as current: they cannot
  /// change while connected, and are cleared when a new connection starts.
  /// One the scanner could no longer confirm (it stopped answering) is
  /// read again when live data resumes, or by [refreshOnce].
  static const Duration connectionLifetime = Duration(days: 365);

  final Map<int, PidReading> readings = {};

  /// Last [historyLength] values per parameter, for sparklines.
  final Map<int, ListQueue<double>> history = {};

  /// Min / max / mean / count per parameter since the scanner connected.
  /// Enumerated parameters (codes, not quantities) are not included.
  final Map<int, PidStats> stats = {};

  /// Timestamped values per parameter for charts: the last [seriesWindow],
  /// at most [seriesCapacity] samples, oldest first.
  final Map<int, List<TimedValue>> series = {};

  /// Requests per parameter that got no usable answer (no data, a read
  /// error or a timeout) since the scanner connected.
  final Map<int, int> failureCounts = {};

  MonitorStatus? monitorStatus;
  double? adapterVoltage;

  /// When [monitorStatus] / [adapterVoltage] were last read successfully.
  DateTime? slowValuesAt;
  bool polling = false;
  String? error;

  /// When a polling cycle last completed with the scanner answering. It is
  /// not advanced by cycles in which nothing answered, so it can be shown as
  /// "updated at".
  DateTime? lastUpdate;
  int cycles = 0;

  final PollScheduler _scheduler = PollScheduler();
  Duration? _cycleTime;
  DateTime? _dialsAt;
  Duration? _dialGap;
  int _generation = 0;
  ConnectionPhase? _seenPhase;
  int _consecutiveFailures = 0;
  bool _disposed = false;

  int get intervalMs => settings.pollingIntervalMs;

  /// Every decodable parameter the vehicle says it supports, in
  /// [Pids.allLive] order, plus the six dashboard parameters even when they
  /// are not supported (so they can say "Not supported").
  List<int> get activePids {
    final s = connection.session?.supported ?? SupportedPids.none;
    return [
      for (final pid in Pids.allLive)
        if (Pids.dashboard.contains(pid) || s.supports(pid)) pid,
    ];
  }

  /// Time between the starts of two polling cycles: the chosen interval, or
  /// longer when there is more to read than fits in it.
  Duration get cyclePeriod {
    final interval = Duration(milliseconds: intervalMs);
    final measured = _cycleTime;
    return measured != null && measured > interval ? measured : interval;
  }

  /// How often the dials ([dialPids]) have really been read lately,
  /// smoothed: about the chosen interval when the link keeps up, longer on
  /// a slow one. Null until measured, and again when polling resumes.
  Duration? get dialRefresh => _dialGap;

  /// How long a reading of [pid] counts as current: [maxReadingAge] for
  /// realtime parameters; for the others, their tier's period
  /// ([PidTier.periodCycles] × [cyclePeriod] × 2.5) but never less than
  /// [maxReadingAge]; once-per-connection facts last the whole connection.
  Duration maxAgeFor(int pid) {
    final tier = Pids.all[pid]?.tier ?? PidTier.realtime;
    if (tier == PidTier.once) return connectionLifetime;
    return _ageForPeriod(tier.periodCycles);
  }

  Duration _ageForPeriod(int periodCycles) {
    if (periodCycles <= 1) return maxReadingAge;
    final scaled = cyclePeriod * (periodCycles * 2.5);
    return scaled > maxReadingAge ? scaled : maxReadingAge;
  }

  /// Whether [r] is recent enough, and was not superseded by a failed refresh,
  /// to be presented as the vehicle's current value.
  bool isFresh(PidReading r) =>
      !r.isStale && r.age(_clock()) <= maxAgeFor(r.pid);

  /// Value of [pid] only when it is current; null otherwise. Prefer this over
  /// `readings[pid].value` anywhere a number is shown as live.
  double? freshValue(int pid) {
    final r = readings[pid];
    return r != null && r.hasValue && isFresh(r) ? r.value : null;
  }

  /// [freshValue] by [PidDefinition.key], e.g. `fuel_rate`. Also answers
  /// `adapter_voltage` (the scanner's own reading of the OBD port), so it can
  /// be passed straight in wherever a `MetricReader` is wanted.
  double? freshValueByKey(String key) {
    if (key == adapterVoltageKey) return freshAdapterVoltage;
    final pid = Pids.pidForKey(key);
    return pid == null ? null : freshValue(pid);
  }

  /// Metric key of [freshAdapterVoltage].
  static const adapterVoltageKey = 'adapter_voltage';

  /// The fuel the engine reports it is using (SAE J1979 PID 51 code), read
  /// once per connection. Null when the vehicle does not say.
  int? get fuelTypeCode => freshValue(Pids.fuelType)?.round();

  /// Latest reading by [PidDefinition.key], current or not.
  PidReading? readingByKey(String key) {
    final pid = Pids.pidForKey(key);
    return pid == null ? null : readings[pid];
  }

  /// True when [pid] has a last-known number that is no longer current.
  bool isStale(int pid) {
    final r = readings[pid];
    return r != null &&
        r.status == ReadingStatus.live &&
        r.value != null &&
        !isFresh(r);
  }

  /// Monitor status / adapter voltage change slowly and are only refreshed
  /// every tenth cycle, so they stay current for longer than a PID reading.
  bool get _slowValuesFresh {
    final t = slowValuesAt;
    if (t == null) return false;
    final tenCycles = _ageForPeriod(10);
    final limit = tenCycles > maxReadingAge * 6 ? tenCycles : maxReadingAge * 6;
    return _clock().difference(t) <= limit;
  }

  MonitorStatus? get freshMonitorStatus =>
      _slowValuesFresh ? monitorStatus : null;
  double? get freshAdapterVoltage => _slowValuesFresh ? adapterVoltage : null;

  /// Time since the scanner last answered a full polling cycle, or null
  /// before the first one.
  Duration? get lastUpdateAge {
    final t = lastUpdate;
    return t == null ? null : _clock().difference(t);
  }

  /// False when polling has stopped getting answers: the gauges are showing
  /// old numbers and must not be labelled "live".
  bool get isUpdating {
    final age = lastUpdateAge;
    return polling && age != null && age <= maxReadingAge;
  }

  /// The vehicle's own supported-PID bitmap says it lacks [pid].
  bool isUnsupported(int pid) {
    final s = connection.session?.supported;
    if (s == null) return false;
    return s.knows(pid) && !s.supports(pid);
  }

  /// Whether the vehicle reports [pid]: from its supported-PID bitmaps, and
  /// "unsupported" too when a module rejected the request. Unknown while not
  /// connected, or when that bitmap could not be read.
  SupportState supportOf(int pid) {
    final s = connection.session?.supported;
    if (s == null) return SupportState.unknown;
    if (readings[pid]?.status == ReadingStatus.unsupported) {
      return SupportState.unsupported;
    }
    return s.stateOf(pid);
  }

  Future<void> setInterval(int ms) async {
    await settings.setPollingInterval(ms);
    _notify();
  }

  void start() {
    if (polling || !connection.isReady) return;
    polling = true;
    error = null;
    _consecutiveFailures = 0;
    _dialsAt = null;
    _dialGap = null;
    _confirmFactsAgain();
    final gen = ++_generation;
    log.info(LogCategory.decode, 'Live polling started (${intervalMs}ms)');
    _notify();
    unawaited(_loop(gen));
  }

  void stop() {
    if (!polling) return;
    polling = false;
    _generation++;
    log.info(LogCategory.decode, 'Live polling stopped');
    _notify();
  }

  void toggle() => polling ? stop() : start();

  Future<void> _loop(int gen) async {
    while (polling && gen == _generation) {
      final session = connection.session;
      if (session == null || !connection.isReady) break;
      final started = _clock();
      final bool answered;
      try {
        answered = await _cycle(session, gen);
      } on TransportException catch (e) {
        error = e.userMessage;
        _markAllStale();
        break;
      } on _ScannerSilent catch (e) {
        error =
            'Live data paused: the scanner stopped answering. '
            '${e.cause.userMessage}';
        _markAllStale();
        break;
      }
      if (gen != _generation) return;
      // A cycle nothing answered is not an update: keep the last good time
      // so the UI can tell the numbers are going out of date.
      if (answered) {
        cycles++;
        lastUpdate = _clock();
      }
      _notify();
      final elapsed = _clock().difference(started);
      final last = _cycleTime;
      _cycleTime = last == null ? elapsed : last * 0.7 + elapsed * 0.3;
      final wait = Duration(milliseconds: intervalMs) - elapsed;
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
    if (gen == _generation) {
      polling = false;
      _notify();
    }
  }

  /// One polling cycle: this cycle's share of parameters, plus the monitor
  /// status and adapter voltage every tenth cycle. False when every request
  /// sent went unanswered.
  Future<bool> _cycle(Elm327Session s, int gen) async {
    final cycle = cycles;
    var (asked, answered) = await _readAll(
      s,
      gen,
      _scheduler.plan(cycle, activePids),
      cycle,
      dials: true,
    );
    if (gen != _generation) return answered > 0;
    // Slower-changing values every 10th cycle.
    if (cycle % 10 == 0) {
      asked++;
      if (await _refreshSlowValues(s)) answered++;
    }
    return asked == 0 || answered > 0;
  }

  /// Reads [pids] in order. Returns how many requests were sent and how
  /// many were answered.
  ///
  /// With [dials] (a polling cycle, whose plan starts with them), the dials
  /// are read again between the slower parameters once the chosen interval
  /// has passed since they were last read, at most every
  /// [minReadsBetweenDials] slower parameters. A cycle that fits in the
  /// interval reads them just once, as before.
  Future<(int, int)> _readAll(
    Elm327Session s,
    int gen,
    List<int> pids,
    int cycle, {
    bool dials = false,
  }) async {
    var asked = 0;
    var answered = 0;
    var gaugesShown = false;
    final interval = Duration(milliseconds: intervalMs);
    final withDials = dials && dialPids.any(pids.contains);
    if (withDials) _dialsRead(); // the plan opens with them
    var slowerSinceDials = 0;
    for (final pid in pids) {
      if (gen != _generation) break;
      final slower =
          (Pids.all[pid]?.tier ?? PidTier.realtime) != PidTier.realtime;
      if (slower && asked > 0) {
        // Let the gauges update before the slower parameters are read.
        if (!gaugesShown) {
          gaugesShown = true;
          _notify();
        }
        if (withDials &&
            slowerSinceDials >= minReadsBetweenDials &&
            _clock().difference(_dialsAt ?? _clock()) >= interval) {
          slowerSinceDials = 0;
          final (a, ok) = await _readDialsAgain(s, gen, pids, cycle);
          asked += a;
          answered += ok;
          if (a > 0) _notify();
          if (gen != _generation) break;
        }
      }
      if (isUnsupported(pid)) {
        readings[pid] = PidReading(
          pid: pid,
          status: ReadingStatus.unsupported,
          time: _clock(),
        );
        continue;
      }
      asked++;
      if (await _read(s, pid, cycle)) answered++;
      if (slower) slowerSinceDials++;
    }
    return (asked, answered);
  }

  /// Reads this cycle's dials again – only those that gave a value: one
  /// that missed waits for the next cycle rather than miss twice in one
  /// (and be backed off). Returns requests sent and answered.
  Future<(int, int)> _readDialsAgain(
    Elm327Session s,
    int gen,
    List<int> pids,
    int cycle,
  ) async {
    final again = [
      for (final pid in dialPids)
        if (pids.contains(pid) && (readings[pid]?.hasValue ?? false)) pid,
    ];
    if (again.isNotEmpty) _dialsRead();
    var asked = 0;
    var answered = 0;
    for (final pid in again) {
      if (gen != _generation) break;
      asked++;
      if (await _read(s, pid, cycle)) answered++;
    }
    return (asked, answered);
  }

  /// Notes that the dials are being read now, and how long it has been.
  void _dialsRead() {
    final now = _clock();
    final last = _dialsAt;
    if (last != null) {
      final gap = now.difference(last);
      final smoothed = _dialGap;
      _dialGap = smoothed == null ? gap : smoothed * 0.7 + gap * 0.3;
    }
    _dialsAt = now;
  }

  /// Reads one parameter. A failed request only marks that reading stale and
  /// is counted; the cycle carries on. [maxConsecutiveFailures] failures in
  /// a row mean the scanner has stopped answering. A dropped link
  /// ([TransportException]) ends polling at once.
  Future<bool> _read(Elm327Session s, int pid, int cycle) async {
    final PidReading r;
    try {
      r = await s.readPid(pid);
    } on ObdException catch (e) {
      if (readings.containsKey(pid)) {
        _markStale(pid);
      } else {
        // Never read yet: say so, rather than "reading…" while it waits.
        readings[pid] = PidReading(
          pid: pid,
          status: ReadingStatus.error,
          time: _clock(),
          message: e.userMessage,
        );
      }
      _countFailure(pid);
      _scheduler.record(pid, cycle, PollOutcome.missed);
      _failed(e);
      return false;
    } on TransportException {
      _markStale(pid);
      rethrow;
    }
    _consecutiveFailures = 0;
    _store(r);
    if (!r.hasValue) _countFailure(pid);
    _scheduler.record(
      pid,
      cycle,
      r.hasValue
          ? PollOutcome.value
          : r.status == ReadingStatus.unsupported
          ? PollOutcome.unsupported
          : PollOutcome.missed,
    );
    return true;
  }

  /// Stores [reading] exactly as the polling loop does, updating
  /// [readings], [history], [stats] and [series].
  @visibleForTesting
  void debugIngest(PidReading reading) => _store(reading);

  void _store(PidReading r) {
    readings[r.pid] = r;
    final v = r.value;
    if (!r.hasValue || v == null) return;
    // A status code is not a quantity: no sparkline, statistics or chart.
    if (Pids.all[r.pid]?.isText ?? false) return;
    final h = history.putIfAbsent(r.pid, () => ListQueue<double>());
    h.addLast(v);
    while (h.length > historyLength) {
      h.removeFirst();
    }
    stats[r.pid] = stats[r.pid]?.add(v) ?? PidStats.first(v);
    final points = series.putIfAbsent(r.pid, () => <TimedValue>[]);
    points.add(TimedValue(r.time, v));
    final cutoff = r.time.subtract(seriesWindow);
    var drop = 0;
    while (drop < points.length &&
        (points.length - drop > seriesCapacity ||
            points[drop].time.isBefore(cutoff))) {
      drop++;
    }
    if (drop > 0) points.removeRange(0, drop);
  }

  void _countFailure(int pid) =>
      failureCounts[pid] = (failureCounts[pid] ?? 0) + 1;

  void _failed(ObdException e) {
    _consecutiveFailures++;
    log.warn(LogCategory.decode, 'Poll failed: ${e.userMessage}');
    if (_consecutiveFailures >= maxConsecutiveFailures) {
      throw _ScannerSilent(e);
    }
  }

  /// A failed refresh drops the old value rather than leaving it to pass as
  /// current. True when the scanner answered.
  Future<bool> _refreshSlowValues(Elm327Session s) async {
    try {
      monitorStatus = await s.readMonitorStatus();
      adapterVoltage = await s.readAdapterVoltage();
      slowValuesAt = _clock();
      _consecutiveFailures = 0;
      return true;
    } on ObdException catch (e) {
      monitorStatus = null;
      adapterVoltage = null;
      _failed(e);
      return false;
    } on TransportException {
      monitorStatus = null;
      adapterVoltage = null;
      rethrow;
    }
  }

  void _markStale(int pid) {
    final r = readings[pid];
    if (r != null && !r.isStale) readings[pid] = r.asStale();
  }

  void _markAllStale() {
    for (final pid in readings.keys.toList()) {
      _markStale(pid);
    }
  }

  /// Once-per-connection facts (fuel type, OBD standard, reference torque)
  /// the scanner could no longer confirm are read again rather than left
  /// out of date for the rest of the connection: torque, power and the
  /// petrol fuel estimate depend on them. The IQ has its own battery, so
  /// its link can even outlast the car it was plugged into.
  void _confirmFactsAgain() {
    for (final MapEntry(key: pid, value: r) in readings.entries) {
      if (r.isStale && Pids.all[pid]?.tier == PidTier.once) {
        _scheduler.retryOnce(pid);
      }
    }
  }

  /// One-off refresh used by reports when polling is off: every active
  /// parameter once (facts already read this connection are not asked
  /// again, unless they could no longer be confirmed), then the monitor
  /// status and adapter voltage.
  Future<void> refreshOnce() async {
    final s = connection.session;
    if (s == null || !connection.isReady) return;
    final gen = _generation;
    _confirmFactsAgain();
    final pids = [
      for (final pid in activePids)
        if (Pids.all[pid]?.tier != PidTier.once || _scheduler.wantsOnce(pid))
          pid,
    ];
    try {
      await _readAll(s, gen, pids, cycles);
      await _refreshSlowValues(s);
    } on _ScannerSilent catch (e) {
      throw e.cause;
    }
    lastUpdate = _clock();
    _notify();
  }

  void _onConnectionChanged() {
    final phase = connection.phase;
    // A new attempt starts clean. Without this an error left over from the
    // previous link would stop the dashboard from starting live data again.
    if (phase != _seenPhase &&
        (phase == ConnectionPhase.connecting ||
            phase == ConnectionPhase.ready)) {
      error = null;
    }
    _seenPhase = phase;
    if (!connection.isReady) {
      if (polling) stop();
      if (phase == ConnectionPhase.idle ||
          phase == ConnectionPhase.connecting) {
        readings.clear();
        history.clear();
        stats.clear();
        series.clear();
        failureCounts.clear();
        _scheduler.reset();
        _cycleTime = null;
        _dialsAt = null;
        _dialGap = null;
        _consecutiveFailures = 0;
        monitorStatus = null;
        adapterVoltage = null;
        slowValuesAt = null;
        lastUpdate = null;
        cycles = 0;
      } else {
        // Link lost or failed: whatever is on screen can no longer be
        // confirmed.
        _markAllStale();
      }
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    connection.removeListener(_onConnectionChanged);
    super.dispose();
  }
}

/// Raised inside a cycle when [LiveDataController.maxConsecutiveFailures]
/// requests in a row went unanswered.
class _ScannerSilent implements Exception {
  const _ScannerSilent(this.cause);
  final ObdException cause;
}

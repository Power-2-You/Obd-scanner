import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../core/telemetry/diagnostic_log.dart';
import '../core/telemetry/telemetry.dart';
import '../device/connection_controller.dart';
import '../obd/elm327_session.dart';
import '../obd/pids.dart';
import 'clear_codes_result.dart';
import 'cleared_history.dart';
import 'dtc.dart';
import 'freeze_frame.dart';

export 'clear_codes_result.dart';
export 'cleared_history.dart';
export 'freeze_frame.dart';

/// Reads stored, pending and permanent trouble codes, and clears them when
/// the user asks ([clearCodes]). Scanning never changes anything in the car.
class FaultScanController extends ChangeNotifier {
  FaultScanController({
    required this.connection,
    required this.telemetry,
    this.clearSettle = const Duration(milliseconds: 1500),
  }) {
    connection.addListener(_onConnection);
  }

  final ConnectionController connection;
  final Telemetry telemetry;

  /// How long the car gets after clearing before its codes are read again.
  final Duration clearSettle;

  bool scanning = false;

  /// Codes are being cleared, from the first check until the scan that
  /// follows has finished ([scanning] is true as well during that scan).
  bool clearing = false;

  /// The scan or the clearing has the car's attention.
  bool get busy => scanning || clearing;

  /// Whether [clearCodes] can run now. The engine is checked when it does.
  bool get canClear => connection.isReady && hasResult && !busy;

  String? error;
  DateTime? scannedAt;

  /// Whether the last scan read the demo scanner. Null until this
  /// connection has been scanned: a demo scan never labels the next car.
  bool? scannedSimulated;
  DtcReadResult? stored;
  DtcReadResult? pending;

  /// Permanent codes (mode 0A): emissions faults the car keeps until its own
  /// self-tests confirm the fix – clearing the codes doesn't remove them.
  /// Read best effort after the other codes. A car that doesn't report them
  /// (NO DATA, a rejection, a scanner that doesn't know the request) leaves
  /// an answer with no responding module: "not reported", never "none".
  /// Null when they couldn't be read at all.
  DtcReadResult? permanent;
  MonitorStatus? monitor;

  /// What the vehicle reports about the time since its codes were last
  /// cleared. Null when nothing was reported or it could not be read.
  ClearedHistory? sinceCleared;

  /// Readings the vehicle saved when it stored a code. Only read when the
  /// check-engine light is on or stored codes were found; null when there is
  /// no frame, the vehicle does not support freeze frames, or it could not
  /// be read.
  FreezeFrame? freezeFrame;
  bool _disposed = false;

  /// Moves on with every connection attempt, so a scan still running when
  /// the next one starts never files its results under it.
  int _attempt = 0;

  /// Parameters read for [sinceCleared], in the order they are asked for.
  static const List<int> sinceClearedPids = [
    Pids.warmupsSinceClear,
    Pids.distanceSinceClear,
    Pids.timeSinceClear,
    Pids.distanceWithMil,
    Pids.timeWithMil,
  ];

  bool get hasResult => stored != null;

  /// Every code from the last scan: stored, then pending, then permanent. A
  /// permanent code that was also read as stored or pending is listed once,
  /// under that status; [isAlsoPermanent] keeps its permanent status visible.
  List<DiagnosticTroubleCode> get allCodes {
    final listed = [...?stored?.codes, ...?pending?.codes];
    final seen = {for (final c in listed) c.code};
    return [
      ...listed,
      for (final c in permanentCodes)
        if (seen.add(c.code)) c,
    ];
  }

  /// The car answered the permanent-code request, so an empty list really
  /// means none.
  bool get permanentKnown => permanent?.answered ?? false;

  /// Permanent codes read, or null when the car didn't report them.
  int? get permanentCount => permanentKnown ? permanent!.codes.length : null;

  /// Codes the car keeps as permanent; empty when none or not reported.
  List<DiagnosticTroubleCode> get permanentCodes =>
      permanentKnown ? permanent!.codes : const [];

  /// Whether a stored or pending [dtc] is also kept as a permanent code.
  bool isAlsoPermanent(DiagnosticTroubleCode dtc) =>
      dtc.status != DtcStatus.permanent &&
      permanentCodes.any((p) => p.code == dtc.code);

  /// How much of the picture the last scan obtained. Anything short of
  /// [FaultScanState.complete] must not be shown as "no fault codes".
  FaultScanState get state {
    final s = stored;
    if (s == null) return FaultScanState.notScanned;
    if (!s.answered) return FaultScanState.unreadable;
    return (pending?.answered ?? false)
        ? FaultScanState.complete
        : FaultScanState.storedOnly;
  }

  /// Codes read, or null when the vehicle gave no answer (unknown, not zero).
  int? get storedCount => state.storedKnown ? stored!.codes.length : null;
  int? get pendingCount => state.pendingKnown ? pending!.codes.length : null;

  /// Stored-code count the vehicle's own monitor reported (PID 01), if read.
  int? get reportedCount => monitor?.dtcCount;

  /// Honest cross-checks between the monitor and the codes read.
  List<String> get crossChecks => FaultScanChecks.notes(
    state: state,
    storedCount: stored?.codes.length ?? 0,
    pendingCount: pending?.codes.length ?? 0,
    reportedCount: reportedCount,
    milOn: monitor?.milOn,
  );

  List<String> get problems =>
      {...?stored?.problems, ...?pending?.problems}.toList();

  Future<void> scan() async {
    if (!clearing) await _scan();
  }

  /// Clears the car's codes (OBD mode 04), then scans again so [allCodes] is
  /// what the car reports now. Also erases the freeze frame and resets the
  /// emissions self-tests, so confirm with the user first. Never throws, and
  /// never repeats the request. Leaves [error] to the scan.
  ///
  /// Refuses while the engine is running. A car that doesn't report its
  /// engine speed is asked anyway; one whose engine speed couldn't be read
  /// is not.
  Future<ClearCodesResult> clearCodes() async {
    final s = connection.session;
    if (s == null || !connection.isReady) return const ClearDisconnected();
    if (busy) {
      return const ClearFailed('Wait for the scan to finish, then try again.');
    }
    if (!hasResult) {
      return const ClearFailed('Scan for codes before clearing them.');
    }
    final attempt = _attempt;
    bool linkLost() => attempt != _attempt || !connection.isReady;
    var sent = false;
    clearing = true;
    _notify();
    try {
      final rpm = await s.readPid(Pids.rpm);
      if (linkLost()) return const ClearDisconnected();
      if (rpm.hasValue && rpm.value! > 0) return const ClearEngineRunning();
      if (rpm.status == ReadingStatus.error) {
        return const ClearFailed(
          'Couldn’t check that the engine is off, so nothing was cleared. '
          'Try again.',
        );
      }
      sent = true;
      if (await s.clearDtcs() == ClearDtcsReply.unconfirmed) {
        return linkLost()
            ? const ClearDisconnected(requestSent: true)
            : const ClearNotConfirmed();
      }
      await Future<void>.delayed(clearSettle);
      if (linkLost()) return const ClearDisconnected(requestSent: true);
      final before = scannedAt;
      await _scan();
      if (linkLost()) return const ClearDisconnected(requestSent: true);
      if (error != null || identical(scannedAt, before)) {
        // The codes on screen are from before the car cleared them.
        _forgetResults();
        return const ClearNotConfirmed(accepted: true);
      }
      final left = allCodes;
      if (left.isNotEmpty) return ClearedWithRemaining(left);
      return state == FaultScanState.complete
          ? const CodesCleared()
          : const ClearNotConfirmed(accepted: true);
    } on ObdException catch (e) {
      return switch (e.failure) {
        ObdFailure.conditionsNotCorrect ||
        ObdFailure.rejected => ClearRefused(e.userMessage),
        _ when linkLost() || e.failure == ObdFailure.notReady =>
          ClearDisconnected(requestSent: sent),
        ObdFailure.timeout => const ClearFailed(
          'The car stopped answering, so nothing was cleared. Try again.',
        ),
        _ => ClearFailed(e.userMessage),
      };
    } on TransportException catch (e) {
      // Unless the write itself failed, the request may have got through.
      if (e.failure == TransportFailure.writeFailed && !linkLost()) {
        return ClearFailed(e.userMessage);
      }
      return ClearDisconnected(requestSent: sent);
    } on AppException catch (e) {
      return ClearFailed(e.userMessage);
    } finally {
      clearing = false;
      _notify();
    }
  }

  Future<void> _scan() async {
    final s = connection.session;
    if (s == null || !connection.isReady || scanning) return;
    // Settled now, for the link the codes come from: by the time the scan
    // finishes the user may have disconnected or switched scanners.
    final attempt = _attempt;
    final simulated = connection.isSimulated;
    scanning = true;
    error = null;
    _notify();
    try {
      // Keep the previous result intact until the whole scan has succeeded,
      // so a failure part-way never mixes old and new codes.
      final newStored = await s.readDtcs(DtcStatus.stored);
      final newPending = await s.readDtcs(DtcStatus.pending);
      MonitorStatus? newMonitor;
      try {
        newMonitor = await s.readMonitorStatus();
      } on AppException {
        newMonitor = null; // the codes are still worth showing
      }
      // Extras are best effort: they never fail a scan whose codes were read.
      final extras = _Extras(s);
      final newPermanent = await extras.permanent();
      final newCleared = await extras.sinceCleared();
      final wantFrame =
          (newMonitor?.milOn ?? false) || newStored.codes.isNotEmpty;
      final newFrame = wantFrame ? await extras.freezeFrame() : null;
      if (attempt != _attempt) {
        // A new connection started while this scan ran: these codes belong
        // to the previous scanner or car, not the one connected now.
        s.log.info(
          LogCategory.decode,
          'Scan finished after the connection changed – results not kept',
        );
        return;
      }
      stored = newStored;
      pending = newPending;
      permanent = newPermanent;
      monitor = newMonitor;
      sinceCleared = newCleared;
      freezeFrame = newFrame;
      scannedAt = DateTime.now();
      scannedSimulated = simulated;
      telemetry.count('dtc.scan', {
        'state': state.name,
        // Stored and pending, as before: nothing new is counted or sent.
        if (state.storedKnown)
          'count': newStored.codes.length + newPending.codes.length,
        'simulated': simulated,
        'mil': monitor?.milOn ?? false,
      });
    } on AppException catch (e) {
      if (attempt == _attempt) error = e.userMessage;
    } finally {
      scanning = false;
      _notify();
    }
  }

  void _onConnection() {
    if (connection.phase == ConnectionPhase.connecting) {
      // A new scanner or car: nothing from the last one carries over – not
      // its codes, and not whether they came from the demo scanner.
      _attempt++;
      _forgetResults();
      error = null;
    }
    _notify();
  }

  void _forgetResults() {
    stored = null;
    pending = null;
    permanent = null;
    monitor = null;
    sinceCleared = null;
    freezeFrame = null;
    scannedAt = null;
    scannedSimulated = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    connection.removeListener(_onConnection);
    super.dispose();
  }
}

/// The best-effort reads that follow the codes. A failure is logged and
/// leaves that part empty. Once the scanner stops answering (a timeout or a
/// dropped link) nothing more is asked, so a scan never drags on.
class _Extras {
  _Extras(this.session);

  final Elm327Session session;
  bool _gaveUp = false;

  DiagnosticLog get _log => session.log;

  /// Permanent codes (mode 0A). A car that doesn't report them comes back
  /// unanswered ("not reported"). Any other failure is logged and leaves
  /// them unread; silence (a timeout or a dropped link) also ends the
  /// extras, like the reads below.
  Future<DtcReadResult?> permanent() async {
    if (_gaveUp) return null;
    try {
      final r = await session.readDtcs(DtcStatus.permanent);
      if (!r.answered) {
        _log.info(
          LogCategory.decode,
          'Permanent codes not reported by this vehicle',
        );
      }
      return r;
    } on AppException catch (e) {
      final silent =
          e is TransportException ||
          (e is ObdException && e.failure == ObdFailure.timeout);
      if (silent) {
        _giveUp('Permanent codes', e);
      } else {
        _log.warn(
          LogCategory.decode,
          'Permanent codes not read: ${e.userMessage}',
        );
      }
      return null;
    }
  }

  Future<ClearedHistory?> sinceCleared() async {
    final values = <int, double>{};
    for (final pid in FaultScanController.sinceClearedPids) {
      if (_gaveUp) break;
      // Parameters the vehicle says it lacks are skipped, not shown as zero.
      if (session.supported.knows(pid) && !session.supported.supports(pid)) {
        continue;
      }
      try {
        final r = await session.readPid(pid);
        if (r.hasValue) values[pid] = r.value!;
      } on AppException catch (e) {
        _giveUp('Since-cleared ${Pids.hex(pid)}', e);
      }
    }
    if (values.isEmpty) return null;
    return ClearedHistory(
      warmUps: values[Pids.warmupsSinceClear]?.round(),
      distanceKm: values[Pids.distanceSinceClear],
      minutes: values[Pids.timeSinceClear]?.round(),
      milDistanceKm: values[Pids.distanceWithMil],
      milMinutes: values[Pids.timeWithMil]?.round(),
    );
  }

  Future<FreezeFrame?> freezeFrame() async {
    if (_gaveUp) return null;
    try {
      return await session.readFreezeFrame();
    } on AppException catch (e) {
      _giveUp('Freeze frame', e);
      return null;
    }
  }

  void _giveUp(String what, AppException e) {
    _gaveUp = true;
    _log.warn(LogCategory.decode, '$what not read: ${e.userMessage}');
  }
}

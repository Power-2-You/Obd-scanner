import 'package:flutter/foundation.dart';

import '../device/connection_controller.dart';
import '../dtc/dtc.dart';
import '../dtc/fault_scan_controller.dart';
import '../obd/live_data_controller.dart';
import '../obd/metric_catalog.dart';
import '../obd/pids.dart';
import 'current_monitor.dart';

/// One current reading the built-in guide can talk about: the vehicle's own
/// value (never an estimate) with the catalogue's knowledge about it.
@immutable
class GuideReading {
  const GuideReading({
    required this.info,
    required this.value,
    required this.status,
  });

  final MetricInfo info;
  final double value;

  /// How the value compares with the catalogue's guidance. `unknown` means
  /// there is nothing to judge it against – never "fine".
  final MetricStatus status;

  String get key => info.key;

  bool get outsideTypical =>
      status == MetricStatus.unusual || status == MetricStatus.alert;

  /// Whether the catalogue gave a verdict either way.
  bool get judged => status != MetricStatus.unknown;

  /// The value as it is shown, e.g. "92 °C", "5 h 12 min" or "Closed loop".
  String get valueText {
    final time = durationText(value, info.unit);
    if (time != null) return time;
    final def = Pids.byKey(info.key);
    if (def != null) return def.formatValue(value);
    var n = value.toStringAsFixed(info.decimals);
    if (RegExp(r'^-0(\.0+)?$').hasMatch(n)) n = n.substring(1);
    return info.unit.isEmpty ? n : '$n ${info.unit}';
  }

  /// A time kept in seconds or minutes, written the way people say it
  /// ("12 min 34 s", "5 h 12 min"). Null below a minute or for other units,
  /// where the plain number reads fine.
  static String? durationText(double value, String unit) {
    final seconds = switch (unit) {
      's' => value.round(),
      'min' => (value * 60).round(),
      _ => null,
    };
    if (seconds == null || seconds < 60) return null;
    final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60, s = seconds % 60;
    if (h > 0) return m == 0 ? '$h h' : '$h h $m min';
    return s == 0 ? '$m min' : '$m min $s s';
  }
}

/// Everything the built-in guide answers from, captured at one moment from
/// the app's controllers. Plain data, so the answers are deterministic and
/// can be tested without a scanner.
///
/// Honesty rules: codes are only "known" when the vehicle answered the scan;
/// readings are only included while they are current; nothing is filled in
/// or estimated.
@immutable
class GuideFacts {
  const GuideFacts({
    required this.takenAt,
    this.simulated = false,
    this.connected = false,
    this.connecting = false,
    this.scanning = false,
    this.vehicleName,
    this.scanState = FaultScanState.notScanned,
    this.scannedAt,
    this.stored = const [],
    this.pending = const [],
    this.permanent,
    this.milOn,
    this.reportedCount,
    this.crossChecks = const [],
    this.changedSinceScan = false,
    this.lightCameOn = false,
    this.monitor,
    this.sinceCleared,
    this.freezeFrame,
    this.readings = const [],
    this.staleReadings = 0,
    this.engineRunning,
  });

  /// When this snapshot was taken.
  final DateTime takenAt;

  /// The scan or the readings came from the built-in demo scanner.
  final bool simulated;

  /// A scanner is connected and the vehicle is answering.
  final bool connected;

  /// A connection is being set up.
  final bool connecting;

  /// A fault-code scan is running now.
  final bool scanning;
  final String? vehicleName;

  /// How much of the fault-code picture the last scan obtained.
  final FaultScanState scanState;
  final DateTime? scannedAt;

  /// Stored codes – empty unless [scanState] says stored codes were read.
  final List<DiagnosticTroubleCode> stored;

  /// Pending codes – empty unless [scanState] says pending codes were read.
  final List<DiagnosticTroubleCode> pending;

  /// Permanent codes: faults the car keeps until its own self-tests confirm
  /// the fix. Null when the car didn't report them; empty when it has none.
  final List<DiagnosticTroubleCode>? permanent;

  /// Check-engine light as the car reports it now (see [CurrentMonitor]);
  /// null when not read.
  final bool? milOn;

  /// Stored-code count the car's monitor reports now, if read.
  final int? reportedCount;

  /// Cross-checks between the car's report and the codes read
  /// (see [CurrentMonitor.notes]).
  final List<String> crossChecks;

  /// The light or the stored-code count changed after the last scan, so its
  /// codes are out of date; [crossChecks] says how.
  final bool changedSinceScan;

  /// The check-engine light came on after the last scan, which read it off:
  /// the code behind it hasn't been read yet.
  final bool lightCameOn;

  /// The car's status report now – light, code count and readiness
  /// self-tests – from live data or the last scan, whichever is newer.
  final MonitorStatus? monitor;
  final ClearedHistory? sinceCleared;
  final FreezeFrame? freezeFrame;

  /// Current readings that have an entry in the metric catalogue, in the
  /// dashboard's order. Out-of-date readings are left out.
  final List<GuideReading> readings;

  /// Readings left out because they were no longer current.
  final int staleReadings;

  /// From a current engine-speed reading; null when not known.
  final bool? engineRunning;

  List<DiagnosticTroubleCode> get codes => [...stored, ...pending];

  /// Permanent codes that weren't also read as stored or pending.
  List<DiagnosticTroubleCode> get permanentOnly {
    final listed = {for (final c in codes) c.code};
    return [
      for (final c in permanent ?? const <DiagnosticTroubleCode>[])
        if (listed.add(c.code)) c,
    ];
  }

  /// Every code the car keeps, each once: stored, pending, then permanent.
  List<DiagnosticTroubleCode> get allCodes => [...codes, ...permanentOnly];

  /// Stored codes were read, so an empty list really means "none stored".
  bool get codesKnown => scanState.storedKnown;

  /// A scan was run (whatever it found).
  bool get scanned => scanState != FaultScanState.notScanned;

  /// Takes a snapshot of the app's current state. Cheap enough for a build
  /// method: a few dozen map lookups.
  factory GuideFacts.capture({
    required ConnectionController connection,
    required FaultScanController faults,
    required LiveDataController live,
    String? vehicleName,
    DateTime? now,
  }) {
    final state = faults.state;
    final takenAt = now ?? DateTime.now();
    // One rule for the light, the code count and readiness, shared with the
    // Faults tab and reports: whichever of live data and the scan is newer.
    final current = CurrentMonitor.of(faults, live);
    final running = MetricCatalog.isEngineRunning(live.freshValue(Pids.rpm));
    final readings = <GuideReading>[];
    var stale = 0;
    for (final pid in Pids.allLive) {
      final def = Pids.all[pid];
      if (def == null || def.isText || !live.readings.containsKey(pid)) {
        continue;
      }
      final value = live.freshValue(pid);
      if (value == null) {
        if (live.isStale(pid)) stale++;
        continue;
      }
      final info = MetricCatalog.forKey(def.key);
      if (info == null) continue;
      readings.add(
        GuideReading(
          info: info,
          value: value,
          status: info.statusOf(value, engineRunning: running),
        ),
      );
    }
    final volts = live.freshAdapterVoltage;
    final voltsInfo = MetricCatalog.forKey(
      LiveDataController.adapterVoltageKey,
    );
    if (volts != null && voltsInfo != null) {
      readings.add(
        GuideReading(
          info: voltsInfo,
          value: volts,
          status: voltsInfo.statusOf(volts, engineRunning: running),
        ),
      );
    }
    return GuideFacts(
      takenAt: takenAt,
      // Only a scan that kept a result can make the answer the demo's.
      simulated:
          connection.isSimulated ||
          (faults.hasResult && faults.scannedSimulated == true),
      connected: connection.isReady,
      connecting: connection.isBusy,
      scanning: faults.scanning,
      vehicleName: vehicleName,
      scanState: state,
      scannedAt: faults.scannedAt,
      stored: state.storedKnown ? faults.stored!.codes : const [],
      pending: state.pendingKnown ? faults.pending!.codes : const [],
      permanent: faults.permanentKnown ? faults.permanentCodes : null,
      milOn: current.milOn,
      reportedCount: current.reportedCount,
      crossChecks: current.notes(
        state: state,
        storedCount: faults.stored?.codes.length ?? 0,
        pendingCount: faults.pending?.codes.length ?? 0,
        now: takenAt,
      ),
      changedSinceScan: current.changedSinceScan,
      lightCameOn: current.lightCameOn,
      monitor: current.status,
      sinceCleared: faults.sinceCleared,
      freezeFrame: faults.freezeFrame,
      readings: readings,
      staleReadings: stale,
      engineRunning: running,
    );
  }

  /// A short fingerprint of what the guide would say about the live data:
  /// whether there are readings, which ones are outside typical, the engine
  /// state and readiness. It only changes when an answer would, so a screen
  /// can listen to the live controller without rebuilding on every reading.
  static String liveDigest(LiveDataController live) {
    final running = MetricCatalog.isEngineRunning(live.freshValue(Pids.rpm));
    final out = StringBuffer();
    var current = 0;
    void judge(String key, double value) {
      current++;
      final s = MetricCatalog.statusOf(key, value, engineRunning: running);
      if (s == MetricStatus.unusual || s == MetricStatus.alert) {
        out.write('$key:${s.name},');
      }
    }

    for (final e in live.readings.entries) {
      final def = Pids.all[e.key];
      if (def == null || def.isText) continue;
      final v = live.freshValue(e.key);
      if (v != null) judge(def.key, v);
    }
    final volts = live.freshAdapterVoltage;
    if (volts != null) judge(LiveDataController.adapterVoltageKey, volts);
    final m = live.freshMonitorStatus;
    return '${current > 0}|$running|$out|${m?.milOn}|${m?.dtcCount}|'
        '${m?.readyCount}/${m?.supportedMonitors.length}';
  }
}

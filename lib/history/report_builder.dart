import 'package:uuid/uuid.dart';

import '../ai/ai_models.dart';
import '../ai/current_monitor.dart';
import '../device/connection_controller.dart';
import '../dtc/dtc.dart';
import '../dtc/dtc_guidance.dart';
import '../dtc/fault_scan_controller.dart';
import '../obd/derived_metrics.dart';
import '../obd/elm327_session.dart';
import '../obd/live_data_controller.dart';
import '../obd/pids.dart';
import '../obd/trip_computer.dart';
import '../vehicle/health_score.dart';
import '../vehicle/vehicle.dart';
import 'diagnostic_report.dart';
import 'report_text.dart';

/// Builds report snapshots from the current session and renders them as
/// shareable text. The same snapshot feeds the AI mechanic, so the AI sees
/// exactly the confirmed data the user sees.
class ReportBuilder {
  const ReportBuilder._();

  static const _uuid = Uuid();

  /// Parameters a report mentions even when the vehicle lacks them, so a
  /// reader can tell "not supported" from "not read": the dashboard, the
  /// original extras and the facts shown with the vehicle.
  static final Set<int> _alwaysListed = {
    ...Pids.dashboard,
    ...Pids.extras,
    Pids.fuelType,
    Pids.obdStandard,
    Pids.odometer,
  };

  /// Readings the AI mechanic is sent: the same set it was always sent, so
  /// asking it shares nothing new even though reports now hold more.
  static final Set<String> _aiReadingKeys = {
    for (final pid in [...Pids.dashboard, ...Pids.extras]) Pids.all[pid]!.key,
    LiveDataController.adapterVoltageKey,
  };

  static DiagnosticReport snapshot({
    required ConnectionController connection,
    required FaultScanController faults,
    required LiveDataController live,
    Vehicle? vehicle,
    TripSnapshot? trip,
  }) {
    final session = connection.session;
    final readings = _readings(live);
    // Only a scan that kept a result can make the report the demo's.
    final simulated =
        connection.isSimulated ||
        (faults.hasResult && faults.scannedSimulated == true);
    // The light, the code count and readiness by the one rule the Faults tab
    // and the guide use: live data's when it was read after the scan.
    final current = CurrentMonitor.of(faults, live);
    final changed = current.changedSinceScan;
    final milOn = current.milOn;
    final faultScan = faults.state;
    // Codes only count when a module answered; otherwise they are unknown
    // and the report says so instead of listing "none".
    final stored = _storedOf(faults);
    final pending = _pendingOf(faults);
    final readiness = _readinessOf(current, faults, live);
    final sinceCleared = faults.sinceCleared ?? _clearedFromLive(live);
    final derived = DerivedMetrics.all(
      live.freshValueByKey,
      fuelTypeCode: live.fuelTypeCode,
    );
    return DiagnosticReport(
      id: _uuid.v4(),
      createdAt: DateTime.now(),
      dataOrigin: simulated ? 'simulated' : 'live',
      scannerName: connection.details?.deviceName ?? 'No scanner',
      scannerFamily: session?.identity?.banner,
      protocol: session?.protocol.label,
      vehicleId: vehicle?.id,
      vehicle: vehicle?.toJson(includeVin: false),
      storedCodes: stored,
      pendingCodes: pending,
      faultScan: faultScan,
      scannedAt: faults.scannedAt,
      reportedDtcCount: current.reportedCount,
      milOn: milOn,
      // What the scan saw, kept only when the newer reading differs.
      scanReportedDtcCount: changed ? current.scanned!.dtcCount : null,
      scanMilOn: changed ? current.scanned!.milOn : null,
      permanentCodes: faults.permanentCodes,
      permanentAnswered: faults.permanent?.answered,
      readings: readings,
      readiness: readiness,
      sinceCleared: sinceCleared,
      freezeFrame: (faults.freezeFrame?.isEmpty ?? true)
          ? null
          : faults.freezeFrame,
      calculated: [
        // Fuel flow that is just the engine's own fuel rate is already among
        // the readings: it is not something the app worked out.
        for (final key in DerivedMetrics.keys)
          if (derived[key] case final d? when !d.fromVehicle)
            ?CalculatedSnapshot.of(d),
      ],
      // Whether the trip's fuel came from the airflow estimate, as the trip
      // itself recorded it.
      trip: TripSummary.of(trip, fuelEstimated: trip?.fuelEstimated),
      // The dashboard's health score, from the report's own data so the two
      // can never disagree.
      health: HealthSnapshot.of(
        HealthScore.compute(
          _inputs(
            milOn: milOn,
            reportedCodes: current.reportedCount,
            faultScan: faultScan,
            scanStillCurrent: !changed,
            stored: stored,
            pending: pending,
            permanent: faults.permanentKnown ? faults.permanentCodes : null,
            readiness: readiness,
            sinceCleared: sinceCleared,
            reading: (key) {
              for (final r in readings) {
                if (r.key == key) return r.value;
              }
              return null;
            },
          ),
        ),
      ),
    );
  }

  /// What the health score is built from right now: the dashboard's, and
  /// that of a report made at this moment, so the two never disagree. The
  /// light, the code count and readiness follow `CurrentMonitor`, like the
  /// Faults tab, the guide and reports.
  static HealthInputs healthInputs({
    required FaultScanController faults,
    required LiveDataController live,
  }) {
    final current = CurrentMonitor.of(faults, live);
    return _inputs(
      milOn: current.milOn,
      reportedCodes: current.reportedCount,
      faultScan: faults.state,
      scanStillCurrent: !current.changedSinceScan,
      stored: _storedOf(faults),
      pending: _pendingOf(faults),
      permanent: faults.permanentKnown ? faults.permanentCodes : null,
      readiness: _readinessOf(current, faults, live),
      sinceCleared: faults.sinceCleared ?? _clearedFromLive(live),
      reading: live.freshValueByKey,
    );
  }

  /// What [r]'s health score is built from, out of the report's own saved
  /// data – by the same rules as the dashboard, whichever version of the
  /// app made the report.
  static HealthInputs savedHealthInputs(DiagnosticReport r) => _inputs(
    milOn: r.milOn,
    reportedCodes: r.reportedDtcCount,
    faultScan: r.faultScan,
    scanStillCurrent: !r.changedSinceScan,
    stored: r.storedCodes,
    pending: r.pendingCodes,
    permanent: r.permanentKnown ? r.permanentCodes : null,
    readiness: r.readiness,
    sinceCleared: r.sinceCleared,
    reading: (key) {
      final s = r.reading(key);
      return s != null && s.status == 'live' ? s.value : null;
    },
  );

  /// The one rule for what goes into the health score. Codes count only
  /// when a scan read them ([faultScan]) and still describes the car
  /// ([scanStillCurrent] is false once live data has read the light or the
  /// code count differently – then the car's own reported count is scored);
  /// [permanent] is null when the car didn't report them. [reading] gives a
  /// current value by metric key.
  static HealthInputs _inputs({
    required bool? milOn,
    required int? reportedCodes,
    required FaultScanState faultScan,
    required bool scanStillCurrent,
    required List<DiagnosticTroubleCode> stored,
    required List<DiagnosticTroubleCode> pending,
    required List<DiagnosticTroubleCode>? permanent,
    required ReadinessSnapshot? readiness,
    required ClearedHistory? sinceCleared,
    required double? Function(String key) reading,
  }) {
    final listed = {
      for (final c in [...stored, ...pending]) c.code,
    };
    final storedKnown = scanStillCurrent && faultScan.storedKnown;
    return HealthInputs(
      milOn: milOn,
      storedCodes: storedKnown ? stored.length : null,
      pendingCodes: scanStillCurrent && faultScan.pendingKnown
          ? pending.length
          : null,
      reportedCodes: reportedCodes,
      // "Cleared, not yet proven fixed" needs the stored codes to have been
      // read: only then is a permanent code known not to be one of them.
      permanentOnly: permanent == null || !storedKnown
          ? null
          : [
              for (final code in {for (final c in permanent) c.code})
                if (!listed.contains(code)) code,
            ],
      selfTests: readiness?.fitted.length,
      selfTestsUnfinished: readiness?.notReadyCount,
      clearedKm: sinceCleared?.distanceKm,
      coolantC: reading('coolant_temp'),
      rpm: reading('rpm'),
      batteryV:
          reading('module_voltage') ??
          reading(LiveDataController.adapterVoltageKey),
    );
  }

  /// Stored codes, when a module answered the request; otherwise none are
  /// listed and the scan state says they are unknown.
  static List<DiagnosticTroubleCode> _storedOf(FaultScanController f) =>
      f.state.storedKnown ? f.stored!.codes : const [];

  /// Pending codes, when a module answered the request.
  static List<DiagnosticTroubleCode> _pendingOf(FaultScanController f) =>
      f.state.pendingKnown ? f.pending!.codes : const [];

  /// Readiness from the newer monitor status if it carried readiness, else
  /// from the other.
  static ReadinessSnapshot? _readinessOf(
    CurrentMonitor current,
    FaultScanController faults,
    LiveDataController live,
  ) =>
      ReadinessSnapshot.of(current.status) ??
      ReadinessSnapshot.of(
        current.live ? faults.monitor : live.freshMonitorStatus,
      );

  /// Every parameter the vehicle answered, plus the always-listed ones it
  /// lacks. A reading that is old, or whose refresh failed, is not the
  /// vehicle's current value: the number is left out and the reason kept.
  static List<ReadingSnapshot> _readings(LiveDataController live) {
    final out = <ReadingSnapshot>[];
    for (final pid in Pids.allLive) {
      final def = Pids.all[pid]!;
      final r = live.readings[pid];
      final unsupported = live.isUnsupported(pid);
      if (r == null && !Pids.dashboard.contains(pid)) {
        if (!unsupported || !_alwaysListed.contains(pid)) continue;
      }
      final value = r != null && r.hasValue && live.isFresh(r) ? r.value : null;
      final outOfDate =
          !unsupported &&
          r != null &&
          r.status == ReadingStatus.live &&
          value == null;
      out.add(
        ReadingSnapshot(
          key: def.key,
          name: def.name,
          unit: def.unit,
          decimals: def.decimals,
          status: unsupported
              ? 'unsupported'
              : r == null
              ? 'noData'
              : outOfDate
              ? 'stale'
              : r.status.name,
          value: value,
          text: value == null ? null : r!.text ?? def.describeValue(value),
        ),
      );
    }
    final voltage = live.freshAdapterVoltage;
    if (voltage != null) {
      out.add(
        ReadingSnapshot(
          key: LiveDataController.adapterVoltageKey,
          name: 'Battery voltage at OBD port (measured by scanner)',
          unit: 'V',
          decimals: 1,
          status: 'live',
          value: voltage,
        ),
      );
    }
    return out;
  }

  /// The since-cleared counters from live readings, for when no scan has
  /// read them. Only current values; null when there are none.
  static ClearedHistory? _clearedFromLive(LiveDataController live) {
    final h = ClearedHistory(
      warmUps: live.freshValue(Pids.warmupsSinceClear)?.round(),
      distanceKm: live.freshValue(Pids.distanceSinceClear),
      minutes: live.freshValue(Pids.timeSinceClear)?.round(),
      milDistanceKm: live.freshValue(Pids.distanceWithMil),
      milMinutes: live.freshValue(Pids.timeWithMil)?.round(),
    );
    return h.isEmpty ? null : h;
  }

  static DiagnosticContext contextFor(DiagnosticReport r) {
    Map<String, Object?> code(DiagnosticTroubleCode c) => {
      'code': c.code,
      'status': c.status.name,
      'description': c.description,
      'definition': c.definitionType.label,
      'system': c.system.label,
      'subsystem': c.subsystem,
      'source': c.ecuLabel,
    };
    final shared = r.readings.where((x) => _aiReadingKeys.contains(x.key));
    return DiagnosticContext(
      dataOrigin: r.dataOrigin,
      vehicle: r.vehicle == null
          ? null
          : {
              'make': r.vehicle!['make'],
              'model': r.vehicle!['model'],
              'year': r.vehicle!['year'],
              'engine': r.vehicle!['engine'],
            },
      faultCodes: [...r.storedCodes.map(code), ...r.pendingCodes.map(code)],
      readings: [
        for (final x in shared.where((x) => x.value != null))
          {'name': x.name, 'value': x.value, 'unit': x.unit},
      ],
      unsupported: [
        for (final x in shared.where((x) => x.value == null))
          x.status == 'stale' ? '${x.name} (out of date)' : x.name,
        // The proxy only forwards this list, so it is also where the AI is
        // told the absence of codes is not information.
        if (!r.faultScan.storedKnown)
          'Fault codes (not read – an empty list does not mean no faults)'
        else if (!r.faultScan.pendingKnown)
          'Pending fault codes (not read)',
      ],
      milOn: r.milOn,
      reportedDtcCount: r.reportedDtcCount,
      protocol: r.protocol,
      scanTime: r.scannedAt,
      faultScan: r.faultScan.name,
    );
  }

  /// Rule-based next steps (plus AI suggestions when present).
  static List<String> nextSteps(DiagnosticReport r) {
    final steps = <String>[];
    final codes = [...r.storedCodes, ...r.pendingCodes];
    // Permanent codes not already listed: faults not yet confirmed fixed.
    final listed = {for (final c in codes) c.code};
    final kept = {
      if (r.permanentKnown)
        for (final c in r.permanentCodes)
          if (!listed.contains(c.code)) c.code,
    }.toList();
    if (codes.isEmpty) {
      steps.add(switch (r.faultScan) {
        FaultScanState.notScanned =>
          'Fault codes have not been read yet. Open the Faults tab and scan '
              'before relying on this report.',
        FaultScanState.unreadable =>
          'The vehicle did not answer the fault-code request, so it is '
              'unknown whether it has stored codes. Scan again with the '
              'ignition on. If the check-engine light is on, have a mechanic '
              'read the codes.',
        FaultScanState.storedOnly =>
          'No stored codes were reported, but pending codes could not be '
              'read. If you notice a symptom, scan again while it is present.',
        // Never "no trouble codes" while a permanent one is kept.
        FaultScanState.complete when kept.isNotEmpty =>
          'No stored or pending codes were reported. If you notice a '
              'symptom, note when it happens and scan again while it is '
              'present.',
        FaultScanState.complete =>
          'No trouble codes were reported. If you notice a symptom, '
              'note when it happens and scan again while it is present.',
      });
    } else if (r.faultScan == FaultScanState.storedOnly) {
      steps.add('Pending codes could not be read. Scan again to check them.');
    }
    if (kept.isNotEmpty) {
      final one = kept.length == 1;
      steps.add(
        'The vehicle still keeps ${kept.join(', ')} as '
        '${one ? 'a permanent code. It stays' : 'permanent codes. They stay'} '
        'until the vehicle’s own self-tests confirm the fault is fixed – '
        'clearing codes does not remove ${one ? 'it' : 'them'}. If the fault '
        'has not been repaired, have it diagnosed.',
      );
    }
    steps.addAll(r.crossChecks);
    final guidance = {for (final c in codes) c.code: DtcGuidance.forCode(c)};
    final urgent = guidance.entries
        .where((e) => e.value.level == GuidanceLevel.stopAndInspect)
        .map((e) => e.key)
        .toList();
    if (urgent.isNotEmpty) {
      steps.add(
        'Priority: ${urgent.join(', ')} – ${guidance[urgent.first]!.safetyNote}',
      );
    }
    for (final e in guidance.entries) {
      final q = e.value.quickCheck;
      if (q != null) steps.add('${e.key}: $q');
    }
    if (codes.isNotEmpty) {
      steps.add(
        'Have the codes diagnosed before replacing parts – a code points '
        'to a system or circuit, not a specific failed part.',
      );
      steps.add(
        'Do not clear the codes before a mechanic has seen them; they '
        'help diagnosis.',
      );
    }
    final readiness = r.readiness;
    if (readiness != null && readiness.notReadyCount > 0) {
      final n = readiness.notReadyCount;
      steps.add(
        '$n of ${readiness.fitted.length} self-tests '
        '${n == 1 ? 'has' : 'have'} not finished yet. Most finish after a '
        'few days of normal driving – a test that is not ready is not a '
        'fault.',
      );
    }
    final ai = r.aiAnswer;
    if (ai != null) {
      for (final c in ai.nextChecks.take(4)) {
        steps.add(
          '${c.step} (AI suggestion, ${c.who == 'owner' ? 'owner check' : 'workshop'})',
        );
      }
    }
    return steps;
  }

  /// The report as plain text for the share sheet; see [ReportText].
  static String toText(DiagnosticReport r) => ReportText.render(r);

  /// What an empty code list means for [r]. Only a scan the vehicle answered
  /// may say "no codes".
  static String faultCodesNote(DiagnosticReport r) => switch (r.faultScan) {
    FaultScanState.notScanned =>
      'Not scanned. Fault codes were not read for this report, so it cannot '
          'say whether the vehicle has any.',
    FaultScanState.unreadable =>
      'Result unknown. The vehicle did not answer the fault-code request, so '
          'stored codes are unknown. This is not an all-clear.',
    FaultScanState.storedOnly =>
      'No stored codes were reported. The vehicle did not answer the '
          'pending-code request, so pending codes are unknown.',
    FaultScanState.complete =>
      'No stored or pending emission-related codes reported.',
  };

  static String readingValue(PidReading? r, int pid, bool unsupported) {
    if (unsupported) return 'Not supported';
    if (r == null) return '—';
    if (!r.hasValue) return 'Unavailable';
    final def = Pids.all[pid];
    return r.value!.toStringAsFixed(def?.decimals ?? 0);
  }
}

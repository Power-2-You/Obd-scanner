import 'package:flutter/foundation.dart';

import '../ai/ai_models.dart';
import '../ai/current_monitor.dart';
import '../dtc/cleared_history.dart';
import '../dtc/dtc.dart';
import '../dtc/freeze_frame.dart';
import 'report_sections.dart';

export '../dtc/cleared_history.dart';
export '../dtc/freeze_frame.dart';
export 'report_sections.dart';

@immutable
class ReadingSnapshot {
  const ReadingSnapshot({
    required this.key,
    required this.name,
    required this.unit,
    required this.status,
    this.value,
    this.decimals = 0,
    this.text,
  });

  final String key;
  final String name;
  final String unit;

  /// live | unsupported | noData | error | stale (a later refresh failed or
  /// the reading is too old to call current)
  final String status;

  /// The reading. For enumerated parameters (fuel type, fuel system status)
  /// it is the vehicle's code and [text] says what it means.
  final double? value;
  final int decimals;

  /// Plain-English meaning of an enumerated reading, e.g. "Diesel".
  final String? text;

  /// The value as shown, unit included, or why there is none.
  String get display {
    final v = value;
    if (v == null) {
      return switch (status) {
        'unsupported' => 'Not supported by vehicle',
        'stale' => 'Out of date',
        _ => 'Unavailable',
      };
    }
    return text ?? formatNumber(v, decimals, unit);
  }

  /// [v] to [decimals] places with [unit]: never "-0", no space before a
  /// bare degree sign, no unit when there is none.
  static String formatNumber(double v, int decimals, String unit) {
    var n = v.toStringAsFixed(decimals);
    if (RegExp(r'^-0(\.0+)?$').hasMatch(n)) n = n.substring(1);
    if (unit.isEmpty) return n;
    return unit == '°' ? '$n°' : '$n $unit';
  }

  Map<String, Object?> toJson() => {
    'key': key,
    'name': name,
    'unit': unit,
    'status': status,
    'value': value,
    'decimals': decimals,
    if (text != null) 'text': text,
  };

  factory ReadingSnapshot.fromJson(Map<String, dynamic> j) => ReadingSnapshot(
    key: j['key'] as String,
    name: j['name'] as String,
    unit: j['unit'] as String? ?? '',
    status: j['status'] as String? ?? 'error',
    value: (j['value'] as num?)?.toDouble(),
    decimals: (j['decimals'] as num?)?.toInt() ?? 0,
    text: j['text'] as String?,
  );
}

/// A saved diagnostic session.
@immutable
class DiagnosticReport {
  const DiagnosticReport({
    required this.id,
    required this.createdAt,
    required this.dataOrigin,
    required this.scannerName,
    this.vehicleId,
    this.vehicle,
    this.scannerFamily,
    this.protocol,
    this.storedCodes = const [],
    this.pendingCodes = const [],
    this.faultScan = FaultScanState.notScanned,
    this.scannedAt,
    this.reportedDtcCount,
    this.milOn,
    this.scanReportedDtcCount,
    this.scanMilOn,
    this.permanentCodes = const [],
    this.permanentAnswered,
    this.readings = const [],
    this.aiQuestion,
    this.aiAnswer,
    this.notes = '',
    this.schema = currentSchema,
    this.readiness,
    this.sinceCleared,
    this.freezeFrame,
    this.calculated = const [],
    this.trip,
    this.health,
  });

  /// Layout of reports made by this version of the app. Schema 1 reports
  /// were made before readiness, freeze frames, the full set of readings,
  /// calculated values, the trip and the health score were recorded; those
  /// parts were never captured, which is different from "not reported".
  static const int currentSchema = 2;

  final String id;
  final DateTime createdAt;

  /// 'live' or 'simulated'.
  final String dataOrigin;
  final String scannerName;
  final String? vehicleId;

  /// Snapshot of the vehicle profile at report time (VIN excluded).
  final Map<String, Object?>? vehicle;
  final String? scannerFamily;
  final String? protocol;
  final List<DiagnosticTroubleCode> storedCodes;
  final List<DiagnosticTroubleCode> pendingCodes;

  /// How much of the fault-code picture the scan obtained. An empty
  /// [storedCodes] only means "no codes" when this says the vehicle answered.
  final FaultScanState faultScan;

  /// When the fault scan ran; null when it never did.
  final DateTime? scannedAt;

  /// Stored-code count the vehicle's own monitor reported, when known: the
  /// newest reading when the report was made (see `CurrentMonitor`).
  final int? reportedDtcCount;

  /// The check-engine light: the newest reading when the report was made.
  final bool? milOn;

  /// What the fault scan itself read for [reportedDtcCount] and [milOn].
  /// Kept only when a later live reading differed from it – the light came
  /// on, say – so [crossChecks] can say the scan is out of date. Null
  /// otherwise, and in reports made before this was kept.
  final int? scanReportedDtcCount;
  final bool? scanMilOn;

  /// Permanent codes (mode 0A): faults the car keeps until its own
  /// self-tests confirm the fix. Only meaningful when [permanentKnown]. Not
  /// counted in [codeCount].
  final List<DiagnosticTroubleCode> permanentCodes;

  /// Whether the car answered the permanent-code request: false when it
  /// didn't report them, null when they weren't read for this report (no
  /// scan, the scanner stopped answering, or a report made before they were
  /// kept).
  final bool? permanentAnswered;

  /// Every reading captured, current values only (see [ReadingSnapshot]).
  final List<ReadingSnapshot> readings;
  final String? aiQuestion;
  final AiMechanicAnswer? aiAnswer;
  final String notes;

  /// Which layout this report was made with; see [currentSchema].
  final int schema;

  /// Readiness monitors; null when not read or not reported.
  final ReadinessSnapshot? readiness;

  /// Counters since the codes were last cleared; null when none reported.
  final ClearedHistory? sinceCleared;

  /// What the engine module saved when it stored a code; null when none.
  final FreezeFrame? freezeFrame;

  /// Values the app worked out from the readings (only those it could).
  final List<CalculatedSnapshot> calculated;

  /// The trip since connecting; null when none was recorded.
  final TripSummary? trip;

  /// The health score at report time; null in schema 1 reports.
  final HealthSnapshot? health;

  bool get isSimulated => dataOrigin != 'live';
  int get codeCount => storedCodes.length + pendingCodes.length;

  /// Code count, or null when the vehicle was never successfully asked.
  int? get knownCodeCount => faultScan.storedKnown ? codeCount : null;

  /// The car reported its permanent codes, so an empty [permanentCodes]
  /// really means none.
  bool get permanentKnown => permanentAnswered == true;

  /// The check-engine light or the code count changed after the fault
  /// scan, so its codes were out of date when the report was made.
  bool get changedSinceScan =>
      scanMilOn != null || scanReportedDtcCount != null;

  /// Whether this report was made by a version that records readiness,
  /// freeze frames, the trip and the rest. Older reports never captured
  /// them, so their absence says nothing about the vehicle.
  bool get recordsDetails => schema >= 2;

  /// The reading for metric [key], if one was captured.
  ReadingSnapshot? reading(String key) {
    for (final r in readings) {
      if (r.key == key) return r;
    }
    return null;
  }

  /// Calm notes where the monitor and the codes read disagree, worded as
  /// the app words them (see `CurrentMonitor.crossChecks`).
  List<String> get crossChecks => CurrentMonitor.crossChecks(
    state: faultScan,
    storedCount: storedCodes.length,
    pendingCount: pendingCodes.length,
    reportedCount: reportedDtcCount,
    milOn: milOn,
    scanReportedCount: scanReportedDtcCount,
    scanMilOn: scanMilOn,
    scannedAt: scannedAt,
    now: createdAt,
  );

  String get vehicleName {
    final v = vehicle;
    if (v == null) return 'Unspecified vehicle';
    final nick = v['nickname'] as String? ?? '';
    if (nick.isNotEmpty) return nick;
    return [
      v['year'],
      v['make'],
      v['model'],
    ].where((e) => e != null && '$e'.isNotEmpty).join(' ');
  }

  /// A copy with any of the editable parts changed. The vehicle is replaced
  /// as a pair: its id and its profile snapshot (VIN already excluded).
  DiagnosticReport copyWith({
    String? aiQuestion,
    AiMechanicAnswer? aiAnswer,
    String? notes,
    String? vehicleId,
    Map<String, Object?>? vehicle,
  }) => DiagnosticReport(
    id: id,
    createdAt: createdAt,
    dataOrigin: dataOrigin,
    scannerName: scannerName,
    vehicleId: vehicleId ?? this.vehicleId,
    vehicle: vehicle ?? this.vehicle,
    scannerFamily: scannerFamily,
    protocol: protocol,
    storedCodes: storedCodes,
    pendingCodes: pendingCodes,
    faultScan: faultScan,
    scannedAt: scannedAt,
    reportedDtcCount: reportedDtcCount,
    milOn: milOn,
    scanReportedDtcCount: scanReportedDtcCount,
    scanMilOn: scanMilOn,
    permanentCodes: permanentCodes,
    permanentAnswered: permanentAnswered,
    readings: readings,
    aiQuestion: aiQuestion ?? this.aiQuestion,
    aiAnswer: aiAnswer ?? this.aiAnswer,
    notes: notes ?? this.notes,
    schema: schema,
    readiness: readiness,
    sinceCleared: sinceCleared,
    freezeFrame: freezeFrame,
    calculated: calculated,
    trip: trip,
    health: health,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'createdAt': createdAt.toIso8601String(),
    'dataOrigin': dataOrigin,
    'scannerName': scannerName,
    'vehicleId': vehicleId,
    'vehicle': vehicle,
    'scannerFamily': scannerFamily,
    'protocol': protocol,
    'storedCodes': storedCodes.map((c) => c.toJson()).toList(),
    'pendingCodes': pendingCodes.map((c) => c.toJson()).toList(),
    'faultScan': faultScan.name,
    'scannedAt': scannedAt?.toIso8601String(),
    'reportedDtcCount': reportedDtcCount,
    'milOn': milOn,
    if (scanReportedDtcCount != null)
      'scanReportedDtcCount': scanReportedDtcCount,
    if (scanMilOn != null) 'scanMilOn': scanMilOn,
    if (permanentAnswered != null) 'permanentAnswered': permanentAnswered,
    if (permanentKnown)
      'permanentCodes': permanentCodes.map((c) => c.toJson()).toList(),
    'readings': readings.map((r) => r.toJson()).toList(),
    'aiQuestion': aiQuestion,
    'aiAnswer': aiAnswer?.toJson(),
    'notes': notes,
    'schema': schema,
    if (readiness != null) 'readiness': readiness!.toJson(),
    if (sinceCleared != null) 'sinceCleared': sinceCleared!.toJson(),
    if (freezeFrame != null) 'freezeFrame': freezeFrame!.toJson(),
    if (calculated.isNotEmpty)
      'calculated': calculated.map((c) => c.toJson()).toList(),
    if (trip != null) 'trip': trip!.toJson(),
    if (health != null) 'health': health!.toJson(),
  };

  /// Reads reports from any version of the app. Parts added later are
  /// optional, and one unreadable part (or reading) is dropped rather than
  /// costing the whole report.
  factory DiagnosticReport.fromJson(Map<String, dynamic> j) {
    List<DiagnosticTroubleCode> codes(String k) => (j[k] as List? ?? [])
        .whereType<Map>()
        .map(
          (m) => DiagnosticTroubleCode.fromJson(Map<String, dynamic>.from(m)),
        )
        .toList();
    final stored = codes('storedCodes');
    final pending = codes('pendingCodes');
    return DiagnosticReport(
      id: j['id'] as String,
      createdAt:
          DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
      dataOrigin: j['dataOrigin'] as String? ?? 'simulated',
      scannerName: j['scannerName'] as String? ?? '',
      vehicleId: j['vehicleId'] as String?,
      vehicle: (j['vehicle'] as Map?)?.cast<String, Object?>(),
      scannerFamily: j['scannerFamily'] as String?,
      protocol: j['protocol'] as String?,
      storedCodes: stored,
      pendingCodes: pending,
      faultScan: FaultScanState.parse(
        j['faultScan'],
        hasCodes: stored.isNotEmpty || pending.isNotEmpty,
      ),
      scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? ''),
      reportedDtcCount: (j['reportedDtcCount'] as num?)?.toInt(),
      milOn: j['milOn'] as bool?,
      // Added later; anything unreadable is left out, never guessed.
      scanReportedDtcCount: switch (j['scanReportedDtcCount']) {
        final num n => n.toInt(),
        _ => null,
      },
      scanMilOn: switch (j['scanMilOn']) {
        final bool b => b,
        _ => null,
      },
      permanentAnswered: switch (j['permanentAnswered']) {
        final bool b => b,
        _ => null,
      },
      permanentCodes: [
        if (j['permanentCodes'] case final List list)
          for (final m in list.whereType<Map>())
            ?_part(m, DiagnosticTroubleCode.fromJson),
      ],
      readings: [
        for (final m in (j['readings'] as List? ?? []).whereType<Map>())
          ?_part(m, ReadingSnapshot.fromJson),
      ],
      aiQuestion: j['aiQuestion'] as String?,
      aiAnswer: j['aiAnswer'] is Map
          ? AiMechanicAnswer.fromJson(
              Map<String, dynamic>.from(j['aiAnswer'] as Map),
            )
          : null,
      notes: j['notes'] as String? ?? '',
      // Files written before the schema existed are schema 1.
      schema: (j['schema'] as num?)?.toInt() ?? 1,
      readiness: _part(j['readiness'], ReadinessSnapshot.fromJson),
      sinceCleared: _part(
        j['sinceCleared'],
        (m) => _nonEmpty(ClearedHistory.fromJson(m)),
      ),
      freezeFrame: _part(
        j['freezeFrame'],
        (m) => _withValues(FreezeFrame.fromJson(m)),
      ),
      calculated: [
        for (final m in (j['calculated'] as List? ?? []).whereType<Map>())
          ?_part(m, CalculatedSnapshot.fromJson),
      ],
      trip: _part(j['trip'], TripSummary.fromJson),
      health: _part(j['health'], HealthSnapshot.fromJson),
    );
  }

  /// Parses one optional part, or null when it is missing or unreadable.
  static T? _part<T>(Object? raw, T? Function(Map<String, dynamic>) parse) {
    if (raw is! Map) return null;
    try {
      return parse(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  static ClearedHistory? _nonEmpty(ClearedHistory h) => h.isEmpty ? null : h;
  static FreezeFrame? _withValues(FreezeFrame f) => f.isEmpty ? null : f;
}

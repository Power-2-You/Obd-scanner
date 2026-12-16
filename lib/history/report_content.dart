import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../dtc/dtc.dart';
import '../obd/elm327_session.dart';
import '../obd/metric_catalog.dart';
import '../obd/pids.dart';
import '../vehicle/health_score.dart';
import 'diagnostic_report.dart';

/// How much a fact should stand out. The words always carry the meaning
/// too, so colour is never the only signal.
enum FactTone { plain, quiet, good, caution, alert }

/// One labelled fact in a report section, e.g. "Odometer (from the car):
/// 87,412 km".
@immutable
class ReportFact {
  const ReportFact(
    this.label,
    this.value, {
    this.detail,
    this.tone = FactTone.plain,
    this.badge,
  });

  final String label;

  /// Formatted, unit included.
  final String value;

  /// A second line, e.g. how a calculated value was worked out.
  final String? detail;
  final FactTone tone;

  /// A short tag such as "Estimate" or "Calculated".
  final String? badge;
}

/// Readings of one kind under a heading ("Temperatures").
@immutable
class ReadingGroup {
  const ReadingGroup(this.title, this.facts, {this.category});
  final String title;
  final MetricCategory? category;
  final List<ReportFact> facts;
}

/// What a report says, worded once and shared by the report screen, the
/// plain-text share and the PDF, so all three always agree.
///
/// Everything here is a fact the vehicle reported or the app worked out from
/// those reports, labelled as such. Where a part is missing it says why
/// ("Not reported by the vehicle", "Not read for this report") instead of
/// leaving a gap that could pass for "all clear".
class ReportContent {
  ReportContent(this.report);

  final DiagnosticReport report;

  static final NumberFormat _grouped = NumberFormat('#,##0');
  // A no-break space keeps "AM"/"PM" with its time when a line wraps (the
  // PDF prints it as an ordinary space).
  static final DateFormat dateTime = DateFormat('d MMM yyyy, h:mm\u00a0a');
  static final DateFormat longDateTime = DateFormat(
    'EEEE d MMMM yyyy, h:mm\u00a0a',
  );

  /// Facts about the car, shown with the vehicle rather than as readings.
  static const List<String> vehicleKeys = [
    'fuel_type',
    'odometer',
    'obd_standard',
    'reference_torque',
  ];

  /// Shown under "Since codes were last cleared" rather than as readings.
  static const Set<String> sinceClearedKeys = {
    'distance_since_clear',
    'warmups_since_clear',
    'time_since_clear',
    'distance_with_mil',
    'time_with_mil',
  };

  // Counters the vehicle stops at (SAE J1979): beyond these it says no more.
  static const double _maxDistanceKm = 65535;
  static const int _maxWarmUps = 255;
  static const int _maxMinutes = 65535;

  static const String readinessNote =
      'Self-tests the car runs on its emission systems as it is driven. Not '
      'ready means a test has not finished since the codes were last cleared '
      '– it is not a fault.';

  static const String sinceClearedNote =
      'The car keeps these counters itself and restarts them whenever its '
      'fault codes are cleared – by a workshop, a scan tool or a disconnected '
      'battery.';

  static const String readingsNote =
      'Taken when the report was made. Readings that had stopped updating are '
      'marked out of date rather than shown.';

  static const String calculatedNote =
      'Worked out by the app from the readings above – not read from the car '
      'itself.';

  static const String tripNote =
      'Worked out by the app from live readings since the scanner connected.';

  static const String healthNote =
      'A simple guide worked out from the readings in this report. It is not '
      'a diagnosis.';

  static const String earlierVersionNote =
      'Saved by an earlier version of the app, which did not record '
      'readiness, freeze frames, the trip or the full set of readings.';

  /// Whether the engine was running, from the report's own engine speed.
  bool? get engineRunning =>
      MetricCatalog.isEngineRunning(report.reading('rpm')?.value);

  // ------------------------------------------------------------- summary

  /// "4 (3 stored, 1 pending)", "None" or "Not read".
  String get codesSummary => switch (report.knownCodeCount) {
    null => 'Not read',
    0 => 'None',
    final n =>
      '$n (${report.storedCodes.length} stored, '
          '${report.faultScan.pendingKnown ? '${report.pendingCodes.length} pending' : 'pending not read'})',
  };

  String get milSummary => switch (report.milOn) {
    null => 'Not reported',
    true => 'On',
    false => 'Off',
  };

  /// What a permanent code is, for under the list.
  static const String permanentNote =
      'Kept until the vehicle’s own self-tests confirm the fault is fixed – '
      'clearing codes does not remove them.';

  /// The permanent codes as one value – "P0420", "None" or "Not reported by
  /// the vehicle" – or null when they weren't read for this report.
  String? get permanentSummary => switch (report.permanentAnswered) {
    null => null,
    false => 'Not reported by the vehicle',
    true when report.permanentCodes.isEmpty => 'None',
    true => {for (final c in report.permanentCodes) c.code}.join(', '),
  };

  /// "9 of 11 ready", or null when readiness is unknown.
  String? get readinessSummary {
    final r = report.readiness;
    if (r == null) return null;
    final fitted = r.fitted.length;
    return fitted == 0
        ? 'No self-tests reported'
        : '${r.readyCount} of $fitted ready';
  }

  /// "92 out of 100 – Looking healthy".
  String? get healthSummary {
    final h = report.health;
    if (h == null) return null;
    return h.score == null
        ? 'No score – ${h.headline.toLowerCase()}'
        : '${h.score} out of 100 – ${h.headline}';
  }

  /// "Worked out from 3 checks."
  String? get healthBasis {
    final h = report.health;
    if (h == null) return null;
    if (h.score == null) {
      return 'Needs at least two real readings, such as fault codes and '
          'coolant temperature.';
    }
    return 'Worked out from ${h.checks} '
        '${h.checks == 1 ? 'check' : 'checks'} when the report was made.';
  }

  List<ReportFact> get healthFacts => [
    for (final f in report.health?.factors ?? const <HealthFactor>[])
      ReportFact(f.label, f.detail, tone: _factorTone(f.status)),
  ];

  static FactTone _factorTone(FactorStatus s) => switch (s) {
    FactorStatus.ok => FactTone.good,
    FactorStatus.warn => FactTone.caution,
    FactorStatus.bad => FactTone.alert,
    FactorStatus.info => FactTone.quiet,
  };

  /// Distance since the codes were cleared, when the car reported it.
  String? get distanceSinceCleared {
    final km = report.sinceCleared?.distanceKm;
    return km == null ? null : _capped(km, _maxDistanceKm, 'km');
  }

  // ------------------------------------------------------------- vehicle

  /// Fuel type, odometer, OBD standard and reference torque as the car
  /// reported them, then the protocol. Facts the app never asked about are
  /// left out; ones the car lacks say so.
  List<ReportFact> get vehicleFacts => [
    for (final key in vehicleKeys)
      if (report.reading(key) case final r?)
        ReportFact(
          _vehicleLabel(key, r),
          _readingValue(r),
          tone: r.value == null ? FactTone.quiet : FactTone.plain,
        ),
    if (report.protocol != null)
      ReportFact('Vehicle protocol', report.protocol!),
  ];

  static String _vehicleLabel(String key, ReadingSnapshot r) => switch (key) {
    'odometer' => 'Odometer (from the car)',
    'fuel_type' => 'Fuel type (from the car)',
    _ => MetricCatalog.forKey(key)?.title ?? r.name,
  };

  /// What the profile says under the vehicle's name: the model when the
  /// name is a nickname, and the engine.
  String get vehicleSubtitle {
    final v = report.vehicle;
    if (v == null) return '';
    final nickname = v['nickname'] as String? ?? '';
    final engine = v['engine'] as String? ?? '';
    final model = [
      v['year'],
      v['make'],
      v['model'],
    ].where((e) => e != null && '$e'.isNotEmpty).join(' ');
    return [
      if (nickname.isNotEmpty && model.isNotEmpty) model,
      if (engine.isNotEmpty) engine,
    ].join(' · ');
  }

  /// The scanner, as named by the connection.
  String get scannerLine =>
      '${report.scannerName}'
      '${report.scannerFamily == null ? '' : ' · ${report.scannerFamily}'}';

  // ------------------------------------------------------------ readings

  /// Readings with a current value.
  int get readingCount => _listedReadings.where((r) => r.value != null).length;

  Iterable<ReadingSnapshot> get _listedReadings => report.readings.where(
    (r) => !vehicleKeys.contains(r.key) && !sinceClearedKeys.contains(r.key),
  );

  /// Every reading by category in dashboard order, most useful first.
  /// Readings shown with the vehicle or the cleared counters are not
  /// repeated here.
  List<ReadingGroup> get readingGroups {
    final byCategory = <MetricCategory?, List<ReadingSnapshot>>{};
    for (final r in _listedReadings) {
      final c = MetricCatalog.forKey(r.key)?.category;
      byCategory.putIfAbsent(c, () => []).add(r);
    }
    final groups = <ReadingGroup>[];
    for (final c in MetricCategory.values) {
      final list = byCategory[c];
      if (list == null) continue;
      final rank = {
        for (final (i, m) in MetricCatalog.inCategory(c).indexed) m.key: i,
      };
      list.sort((a, b) => (rank[a.key] ?? 999).compareTo(rank[b.key] ?? 999));
      groups.add(
        ReadingGroup(c.label, [
          for (final r in list) readingFact(r),
        ], category: c),
      );
    }
    final other = byCategory[null];
    if (other != null) {
      groups.add(
        ReadingGroup('Other readings', [for (final r in other) readingFact(r)]),
      );
    }
    return groups;
  }

  /// One reading, with "high" or "low" when it is past the catalogue's
  /// caution or alert limits (never a verdict where there are none).
  ReportFact readingFact(ReadingSnapshot r) {
    final label = MetricCatalog.forKey(r.key)?.title ?? r.name;
    final v = r.value;
    if (v == null) return ReportFact(label, r.display, tone: FactTone.quiet);
    final flag = r.text == null ? _flag(r.key, v) : null;
    final value = _readingValue(r);
    return ReportFact(
      label,
      flag == null ? value : '$value · ${flag.$1}',
      tone: flag?.$2 ?? FactTone.plain,
    );
  }

  (String, FactTone)? _flag(String key, double value) {
    final info = MetricCatalog.forKey(key);
    if (info == null) return null;
    final running = engineRunning;
    final status = info.statusOf(value, engineRunning: running);
    if (status != MetricStatus.unusual && status != MetricStatus.alert) {
      return null;
    }
    final l = info.limitsFor(engineRunning: running);
    final high =
        (l.alertAbove != null && value > l.alertAbove!) ||
        (l.cautionAbove != null && value > l.cautionAbove!);
    final word = high ? 'high' : 'low';
    return status == MetricStatus.alert
        ? ('very $word', FactTone.alert)
        : (word, FactTone.caution);
  }

  static String _readingValue(ReadingSnapshot r) {
    final v = r.value;
    if (v == null) return r.display;
    return r.text ?? measure(v, r.decimals, r.unit);
  }

  /// A measurement as people read it: long distances grouped and whole
  /// ("87,412 km"), engine run time in minutes and seconds ("12 min 34 s"),
  /// anything else to its own decimals ("14.2 V").
  static String measure(double v, int decimals, String unit) {
    if (unit == 'km' && v.abs() >= 1000) {
      return '${_grouped.format(v.round())} km';
    }
    if (unit == 'min' && v >= 1000) {
      return '${_grouped.format(v.round())} min';
    }
    if (unit == 's' && v >= 60) return longDuration(v.round());
    return ReadingSnapshot.formatNumber(v, decimals, unit);
  }

  // ---------------------------------------------------------- calculated

  List<ReportFact> get calculatedFacts => [
    for (final c in report.calculated)
      ReportFact(
        MetricCatalog.forKey(c.key)?.title ?? c.key,
        ReadingSnapshot.formatNumber(c.value, c.decimals, c.unit),
        detail: c.source.isEmpty ? null : c.source,
        badge: c.estimated ? 'Estimate' : 'Calculated',
      ),
  ];

  // ---------------------------------------------------------------- trip

  /// Shortest trip worth summarising; anything less is mostly zeros.
  static const Duration minTrip = Duration(minutes: 1);

  /// Whether the report's trip has enough in it to show.
  bool get tripShown {
    final t = report.trip;
    return t != null && (t.duration >= minTrip || t.distanceKm >= 0.1);
  }

  List<ReportFact> get tripFacts {
    final t = report.trip;
    if (t == null || !tripShown) return const [];
    String metric(String key, double v) {
      final info = MetricCatalog.forKey(key);
      return ReadingSnapshot.formatNumber(
        v,
        info?.decimals ?? 0,
        info?.unit ?? '',
      );
    }

    return [
      ReportFact(
        'Distance',
        metric('trip_distance', t.distanceKm),
        detail: t.distancePartial
            ? 'Part of the trip had no speed readings, so the real distance '
                  'may be longer.'
            : null,
      ),
      ReportFact(
        'Time',
        duration(t.duration),
        detail: _capitalised(
          [
            if (t.movingTime > Duration.zero)
              'moving ${duration(t.movingTime)}',
            if (t.idleTime > Duration.zero) 'idling ${duration(t.idleTime)}',
          ].join(' · '),
        ),
      ),
      if (t.avgSpeedKmh != null)
        ReportFact(
          'Average speed while moving',
          metric('trip_avg_speed', t.avgSpeedKmh!),
        ),
      if (t.maxSpeedKmh != null)
        ReportFact('Top speed', metric('trip_max_speed', t.maxSpeedKmh!)),
      if (t.maxRpm != null)
        ReportFact('Highest engine speed', metric('trip_max_rpm', t.maxRpm!)),
      if (t.fuelUsedL != null)
        ReportFact(
          'Fuel used',
          metric('trip_fuel_used', t.fuelUsedL!),
          badge: _tripFuelEstimated ? 'Estimate' : null,
          detail: [
            _tripFuelSource,
            if (t.fuelPartial)
              'Covers only part of the trip – fuel use was not available the '
                  'whole time.',
          ].join(' '),
        ),
      if (t.avgEconomyL100 != null)
        ReportFact(
          'Average fuel economy',
          metric('trip_avg_economy', t.avgEconomyL100!),
          badge: _tripFuelEstimated ? 'Estimate' : null,
        ),
    ];
  }

  /// The fuel flow at report time, for reports whose trip doesn't record
  /// where its fuel figures came from.
  CalculatedSnapshot? get _fuelFlow {
    for (final c in report.calculated) {
      if (c.key == 'fuel_flow') return c;
    }
    return null;
  }

  /// Whether the trip's fuel figures rest on the airflow estimate: as the
  /// trip recorded it, else as the fuel flow at report time suggests. Null
  /// when neither says.
  bool? get _tripFuelEstimate =>
      report.trip?.fuelEstimated ?? _fuelFlow?.estimated;

  bool get _tripFuelEstimated => _tripFuelEstimate ?? false;

  String get _tripFuelSource => switch (_tripFuelEstimate) {
    true => 'Estimated from airflow – petrol engines only.',
    false => 'Added up from the engine’s fuel-rate reading.',
    null =>
      'Added up from the engine’s fuel-rate reading, or estimated from '
          'airflow on petrol engines.',
  };

  static String? _capitalised(String s) =>
      s.isEmpty ? null : '${s[0].toUpperCase()}${s.substring(1)}';

  /// "Started 2:01 PM".
  String? get tripStarted {
    final t = report.trip;
    return t == null ? null : 'Started ${dateTime.format(t.startedAt)}';
  }

  // -------------------------------------------------------- since cleared

  /// The used-car facts: the car's own counters since its codes were last
  /// cleared and, [withReadiness], how many self-tests have finished. Facts
  /// only – no verdict.
  List<ReportFact> sinceClearedFacts({bool withReadiness = true}) {
    final h = report.sinceCleared;
    final r = withReadiness ? report.readiness : null;
    return [
      if (h?.distanceKm case final km?)
        ReportFact('Distance driven', _capped(km, _maxDistanceKm, 'km')),
      if (h?.warmUps case final n?)
        ReportFact(
          'Engine warm-ups',
          n >= _maxWarmUps ? '$_maxWarmUps or more' : '$n',
        ),
      if (h?.minutes case final m?)
        ReportFact('Engine running time', minutes(m, cap: _maxMinutes)),
      if (h?.milDistanceKm case final km?)
        ReportFact(
          'Distance with the check-engine light on',
          _capped(km, _maxDistanceKm, 'km'),
        ),
      if (h?.milMinutes case final m?)
        ReportFact(
          'Running time with the check-engine light on',
          minutes(m, cap: _maxMinutes),
        ),
      if (r != null && r.fitted.isNotEmpty)
        ReportFact('Self-tests ready', '${r.readyCount} of ${r.fitted.length}'),
    ];
  }

  static String _capped(double v, double cap, String unit) {
    final n = _grouped.format(v.round());
    return v >= cap ? '$n $unit or more' : '$n $unit';
  }

  // ------------------------------------------------------------ readiness

  /// Every self-test the car has, with why a test that has not finished may
  /// still be running.
  List<ReportFact> get readinessFacts => [
    for (final m in report.readiness?.fitted ?? const <MonitorState>[])
      ReportFact(
        MonitorCatalog.forKey(m.monitor.key)?.name ?? m.monitor.label,
        m.complete ? 'Ready' : 'Not ready',
        tone: m.complete ? FactTone.good : FactTone.caution,
        detail: m.complete
            ? null
            : MonitorCatalog.forKey(m.monitor.key)?.whyNotReady,
      ),
  ];

  // ---------------------------------------------------------- freeze frame

  /// "Saved by ECU 7E8 when P0301 was stored…".
  String? get freezeFrameIntro {
    final f = report.freezeFrame;
    if (f == null) return null;
    return 'Saved by ${f.ecu ?? 'the engine computer'} when '
        '${f.triggerCode ?? 'a fault code'} was stored. These are the car’s '
        'own readings from that moment, not live values.';
  }

  List<ReportFact> get freezeFrameFacts {
    final f = report.freezeFrame;
    if (f == null) return const [];
    const order = Elm327Session.freezeFramePids;
    int rank(int pid) {
      final i = order.indexOf(pid);
      return i < 0 ? order.length + pid : i;
    }

    final pids = f.values.keys.toList()
      ..sort((a, b) => rank(a).compareTo(rank(b)));
    return [
      for (final pid in pids)
        if (Pids.all[pid] case final def?)
          ReportFact(
            MetricCatalog.forKey(def.key)?.title ?? def.name,
            def.isText
                ? def.formatValue(f.values[pid]!)
                : measure(f.values[pid]!, def.decimals, def.unit),
          ),
    ];
  }

  // ---------------------------------------------------- what is missing

  /// Why there is no readiness list, or null when there is one (or the
  /// report predates it).
  String? get readinessMissing {
    if (!report.recordsDetails || report.readiness != null) return null;
    // A monitor status without the readiness bytes: the car was asked.
    return report.milOn != null
        ? 'Not reported by the vehicle.'
        : 'Not read for this report.';
  }

  String? get sinceClearedMissing {
    if (!report.recordsDetails || report.sinceCleared != null) return null;
    return report.faultScan == FaultScanState.notScanned
        ? 'Not read for this report – these are read with the fault codes.'
        : 'Not reported by the vehicle.';
  }

  String? get freezeFrameMissing {
    if (!report.recordsDetails || report.freezeFrame != null) return null;
    if (!report.faultScan.storedKnown) {
      return 'Not read for this report – it is read with the fault codes.';
    }
    // The light as the scan saw it: the frame is read with the codes.
    final lightAtScan = report.scanMilOn ?? report.milOn;
    if (report.storedCodes.isEmpty && lightAtScan != true) {
      return 'None stored. The car saves one only when it stores a fault '
          'code.';
    }
    return 'The vehicle did not provide one.';
  }

  String? get tripMissing {
    if (!report.recordsDetails || tripShown) return null;
    return report.trip == null
        ? 'No trip was recorded. The app works one out from live readings '
              'while it is connected.'
        : 'Under a minute since the scanner connected – too short to '
              'summarise.';
  }

  // ---------------------------------------------------------- formatting

  /// "45 s", "18 min", "1 h 5 min".
  static String duration(Duration d) {
    if (d < const Duration(minutes: 1)) return '${d.inSeconds} s';
    final h = d.inHours;
    final m = d.inMinutes % 60;
    if (h == 0) return '$m min';
    return m == 0 ? '$h h' : '$h h $m min';
  }

  /// Seconds as "12 min 34 s" or "1 h 5 min".
  static String longDuration(int seconds) {
    final d = Duration(seconds: seconds);
    if (d < const Duration(minutes: 1)) return '$seconds s';
    if (d < const Duration(hours: 1)) {
      final s = seconds % 60;
      return s == 0 ? '${d.inMinutes} min' : '${d.inMinutes} min $s s';
    }
    return duration(d);
  }

  /// Engine-running minutes as the car counts them: "45 min", "5 h 12 min",
  /// "304 h"; "… or more" once the counter has stopped at [cap].
  static String minutes(int m, {int? cap}) {
    final more = cap != null && m >= cap ? ' or more' : '';
    if (m < 60) return '$m min$more';
    final h = m ~/ 60;
    final rest = m % 60;
    if (h >= 100) return '${_grouped.format(h)} h$more';
    return rest == 0 ? '$h h$more' : '$h h $rest min$more';
  }
}

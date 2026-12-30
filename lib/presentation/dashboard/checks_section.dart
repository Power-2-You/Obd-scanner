import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../dtc/fault_scan_controller.dart';
import '../../history/report_builder.dart';
import '../../mechanic/current_monitor.dart';
import '../../obd/metric_catalog.dart' show MonitorCatalog;
import '../../obd/readiness.dart';
import '../../vehicle/health_score.dart';
import '../battery/battery_test_screen.dart';
import '../home/home_shell.dart';
import '../widgets/design_system.dart';
import 'reading_feed.dart';
import 'readings.dart';

/// What isn't a live reading, one line each under the readings: vehicle
/// health, fault codes, the emissions self-tests and the battery test. Each
/// opens the place that explains it.
class ChecksSection extends StatelessWidget {
  const ChecksSection({super.key});

  @override
  Widget build(BuildContext context) {
    // Scans change rarely; the selector below re-reads them when they do.
    final faults = context.watch<FaultScanController>();
    return FeedSelector<_Status>(
      select: (r) => _Status.of(r, faults),
      builder: (context, s) => _Rows(status: s),
    );
  }
}

@immutable
class _Status {
  const _Status({
    required this.health,
    required this.codes,
    required this.codesSpoken,
    required this.codesShown,
    required this.milOn,
    required this.testsRead,
    required this.ready,
    required this.total,
    required this.notReady,
  });

  factory _Status.of(Readings r, FaultScanController faults) {
    final live = r.live;
    // The car's own status report by the one rule the Codes tab, the guide
    // and reports use: live data's when it was read after the scan and is
    // still current, else the scan's. Null means "not read", which is
    // different from zero codes.
    final current = CurrentMonitor.of(faults, live);
    final monitor = current.status;
    // The scan's codes count only while they still describe the car: not
    // once live data has read the light or the code count differently.
    final scanned = faults.state.storedKnown && !current.changedSinceScan;
    final (codes, spoken, shown) = _codes(faults, scanned, monitor?.dtcCount);
    final tests = monitor?.supportedMonitors ?? const <MonitorState>[];
    return _Status(
      // The same inputs a report made now would use, so the two agree.
      health: ReportBuilder.healthInputs(faults: faults, live: live),
      codes: codes,
      codesSpoken: spoken,
      codesShown: shown,
      milOn: monitor?.milOn ?? false,
      testsRead: monitor != null,
      ready: monitor?.readyCount ?? 0,
      total: tests.length,
      notReady: [
        for (final t in tests)
          if (t.notReady)
            MonitorCatalog.forKey(t.monitor.key)?.name ?? t.monitor.label,
      ],
    );
  }

  /// How many fault codes there are, how VoiceOver says them, and how the
  /// row does.
  ///
  /// After a scan whose codes still describe the car ([scanned]): every
  /// code it read – stored, pending and permanent – as the Codes tab, its
  /// badge and the guide count them. Otherwise the stored codes the car
  /// itself reports ([reported]), or nothing when it hasn't said.
  static (int?, String, String) _codes(
    FaultScanController f,
    bool scanned,
    int? reported,
  ) {
    if (!scanned) {
      return reported == null
          ? (null, 'not read yet', 'Not read yet')
          : (
              reported,
              '$reported stored, as reported by your car',
              reported == 0
                  ? 'Your car reports no stored codes. Scan to read '
                        'stored and pending codes.'
                  : 'Reported by your car. Scan to read '
                        '${reported == 1 ? 'it' : 'them'}.',
            );
    }
    final all = f.allCodes.length;
    final stored = f.storedCount ?? 0;
    final pending = f.pendingCount;
    // Permanent codes not also read as stored or pending.
    final permanent = all - stored - (pending ?? 0);
    final kinds = [
      if (stored > 0) '$stored stored',
      if (pending != null && pending > 0) '$pending pending',
      if (permanent > 0) '$permanent permanent',
    ];
    final head = switch (kinds.length) {
      0 => '$all',
      1 => kinds.single,
      _ => '$all: ${kinds.join(', ')}',
    };
    final words = kinds.isEmpty ? 'None found' : kinds.join(', ');
    return pending == null
        ? (all, '$head, pending not read', '$words, pending not read')
        : (all, head, words);
  }

  final HealthInputs health;
  final int? codes;

  /// The count in words, e.g. "4: 3 stored, 1 pending".
  final String codesSpoken;

  /// What the row says under its title.
  final String codesShown;
  final bool milOn;

  /// The vehicle has answered the readiness request.
  final bool testsRead;
  final int ready;

  /// Self-tests this vehicle runs.
  final int total;
  final List<String> notReady;

  @override
  bool operator ==(Object other) =>
      other is _Status &&
      other.health.milOn == health.milOn &&
      other.health.storedCodes == health.storedCodes &&
      other.health.pendingCodes == health.pendingCodes &&
      other.health.reportedCodes == health.reportedCodes &&
      other.health.coolantC == health.coolantC &&
      other.health.rpm == health.rpm &&
      other.health.batteryV == health.batteryV &&
      other.codes == codes &&
      other.codesSpoken == codesSpoken &&
      other.codesShown == codesShown &&
      other.milOn == milOn &&
      other.testsRead == testsRead &&
      other.ready == ready &&
      other.total == total &&
      listEquals(other.notReady, notReady);

  @override
  int get hashCode => Object.hash(
    health.milOn,
    health.storedCodes,
    health.pendingCodes,
    health.reportedCodes,
    health.coolantC,
    health.batteryV,
    health.rpm,
    codes,
    codesSpoken,
    milOn,
    testsRead,
    ready,
    total,
    Object.hashAll(notReady),
  );
}

class _Rows extends StatelessWidget {
  const _Rows({required this.status});
  final _Status status;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final tabs = HomeTabs.of(context);
    void codes() => tabs?.select(HomeTabs.codes);
    final toCodes = tabs == null ? null : codes;

    final tests = !s.testsRead
        ? 'Not read yet. They’re read with the live data, or with a scan.'
        : s.total == 0
        ? 'Your vehicle didn’t say which self-tests it runs.'
        : s.notReady.isEmpty
        ? 'Every self-test your car runs has finished.'
        : 'Not finished yet: ${s.notReady.join(', ')}. That means a test '
              'hasn’t run to the end, not that it failed.';
    final counted = s.testsRead && s.total > 0;

    final rows = [
      HealthRow(health: HealthScore.compute(s.health)),
      CheckRow(
        title: 'Fault codes',
        detail: s.milOn
            ? 'Check-engine light is on. ${s.codesShown}'
            : s.codesShown,
        value: s.codes?.toString(),
        // Status only: the light on, or codes to look at.
        status: s.milOn
            ? AppColors.danger
            : (s.codes ?? 0) > 0
            ? AppColors.caution
            : null,
        semanticLabel:
            'Fault codes, ${s.codesSpoken}'
            '${s.milOn ? ', check-engine light on' : ''}',
        hint: 'Opens the Codes tab',
        onTap: toCodes,
      ),
      CheckRow(
        title: 'Emissions self-tests',
        detail: tests,
        value: counted ? '${s.ready} of ${s.total}' : null,
        semanticLabel:
            'Emissions self-tests. '
            '${counted ? '${s.ready} of ${s.total} ready. ' : ''}$tests',
        hint: 'Opens the Codes tab',
        onTap: toCodes,
      ),
      CheckRow(
        title: 'Battery test',
        detail: 'Test the battery, starting and charging while you’re parked.',
        onTap: () => BatteryTestScreen.open(context),
      ),
    ];
    return MghCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, indent: Space.l),
            row,
          ],
        ],
      ),
    );
  }
}

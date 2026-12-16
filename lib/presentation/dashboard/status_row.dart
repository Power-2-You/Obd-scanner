import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../mechanic/current_monitor.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../history/report_builder.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/pids.dart';
import '../../vehicle/health_score.dart';
import '../home/home_shell.dart';
import '../widgets/design_system.dart';
import 'metric_detail_screen.dart';
import 'reading_feed.dart';
import 'readings.dart';

/// Vehicle health and three facts at a glance: fault codes, battery
/// voltage and how many emissions self-tests are ready.
class StatusRow extends StatelessWidget {
  const StatusRow({super.key});

  @override
  Widget build(BuildContext context) {
    // Scans change rarely; the selector below re-reads them when they do.
    final faults = context.watch<FaultScanController>();
    return FeedSelector<_Status>(
      select: (r) => _Status.of(r, faults),
      builder: (context, s) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HealthCard(health: HealthScore.compute(s.health)),
          const SizedBox(height: Space.m),
          _Chips(status: s),
        ],
      ),
    );
  }
}

@immutable
class _Status {
  const _Status({
    required this.health,
    required this.codes,
    required this.codesSpoken,
    required this.milOn,
    required this.battery,
    required this.ready,
    required this.monitors,
  });

  factory _Status.of(Readings r, FaultScanController faults) {
    final live = r.live;
    // The car's own status report by the one rule the Faults tab, the guide
    // and reports use: live data's when it was read after the scan and is
    // still current, else the scan's. Null means "not read", which is
    // different from zero codes.
    final current = CurrentMonitor.of(faults, live);
    final monitor = current.status;
    // The scan's codes count only while they still describe the car: not
    // once live data has read the light or the code count differently.
    final scanned = faults.state.storedKnown && !current.changedSinceScan;
    final (codes, spoken) = _codes(faults, scanned, monitor?.dtcCount);
    // The car's own voltage when it has one, else the scanner's measurement
    // at the port; the chip opens whichever it shows.
    final module = r.view('module_voltage');
    final port = r.view(LiveDataController.adapterVoltageKey);
    final useModule =
        module.value != null ||
        (port.value == null && r.reportsPid(Pids.moduleVoltage));
    final battery = useModule ? module : port;
    return _Status(
      // The same inputs a report made now would use, so the two agree.
      health: ReportBuilder.healthInputs(faults: faults, live: live),
      codes: codes,
      codesSpoken: spoken,
      milOn: monitor?.milOn ?? false,
      battery: battery,
      ready: monitor != null && monitor.hasReadiness
          ? monitor.readyCount
          : null,
      monitors: monitor != null && monitor.hasReadiness
          ? monitor.supportedMonitors.length
          : null,
    );
  }

  /// How many fault codes the chip shows, and how VoiceOver says them.
  ///
  /// After a scan whose codes still describe the car ([scanned]): every
  /// code it read – stored, pending and permanent – as the Faults tab, its
  /// badge and the guide count them. Otherwise the stored codes the car
  /// itself reports ([reported]), or nothing when it hasn't said.
  static (int?, String) _codes(
    FaultScanController f,
    bool scanned,
    int? reported,
  ) {
    if (!scanned) {
      return reported == null
          ? (null, 'not read yet')
          : (reported, '$reported stored, as reported by your car');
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
    return (all, pending == null ? '$head, pending not read' : head);
  }

  final HealthInputs health;
  final int? codes;

  /// The chip's count in words, e.g. "4: 3 stored, 1 pending".
  final String codesSpoken;
  final bool milOn;

  /// The voltage the battery chip shows, and opens.
  final ReadingView battery;
  final int? ready;
  final int? monitors;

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
      other.milOn == milOn &&
      other.battery == battery &&
      other.ready == ready &&
      other.monitors == monitors;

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
    battery,
    ready,
    monitors,
  );
}

class _Chips extends StatelessWidget {
  const _Chips({required this.status});
  final _Status status;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final tabs = HomeTabs.of(context);
    final battery = s.battery;
    final volts = battery.value == null
        ? null
        : formatReading(battery.value!, battery.decimals);
    // Spoken in words: a dash is not a value, and a status colour is said
    // out loud too.
    final chips = [
      StatChip(
        icon: Icons.warning_amber_rounded,
        value: s.codes?.toString() ?? '—',
        label: 'Fault codes',
        // Status only: the light on, or codes to look at.
        status: s.milOn
            ? BrandColors.danger
            : (s.codes ?? 0) > 0
            ? BrandColors.caution
            : null,
        semanticLabel:
            'Fault codes, ${s.codesSpoken}'
            '${s.milOn ? ', check-engine light on' : ''}',
        onTap: tabs == null ? null : () => tabs.select(HomeTabs.faults),
      ),
      StatChip(
        icon: Icons.battery_charging_full_rounded,
        value: volts ?? '—',
        unit: volts == null ? null : 'V',
        label: 'Battery',
        status: volts == null ? null : battery.status.color,
        semanticLabel: volts == null
            ? 'Battery, no reading'
            : 'Battery, $volts V'
                  '${battery.statusLabel == null ? '' : ', ${battery.statusLabel}'}',
        onTap: () => MetricDetailScreen.open(context, battery.key),
      ),
      StatChip(
        icon: Icons.fact_check_outlined,
        value: s.ready == null ? '—' : '${s.ready} of ${s.monitors}',
        label: 'Self-tests ready',
        semanticLabel: s.ready == null
            ? 'Self-tests ready, not known yet'
            : 'Self-tests ready, ${s.ready} of ${s.monitors}',
        onTap: tabs == null ? null : () => tabs.select(HomeTabs.faults),
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        // Side by side while each chip has room for its words; otherwise
        // one under another.
        final across = (box.maxWidth - 2 * Space.s) / 3 >= 108 * scale;
        if (!across) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, c) in chips.indexed) ...[
                if (i > 0) const SizedBox(height: Space.s),
                c,
              ],
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, c) in chips.indexed) ...[
                if (i > 0) const SizedBox(width: Space.s),
                Expanded(child: c),
              ],
            ],
          ),
        );
      },
    );
  }
}

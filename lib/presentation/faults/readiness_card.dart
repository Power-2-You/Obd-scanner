import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../mechanic/current_monitor.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/metric_catalog.dart' show MonitorCatalog, MonitorInfo;
import '../../obd/pids.dart';
import '../widgets/design_system.dart';
import 'fault_widgets.dart';

/// The car's status report now – check-engine light, stored-code count and
/// readiness – by the one rule the guide and reports use too: live data's
/// when it was read after the scan and is still current, else the scan's.
///
/// Watches only what that depends on, so a widget calling this from its
/// build rebuilds when the monitor status is re-read (every tenth polling
/// cycle), not on every live reading. Works without a [LiveDataController]
/// in the tree (the scan's status is used).
CurrentMonitor watchMonitor(BuildContext context) {
  final scan = context.select<FaultScanController, (MonitorStatus?, DateTime?)>(
    (f) => (f.monitor, f.scannedAt),
  );
  final live = context.select<LiveDataController?, (MonitorStatus?, DateTime?)>(
    (l) => (l?.freshMonitorStatus, l?.slowValuesAt),
  );
  return CurrentMonitor.pick(
    scanned: scan.$1,
    scannedAt: scan.$2,
    fresh: live.$1,
    freshAt: live.$2,
  );
}

/// Emissions readiness: how many of the car's self-tests have finished, each
/// fitted test with its status (tap for what it checks and needs), and the
/// tests this car doesn't have tucked away. Unknown readiness is said
/// plainly, never shown as ready.
class ReadinessCard extends StatefulWidget {
  const ReadinessCard({super.key, required this.monitor});

  /// The readiness to show; see [watchMonitor].
  final CurrentMonitor monitor;

  /// Shown on the card whenever a test hasn't finished.
  static const String notReadyMeaning =
      '“Not ready” means a test hasn’t finished yet – not that it failed. '
      'Tap one to see what it needs.';

  @override
  State<ReadinessCard> createState() => _ReadinessCardState();
}

class _ReadinessCardState extends State<ReadinessCard> {
  bool _showUnfitted = false;

  @override
  Widget build(BuildContext context) {
    final status = widget.monitor.status;
    final fitted = status?.supportedMonitors ?? const <MonitorState>[];
    if (status == null || !status.hasReadiness || fitted.isEmpty) {
      return const _NotReported();
    }
    final text = Theme.of(context).textTheme;
    final open = status.notReadyCount;
    final ready = status.readyCount;
    final unfitted = status.monitors.where((m) => !m.available).toList();
    final unfittedNames = [
      for (final m in unfitted) _info(m)?.name ?? m.monitor.label,
    ].join(', ');
    // Unfinished tests first, each group in the car's own report order.
    final rows = [
      ...fitted.where((m) => m.notReady),
      ...fitted.where((m) => m.complete),
    ];
    final readAt = widget.monitor.readAt;
    const rule = Divider(height: 1, color: Color(0x14FFFFFF));

    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, 20, Space.l, Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LeadingLayout(
            leading: ScoreRing(
              value: ready.toDouble(),
              max: fitted.length.toDouble(),
              segments: fitted.length,
              size: 64,
              semanticLabel:
                  '$ready of ${fitted.length} emissions self-tests ready',
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  open == 0
                      ? (fitted.length == 1
                            ? 'Its one self-test is ready'
                            : 'All ${fitted.length} self-tests ready')
                      : '$open not ready yet',
                  style: text.titleLarge,
                ),
                const SizedBox(height: 2),
                Text(status.ignition.label, style: text.bodySmall),
                if (widget.monitor.live && readAt != null)
                  Text(
                    'Updated ${DateFormat('h:mm\u00a0a').format(readAt)} '
                    'while connected',
                    style: text.bodySmall,
                  ),
              ],
            ),
          ),
          if (open > 0) ...[
            const SizedBox(height: Space.l),
            Text(ReadinessCard.notReadyMeaning, style: text.bodySmall),
          ],
          const SizedBox(height: Space.l),
          rule,
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) rule,
            _MonitorRow(state: rows[i]),
          ],
          if (unfitted.isNotEmpty) ...[
            rule,
            Semantics(
              expanded: _showUnfitted,
              child: InfoRow(
                label: 'Not fitted to this car (${unfitted.length})',
                onTap: () => setState(() => _showUnfitted = !_showUnfitted),
                trailing: AnimatedRotation(
                  turns: _showUnfitted ? 0.5 : 0,
                  duration: Motion.of(context, Motion.base),
                  curve: Motion.glide,
                  child: const Icon(
                    Icons.expand_more_rounded,
                    color: BrandColors.faint,
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: Motion.of(context, Motion.base),
              curve: Motion.enter,
              alignment: Alignment.topCenter,
              child: _showUnfitted
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: Space.l),
                      child: Text(
                        '$unfittedNames. Your car doesn’t have these tests, '
                        'so they don’t count towards readiness.',
                        style: text.bodySmall,
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
          rule,
          InfoRow(
            icon: Icons.info_outline_rounded,
            label: 'What readiness means',
            onTap: () => _AboutSheet.show(context),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: BrandColors.faint,
            ),
          ),
        ],
      ),
    );
  }
}

MonitorInfo? _info(MonitorState m) => MonitorCatalog.forKey(m.monitor.key);

/// One fitted self-test: its name and Ready or Not ready. Tapping explains
/// what it checks and what it needs to finish.
class _MonitorRow extends StatelessWidget {
  const _MonitorRow({required this.state});
  final MonitorState state;

  @override
  Widget build(BuildContext context) {
    final info = _info(state);
    return FactRow(
      label: info?.name ?? state.monitor.label,
      value: state.complete ? 'Ready' : 'Not ready',
      valueColor: state.complete ? BrandColors.success : BrandColors.caution,
      onTap: info == null
          ? null
          : () => _MonitorSheet.show(context, state, info),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        size: 20,
        color: BrandColors.faint,
      ),
    );
  }
}

class _MonitorSheet extends StatelessWidget {
  const _MonitorSheet({required this.state, required this.info});
  final MonitorState state;
  final MonitorInfo info;

  static Future<void> show(
    BuildContext context,
    MonitorState state,
    MonitorInfo info,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _MonitorSheet(state: state, info: info),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final heading = text.titleSmall?.copyWith(color: BrandColors.muted);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          0,
          Space.screen,
          Space.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(info.name, style: text.headlineSmall),
            ),
            const SizedBox(height: Space.s),
            Wrap(
              spacing: Space.s,
              runSpacing: Space.s,
              children: [
                Pill(
                  state.complete ? 'Ready' : 'Not ready',
                  color: state.complete
                      ? BrandColors.success
                      : BrandColors.caution,
                ),
                if (info.appliesTo case final applies?) Pill(applies),
              ],
            ),
            const SizedBox(height: Space.xl),
            Text('What it checks', style: heading),
            const SizedBox(height: Space.xs),
            Text(info.whatItChecks, style: text.bodyMedium),
            const SizedBox(height: Space.l),
            Text(
              state.complete
                  ? 'What it needs to run'
                  : 'What it needs to finish',
              style: heading,
            ),
            const SizedBox(height: Space.xs),
            Text(info.whyNotReady, style: text.bodyMedium),
            if (state.notReady) ...[
              const SizedBox(height: Space.xl),
              const InfoNote(
                text:
                    '“Not ready” means the test hasn’t finished yet – not '
                    'that it failed. Drive as you normally would; there’s no '
                    'need to watch the app. Scan again once you’re parked.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What readiness monitors are, from the catalogue.
class _AboutSheet extends StatelessWidget {
  const _AboutSheet();

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _AboutSheet(),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          0,
          Space.screen,
          Space.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Emissions readiness', style: text.headlineSmall),
            ),
            const SizedBox(height: Space.m),
            Text(MonitorCatalog.aboutReadiness, style: text.bodyMedium),
          ],
        ),
      ),
    );
  }
}

/// Readiness the car didn't report: unknown, never ready.
class _NotReported extends StatelessWidget {
  const _NotReported();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      child: LeadingLayout(
        leading: const ScoreRing(
          value: null,
          size: 64,
          semanticLabel: 'Readiness not reported',
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Not reported', style: text.titleLarge),
            const SizedBox(height: 2),
            Text(
              'Your car didn’t report its emissions self-tests, so '
              'readiness is unknown – which isn’t the same as ready.',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

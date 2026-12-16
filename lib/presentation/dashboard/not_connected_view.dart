import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../history/diagnostic_report.dart';
import '../../history/report_builder.dart';
import '../../history/history_repository.dart';
import '../../vehicle/health_score.dart';
import '../../vehicle/vehicle_repository.dart';
import '../connect/connect_screen.dart';
import '../garage/up_next_card.dart';
import '../report/report_screen.dart';
import '../widgets/design_system.dart';

/// The dashboard before a scanner is connected: one calm invitation to
/// connect (or try the demo), the last saved scan, what is coming up for the
/// car, and a short preview of what live data will show.
class NotConnectedView extends StatelessWidget {
  const NotConnectedView({super.key, required this.connection});
  final ConnectionController connection;

  @override
  Widget build(BuildContext context) {
    final busy = connection.isBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Reveal(child: _Hero(connection: connection)),
        if (!busy) ...[
          const Reveal(index: 1, child: _LastScan()),
          const Reveal(
            index: 2,
            child: Padding(
              padding: EdgeInsets.only(top: Space.m),
              child: UpNextCard(),
            ),
          ),
          const Reveal(index: 3, child: _Preview()),
        ],
      ],
    );
  }
}

/// The mark, one headline, one sentence and one gold button. While a
/// connection is in progress the mark gives way to the animated IQ graphic.
class _Hero extends StatelessWidget {
  const _Hero({required this.connection});
  final ConnectionController connection;

  @override
  Widget build(BuildContext context) {
    final busy = connection.isBusy;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: Space.s),
      child: Column(
        children: [
          SizedBox(
            height: 140,
            child: AnimatedSwitcher(
              duration: Motion.of(context, Motion.base),
              child: busy
                  ? const IqHeroGraphic(
                      key: ValueKey('connecting'),
                      size: 140,
                      active: true,
                    )
                  : const Center(
                      key: ValueKey('idle'),
                      child: MghMark(size: 68),
                    ),
            ),
          ),
          const SizedBox(height: Space.l),
          Text(
            busy ? connection.statusLabel : 'Connect your IQ to see live data',
            textAlign: TextAlign.center,
            style: text.headlineSmall,
          ),
          const SizedBox(height: Space.s),
          Text(
            switch (connection.phase) {
              ConnectionPhase.noVehicle =>
                'The scanner is connected but the vehicle is not answering. '
                    'Turn the ignition on.',
              ConnectionPhase.disconnecting =>
                'Closing the connection to the scanner.',
              _ when busy => 'Keep your phone near the IQ while it connects.',
              _ =>
                'See engine speed, temperatures, battery voltage and fault '
                    'codes live, straight from your car.',
            },
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: BrandColors.muted),
          ),
          if (connection.phase == ConnectionPhase.failed &&
              connection.error != null) ...[
            const SizedBox(height: Space.l),
            InfoNote(
              live: true,
              icon: Icons.link_off_rounded,
              color: BrandColors.caution,
              text: connection.error!.userMessage,
            ),
          ],
          const SizedBox(height: Space.xl),
          FilledButton(
            onPressed: () => ConnectScreen.open(context),
            child: Text(busy ? 'View progress' : 'Connect My IQ'),
          ),
          if (!busy) ...[
            const SizedBox(height: Space.s),
            // Anyone without a scanner (or a reviewer) can still look around.
            TextButton(
              onPressed: () => ConnectScreen.open(context, openDemo: true),
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              child: const Text('Try the demo IQ'),
            ),
          ],
        ],
      ),
    );
  }
}

/// The newest saved report – for the car in the garage when there is one –
/// with its codes and the health score its readings gave. Opens the report.
class _LastScan extends StatelessWidget {
  const _LastScan();

  @override
  Widget build(BuildContext context) {
    final history = context.watch<HistoryRepository>();
    final vehicle = context.watch<VehicleRepository>().active;
    final mine = vehicle == null
        ? const <DiagnosticReport>[]
        : history.forVehicle(vehicle.id);
    final DiagnosticReport? r = mine.isNotEmpty
        ? mine.first
        : history.reports.isEmpty
        ? null
        : history.reports.first;
    if (r == null) return const SizedBox.shrink();

    final text = Theme.of(context).textTheme;
    final health = healthOf(r);
    final score = health.score;
    final when = DateFormat('d MMM, h:mm\u00a0a').format(r.createdAt);
    // "No codes" only when the scan read them and the car kept no permanent
    // one either; otherwise say so. Permanent codes not also stored or
    // pending count too, as the Faults tab counts them.
    final listed = {
      for (final c in [...r.storedCodes, ...r.pendingCodes]) c.code,
    };
    final permanent = r.permanentKnown
        ? r.permanentCodes.where((c) => !listed.contains(c.code)).length
        : 0;
    final codes = switch (r.knownCodeCount) {
      null => 'Codes not read',
      0 when permanent == 1 => '1 permanent code',
      0 when permanent > 1 => '$permanent permanent codes',
      0 => 'No codes',
      final n when n + permanent == 1 => '1 code',
      final n => '${n + permanent} codes',
    };
    final light = r.milOn == true ? ' · check-engine light on' : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Last scan', icon: Icons.history_rounded),
        Semantics(
          container: true,
          excludeSemantics: true,
          button: true,
          label: [
            'Last scan, ${r.vehicleName}, $when',
            '$codes$light',
            if (score != null) 'health $score out of 100 at the time',
            if (r.isSimulated) 'simulated',
          ].join(', '),
          hint: 'Opens the saved report',
          onTap: () => ReportScreen.openSaved(context, r),
          child: MghCard(
            onTap: () => ReportScreen.openSaved(context, r),
            child: Row(
              children: [
                if (score != null)
                  ScoreRing(
                    value: score.toDouble(),
                    size: 52,
                    color: healthColor(health.level),
                  )
                else
                  const Icon(
                    Icons.description_outlined,
                    size: 28,
                    color: BrandColors.muted,
                  ),
                const SizedBox(width: Space.l),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.vehicleName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text('$when · $codes$light', style: text.bodySmall),
                      if (r.isSimulated) ...[
                        const SizedBox(height: Space.xs),
                        const Pill('Simulated'),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: Space.s),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: BrandColors.faint,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The health score the report's own saved readings give – the same
  /// transparent checks as the live dashboard, nothing added.
  static HealthScore healthOf(DiagnosticReport r) =>
      HealthScore.compute(ReportBuilder.savedHealthInputs(r));
}

/// A short preview of what the dashboard shows once connected.
class _Preview extends StatelessWidget {
  const _Preview();

  static const _items = [
    (Icons.speed_rounded, 'Live gauges', 'Engine and road speed'),
    (Icons.thermostat_rounded, 'Temperatures', 'Coolant, oil and intake air'),
    (Icons.bolt_rounded, 'Battery & charging', 'At rest and while running'),
    (Icons.warning_amber_rounded, 'Fault codes', 'In plain English'),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(
          title: 'What you’ll see',
          icon: Icons.visibility_outlined,
        ),
        MghCard(
          padding: const EdgeInsets.fromLTRB(
            Space.l,
            Space.l,
            Space.l,
            Space.m,
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final columns = box.maxWidth / scale >= 280 ? 2 : 1;
              final width = (box.maxWidth - Space.l * (columns - 1)) / columns;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: Space.l,
                    runSpacing: Space.l,
                    children: [
                      for (final (icon, title, caption) in _items)
                        SizedBox(
                          width: width,
                          child: MergeSemantics(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(icon, size: 20, color: BrandColors.muted),
                                const SizedBox(width: Space.m),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        style: text.bodyMedium?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: BrandColors.white,
                                        ),
                                      ),
                                      Text(caption, style: text.bodySmall),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.l),
                  Text(
                    'What appears depends on what your car reports. Older '
                    'cars share fewer readings.',
                    style: text.bodySmall,
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

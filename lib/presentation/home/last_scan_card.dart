import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../history/diagnostic_report.dart';
import '../../history/history_repository.dart';
import '../../history/report_builder.dart';
import '../../vehicle/health_score.dart';
import '../../vehicle/vehicle_repository.dart';
import '../report/report_screen.dart';
import '../widgets/design_system.dart';

/// The newest saved report – for the car in the garage when there is one –
/// with its codes and the health score its readings gave. Opens the report.
class LastScanCard extends StatelessWidget {
  const LastScanCard({super.key});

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
                    color: AppColors.muted,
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
                    ],
                  ),
                ),
                const SizedBox(width: Space.s),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: AppColors.faint,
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

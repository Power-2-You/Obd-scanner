import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../dtc/dtc.dart';
import '../../history/diagnostic_report.dart';
import '../../history/report_content.dart';
import '../../vehicle/health_score.dart';
import '../widgets/design_system.dart';

/// The top of a report: the vehicle, what it is, and when the report was
/// made. Plain text on the page, like the head of a printed report.
class ReportHeader extends StatelessWidget {
  const ReportHeader({
    super.key,
    required this.report,
    required this.vehicleTitle,
  });

  final DiagnosticReport report;

  /// The vehicle's name; a picker when there are vehicles to choose from.
  final Widget vehicleTitle;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: AppColors.muted);
    final subtitle = ReportContent(report).vehicleSubtitle;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          vehicleTitle,
          if (subtitle.isNotEmpty) Text(subtitle, style: style),
          Text(
            ReportContent.longDateTime.format(report.createdAt),
            style: style,
          ),
        ],
      ),
    );
  }
}

/// The health score with every factor behind it.
class ReportHealthCard extends StatelessWidget {
  const ReportHealthCard({super.key, required this.report});

  /// Must have a health snapshot.
  final DiagnosticReport report;

  @override
  Widget build(BuildContext context) {
    final health = report.health!;
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HealthRow(health: health, basis: ReportContent(report).healthBasis!),
          if (health.factors.isNotEmpty) ...[
            const SizedBox(height: Space.l),
            const Divider(height: 1, color: AppColors.hairline),
            const SizedBox(height: Space.m),
            for (final f in health.factors)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: _FactorLine(factor: f),
              ),
          ],
        ],
      ),
    );
  }
}

class _HealthRow extends StatelessWidget {
  const _HealthRow({required this.health, required this.basis});
  final HealthSnapshot health;
  final String basis;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final score = health.score;
    final ring = ScoreRing(
      value: score?.toDouble(),
      size: 64,
      color: score == null ? AppColors.accent : healthColor(health.level),
      semanticLabel: score == null
          ? 'No health score'
          : 'Health score $score out of 100',
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(health.headline, style: text.titleLarge),
        const SizedBox(height: 2),
        Text(basis, style: text.bodySmall),
      ],
    );
    // At very large text the words get the full width under the ring.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 15;
    return MergeSemantics(
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ring,
                const SizedBox(height: Space.m),
                words,
              ],
            )
          : Row(
              children: [
                ring,
                const SizedBox(width: Space.l),
                Expanded(child: words),
              ],
            ),
    );
  }
}

/// One factor behind the score: a status dot, its name and what was found.
class _FactorLine extends StatelessWidget {
  const _FactorLine({required this.factor});
  final HealthFactor factor;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          // Centres the dot on the first line of text.
          padding: const EdgeInsets.only(top: 6),
          child: ExcludeSemantics(
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: factorColor(factor.status),
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
        const SizedBox(width: Space.m),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: factor.label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.body,
                  ),
                ),
                TextSpan(
                  text: '  ${factor.detail}',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
            style: text.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Facts at a glance under the summary: codes, the check-engine light,
/// self-tests and distance since the codes were cleared, in a
/// [StatChipGrid].
class ReportKeyFacts extends StatelessWidget {
  const ReportKeyFacts({super.key, required this.report});
  final DiagnosticReport report;

  @override
  Widget build(BuildContext context) {
    final readiness = report.readiness;
    final codes = report.knownCodeCount;
    final km = report.sinceCleared?.distanceKm;
    final chips = [
      StatChip(
        icon: Icons.warning_amber_rounded,
        value: codes == null ? '—' : '$codes',
        label: codes == null
            ? 'Codes not read'
            : codes == 1
            ? 'Code'
            : 'Codes',
        // Green only for a real all-clear, as on the Codes tab: not while
        // the light is on, the car's own report doesn't match the codes (or
        // changed after the scan), or it still keeps a permanent code.
        status: codes == null
            ? null
            : codes > 0
            ? AppColors.caution
            : report.faultScan == FaultScanState.complete &&
                  report.milOn != true &&
                  report.crossChecks.isEmpty &&
                  !(report.permanentKnown && report.permanentCodes.isNotEmpty)
            ? AppColors.success
            : null,
      ),
      StatChip(
        icon: Icons.error_outline_rounded,
        value: switch (report.milOn) {
          null => '—',
          true => 'On',
          false => 'Off',
        },
        label: report.milOn == null
            ? 'Check-engine light not reported'
            : 'Check-engine light',
        status: switch (report.milOn) {
          true => AppColors.caution,
          false => AppColors.success,
          null => null,
        },
      ),
      // Reports from the previous version never recorded these two, so they
      // are left out rather than called "not reported".
      if (report.recordsDetails) ...[
        if (readiness == null || readiness.fitted.isEmpty)
          const StatChip(
            icon: Icons.fact_check_outlined,
            value: '—',
            label: 'Self-tests not reported',
          )
        else
          // "7/7" reads better aloud as "7 of 7".
          Semantics(
            container: true,
            excludeSemantics: true,
            label:
                'Self-tests ready, ${readiness.readyCount} of '
                '${readiness.fitted.length}',
            child: StatChip(
              icon: Icons.fact_check_outlined,
              value: '${readiness.readyCount}/${readiness.fitted.length}',
              label: 'Self-tests ready',
              status: readiness.allReady ? AppColors.success : null,
            ),
          ),
        StatChip(
          icon: Icons.history_rounded,
          // The car stops counting at 65,535 km.
          value: km == null
              ? '—'
              : '${NumberFormat('#,##0').format(km.round())}'
                    '${km >= 65535 ? '+' : ''}',
          unit: km == null ? null : 'km',
          label: km == null
              ? 'Distance since clear not reported'
              : 'Since codes cleared',
        ),
      ],
    ];
    return StatChipGrid(chips: chips);
  }
}

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../vehicle/health_score.dart';
import 'check_row.dart';
import 'common.dart';
import 'score_ring.dart';

Color healthColor(HealthLevel l) => switch (l) {
  HealthLevel.good => AppColors.success,
  HealthLevel.fair => AppColors.caution,
  HealthLevel.attention => AppColors.danger,
  HealthLevel.unknown => AppColors.faint,
};

/// Colour for one health factor's status dot.
Color factorColor(FactorStatus s) => switch (s) {
  FactorStatus.ok => AppColors.success,
  FactorStatus.warn => AppColors.caution,
  FactorStatus.bad => AppColors.danger,
  FactorStatus.info => AppColors.muted,
};

/// The vehicle-health summary in one line: the headline, what needs a look,
/// and the score. Tapping shows exactly which readings produced it.
class HealthRow extends StatelessWidget {
  const HealthRow({super.key, required this.health});
  final HealthScore health;

  static int _rank(FactorStatus s) => switch (s) {
    FactorStatus.bad => 0,
    FactorStatus.warn => 1,
    FactorStatus.info => 2,
    FactorStatus.ok => 3,
  };

  @override
  Widget build(BuildContext context) {
    final score = health.score;
    final concerns =
        health.factors
            .where(
              (f) =>
                  f.status == FactorStatus.bad || f.status == FactorStatus.warn,
            )
            .toList()
          ..sort((a, b) => _rank(a.status).compareTo(_rank(b.status)));
    final how = score == null
        ? 'It needs at least two live readings.'
        : 'Worked out from ${health.checks} live '
              '${health.checks == 1 ? 'check' : 'checks'}.';
    final spoken = [
      for (final f in concerns)
        '${f.label}: ${f.detail}${f.detail.endsWith('.') ? '' : '.'}',
    ];
    return CheckRow(
      title: 'Vehicle health',
      // What needs a look comes first; otherwise how the score was made.
      detail: [
        '${health.headline}.',
        if (spoken.isEmpty) how else ...spoken,
      ].join(' '),
      value: score?.toString(),
      unit: score == null ? null : '/ 100',
      status: score == null || concerns.isEmpty
          ? null
          : healthColor(health.level),
      semanticLabel: [
        'Vehicle health. ${health.headline}'
            '${score == null ? '' : ', score $score out of 100'}.',
        how,
        ...spoken,
      ].join(' '),
      hint: 'Shows how this is worked out',
      onTap: () => _showDetails(context),
    );
  }

  void _showDetails(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            0,
            Space.screen,
            Space.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ScoreRing(
                    value: health.score?.toDouble(),
                    size: 56,
                    color: health.score == null
                        ? AppColors.accent
                        : healthColor(health.level),
                  ),
                  const SizedBox(width: Space.l),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          health.headline,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          health.score == null
                              ? 'It needs at least two live readings to score your car.'
                              : 'Score ${health.score} out of 100, from ${health.checks} checks.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.l),
              for (final f in health.factors) _FactorRow(factor: f),
              const SizedBox(height: Space.m),
              const InfoNote(
                text:
                    'A simple guide built only from readings your vehicle '
                    'reports. It isn’t a diagnosis. Ask a workshop about '
                    'anything that worries you.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FactorRow extends StatelessWidget {
  const _FactorRow({required this.factor});
  final HealthFactor factor;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final icon = switch (factor.status) {
      FactorStatus.ok => Icons.check_circle_rounded,
      FactorStatus.warn => Icons.error_rounded,
      FactorStatus.bad => Icons.cancel_rounded,
      FactorStatus.info => Icons.info_rounded,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: factorColor(factor.status)),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  factor.label,
                  style: text.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                Text(
                  factor.detail,
                  style: text.bodyMedium?.copyWith(
                    color: AppColors.muted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

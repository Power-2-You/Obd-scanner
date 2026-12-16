import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../vehicle/health_score.dart';
import 'common.dart';
import 'score_ring.dart';

Color healthColor(HealthLevel l) => switch (l) {
  HealthLevel.good => BrandColors.success,
  HealthLevel.fair => BrandColors.caution,
  HealthLevel.attention => BrandColors.danger,
  HealthLevel.unknown => BrandColors.faint,
};

/// Colour for one health factor's status dot.
Color factorColor(FactorStatus s) => switch (s) {
  FactorStatus.ok => BrandColors.success,
  FactorStatus.warn => BrandColors.caution,
  FactorStatus.bad => BrandColors.danger,
  FactorStatus.info => BrandColors.muted,
};

/// Headline vehicle-health summary – the emphasis card on the dashboard. The
/// score ring, the headline, how it was worked out, and the factors behind
/// it (concerns first). Tapping shows exactly which readings produced the
/// score.
class HealthCard extends StatelessWidget {
  const HealthCard({super.key, required this.health});
  final HealthScore health;

  /// At most this many factors are previewed on the card.
  static const preview = 3;

  static int _rank(FactorStatus s) => switch (s) {
    FactorStatus.bad => 0,
    FactorStatus.warn => 1,
    FactorStatus.info => 2,
    FactorStatus.ok => 3,
  };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = healthColor(health.level);
    final score = health.score;
    final concerns = health.factors
        .where(
          (f) => f.status == FactorStatus.bad || f.status == FactorStatus.warn,
        )
        .toList();
    final how = score == null
        ? 'Connect and scan to build a picture of your car.'
        : 'Calculated from ${health.checks} live '
              '${health.checks == 1 ? 'check' : 'checks'}';
    final factors = [...health.factors]
      ..sort((a, b) => _rank(a.status).compareTo(_rank(b.status)));
    final shown = factors.take(preview).toList();
    // Above 150 % text the ring sits above the words, which then have the
    // card's whole width and every line they need.
    final large = MediaQuery.textScalerOf(context).scale(10) > 15;

    final ring = ScoreRing(
      value: score?.toDouble(),
      size: 72,
      color: score == null ? BrandColors.yellow : color,
    );
    const chevron = Icon(
      Icons.chevron_right_rounded,
      size: 22,
      color: BrandColors.faint,
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Vehicle health', style: text.labelMedium),
        const SizedBox(height: 2),
        Text(health.headline, style: text.titleLarge),
        const SizedBox(height: 2),
        Text(
          how,
          maxLines: large ? null : 2,
          overflow: large ? null : TextOverflow.ellipsis,
          style: text.bodySmall,
        ),
      ],
    );

    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      // The visible concerns ("Coolant · running hot") are part of the
      // message, so they are read out too.
      label: [
        'Vehicle health. ${health.headline}'
            '${score == null ? '' : ', score $score out of 100'}.',
        how.endsWith('.') ? how : '$how.',
        for (final f in concerns) '${f.label}: ${f.detail}.',
      ].join(' '),
      hint: 'Shows how this is worked out',
      onTap: () => _showDetails(context),
      child: MghCard(
        tone: CardTone.emphasis,
        onTap: () => _showDetails(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (large) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [ring, const Spacer(), chevron],
              ),
              const SizedBox(height: Space.m),
              words,
            ] else
              Row(
                children: [
                  ring,
                  const SizedBox(width: Space.l),
                  Expanded(child: words),
                  const SizedBox(width: Space.s),
                  chevron,
                ],
              ),
            if (shown.isNotEmpty) ...[
              const SizedBox(height: Space.l),
              const Divider(height: 1, color: Color(0x14FFFFFF)),
              const SizedBox(height: Space.m),
              for (final f in shown)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: _FactorLine(factor: f, wrap: large),
                ),
            ],
          ],
        ),
      ),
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
                        ? BrandColors.yellow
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
                              ? 'We need at least two real readings to score your car.'
                              : 'Score ${health.score}/100 from ${health.checks} checks.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: BrandColors.muted),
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
                    'reports. It is not a diagnosis – always get a workshop '
                    'opinion for anything that worries you.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One factor on the card: status dot, label, and its detail in muted text.
/// Two lines at most, unless [wrap] gives it every line it needs (large
/// text, where two lines would cut the status short).
class _FactorLine extends StatelessWidget {
  const _FactorLine({required this.factor, this.wrap = false});
  final HealthFactor factor;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          // Centres the dot on the first line of text.
          padding: const EdgeInsets.only(top: 6),
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: factorColor(factor.status),
              shape: BoxShape.circle,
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
                    color: BrandColors.lightGrey,
                  ),
                ),
                TextSpan(
                  text: '  ${factor.detail}',
                  style: const TextStyle(color: BrandColors.muted),
                ),
              ],
            ),
            maxLines: wrap ? null : 2,
            overflow: wrap ? null : TextOverflow.ellipsis,
            style: text.bodySmall,
          ),
        ),
      ],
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
                    color: BrandColors.white,
                  ),
                ),
                Text(
                  factor.detail,
                  style: text.bodyMedium?.copyWith(
                    color: BrandColors.muted,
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

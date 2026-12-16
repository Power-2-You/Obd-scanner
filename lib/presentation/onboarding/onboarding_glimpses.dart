import 'package:flutter/material.dart';

import '../../dtc/dtc_database.dart';
import '../../dtc/dtc_guidance.dart';
import '../widgets/design_system.dart';

// Small, still pictures of the app built from its real components, shown on
// the first-run pages instead of stock art.
//
// They are illustrations, not readings: each is marked "Example", never
// pulses as if live, and is read by VoiceOver as one sentence that starts
// with "Example".

/// An example of the live dashboard: the engine-speed dial beside three
/// readings, as the Dashboard tab draws them.
class DashboardGlimpse extends StatelessWidget {
  const DashboardGlimpse({super.key});

  static const spoken =
      'Example of the live dashboard: engine 2450 rpm, coolant 92 °C, '
      'battery 14.1 V, fuel 64 %.';

  static String? _thousands(double v) {
    final k = (v / 1000).round();
    return k.isEven ? '$k' : null;
  }

  @override
  Widget build(BuildContext context) {
    const chips = [
      StatChip(
        icon: Icons.thermostat_rounded,
        value: '92',
        unit: '°C',
        label: 'Coolant',
      ),
      StatChip(
        icon: Icons.battery_charging_full_rounded,
        value: '14.1',
        unit: 'V',
        label: 'Battery',
      ),
      StatChip(
        icon: Icons.local_gas_station_rounded,
        value: '64',
        unit: '%',
        label: 'Fuel',
      ),
    ];
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: spoken,
      child: MghCard(
        tone: CardTone.emphasis,
        padding: const EdgeInsets.all(Space.l),
        child: LayoutBuilder(
          builder: (context, box) {
            // Side by side like a cluster when there is room; stacked on a
            // narrow phone or with large text.
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final wide = box.maxWidth >= 290 && scale <= 1.35;
            final dial = ArcGauge(
              label: 'Engine',
              unit: 'rpm',
              min: 0,
              max: 8000,
              value: 2450,
              warnAbove: 6000,
              tickLabel: _thousands,
              size: wide ? (box.maxWidth * 0.5).clamp(132.0, 176.0) : 168,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _GlimpseHeader('Live dashboard'),
                const SizedBox(height: Space.m),
                if (wide)
                  Row(
                    children: [
                      dial,
                      const SizedBox(width: Space.m),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (i, chip) in chips.indexed) ...[
                              if (i > 0) const SizedBox(height: Space.s),
                              chip,
                            ],
                          ],
                        ),
                      ),
                    ],
                  )
                else ...[
                  Center(child: dial),
                  const SizedBox(height: Space.m),
                  const Wrap(
                    spacing: Space.s,
                    runSpacing: Space.s,
                    children: chips,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// An example fault code as the Faults tab explains it, taken from the app's
/// own code list and guidance (P0301, a cylinder 1 misfire).
class FaultCodeGlimpse extends StatelessWidget {
  const FaultCodeGlimpse({super.key});

  static const code = 'P0301';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final meaning = _sentenceCase(
      DtcDatabase.describe(code) ?? 'Cylinder 1 misfire detected',
    );
    final guidance = DtcGuidance.forCodeString(code);
    final checks = guidance.commonAreas.take(2).map(_lowerFirst).join(', ');
    final spoken =
        'Example fault code $code: $meaning. ${guidance.level.label}. '
        'Commonly checked: $checks.';
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: spoken,
      child: MghCard(
        padding: const EdgeInsets.all(Space.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _GlimpseHeader('Fault codes, explained'),
            const SizedBox(height: Space.m),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _CodeChip(code),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          meaning,
                          style: text.titleMedium?.copyWith(
                            color: BrandColors.white,
                            height: 1.25,
                          ),
                        ),
                      ),
                      const SizedBox(height: Space.s),
                      Pill(
                        guidance.level.label,
                        color: BrandColors.caution,
                        icon: Icons.error_outline_rounded,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.m),
            Text('Commonly checked: $checks', style: text.bodySmall),
          ],
        ),
      ),
    );
  }

  /// "Cylinder 1 Misfire Detected" → "Cylinder 1 misfire detected".
  static String _sentenceCase(String s) => s.isEmpty
      ? s
      : s[0] +
            s
                .substring(1)
                .split(' ')
                .map(
                  (w) => w.length > 1 && w != w.toUpperCase()
                      ? w.toLowerCase()
                      : w,
                )
                .join(' ');

  /// "Spark plugs" → "spark plugs", leaving acronyms ("EGR valve") alone.
  static String _lowerFirst(String s) =>
      s.length > 1 && s[1] == s[1].toLowerCase()
      ? s[0].toLowerCase() + s.substring(1)
      : s;
}

/// The title row every glimpse card shares: what it shows, and "Example".
class _GlimpseHeader extends StatelessWidget {
  const _GlimpseHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Wrap(
      // Side by side; with large text "Example" drops under the title.
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Space.s,
      runSpacing: Space.s,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(color: BrandColors.white),
        ),
        const Pill('Example'),
      ],
    ),
  );
}

/// A fault code in tabular figures on a raised chip, as the Faults list
/// shows it.
class _CodeChip extends StatelessWidget {
  const _CodeChip(this.code);
  final String code;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(Radii.chip);
    return CustomPaint(
      foregroundPainter: LitEdgePainter(borderRadius: r, fade: 18),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: Surfaces.raised, borderRadius: r),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Text(
            code,
            style: Theme.of(context).textTheme
                .numeral(15, color: BrandColors.white),
          ),
        ),
      ),
    );
  }
}

/// What a feature row shows on its left: a small tile holding a miniature of
/// the real thing.
enum GlimpseKind { readiness, battery, service, mechanic, guide }

/// A feature on the first-run pages: a miniature on the left, a title and
/// one line on the right. Read as "title. line".
class FeatureGlimpseRow extends StatelessWidget {
  const FeatureGlimpseRow({
    super.key,
    required this.kind,
    required this.title,
    required this.body,
  });

  final GlimpseKind kind;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: _GlimpseTile(kind: kind)),
          const SizedBox(width: Space.l),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: text.titleMedium?.copyWith(
                      color: BrandColors.white,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(body, style: text.bodySmall),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlimpseTile extends StatelessWidget {
  const _GlimpseTile({required this.kind});
  final GlimpseKind kind;

  static const side = 52.0;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(Radii.control);
    return SizedBox.square(
      dimension: side,
      child: CustomPaint(
        foregroundPainter: LitEdgePainter(borderRadius: r, fade: 22),
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: Surfaces.card, borderRadius: r),
          // The miniature is a picture: it keeps its size at any text size.
          child: MediaQuery.withNoTextScaling(
            child: Center(child: _miniature(context)),
          ),
        ),
      ),
    );
  }

  Widget _miniature(BuildContext context) {
    final text = Theme.of(context).textTheme;
    switch (kind) {
      case GlimpseKind.readiness:
        return const ScoreRing(
          value: 5,
          max: 6,
          segments: 6,
          size: 36,
          strokeWidth: 3.5,
          center: Icon(Icons.eco_outlined, size: 14, color: BrandColors.muted),
        );
      case GlimpseKind.battery:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '12.6', style: text.numeral(14)),
                    TextSpan(text: ' V', style: text.unit(9)),
                  ],
                ),
                maxLines: 1,
              ),
              const SizedBox(height: 3),
              const RangeBar(
                scale: ReadingScale(
                  min: 11,
                  max: 15,
                  typical: TypicalBand(12.4, 12.8),
                ),
                value: 12.6,
                unit: 'V',
                decimals: 1,
              ),
            ],
          ),
        );
      case GlimpseKind.service:
        return const ScoreRing(
          value: 68,
          size: 36,
          strokeWidth: 3.5,
          center: Icon(
            Icons.build_outlined,
            size: 14,
            color: BrandColors.muted,
          ),
        );
      case GlimpseKind.mechanic:
        return const Icon(
          Icons.auto_awesome_rounded,
          size: 22,
          color: BrandColors.lightGrey,
        );
      case GlimpseKind.guide:
        return const Icon(
          Icons.menu_book_rounded,
          size: 22,
          color: BrandColors.lightGrey,
        );
    }
  }
}

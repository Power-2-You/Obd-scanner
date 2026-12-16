import 'package:flutter/material.dart';

import '../widgets/design_system.dart';

// Small building blocks shared by the Faults screens.

/// True above 150 % text, where side-by-side layouts stack instead (the same
/// point at which `SectionHeader` moves its action under the title).
bool largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 15;

/// A rounded square holding a status icon on a soft tint of its colour.
/// Decorative: the words beside it carry the meaning.
class StatusIconWell extends StatelessWidget {
  const StatusIconWell({
    super.key,
    required this.icon,
    this.color,
    this.size = 48,
  });

  final IconData icon;

  /// A status colour, or null for a neutral raised well.
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(Radii.control);
    final c = color;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          foregroundPainter: LitEdgePainter(borderRadius: r, fade: 20),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: r,
              color: c?.withValues(alpha: 0.14),
              gradient: c == null ? Surfaces.raised : null,
            ),
            child: Icon(icon, size: size * 0.5, color: c ?? BrandColors.muted),
          ),
        ),
      ),
    );
  }
}

/// A leading visual (icon well, score ring) beside a block of text. Above
/// 150 % text it sits above the text instead, so the words keep the full
/// width rather than breaking mid-word.
class LeadingLayout extends StatelessWidget {
  const LeadingLayout({super.key, required this.leading, required this.child});

  final Widget leading;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (largeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leading,
          const SizedBox(height: Space.m),
          child,
        ],
      );
    }
    return Row(
      children: [
        leading,
        const SizedBox(width: Space.l),
        Expanded(child: child),
      ],
    );
  }
}

/// A tag whose words are the status itself ("Check-engine light on"). A
/// [Pill] now wraps onto a second line rather than cut those words short.
typedef StatusTag = Pill;

/// A fact row on the Faults screens. An [InfoRow] now stacks its value under
/// the label above 150 % text (and always with `stacked: true`), so this is
/// one.
typedef FactRow = InfoRow;

/// "Also a permanent code", with a small muted icon that stays level with
/// the first line at any text size. For a stored or pending code the car
/// also keeps as permanent, on its tile and its detail screen.
class AlsoPermanentLine extends StatelessWidget {
  const AlsoPermanentLine({super.key});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final line = MediaQuery.textScalerOf(context).scale(13) * 1.4;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: ((line - 16) / 2).clamp(0.0, 20.0)),
          child: const Icon(
            Icons.lock_clock_outlined,
            size: 16,
            color: BrandColors.muted,
          ),
        ),
        const SizedBox(width: Space.xs + 2),
        Expanded(
          child: Text(
            'Also a permanent code: it stays until the car’s self-tests '
            'confirm the fix.',
            style: style?.copyWith(color: BrandColors.lightGrey),
          ),
        ),
      ],
    );
  }
}

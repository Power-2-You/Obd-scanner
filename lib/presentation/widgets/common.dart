import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'pressable.dart';
import 'section_header.dart';

/// What a card's surface says about its place on the screen.
enum CardTone {
  /// The default card on the canvas.
  base,

  /// A quieter panel nested inside a card or a sheet.
  raised,

  /// The single most important card on a screen: a faint warm gold tint and
  /// a gold lit edge. At most one per screen.
  emphasis,
}

/// The app's card. Depth comes from light, not lines: a soft gradient that is
/// a little lighter at the top and a 1-px lit top edge – no outline, no drop
/// shadow. Tappable cards dip slightly while pressed (see [Pressable]).
///
/// Ink from `ListTile`s or `InkWell`s inside the card paints on the card.
class MghCard extends StatelessWidget {
  const MghCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
    this.highlight = false,
    this.color,
    this.tone = CardTone.base,
    this.radius = Radii.card,
    this.onLongPress,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Same as `tone: CardTone.emphasis`; kept for existing callers.
  final bool highlight;

  /// A flat fill instead of the tone's gradient. The lit edge stays.
  final Color? color;
  final CardTone tone;
  final double radius;
  final VoidCallback? onLongPress;

  CardTone get _tone => highlight ? CardTone.emphasis : tone;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final emphasis = _tone == CardTone.emphasis;
    final gradient = switch (_tone) {
      CardTone.base => Surfaces.card,
      CardTone.raised => Surfaces.raised,
      CardTone.emphasis => Surfaces.emphasis,
    };
    final card = CustomPaint(
      foregroundPainter: LitEdgePainter(
        borderRadius: r,
        color: emphasis ? BrandColors.litEdgeGold : BrandColors.litEdge,
        fade: emphasis ? 72 : 40,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          gradient: color == null ? gradient : null,
          borderRadius: r,
        ),
        // Transparent Material so ink from tiles inside paints on the card.
        child: Material(
          type: MaterialType.transparency,
          shape: RoundedRectangleBorder(borderRadius: r),
          clipBehavior: Clip.antiAlias,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    if (onTap == null && onLongPress == null) return card;
    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: r,
      pressedScale: 0.975,
      child: card,
    );
  }
}

/// Quiet section heading. Kept for existing screens; new code uses
/// [SectionHeader], which this draws.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing, this.padding});
  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) =>
      SectionHeader(title: title, trailing: trailing, padding: padding);
}

/// Small rounded label for a status or a tag.
///
/// Like every badge, its text stops growing at 160 %; where even that does
/// not fit, it wraps onto a second line instead of hiding the end of a state
/// behind an ellipsis. The icon grows with the text.
class Pill extends StatelessWidget {
  const Pill(
    this.label, {
    super.key,
    this.color = BrandColors.muted,
    this.icon,
    this.filled = false,
  });
  final String label;
  final Color color;
  final IconData? icon;
  final bool filled;

  /// The largest text size a pill follows.
  static const maxTextScale = 1.6;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? BrandColors.charcoal : color;
    final scaler = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: maxTextScale);
    final style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(fontWeight: FontWeight.w700, color: fg, letterSpacing: 0.2);
    const pad = 4.0;
    // Half the height of a one-line pill: one line is a capsule, two lines
    // a softly rounded tag.
    final line =
        scaler.scale(style?.fontSize ?? 11.5) * (style?.height ?? 1.25);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: pad),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(line / 2 + pad),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: scaler.scale(13), color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textScaler: scaler,
              // A wrapped pill hugs its words.
              textWidthBasis: TextWidthBasis.longestLine,
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

/// Unmissable, but slim: one line saying the numbers on screen come from the
/// built-in demo scanner. VoiceOver reads the full sentence.
class SimulatedBanner extends StatelessWidget {
  const SimulatedBanner({super.key, this.compact = false});
  final bool compact;

  /// What a screen reader announces, at any size.
  static const spokenText =
      'Simulated data from the built-in demo scanner, not a real vehicle.';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: spokenText,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: Space.m,
          vertical: compact ? 6 : 8,
        ),
        decoration: BoxDecoration(
          color: BrandColors.yellow.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(Radii.chip),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.science_outlined,
              size: 15,
              color: BrandColors.yellow,
            ),
            const SizedBox(width: Space.s),
            Expanded(
              child: Text(
                compact
                    ? 'Simulated data · demo scanner'
                    : 'Simulated data · not from a real vehicle',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: BrandColors.yellow,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InfoNote extends StatelessWidget {
  const InfoNote({
    super.key,
    required this.text,
    this.icon = Icons.info_outline,
    this.color = BrandColors.muted,
    this.live = false,
  });
  final String text;
  final IconData icon;
  final Color color;

  /// Announce the text to a screen reader when it appears or changes. Use it
  /// for errors and progress; leave it off for static helper text.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final note = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 16, color: color),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: color, height: 1.4),
          ),
        ),
      ],
    );
    return live
        ? Semantics(liveRegion: true, container: true, child: note)
        : note;
  }
}

/// Nothing to show yet, or something went wrong: a quiet icon well, one
/// title, one sentence and at most one action. Gold stays with the action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 76,
            child: CustomPaint(
              foregroundPainter: const LitEdgePainter(
                borderRadius: BorderRadius.all(Radius.circular(38)),
                color: BrandColors.litEdgeStrong,
                fade: 30,
              ),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: Surfaces.raised,
                ),
                child: Icon(icon, color: BrandColors.muted, size: 32),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: text.titleLarge,
            ),
          ),
          const SizedBox(height: Space.s),
          Text(
            message,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: BrandColors.muted),
          ),
          if (action != null) ...[const SizedBox(height: 22), action!],
        ],
      ),
    );
  }
}

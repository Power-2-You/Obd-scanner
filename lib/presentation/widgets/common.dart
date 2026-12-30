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

  /// The most important card on a screen. Drawn like [base]; it leads by
  /// its content and position.
  emphasis,
}

/// The app's card: white, a 1-px outline, no shadow. Tappable cards dim
/// slightly while pressed (see [Pressable]).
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

  /// A fill instead of the tone's own.
  final Color? color;
  final CardTone tone;
  final double radius;
  final VoidCallback? onLongPress;

  CardTone get _tone => highlight ? CardTone.emphasis : tone;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final fill = switch (_tone) {
      CardTone.raised => AppColors.surfaceRaised,
      _ => AppColors.surface,
    };
    final card = CustomPaint(
      foregroundPainter: HairlinePainter(borderRadius: r),
      child: DecoratedBox(
        decoration: BoxDecoration(color: color ?? fill, borderRadius: r),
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
      pressedScale: 1,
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
    this.color = AppColors.muted,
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
    final fg = filled ? AppColors.onAccent : color;
    final scaler = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: maxTextScale);
    final style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(fontWeight: FontWeight.w700, color: fg, letterSpacing: 0.2);
    const pad = 4.0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: pad),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(5),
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

class InfoNote extends StatelessWidget {
  const InfoNote({
    super.key,
    required this.text,
    this.icon = Icons.info_outline,
    this.color = AppColors.muted,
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
/// title, one sentence and at most one action.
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
              foregroundPainter: const HairlinePainter(
                borderRadius: BorderRadius.all(Radius.circular(38)),
                color: AppColors.hairline,
              ),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.surfaceRaised,
                ),
                child: Icon(icon, color: AppColors.muted, size: 32),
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
            style: text.bodyMedium?.copyWith(color: AppColors.muted),
          ),
          if (action != null) ...[const SizedBox(height: 22), action!],
        ],
      ),
    );
  }
}

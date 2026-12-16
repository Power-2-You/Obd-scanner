import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Heading over a group of content: an optional muted icon, the title, an
/// optional count, and at most one trailing action ("See all").
///
/// Sentence case, quiet (15 / 600 / muted) so the content under it leads.
/// The title is a heading for VoiceOver's rotor; the count is read with it.
/// Above 150 % text the action moves under the title – and so it does at any
/// size where, beside it, the title would need more than two lines or break
/// a word.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.count,
    this.actionLabel,
    this.onAction,
    this.trailing,
    this.padding,
  });

  final String title;
  final IconData? icon;

  /// A small count after the title, e.g. the number of codes in a list.
  final int? count;

  /// Label of the trailing text action. Shown only with [onAction].
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Any other widget on the right, before the action.
  final Widget? trailing;

  /// Defaults to [defaultPadding]: a section's worth of space above.
  final EdgeInsetsGeometry? padding;

  static const defaultPadding = EdgeInsets.fromLTRB(
    4,
    Space.section,
    4,
    Space.m,
  );

  /// Padding beside an action that shares the title's row: its 44-pt target
  /// is taller than the title, so the extra comes out of the space above.
  static const _besidePadding = EdgeInsets.fromLTRB(
    4,
    Space.section - 12,
    0,
    0,
  );

  bool get _hasAction => actionLabel != null && onAction != null;

  @override
  Widget build(BuildContext context) {
    // At very large text the action drops under the title rather than
    // squeezing it into broken words.
    if (!_hasAction) return _header(context, stacked: false);
    if (MediaQuery.textScalerOf(context).scale(10) > 15) {
      return _header(context, stacked: true);
    }
    // Below that, a long action beside a count on a narrow phone could
    // still squeeze the title: measure, and stack when it would.
    return LayoutBuilder(
      builder: (context, box) {
        final pad = (padding ?? _besidePadding).resolve(
          Directionality.of(context),
        );
        final fits =
            !box.maxWidth.isFinite ||
            _fitsBeside(context, box.maxWidth - pad.horizontal);
        return _header(context, stacked: !fits);
      },
    );
  }

  /// Whether, with the action beside it in [width], the title keeps every
  /// word whole and needs at most two lines.
  bool _fitsBeside(BuildContext context, double width) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    TextPainter paint(String s, TextStyle? style, {double? maxWidth}) =>
        TextPainter(
          text: TextSpan(text: s, style: style),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 2,
        )..layout(maxWidth: maxWidth ?? double.infinity);
    double measure(String s, TextStyle? style) {
      final painter = paint(s, style);
      final w = painter.width;
      painter.dispose();
      return w;
    }

    final actionStyle =
        theme.textButtonTheme.style?.textStyle?.resolve(const {}) ??
        text.labelLarge;
    final room =
        width -
        (icon == null ? 0 : 18 + Space.s) -
        (count == null
            ? 0
            : Space.s + 14 + measure('$count', text.labelSmall)) -
        math.max(44, measure(actionLabel!, actionStyle) + 2 * Space.s) -
        // Rounding and the theme's letter spacing.
        Space.xs;
    final titleStyle = text.titleSmall;
    final word = title
        .split(' ')
        .fold<double>(0, (w, part) => math.max(w, measure(part, titleStyle)));
    if (room < word) return false;
    final lines = paint(title, titleStyle, maxWidth: room);
    final fits = !lines.didExceedMaxLines;
    lines.dispose();
    return fits;
  }

  Widget _header(BuildContext context, {required bool stacked}) {
    final text = Theme.of(context).textTheme;
    final hasAction = _hasAction;
    final pad =
        padding ?? (hasAction && !stacked ? _besidePadding : defaultPadding);

    final heading = Semantics(
      header: true,
      label: count == null ? title : '$title, $count',
      excludeSemantics: true,
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: BrandColors.muted),
            const SizedBox(width: Space.s),
          ],
          Flexible(
            child: Text(
              title,
              // A wrapped title hugs its text, so the count stays beside it.
              textWidthBasis: TextWidthBasis.longestLine,
              style: text.titleSmall?.copyWith(color: BrandColors.muted),
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: Space.s),
            _Count(count!),
          ],
        ],
      ),
    );
    final action = hasAction
        ? TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: Space.s),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(actionLabel!),
          )
        : null;

    return Padding(
      padding: pad,
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: heading),
                    ?trailing,
                  ],
                ),
                Transform.translate(
                  // Lines the action's text up with the title.
                  offset: const Offset(-Space.s, 0),
                  child: action,
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: heading),
                ?trailing,
                ?action,
              ],
            ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.count);
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text(
        '$count',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: BrandColors.lightGrey,
          fontFeatures: AppTheme.tabular,
        ),
      ),
    );
  }
}

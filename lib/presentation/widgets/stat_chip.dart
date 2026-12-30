import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'pressable.dart';

/// A compact fact for a summary row: icon, value and a short label
/// ("14.1 V · Battery"). Raised surface, lit edge, at least 44 pt tall.
///
/// Pass the value already formatted, and "—" (never a guess) when it is not
/// known. A [status] colour tints the icon and value; status only.
///
/// Stretched to the height of a taller neighbour, the content stays centred.
/// [compact] trims the padding and the gap after the icon, for rows where
/// every point of width counts.
class StatChip extends StatelessWidget {
  const StatChip({
    super.key,
    required this.value,
    required this.label,
    this.icon,
    this.unit,
    this.status,
    this.onTap,
    this.semanticLabel,
    this.compact = false,
  });

  final String value;
  final String label;
  final IconData? icon;
  final String? unit;
  final Color? status;
  final VoidCallback? onTap;

  /// What VoiceOver reads instead of "label, value unit" – e.g. "Self-tests
  /// ready, 5 of 6" for a chip that shows "5/6".
  final String? semanticLabel;

  /// Less padding and a smaller gap after the icon.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = BorderRadius.circular(Radii.control);
    final chip = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: CustomPaint(
        foregroundPainter: HairlinePainter(borderRadius: r),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.surfaceRaised,
            borderRadius: r,
          ),
          child: Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(10, 8, 10, 8)
                : const EdgeInsets.fromLTRB(Space.m, 9, 14, 9),
            // Centred on the chip's height when a row stretches it to match
            // a taller neighbour; its own size otherwise.
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1,
              heightFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: status ?? AppColors.muted),
                    SizedBox(width: compact ? 6 : 10),
                  ],
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: value,
                                style: text.numeral(17, color: status),
                              ),
                              if (unit != null && unit!.isNotEmpty)
                                TextSpan(text: ' $unit', style: text.unit(12)),
                            ],
                          ),
                        ),
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelSmall?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final spoken =
        semanticLabel ??
        '$label, $value${unit == null || unit!.isEmpty ? '' : ' $unit'}';
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: onTap != null,
      label: spoken,
      onTap: onTap,
      child: onTap == null
          ? chip
          : Pressable(
              onTap: onTap,
              borderRadius: r,
              pressedScale: 0.95,
              child: chip,
            ),
    );
  }
}

/// Stat chips in an even grid: two to a row, each pair stretched to the
/// same height so their edges line up, or one to a row when two would not
/// fit their words (each needs about 150 points at the text size in use).
class StatChipGrid extends StatelessWidget {
  const StatChipGrid({super.key, required this.chips});

  final List<Widget> chips;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final twoUp =
            box.maxWidth >= MediaQuery.textScalerOf(context).scale(300);
        if (!twoUp) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < chips.length; i++) ...[
                if (i > 0) const SizedBox(height: Space.s),
                chips[i],
              ],
            ],
          );
        }
        return Column(
          children: [
            for (var i = 0; i < chips.length; i += 2) ...[
              if (i > 0) const SizedBox(height: Space.s),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: chips[i]),
                    const SizedBox(width: Space.s),
                    Expanded(
                      child: i + 1 < chips.length
                          ? chips[i + 1]
                          : const SizedBox(),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

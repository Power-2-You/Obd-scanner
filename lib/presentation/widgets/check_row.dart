import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'haptics.dart';

/// One line that sums something up and opens it: a title, what was found in
/// words under it, and an optional figure on the right. Put several in an
/// `MghCard(padding: EdgeInsets.zero)` with a `Divider(height: 1)` between.
///
/// [status] tints the figure only; [detail] always says the same in words.
/// Above 150 % text the figure moves under the title.
class CheckRow extends StatelessWidget {
  const CheckRow({
    super.key,
    required this.title,
    required this.detail,
    this.value,
    this.unit,
    this.status,
    this.semanticLabel,
    this.hint,
    this.onTap,
  });

  final String title;
  final String detail;

  /// Already formatted. Left out when it isn't known: [detail] says why.
  final String? value;
  final String? unit;
  final Color? status;

  /// What VoiceOver reads instead of "title, value. detail".
  final String? semanticLabel;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final large = MediaQuery.textScalerOf(context).scale(10) > 15;
    final figure = value == null
        ? null
        : Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: text.numeral(24, color: status),
                ),
                if (unit != null)
                  TextSpan(text: ' $unit', style: text.unit(14)),
              ],
            ),
          );
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, 14, Space.m, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleMedium),
                if (large && figure != null) figure,
                const SizedBox(height: 2),
                Text(detail, style: text.bodySmall),
              ],
            ),
          ),
          if (!large && figure != null) ...[
            const SizedBox(width: Space.m),
            figure,
          ],
          if (onTap != null) ...[
            const SizedBox(width: Space.xs),
            const Icon(
              Icons.chevron_right_rounded,
              size: 22,
              color: AppColors.faint,
            ),
          ],
        ],
      ),
    );
    void tap() {
      Haptics.tap();
      onTap!();
    }

    return Semantics(
      container: true,
      excludeSemantics: true,
      button: onTap != null,
      label:
          semanticLabel ??
          '$title${value == null ? '' : ', $value${unit == null ? '' : ' $unit'}'}'
              '. $detail',
      hint: hint,
      onTap: onTap == null ? null : tap,
      child: onTap == null ? row : InkWell(onTap: tap, child: row),
    );
  }
}

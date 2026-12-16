import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'haptics.dart';

/// One fact in a detail list: a muted label on the left, the value on the
/// right in tabular figures. Put several in an `MghCard(padding:
/// EdgeInsets.symmetric(horizontal: Space.l))` with `Divider(height: 1)`
/// between them.
///
/// Above 150 % text (the point where `SectionHeader` moves its action under
/// its title) the value moves under the label, and the detail under the
/// value, each with the whole width of the row – side by side, both would
/// break mid-word on a small phone. The decorative [icon] is left out then;
/// [trailing] stays on the right. [stacked] stacks at every text size;
/// [sideBySide] never does.
///
/// VoiceOver reads "label, value". [valueColor] is a status colour – say the
/// status in words too (e.g. "14.9 V · high"), never by colour alone.
class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.label,
    this.value,
    this.valueColor,
    this.icon,
    this.detail,
    this.trailing,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(vertical: 14),
    this.stacked = false,
    this.sideBySide = false,
  }) : assert(!(stacked && sideBySide), 'Choose one layout, or neither.');

  final String label;

  /// Already formatted, unit included ("92 °C"). Null shows nothing on the
  /// right – use "Not supported by vehicle" or similar when that is the fact.
  final String? value;
  final Color? valueColor;

  /// A small muted icon before the label.
  final IconData? icon;

  /// A second, smaller line under the label.
  final String? detail;

  /// After the value: a `Pill`, a chevron, a switch.
  final Widget? trailing;

  /// Makes the whole row tappable (with a highlight on the card).
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  /// Always put the value under the label, at any text size: for values
  /// that are a phrase rather than a number ("Closed loop (using oxygen
  /// sensor)").
  final bool stacked;

  /// Keep the value beside the label at every text size: only for a short
  /// label and a short value that fit side by side even at 200 % on a small
  /// phone ("Lowest 38 °C").
  final bool sideBySide;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final labelText = Text(
      label,
      style: text.bodyMedium?.copyWith(color: BrandColors.muted),
    );
    final detailText = detail == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(detail!, style: text.bodySmall),
          );
    final valueStyle = text.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
      color: valueColor ?? BrandColors.white,
      fontFeatures: AppTheme.tabular,
    );
    final oneUnderAnother =
        value != null &&
        !sideBySide &&
        (stacked || MediaQuery.textScalerOf(context).scale(10) > 15);

    final Widget row;
    if (oneUnderAnother) {
      row = Padding(
        padding: padding,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  labelText,
                  const SizedBox(height: 2),
                  Text(value!, style: valueStyle),
                  ?detailText,
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: Space.s),
              trailing!,
            ],
          ],
        ),
      );
    } else {
      row = Padding(
        padding: padding,
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: BrandColors.muted),
                const SizedBox(width: Space.m),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [labelText, ?detailText],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: Space.m),
                // Flush right; wraps once it would take more than ~60 % of
                // the row, so long labels keep room too.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: box.maxWidth.isFinite
                        ? box.maxWidth * 0.6
                        : double.infinity,
                  ),
                  child: Text(
                    value!,
                    textAlign: TextAlign.end,
                    style: valueStyle,
                  ),
                ),
              ],
              if (trailing != null) ...[
                const SizedBox(width: Space.s),
                trailing!,
              ],
            ],
          ),
        ),
      );
    }
    return MergeSemantics(
      child: onTap == null
          ? row
          : Semantics(
              button: true,
              child: InkWell(
                onTap: () {
                  Haptics.tap();
                  onTap!();
                },
                child: row,
              ),
            ),
    );
  }
}

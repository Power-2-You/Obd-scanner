import 'package:flutter/material.dart';

import '../../dtc/dtc_guidance.dart';
import '../widgets/design_system.dart';
import 'guidance_style.dart';

// Small building blocks shared by the Faults screens.

/// True above 150 % text, where side-by-side layouts stack instead (the same
/// point at which `SectionHeader` moves its action under the title).
bool largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 15;

/// How urgent a code is, in words beside its status colour and icon.
class UrgencyLabel extends StatelessWidget {
  const UrgencyLabel(this.level, {super.key, this.size = 14});
  final GuidanceLevel level;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = guidanceColor(level);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          guidanceIcon(level),
          size: MediaQuery.textScalerOf(context).scale(size + 2),
          color: color,
        ),
        const SizedBox(width: Space.xs),
        Flexible(
          child: Text(
            level.label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontSize: size,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// One bulleted line.
class BulletLine extends StatelessWidget {
  const BulletLine(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Text('•', style: style?.copyWith(color: AppColors.muted)),
          ),
          const SizedBox(width: Space.m),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }
}

/// A leading visual (icon, score ring) beside a block of text. Above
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
            color: AppColors.muted,
          ),
        ),
        const SizedBox(width: Space.xs + 2),
        Expanded(
          child: Text(
            'Also a permanent code: it stays until the car’s self-tests '
            'confirm the fix.',
            style: style?.copyWith(color: AppColors.body),
          ),
        ),
      ],
    );
  }
}

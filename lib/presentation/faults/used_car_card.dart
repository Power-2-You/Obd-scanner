import 'package:flutter/material.dart';

import '../widgets/design_system.dart';
import 'fault_widgets.dart';
import 'used_car_check.dart';

/// The used-car verdict: a status icon and headline, the facts behind it,
/// the car's permanent codes, and what to ask the seller. Hedged, factual
/// wording throughout – see [UsedCarCheck].
class UsedCarCard extends StatelessWidget {
  const UsedCarCard({super.key, required this.check});
  final UsedCarCheck check;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (icon, color) = switch (check.verdict) {
      UsedCarVerdict.recentlyCleared => (
        Icons.restart_alt_rounded,
        BrandColors.caution,
      ),
      UsedCarVerdict.testsUnfinished => (
        Icons.hourglass_bottom_rounded,
        BrandColors.caution,
      ),
      UsedCarVerdict.noSign => (Icons.verified_outlined, BrandColors.success),
      UsedCarVerdict.cantTell => (Icons.help_outline_rounded, null),
    };
    final ask = check.askTheSeller;
    const rule = Divider(height: 1, color: Color(0x14FFFFFF));

    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LeadingLayout(
            leading: StatusIconWell(icon: icon, color: color, size: 44),
            child: Text(check.title, style: text.titleMedium),
          ),
          const SizedBox(height: Space.m),
          Text(
            check.summary,
            style: text.bodyMedium?.copyWith(color: BrandColors.lightGrey),
          ),
          const SizedBox(height: Space.s),
          rule,
          FactRow(
            icon: Icons.lock_clock_outlined,
            label: 'Permanent fault codes',
            value: check.permanentValue,
            valueColor: check.hasPermanent
                ? BrandColors.caution
                : check.permanent == null
                ? BrandColors.muted
                : null,
          ),
          if (check.permanentSummary case final meaning?)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: Text(
                meaning,
                style: text.bodyMedium?.copyWith(color: BrandColors.lightGrey),
              ),
            ),
          if (ask.isNotEmpty) ...[
            const SizedBox(height: Space.s),
            rule,
            const SizedBox(height: Space.l),
            Text(
              'Worth asking the seller',
              style: text.titleSmall?.copyWith(color: BrandColors.muted),
            ),
            const SizedBox(height: Space.s),
            for (final q in ask) _Question(q),
          ],
          const SizedBox(height: Space.m),
          Text(UsedCarCheck.limits, style: text.bodySmall),
        ],
      ),
    );
  }
}

class _Question extends StatelessWidget {
  const _Question(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    // Centres the dot on the first line at any text size.
    final top = MediaQuery.textScalerOf(context).scale(15) * 1.45 / 2 - 2.5;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: top, right: Space.m),
            child: const SizedBox.square(
              dimension: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: BrandColors.faint,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../history/report_content.dart';
import '../widgets/design_system.dart';

/// Status colour for a fact's tone; null keeps the default white value.
Color? toneColor(FactTone tone) => switch (tone) {
  FactTone.plain => null,
  FactTone.quiet => BrandColors.muted,
  FactTone.good => BrandColors.success,
  FactTone.caution => BrandColors.caution,
  FactTone.alert => BrandColors.danger,
};

/// A report section under a heading that opens and closes. Closed sections
/// are not built at all, so a long list costs nothing until it is opened.
class ReportSection extends StatefulWidget {
  const ReportSection({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.count,
    this.initiallyExpanded = true,
  });

  final String title;
  final IconData? icon;

  /// A small count beside the title, e.g. the number of codes.
  final int? count;
  final bool initiallyExpanded;
  final Widget child;

  @override
  State<ReportSection> createState() => _ReportSectionState();
}

class _ReportSectionState extends State<ReportSection> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final duration = Motion.of(context, Motion.base);
    // The 44-pt target is taller than the heading; the padding above is
    // trimmed by the difference so sections keep the usual rhythm.
    final header = MergeSemantics(
      child: Semantics(
        expanded: _open,
        child: Pressable(
          onTap: () => setState(() => _open = !_open),
          pressedScale: 0.99,
          borderRadius: BorderRadius.circular(Radii.control),
          semanticHint: _open ? 'Hides this section' : 'Shows this section',
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Expanded(
                  child: SectionHeader(
                    title: widget.title,
                    icon: widget.icon,
                    count: widget.count,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                ),
                AnimatedRotation(
                  turns: _open ? 0.5 : 0,
                  duration: duration,
                  curve: Motion.glide,
                  child: const Icon(
                    Icons.expand_more_rounded,
                    color: BrandColors.muted,
                  ),
                ),
                const SizedBox(width: Space.xs),
              ],
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: Space.section - 12,
            bottom: Space.xs,
          ),
          child: header,
        ),
        ClipRect(
          child: AnimatedSize(
            duration: duration,
            curve: Motion.enter,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: widget.child,
                  )
                : const SizedBox(width: double.infinity),
          ),
        ),
      ],
    );
  }
}

/// Whether text is so large that a label and its value no longer fit side
/// by side without breaking words.
bool largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 15;

/// One fact as a design-system [InfoRow]. Estimates carry "≈" before the
/// number; how a value was worked out goes on the second line. At very large
/// text the row puts the value under its label itself.
class FactRow extends StatelessWidget {
  const FactRow(this.fact, {super.key, this.showDetail = true});
  final ReportFact fact;
  final bool showDetail;

  @override
  Widget build(BuildContext context) => InfoRow(
    label: fact.label,
    value: fact.badge == 'Estimate' ? '≈ ${fact.value}' : fact.value,
    valueColor: toneColor(fact.tone),
    detail: showDetail ? fact.detail : null,
  );
}

/// Facts in one card with hairlines between them, with an optional intro
/// above the first row.
class FactCard extends StatelessWidget {
  const FactCard({super.key, required this.facts, this.intro, this.lead});

  final List<ReportFact> facts;

  /// A quiet sentence above the rows.
  final String? intro;

  /// A widget above the rows (and above [intro]), e.g. a summary ring.
  final Widget? lead;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      padding: const EdgeInsets.symmetric(horizontal: Space.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (lead != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.l, bottom: Space.s),
              child: lead,
            ),
          if (intro != null)
            Padding(
              padding: EdgeInsets.only(
                top: lead == null ? Space.l : Space.xs,
                bottom: Space.s,
              ),
              child: Text(intro!, style: text.bodySmall),
            ),
          ...divided([for (final f in facts) FactRow(f)]),
        ],
      ),
    );
  }
}

/// A card that only says something, e.g. why a part has nothing to show.
class NoteCard extends StatelessWidget {
  const NoteCard(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => MghCard(
    padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 18),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: BrandColors.muted),
    ),
  );
}

/// [items] with a hairline between each.
List<Widget> divided(List<Widget> items) => [
  for (var i = 0; i < items.length; i++) ...[
    if (i > 0) const Divider(height: 1),
    items[i],
  ],
];

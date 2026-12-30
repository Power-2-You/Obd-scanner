import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../obd/metric_catalog.dart' show MetricCatalog, MetricCategory;
import '../widgets/design_system.dart';
import 'metric_detail_screen.dart';
import 'reading_feed.dart';
import 'reading_row.dart';
import 'readings.dart';
import 'trip_card.dart';

/// Every reading the vehicle reports, one section per category, under a row
/// of filter chips that stays in view while the readings scroll beneath it.
/// Readings the vehicle does not report are listed quietly at the end of
/// each section rather than shown as empty rows.
///
/// A sliver: place it directly in a [CustomScrollView].
class ReadingSections extends StatelessWidget {
  const ReadingSections({
    super.key,
    required this.filter,
    required this.onFilter,
  });

  /// The one category shown, or null for all of them.
  final MetricCategory? filter;
  final ValueChanged<MetricCategory?> onFilter;

  @override
  Widget build(BuildContext context) {
    return FeedSelector<_Layout>(
      select: (r) => _Layout(r.sections),
      builder: (context, layout) {
        final sections = layout.sections;
        final shownCount = sections
            .where((s) => s.category != MetricCategory.trip)
            .fold(0, (n, s) => n + s.shown.length);
        final options = <FilterOption<MetricCategory?>>[
          FilterOption(null, 'All', count: shownCount),
          for (final s in sections)
            if (s.shown.isNotEmpty || s.category == filter)
              FilterOption(
                s.category,
                chipLabel(s.category),
                count: s.category == MetricCategory.trip
                    ? null
                    : s.shown.length,
              ),
        ];
        return SliverMainAxisGroup(
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _FilterBar(
                extent: _FilterBar.extentFor(context),
                child: FilterChips<MetricCategory?>(
                  options: options,
                  selected: filter,
                  onSelected: onFilter,
                ),
              ),
            ),
            for (final s in sections)
              if (filter == null || s.category == filter)
                ..._section(context, s),
          ],
        );
      },
    );
  }

  List<Widget> _section(BuildContext context, SectionLayout s) {
    const side = EdgeInsets.symmetric(horizontal: Space.screen);
    final head = SliverPadding(
      padding: side,
      sliver: SliverToBoxAdapter(child: _SectionHead(section: s)),
    );
    if (s.category == MetricCategory.trip) {
      return [
        head,
        const SliverPadding(
          padding: side,
          sliver: SliverToBoxAdapter(child: TripCard()),
        ),
      ];
    }
    return [
      head,
      if (s.shown.isNotEmpty)
        SliverPadding(
          padding: side,
          sliver: DecoratedSliver(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(Radii.card),
              border: Border.all(color: AppColors.hairline),
            ),
            sliver: SliverList.separated(
              itemCount: s.shown.length,
              separatorBuilder: (_, _) => readingDivider,
              itemBuilder: (_, i) =>
                  ReadingRow(key: ValueKey(s.shown[i]), metricKey: s.shown[i]),
            ),
          ),
        ),
      if (s.notReported.isNotEmpty)
        SliverPadding(
          padding: side.copyWith(top: s.shown.isEmpty ? 0 : Space.s),
          sliver: SliverToBoxAdapter(
            child: NotReportedList(
              key: ValueKey('not-reported-${s.category.name}'),
              keys: s.notReported,
            ),
          ),
        ),
    ];
  }
}

/// Every section's layout, compared by content.
@immutable
class _Layout {
  const _Layout(this.sections);
  final List<SectionLayout> sections;

  @override
  bool operator ==(Object other) =>
      other is _Layout && listEquals(other.sections, sections);

  @override
  int get hashCode => Object.hashAll(sections);
}

class _SectionHead extends StatelessWidget {
  const _SectionHead({required this.section});
  final SectionLayout section;

  @override
  Widget build(BuildContext context) {
    final c = section.category;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: c.label,
          count: c == MetricCategory.trip || section.shown.isEmpty
              ? null
              : section.shown.length,
          padding: const EdgeInsets.fromLTRB(4, Space.xl, 4, Space.s),
        ),
        // The trip is added up by the app rather than read: said up front.
        if (c == MetricCategory.trip)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, Space.m),
            child: Text(c.blurb, style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }
}

/// The filter chips, pinned to the top while the readings scroll. Once it
/// is pinned over them it gets the page's own background and a line under it.
class _FilterBar extends SliverPersistentHeaderDelegate {
  const _FilterBar({required this.extent, required this.child});

  final double extent;
  final Widget child;

  /// Room for the chips (44-pt targets) at the person's text size.
  static double extentFor(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return math.max(44.0, 14 + 14 * 1.35 * scale) + 2 * Space.s;
  }

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    final pinned = shrinkOffset > 0 || overlaps;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Always in the tree (so the chips keep their state); only seen once
        // the bar is pinned over the readings.
        AnimatedOpacity(
          opacity: pinned ? 1 : 0,
          duration: Motion.of(context, Motion.quick),
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.canvas,
              border: Border(bottom: BorderSide(color: AppColors.hairline)),
            ),
            child: SizedBox.expand(),
          ),
        ),
        Center(child: child),
      ],
    );
  }

  @override
  bool shouldRebuild(covariant _FilterBar old) =>
      old.extent != extent || old.child != child;
}

/// A quiet, collapsed line – "Not reported by this vehicle (5)" – that opens
/// to name those readings. Each name opens its page, which explains what it
/// is and which cars report it.
class NotReportedList extends StatefulWidget {
  const NotReportedList({super.key, required this.keys});
  final List<String> keys;

  @override
  State<NotReportedList> createState() => _NotReportedListState();
}

class _NotReportedListState extends State<NotReportedList> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final n = widget.keys.length;
    final label = 'Not reported by this vehicle ($n)';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          excludeSemantics: true,
          button: true,
          expanded: _open,
          label:
              'Not reported by this vehicle, $n '
              '${n == 1 ? 'reading' : 'readings'}',
          onTap: _toggle,
          child: Pressable(
            onTap: _toggle,
            haptic: false,
            pressedScale: 0.98,
            borderRadius: BorderRadius.circular(Radii.chip),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Expanded(child: Text(label, style: text.labelMedium)),
                    const SizedBox(width: Space.s),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: Motion.of(context, Motion.base),
                      curve: Motion.enter,
                      child: const Icon(
                        Icons.expand_more_rounded,
                        size: 20,
                        color: AppColors.faint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: Motion.of(context, Motion.base),
          curve: Motion.enter,
          alignment: Alignment.topCenter,
          child: _open
              ? Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: MghCard(
                    padding: const EdgeInsets.symmetric(horizontal: Space.l),
                    child: Column(
                      children: [
                        for (final (i, key) in widget.keys.indexed) ...[
                          if (i > 0) const Divider(height: 1),
                          InfoRow(
                            label: MetricCatalog.forKey(key)?.title ?? key,
                            detail: MetricCatalog.forKey(key)?.appliesTo,
                            onTap: () => MetricDetailScreen.open(context, key),
                            trailing: const Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: AppColors.faint,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  void _toggle() {
    Haptics.select();
    setState(() => _open = !_open);
  }
}

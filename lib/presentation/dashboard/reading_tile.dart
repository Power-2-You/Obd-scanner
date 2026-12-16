import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../widgets/design_system.dart';
import 'metric_detail_screen.dart';
import 'reading_feed.dart';
import 'readings.dart';

/// The dashboard tile for one reading. It listens for its own reading only,
/// so a polling cycle rebuilds just the tiles whose values changed, and it
/// opens the reading's detail page.
class ReadingTile extends StatelessWidget {
  const ReadingTile({super.key, required this.metricKey});

  final String metricKey;

  @override
  Widget build(BuildContext context) => FeedSelector<ReadingView>(
    select: (r) => r.view(metricKey),
    builder: (context, view) => ReadingTileView(
      view: view,
      onTap: () => MetricDetailScreen.open(context, metricKey),
    ),
  );
}

/// A [ReadingView] drawn as a tile: a [MetricTile] for numbers, or a
/// [TextReadingTile] for readings that are words ("Petrol").
class ReadingTileView extends StatelessWidget {
  const ReadingTileView({super.key, required this.view, this.onTap});

  final ReadingView view;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final v = view;
    if (v.text != null) {
      return TextReadingTile(
        label: v.label,
        text: v.text!,
        categoryIcon: iconFor(v.key),
        onTap: onTap,
      );
    }
    final flagged = v.value != null && v.status != MetricStatus.normal;
    return MetricTile(
      label: v.label,
      unit: v.unit,
      value: v.value,
      decimals: v.decimals,
      history: v.history,
      statusText: v.statusText,
      categoryIcon: iconFor(v.key),
      calculated: v.calculated,
      estimated: v.estimated,
      status: v.status,
      // The tile says "estimated" itself; any other status is spoken here.
      statusLabel: v.estimated ? null : v.statusLabel,
      scale: v.scale,
      // A shape as well as a colour, so the status never rests on colour.
      icon: flagged ? Icons.warning_amber_rounded : null,
      onTap: onTap,
    );
  }
}

/// A reading that is a word or phrase rather than a number – fuel type,
/// OBD standard, fuel system status – laid out like a [MetricTile].
class TextReadingTile extends StatelessWidget {
  const TextReadingTile({
    super.key,
    required this.label,
    required this.text,
    this.categoryIcon,
    this.onTap,
  });

  final String label;
  final String text;
  final IconData? categoryIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: onTap != null,
      label: '$label, $text',
      onTap: onTap == null
          ? null
          : () {
              Haptics.tap();
              onTap!();
            },
      child: MghCard(
        padding: const EdgeInsets.fromLTRB(Space.l, 14, Space.l, Space.m),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, box) => TileLabelRow(
                label: label,
                width: box.maxWidth,
                categoryIcon: categoryIcon,
              ),
            ),
            const SizedBox(height: Space.s),
            Expanded(
              child: Align(
                alignment: Alignment.topLeft,
                child: Text(
                  text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: t.titleMedium?.copyWith(
                    color: BrandColors.white,
                    height: 1.25,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Height of a tile cell: room for a two-line label over the number,
/// growing with the person's text size (to 200 %).
double tileExtent(BuildContext context) =>
    TileGridDelegate.extentFor(MediaQuery.textScalerOf(context).scale(1));

/// The tile grid for the person's text size – the dashboard's sections, its
/// pins and a reading's related readings.
SliverGridDelegate tileGrid(BuildContext context) => TileGridDelegate(
  textScale: MediaQuery.textScalerOf(context).scale(10) / 10,
  extent: tileExtent(context),
);

/// Tiles two to a row with the design system's 12-pt gaps, or one to a row
/// where two would leave a label too little room to be read in full: above
/// 130 % text, or on a narrow phone with larger text. Decided from the
/// grid's own width.
class TileGridDelegate extends SliverGridDelegate {
  const TileGridDelegate({required this.textScale, required this.extent});

  final double textScale;

  /// Each tile's height.
  final double extent;

  static const gap = Space.m;

  /// Two to a row only while each tile keeps at least this much width for
  /// its label inside its padding, in points at 100 % text.
  static const minLabelWidth = 100.0;

  /// [tileExtent] for a text scale: the padding, gaps and trend line keep
  /// their size, while a two-line label and the number grow with the text.
  static double extentFor(double textScale) =>
      60 + 70 * textScale.clamp(1.0, 2.0);

  /// Tiles per row in a grid [width] points wide.
  static int columnsFor(double width, double textScale) {
    if (textScale > 1.3) return 1;
    final inside = (width - gap) / 2 - 2 * Space.l;
    return inside / textScale >= minLabelWidth ? 2 : 1;
  }

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent;
    final columns = columnsFor(width, textScale);
    final tile = (width - gap * (columns - 1)) / columns;
    return SliverGridRegularTileLayout(
      crossAxisCount: columns,
      mainAxisStride: extent + gap,
      crossAxisStride: tile + gap,
      childMainAxisExtent: extent,
      childCrossAxisExtent: tile,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(TileGridDelegate oldDelegate) =>
      oldDelegate.textScale != textScale || oldDelegate.extent != extent;
}

/// A short, non-scrolling grid of [ReadingTile]s.
class ReadingGrid extends StatelessWidget {
  const ReadingGrid({super.key, required this.keys});

  final List<String> keys;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: tileGrid(context),
      itemCount: keys.length,
      itemBuilder: (_, i) =>
          ReadingTile(key: ValueKey(keys[i]), metricKey: keys[i]),
    );
  }
}

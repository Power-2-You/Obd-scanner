import 'package:flutter/material.dart';

import '../widgets/design_system.dart';
import 'metric_detail_screen.dart';
import 'reading_feed.dart';
import 'readings.dart';

/// One reading as a line in a list. It listens for its own reading only, so
/// a polling cycle rebuilds just the rows whose values changed, and it opens
/// the reading's detail page.
class ReadingRow extends StatelessWidget {
  const ReadingRow({super.key, required this.metricKey});

  final String metricKey;

  @override
  Widget build(BuildContext context) => FeedSelector<ReadingView>(
    select: (r) => r.view(metricKey),
    builder: (context, view) => ReadingRowView(
      view: view,
      onTap: () => MetricDetailScreen.open(context, metricKey),
    ),
  );
}

/// A [ReadingView] drawn as a [MetricRow].
class ReadingRowView extends StatelessWidget {
  const ReadingRowView({super.key, required this.view, this.onTap});

  final ReadingView view;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final v = view;
    return MetricRow(
      label: v.label,
      unit: v.unit,
      value: v.value,
      text: v.text,
      decimals: v.decimals,
      history: v.history,
      statusText: v.statusText,
      calculated: v.calculated && v.text == null,
      estimated: v.estimated,
      status: v.status,
      // The row says "estimated" itself; any other status is said here.
      statusLabel: v.estimated ? null : v.statusLabel,
      scale: v.scale,
      onTap: onTap,
    );
  }
}

/// A line between two rows of a list, starting level with the names.
const readingDivider = Divider(height: 1, thickness: 1, indent: Space.l);

/// A short, non-scrolling group of [ReadingRow]s.
class ReadingList extends StatelessWidget {
  const ReadingList({super.key, required this.keys});

  final List<String> keys;

  @override
  Widget build(BuildContext context) => MghCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, key) in keys.indexed) ...[
          if (i > 0) readingDivider,
          ReadingRow(key: ValueKey(key), metricKey: key),
        ],
      ],
    ),
  );
}

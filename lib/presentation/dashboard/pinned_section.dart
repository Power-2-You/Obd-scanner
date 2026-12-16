import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/settings/settings_repository.dart';
import '../../obd/metric_catalog.dart' show MetricCatalog;
import '../widgets/design_system.dart';
import 'reading_feed.dart';
import 'reading_tile.dart';
import 'readings.dart';

/// The readings the person chose to keep at the top. Pins the connected
/// vehicle does not report are left out of the grid and named in one quiet
/// line, never shown as empty tiles.
class PinnedSection extends StatelessWidget {
  const PinnedSection({super.key});

  @override
  Widget build(BuildContext context) {
    final pins = context.select<SettingsRepository, List<String>>(
      (s) => s.dashboardPins,
    );
    final text = Theme.of(context).textTheme;
    return FeedSelector<_Split>(
      select: (r) => _Split.of(r, pins),
      builder: (context, split) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Pinned',
            icon: Icons.push_pin_outlined,
            actionLabel: 'Edit',
            onAction: () => PinsSheet.show(context),
          ),
          if (split.shown.isNotEmpty)
            ReadingGrid(keys: split.shown)
          else
            InfoNote(
              icon: Icons.push_pin_outlined,
              text: pins.isEmpty
                  ? 'Pin the readings you check most: open one and turn on '
                        'Pin to dashboard.'
                  : 'Your vehicle doesn’t report the readings you’ve pinned.',
            ),
          if (split.hidden.isNotEmpty && split.shown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, Space.m, 4, 0),
              child: Text(
                'Not reported by this vehicle: '
                '${split.hidden.map(_title).join(', ')}',
                style: text.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  static String _title(String key) =>
      MetricCatalog.forKey(key)?.shortTitle ?? key;
}

/// Pins split into those the vehicle reports and those it does not. A pin
/// that would only repeat another reading is shown as that reading, once
/// (see [Readings.shownKey]).
@immutable
class _Split {
  const _Split(this.shown, this.hidden);

  factory _Split.of(Readings r, List<String> pins) {
    final keys = {
      for (final k in pins)
        if (MetricCatalog.forKey(k) != null) r.shownKey(k),
    };
    return _Split(
      [
        for (final k in keys)
          if (r.reports(k)) k,
      ],
      [
        for (final k in keys)
          if (!r.reports(k)) k,
      ],
    );
  }

  final List<String> shown;
  final List<String> hidden;

  @override
  bool operator ==(Object other) =>
      other is _Split &&
      listEquals(other.shown, shown) &&
      listEquals(other.hidden, hidden);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(shown), Object.hashAll(hidden));
}

/// Lists the pinned readings with a way to remove each, and to go back to
/// the starting set. New pins are added from a reading's own page.
class PinsSheet extends StatelessWidget {
  const PinsSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const PinsSheet(),
  );

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsRepository>();
    final pins = settings.dashboardPins;
    final text = Theme.of(context).textTheme;
    final isDefault = listEquals(pins, SettingsRepository.defaultDashboardPins);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            0,
            Space.screen,
            Space.xl,
          ),
          children: [
            Semantics(
              header: true,
              child: Text('Pinned readings', style: text.headlineSmall),
            ),
            const SizedBox(height: Space.xs),
            Text(
              'To pin another, open any reading on the dashboard and turn on '
              'Pin to dashboard.',
              style: text.bodyMedium?.copyWith(color: BrandColors.muted),
            ),
            const SizedBox(height: Space.l),
            if (pins.isEmpty)
              const InfoNote(text: 'Nothing is pinned.')
            else
              MghCard(
                padding: const EdgeInsets.symmetric(horizontal: Space.l),
                child: Column(
                  children: [
                    for (final (i, key) in pins.indexed) ...[
                      if (i > 0) const Divider(height: 1),
                      InfoRow(
                        icon: iconFor(key),
                        label: MetricCatalog.forKey(key)?.title ?? key,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        trailing: IconButton(
                          tooltip:
                              'Unpin '
                              '${MetricCatalog.forKey(key)?.shortTitle ?? key}',
                          onPressed: () => settings.setPinned(key, false),
                          icon: const Icon(
                            Icons.remove_circle_outline_rounded,
                            color: BrandColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (!isDefault) ...[
              const SizedBox(height: Space.m),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: settings.resetDashboardPins,
                  child: const Text('Restore the original pins'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/settings/settings_repository.dart';
import '../../device/connection_controller.dart';
import '../../obd/metric_catalog.dart'
    show MetricCatalog, MetricCategory, MetricInfo;
import '../widgets/design_system.dart';
import 'metric_detail_parts.dart';
import 'reading_feed.dart';
import 'reading_tile.dart';
import 'readings.dart';

/// Full-screen view of one reading: live value, chart, typical range and a
/// plain-English explanation. [metricKey] is a PID key (e.g. `coolant_temp`)
/// or a calculated/trip key (e.g. `fuel_economy`).
///
/// Works without a connection: the last values of the session are shown as
/// not live, and with no session at all the explanation still is.
class MetricDetailScreen extends StatelessWidget {
  const MetricDetailScreen({super.key, required this.metricKey});

  final String metricKey;

  static Future<void> open(BuildContext context, String metricKey) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MetricDetailScreen(metricKey: metricKey),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final info = MetricCatalog.forKey(metricKey);
    final simulated = context.select<ConnectionController, bool>(
      (c) => c.isSimulated,
    );
    return Scaffold(
      appBar: AppBar(title: Text(info?.shortTitle ?? 'Reading')),
      body: info == null
          ? const Center(
              child: EmptyState(
                icon: Icons.help_outline_rounded,
                title: 'Unknown reading',
                message: 'The app has nothing on this reading.',
              ),
            )
          : FreshnessTicker(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  Space.screen,
                  Space.xs,
                  Space.screen,
                  MediaQuery.paddingOf(context).bottom + Space.xxl,
                ),
                children: [
                  if (simulated)
                    const Padding(
                      padding: EdgeInsets.only(bottom: Space.m),
                      child: SimulatedBanner(),
                    ),
                  Reveal(child: NowCard(info: info)),
                  if (isTrended(info))
                    Reveal(index: 1, child: SessionChart(info: info)),
                  if (info.category == MetricCategory.trip)
                    Reveal(index: 1, child: TripBreakdown(current: info.key)),
                  if (info.calculated)
                    Reveal(index: 2, child: HowCalculated(info: info)),
                  Reveal(index: 3, child: AboutReading(info: info)),
                  _Related(info: info),
                ],
              ),
            ),
    );
  }
}

/// Readings related to this one, as tiles when connected; otherwise as a
/// list that still leads to each one's explanation.
class _Related extends StatelessWidget {
  const _Related({required this.info});
  final MetricInfo info;

  @override
  Widget build(BuildContext context) {
    final keys = [
      for (final k in info.relatedKeys)
        if (k != info.key && MetricCatalog.forKey(k) != null) k,
    ];
    if (keys.isEmpty) return const SizedBox.shrink();
    return FeedSelector<_KeyList>(
      select: (r) => _KeyList(
        r.connected
            // Only what this vehicle reports, each reading once – fuel flow
            // is the engine's fuel rate when it reports one.
            ? {
                for (final k in keys)
                  if (r.shownKey(k) case final shown
                      when shown != info.key && r.reports(shown))
                    shown,
              }.toList()
            : keys,
        r.connected,
      ),
      builder: (context, related) {
        if (related.keys.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader(title: 'Related readings'),
            if (related.live)
              ReadingGrid(keys: related.keys)
            else
              MghCard(
                padding: const EdgeInsets.symmetric(horizontal: Space.l),
                child: Column(
                  children: [
                    for (final (i, k) in related.keys.indexed) ...[
                      if (i > 0) const Divider(height: 1),
                      InfoRow(
                        icon: iconFor(k),
                        label: MetricCatalog.forKey(k)!.title,
                        onTap: () => MetricDetailScreen.open(context, k),
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: BrandColors.faint,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

@immutable
class _KeyList {
  const _KeyList(this.keys, this.live);
  final List<String> keys;
  final bool live;

  @override
  bool operator ==(Object other) =>
      other is _KeyList && other.live == live && listEquals(other.keys, keys);

  @override
  int get hashCode => Object.hash(live, Object.hashAll(keys));
}

/// "Pin to dashboard", as a switch.
class PinToggle extends StatelessWidget {
  const PinToggle({super.key, required this.metricKey, this.reported = true});

  final String metricKey;

  /// Whether the connected vehicle reports it (pins it does not are kept
  /// but not shown).
  final bool reported;

  @override
  Widget build(BuildContext context) {
    final pinned = context.select<SettingsRepository, bool>(
      (s) => s.isPinned(metricKey),
    );
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Row(
        children: [
          const Icon(
            Icons.push_pin_outlined,
            size: 18,
            color: BrandColors.muted,
          ),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pin to dashboard',
                  style: text.bodyMedium?.copyWith(color: BrandColors.white),
                ),
                if (!reported)
                  Text(
                    'Shown on the dashboard when a vehicle reports it.',
                    style: text.bodySmall,
                  ),
              ],
            ),
          ),
          const SizedBox(width: Space.s),
          Switch(
            value: pinned,
            onChanged: (v) {
              Haptics.select();
              context.read<SettingsRepository>().setPinned(metricKey, v);
            },
          ),
        ],
      ),
    );
  }
}

/// Where a reading comes from, in one plain line – no protocol numbers
/// (Account › Scanner diagnostics lists the parameters a car supports).
String sourceLine(String key) {
  return switch (Readings.sourceOf(key)) {
    ReadingSource.vehicle => 'Reported by the engine computer.',
    ReadingSource.scanner => 'Measured by the scanner at the diagnostic port.',
    ReadingSource.calculated => 'Worked out by the app from live readings.',
    ReadingSource.trip => 'Added up by the app since you connected.',
  };
}

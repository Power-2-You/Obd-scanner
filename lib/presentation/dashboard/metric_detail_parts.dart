import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../obd/elm327_session.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/metric_catalog.dart' as catalog;
import '../../obd/metric_catalog.dart' show MetricCatalog, MetricInfo;
import '../../obd/pids.dart';
import '../widgets/design_system.dart';
import 'metric_detail_screen.dart';
import 'reading_feed.dart';
import 'readings.dart';

/// The reading right now: its value (or why there is none), whether it is
/// live, how it compares with what is typical, where it comes from, and the
/// pin switch.
class NowCard extends StatelessWidget {
  const NowCard({super.key, required this.info});
  final MetricInfo info;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FeedSelector<_Now>(
      select: (r) => _Now.of(r, info),
      builder: (context, now) {
        final v = now.view;
        return MghCard(
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            Space.screen,
            Space.screen,
            Space.s,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    categoryIcon(info.category),
                    size: 15,
                    color: BrandColors.muted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(info.category.label, style: text.labelMedium),
                  ),
                ],
              ),
              const SizedBox(height: Space.xs),
              Semantics(
                header: true,
                child: Text(info.title, style: text.titleLarge),
              ),
              const SizedBox(height: Space.l),
              _Value(now: now),
              const SizedBox(height: Space.m),
              _Pills(now: now, info: info),
              if (now.scale != null) ...[
                const SizedBox(height: Space.l),
                RangeBar(
                  label: info.shortTitle,
                  scale: now.scale!,
                  value: now.rawValue,
                  unit: v.unit,
                  decimals: v.decimals,
                  status: v.status.color,
                  showLabels: true,
                ),
              ],
              const SizedBox(height: Space.m),
              Text(sourceLine(info.key), style: text.bodySmall),
              const Divider(height: Space.xl),
              PinToggle(metricKey: info.key, reported: now.reported),
            ],
          ),
        );
      },
    );
  }
}

/// Everything [NowCard] shows, compared by content.
@immutable
class _Now {
  const _Now({
    required this.view,
    required this.reported,
    required this.connected,
    required this.updating,
    required this.polling,
    required this.fixedFact,
    required this.verdict,
    required this.rawValue,
    required this.scale,
    this.last,
    this.ageSeconds,
    this.reason,
  });

  factory _Now.of(Readings r, MetricInfo info) {
    final key = info.key;
    final view = r.view(key);
    final pid = Pids.pidForKey(key);
    final live = r.live;
    // The value the scale and the verdict use, in catalogue units.
    final raw = view.value == null
        ? null
        : pid != null
        ? live.freshValue(pid)
        : key == LiveDataController.adapterVoltageKey
        ? live.freshAdapterVoltage
        : null;
    String? last;
    DateTime? lastAt;
    // Live data clears when a new connection starts, so anything left with
    // no current value is from this session and is labelled as old.
    if (!view.hasValue) {
      // The session's last value, shown as not current.
      if (pid != null) {
        final rd = live.readings[pid];
        if (rd != null && rd.status == ReadingStatus.live && rd.value != null) {
          final def = Pids.all[pid]!;
          final shown = displayOf(key, rd.value, info.unit, def.decimals);
          last =
              rd.text ??
              def.describeValue(rd.value!) ??
              _withUnit(shown.value!, shown.decimals, shown.unit);
          lastAt = rd.time;
        }
      } else {
        final s = r.feed.seriesOf(key);
        if (s.isNotEmpty) {
          last = _withUnit(s.last.value, view.decimals, view.unit);
          lastAt = s.last.time;
        }
      }
    }
    final derived = r.derived[key];
    return _Now(
      view: view,
      reported: r.connected ? r.reports(key) : true,
      connected: r.connected,
      updating: live.isUpdating,
      polling: live.polling,
      fixedFact: Pids.byKey(key)?.tier == PidTier.once,
      verdict: raw == null
          ? null
          : MetricCatalog.statusOf(key, raw, engineRunning: r.engineRunning),
      rawValue: raw,
      scale: r.detailScaleFor(key),
      last: last,
      // Whole seconds, so the "… ago" label moves on with the clock.
      ageSeconds: lastAt == null
          ? null
          : DateTime.now().difference(lastAt).inSeconds,
      reason: derived?.value == null ? derived?.unavailableReason : null,
    );
  }

  final ReadingView view;
  final bool reported;
  final bool connected;
  final bool updating;
  final bool polling;

  /// Read once per connection (fuel type, OBD standard): never "live".
  final bool fixedFact;
  final catalog.MetricStatus? verdict;
  final double? rawValue;
  final ReadingScale? scale;

  /// The last value this session, when there is no current one, and how
  /// old it is.
  final String? last;
  final int? ageSeconds;

  /// Why a calculated value can't be shown, in full.
  final String? reason;

  @override
  bool operator ==(Object other) =>
      other is _Now &&
      other.view == view &&
      other.reported == reported &&
      other.connected == connected &&
      other.updating == updating &&
      other.polling == polling &&
      other.fixedFact == fixedFact &&
      other.verdict == verdict &&
      other.rawValue == rawValue &&
      other.scale == scale &&
      other.last == last &&
      other.ageSeconds == ageSeconds &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(
    view,
    reported,
    connected,
    updating,
    polling,
    verdict,
    rawValue,
    scale,
    last,
    ageSeconds,
    reason,
  );
}

String _withUnit(double v, int decimals, String unit) {
  final n = formatReading(v, decimals);
  if (unit.isEmpty) return n;
  return unit == '°' ? '$n°' : '$n $unit';
}

class _Value extends StatelessWidget {
  const _Value({required this.now});
  final _Now now;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final v = now.view;
    if (v.text != null) {
      return Text(
        v.text!,
        style: text.headlineSmall?.copyWith(color: BrandColors.white),
      );
    }
    final value = v.value;
    if (value != null) {
      return Semantics(
        label: v.display,
        excludeSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              if (v.estimated) Text('≈ ', style: text.unit(24)),
              Text(
                formatReading(value, v.decimals),
                style: text.numeral(56, color: v.status.color),
              ),
              const SizedBox(width: Space.s),
              Text(v.unit, style: text.unit(20)),
            ],
          ),
        ),
      );
    }
    final age = switch (now.ageSeconds) {
      null => null,
      < 1 => 'moments ago',
      final s => LiveLineChart.relativeLabel(Duration(seconds: s)),
    };
    final headline = !now.connected && now.last == null
        ? 'Not connected'
        : !now.reported && v.calculated
        ? 'Not available on this vehicle'
        : v.statusText ?? 'Not available';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          headline,
          style: text.titleLarge?.copyWith(color: BrandColors.lightGrey),
        ),
        if (now.last != null) ...[
          const SizedBox(height: Space.xs),
          Text(
            'Last reading ${now.last}${age == null ? '' : ' ($age)'}. '
            'It’s no longer current.',
            style: text.bodyMedium?.copyWith(color: BrandColors.muted),
          ),
        ],
        if (now.connected && now.reason != null && now.reason != headline) ...[
          const SizedBox(height: Space.xs),
          Text(
            now.reason!,
            style: text.bodyMedium?.copyWith(color: BrandColors.muted),
          ),
        ],
        if (!now.connected && now.last == null) ...[
          const SizedBox(height: Space.xs),
          Text(
            'Connect your IQ to see this reading live.',
            style: text.bodyMedium?.copyWith(color: BrandColors.muted),
          ),
        ],
      ],
    );
  }
}

/// Small facts beside the value: live or not, the verdict, how it was
/// worked out, which cars report it.
class _Pills extends StatelessWidget {
  const _Pills({required this.now, required this.info});
  final _Now now;
  final MetricInfo info;

  @override
  Widget build(BuildContext context) {
    final v = now.view;
    final trip = v.source == ReadingSource.trip;
    final pills = <Widget>[
      if (v.hasValue && !now.fixedFact)
        if (now.updating)
          const _LivePill()
        else if (trip)
          const Pill('So far')
        else
          Pill(now.polling ? 'Waiting for the scanner' : 'Paused'),
      switch (now.verdict) {
        // "Typical" would contradict a cold engine below the typical band:
        // the catalogue only means that no limit was crossed.
        catalog.MetricStatus.typical => const Pill(
          'Nothing unusual',
          color: BrandColors.success,
        ),
        catalog.MetricStatus.unusual => const Pill(
          'Unusual',
          color: BrandColors.caution,
          icon: Icons.warning_amber_rounded,
        ),
        catalog.MetricStatus.alert => const Pill(
          'Alert',
          color: BrandColors.danger,
          icon: Icons.warning_amber_rounded,
        ),
        _ => const SizedBox.shrink(),
      },
      if (v.estimated)
        const Pill('≈ Estimated')
      else if (v.calculated)
        const Pill('≈ Calculated'),
      if (info.appliesTo != null) Pill(info.appliesTo!),
    ];
    return Wrap(spacing: Space.s, runSpacing: Space.s, children: pills);
  }
}

class _LivePill extends StatelessWidget {
  const _LivePill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: BrandColors.yellowSoft,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LiveDot(size: 6),
          const SizedBox(width: 6),
          Text(
            'Live',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: BrandColors.yellow,
            ),
          ),
        ],
      ),
    );
  }
}

/// The reading over this session: a chart with the typical band, and the
/// lowest, average and highest values.
class SessionChart extends StatelessWidget {
  const SessionChart({super.key, required this.info});
  final MetricInfo info;

  @override
  Widget build(BuildContext context) {
    return FeedSelector<_Series>(
      select: (r) => _Series.of(r, info),
      builder: (context, s) {
        if (!s.reported && s.points.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader(title: 'This session'),
            MghCard(
              padding: const EdgeInsets.fromLTRB(
                Space.l,
                Space.l,
                Space.l,
                Space.m,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LiveLineChart(
                    points: s.points,
                    label: info.title,
                    unit: s.unit,
                    decimals: s.decimals,
                    now: s.now,
                    typical: s.band,
                    gapAfter: s.gapAfter,
                    emptyText: s.connected
                        ? 'No readings yet'
                        : 'Connect your IQ to chart this reading',
                  ),
                  if (s.stats != null) ...[
                    const SizedBox(height: Space.l),
                    _StatsRow(series: s),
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
class _Series {
  const _Series({
    required this.points,
    required this.now,
    required this.band,
    required this.gapAfter,
    required this.unit,
    required this.decimals,
    required this.stats,
    required this.connected,
    required this.reported,
  });

  factory _Series.of(Readings r, MetricInfo info) {
    final key = info.key;
    final live = r.live;
    final pid = Pids.pidForKey(key);
    final List<TimedValue> samples;
    final PidStats? stats;
    final Duration gapAfter;
    if (pid != null) {
      samples = live.series[pid] ?? const [];
      stats = live.stats[pid];
      gapAfter = live.maxAgeFor(pid);
    } else {
      samples = r.feed.seriesOf(key);
      stats = r.feed.statsOf(key);
      // The port voltage is measured every tenth cycle; the rest each cycle.
      final every = key == LiveDataController.adapterVoltageKey ? 10 : 1;
      final span = live.cyclePeriod * (every * 2.5);
      gapAfter = span > live.maxReadingAge ? span : live.maxReadingAge;
    }
    final view = r.view(key);
    return _Series(
      points: [for (final p in samples) ChartPoint(p.time, p.value)],
      // The right edge is always now, so a reading that stops visibly stops
      // short of it.
      now: DateTime.now(),
      band: r.bandFor(key),
      gapAfter: gapAfter,
      unit: view.unit,
      decimals: view.decimals,
      stats: stats == null
          ? null
          : (min: stats.min, max: stats.max, mean: stats.mean, n: stats.count),
      connected: r.connected,
      reported: !r.connected || r.reports(key),
    );
  }

  final List<ChartPoint> points;
  final DateTime now;
  final TypicalBand? band;
  final Duration gapAfter;
  final String unit;
  final int decimals;
  final ({double min, double max, double mean, int n})? stats;
  final bool connected;
  final bool reported;

  @override
  bool operator ==(Object other) =>
      other is _Series &&
      other.now == now &&
      other.band == band &&
      other.gapAfter == gapAfter &&
      other.unit == unit &&
      other.decimals == decimals &&
      other.stats == stats &&
      other.connected == connected &&
      other.reported == reported &&
      listEquals(other.points, points);

  @override
  int get hashCode =>
      Object.hash(now, band, gapAfter, unit, decimals, stats, points.length);
}

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.series});
  final _Series series;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final s = series.stats!;
    String f(double v) => formatReading(v, series.decimals);
    final unit = series.unit;
    Widget stat(String label, double v) => Expanded(
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: '$label, ${_withUnit(v, series.decimals, unit)}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: text.labelMedium),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(f(v), style: text.numeral(22)),
                  if (unit.isNotEmpty) ...[
                    const SizedBox(width: Space.xs),
                    Text(unit, style: text.unit(12)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final wide = MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              stat('Lowest', s.min),
              const SizedBox(width: Space.m),
              stat('Average', s.mean),
              const SizedBox(width: Space.m),
              stat('Highest', s.max),
            ],
          )
        else
          // Large text: one figure per line, so no label breaks mid-word.
          // Each label and figure is short enough to share its line.
          for (final (label, v) in [
            ('Lowest', s.min),
            ('Average', s.mean),
            ('Highest', s.max),
          ])
            InfoRow(
              label: label,
              value: _withUnit(v, series.decimals, unit),
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              sideBySide: true,
            ),
        const SizedBox(height: Space.s),
        Text(
          'From ${NumberFormat.decimalPattern('en_AU').format(s.n)} '
          '${s.n == 1 ? 'reading' : 'readings'} since you connected.',
          style: text.bodySmall,
        ),
      ],
    );
  }
}

/// Every figure of this trip, for a trip reading's page.
class TripBreakdown extends StatelessWidget {
  const TripBreakdown({super.key, required this.current});

  /// The trip reading this page is about; its row is not a link.
  final String current;

  @override
  Widget build(BuildContext context) {
    final keys = [
      for (final m in MetricCatalog.inCategory(catalog.MetricCategory.trip))
        m.key,
    ];
    return FeedSelector<_TripRows>(
      select: (r) => _TripRows(
        [for (final k in keys) r.view(k)],
        r.trip.startedAt,
        r.trip.distancePartial,
        r.trip.fuelPartial,
      ),
      builder: (context, t) {
        final text = Theme.of(context).textTheme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader(title: 'This trip', icon: Icons.route_rounded),
            MghCard(
              padding: const EdgeInsets.symmetric(horizontal: Space.l),
              child: Column(
                children: [
                  for (final (i, v) in t.views.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    InfoRow(
                      label: MetricCatalog.forKey(v.key)?.title ?? v.label,
                      value: v.estimated ? '≈ ${v.display}' : v.display,
                      valueColor: v.hasValue ? null : BrandColors.muted,
                      onTap: v.key == current
                          ? null
                          : () => MetricDetailScreen.open(context, v.key),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: Space.m),
            Text(
              [
                if (t.startedAt != null)
                  'Started at ${DateFormat('h:mm\u00a0a').format(t.startedAt!)}.',
                if (t.distancePartial)
                  'Distance leaves out stretches when speed wasn’t being read.',
                if (t.fuelPartial)
                  'Fuel used covers only the parts of the trip with fuel '
                      'readings.',
                'A new trip starts each time you connect.',
              ].join(' '),
              style: text.bodySmall,
            ),
          ],
        );
      },
    );
  }
}

@immutable
class _TripRows {
  const _TripRows(
    this.views,
    this.startedAt,
    this.distancePartial,
    this.fuelPartial,
  );

  final List<ReadingView> views;
  final DateTime? startedAt;
  final bool distancePartial;
  final bool fuelPartial;

  @override
  bool operator ==(Object other) =>
      other is _TripRows &&
      listEquals(other.views, views) &&
      other.startedAt == startedAt &&
      other.distancePartial == distancePartial &&
      other.fuelPartial == fuelPartial;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(views),
    startedAt,
    distancePartial,
    fuelPartial,
  );
}

/// How the app works a calculated value out, and – for a live calculation –
/// what it is using right now or why it has no value.
class HowCalculated extends StatelessWidget {
  const HowCalculated({super.key, required this.info});
  final MetricInfo info;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(
          title: 'How it’s calculated',
          icon: Icons.functions_rounded,
        ),
        MghCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                info.howCalculated ?? 'Worked out by the app.',
                style: text.bodyMedium,
              ),
              FeedSelector<(String, bool)?>(
                select: (r) {
                  final d = r.connected ? r.derived[info.key] : null;
                  return d == null || !d.hasValue
                      ? null
                      : (d.source, d.estimated);
                },
                builder: (context, now) => now == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: Space.m),
                        child: InfoNote(
                          icon: now.$2
                              ? Icons.info_outline
                              : Icons.check_circle_outline_rounded,
                          text: 'Right now: ${now.$1}.',
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The catalogue's plain-English guidance: what it is, what's typical and
/// when to worry.
class AboutReading extends StatelessWidget {
  const AboutReading({super.key, required this.info});
  final MetricInfo info;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'About this reading'),
        MghCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Paragraph(title: 'What it is', body: info.whatItIs),
              const SizedBox(height: Space.l),
              _Paragraph(title: 'What’s typical', body: info.typical),
              const SizedBox(height: Space.l),
              _Paragraph(title: 'When to worry', body: info.whenToWorry),
            ],
          ),
        ),
      ],
    );
  }
}

class _Paragraph extends StatelessWidget {
  const _Paragraph({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: text.titleSmall?.copyWith(color: BrandColors.white),
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(body, style: text.bodyMedium),
      ],
    );
  }
}

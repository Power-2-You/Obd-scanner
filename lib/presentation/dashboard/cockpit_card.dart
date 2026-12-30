import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../obd/derived_metrics.dart';
import '../../obd/live_data_controller.dart';
import '../widgets/design_system.dart';
import 'reading_feed.dart';
import 'readings.dart';

/// The dials: engine speed (with its red zone) and road
/// speed on twin dials, the live-data controls underneath, and a standing
/// reminder that live data is for when the car is parked.
class CockpitCard extends StatelessWidget {
  const CockpitCard({super.key});

  /// Always under the dials, on its own row (the live-data controls already
  /// fill theirs at large text).
  static const parkedNote =
      'Check live data only when parked, or let a passenger hold the phone.';

  @override
  Widget build(BuildContext context) {
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.m, Space.xl, Space.m, Space.s),
      child: Column(
        children: [
          FeedSelector<_Dials>(
            select: _Dials.of,
            builder: (context, d) => LayoutBuilder(
              builder: (context, box) {
                final size = (box.maxWidth / 2).clamp(0.0, 190.0);
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    ArcGauge(
                      label: 'Engine',
                      unit: 'rpm',
                      min: 0,
                      max: d.diesel ? 6000 : 8000,
                      // Diesels rev lower: their red zone starts sooner.
                      warnAbove: d.diesel ? 4500 : 6000,
                      majorTicks: d.diesel ? 6 : 8,
                      tickLabel: _thousands,
                      value: d.rpm.value,
                      unavailableText: d.rpm.statusText ?? 'Unavailable',
                      size: size,
                      live: d.updating,
                    ),
                    ArcGauge(
                      label: 'Speed',
                      unit: 'km/h',
                      min: 0,
                      max: 240,
                      majorTicks: 6,
                      minorTicks: 3,
                      tickLabel: (v) => '${v.round()}',
                      value: d.speed.value,
                      unavailableText: d.speed.statusText ?? 'Unavailable',
                      size: size,
                      live: d.updating,
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: Space.xs),
          const PollingBar(),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.m,
              Space.xs,
              Space.m,
              Space.s,
            ),
            child: SizedBox(
              width: double.infinity,
              child: Text(
                parkedNote,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Even thousands: 0, 2, 4, 6, 8.
  static String? _thousands(double v) {
    final k = (v / 1000).round();
    return k.isEven ? '$k' : null;
  }
}

/// What the dials show.
@immutable
class _Dials {
  const _Dials({
    required this.rpm,
    required this.speed,
    required this.updating,
    required this.diesel,
  });

  factory _Dials.of(Readings r) => _Dials(
    rpm: r.view('rpm'),
    speed: r.view('speed'),
    updating: r.live.isUpdating,
    diesel: DerivedMetrics.dieselFuelTypes.contains(r.live.fuelTypeCode),
  );

  final ReadingView rpm;
  final ReadingView speed;
  final bool updating;
  final bool diesel;

  @override
  bool operator ==(Object other) =>
      other is _Dials &&
      other.rpm == rpm &&
      other.speed == speed &&
      other.updating == updating &&
      other.diesel == diesel;

  @override
  int get hashCode => Object.hash(rpm, speed, updating, diesel);
}

/// One quiet line under the dials: pause or resume, when the numbers were
/// last confirmed, and how often they are read – with, on a link too slow
/// for the chosen rate, how often that really is. With large text, or on a
/// narrow phone where the status would not fit beside it in two lines, the
/// rate moves under the status, so neither is cut short or broken mid-word.
class PollingBar extends StatelessWidget {
  const PollingBar({super.key});

  /// How often the dials are really read, in tenths of a second, when that
  /// is clearly slower than the chosen [intervalMs] (a slow scanner or car):
  /// otherwise null. Rounded, so the bar only rebuilds when what it says
  /// would change.
  @visibleForTesting
  static int? reachedTenths(Duration? dialRefresh, int intervalMs) {
    if (dialRefresh == null) return null;
    final ms = dialRefresh.inMilliseconds;
    return ms > intervalMs * 1.3 ? (ms / 100).round() : null;
  }

  /// The rate as shown, e.g. "Every 0.5s" or, on a slow link,
  /// "Every 0.5s (about every 0.9s here)" – where "every 0.9s here" never
  /// splits across lines.
  @visibleForTesting
  static String rateLabel(int intervalMs, int? reachedTenths) {
    final chosen = 'Every ${_fmt(intervalMs)}';
    if (reachedTenths == null) return chosen;
    final tenths = reachedTenths % 10 == 0
        ? '${reachedTenths ~/ 10}'
        : (reachedTenths / 10).toStringAsFixed(1);
    return '$chosen (about every\u00a0${tenths}s\u00a0here)';
  }

  /// [rateLabel] in words for VoiceOver.
  static String _rateSpoken(int intervalMs, int? reachedTenths) {
    String seconds(int ms) {
      final s = ms / 1000;
      final n = s == s.roundToDouble() ? '${s.round()}' : '$s';
      return '$n ${s == 1 ? 'second' : 'seconds'}';
    }

    final chosen = 'Every ${seconds(intervalMs)}';
    if (reachedTenths == null) return chosen;
    return '$chosen, about every ${seconds(reachedTenths * 100)} here';
  }

  /// The longest things the status says, measured instead of the live text
  /// so the layout does not change as the time ticks over.
  static const _longestStatus = [
    'Live, updated 12:59:59\u00a0PM',
    'Waiting for the scanner…',
  ];

  /// Whether the status, in at most two lines, fits beside the toggle and
  /// the rate in [width].
  static bool _fitsBeside(BuildContext context, double width, String rate) {
    final style = Theme.of(context).textTheme.labelMedium;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    TextPainter measure(String s, {double maxWidth = double.infinity}) =>
        TextPainter(
          text: TextSpan(text: s, style: style),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 2,
        )..layout(maxWidth: maxWidth);

    final rateText = measure(rate);
    // Toggle, gap, then the menu's padding, words and chevron.
    final room =
        width -
        kMinInteractiveDimension -
        Space.xs -
        math.max(44.0, Space.s + rateText.width + 18 + Space.xs);
    rateText.dispose();
    if (!width.isFinite) return true;
    if (room <= 0) return false;
    var fits = true;
    for (final status in _longestStatus) {
      final lines = measure(status, maxWidth: room);
      fits = fits && !lines.didExceedMaxLines;
      lines.dispose();
      for (final word in status.split(' ')) {
        final w = measure(word);
        fits = fits && w.width <= room;
        w.dispose();
      }
    }
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    return FeedSelector<(bool, bool, DateTime?, int, int?)>(
      select: (r) => (
        r.live.polling,
        r.live.isUpdating,
        r.live.lastUpdate,
        r.live.intervalMs,
        r.live.polling
            ? reachedTenths(r.live.dialRefresh, r.live.intervalMs)
            : null,
      ),
      builder: (context, s) {
        final (polling, updating, updated, intervalMs, reached) = s;
        final rateText = rateLabel(intervalMs, reached);
        final live = ReadingFeed.of(context).live;
        final paused = !polling;
        final text = Theme.of(context).textTheme;
        final large = MediaQuery.textScalerOf(context).scale(10) > 15;
        final toggle = IconButton(
          tooltip: paused ? 'Resume live data' : 'Pause live data',
          onPressed: live.toggle,
          style: IconButton.styleFrom(
            backgroundColor: paused ? AppColors.accent : null,
            foregroundColor: paused ? AppColors.onAccent : AppColors.muted,
          ),
          icon: Icon(
            paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
            size: 22,
          ),
        );
        final status = Text(
          paused
              ? 'Paused'
              : !updating
              ? 'Waiting for the scanner…'
              : 'Live, updated '
                    '${updated == null ? '…' : DateFormat('h:mm:ss\u00a0a').format(updated)}',
          style: text.labelMedium,
        );
        final rate = PopupMenuButton<int>(
          tooltip: 'Update rate',
          initialValue: intervalMs,
          onSelected: live.setInterval,
          itemBuilder: (_) => [
            for (final ms in LiveDataController.intervalsMs)
              PopupMenuItem(value: ms, child: Text('Every ${_fmt(ms)}')),
          ],
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.only(left: Space.s, right: Space.xs),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Never wider than the bar, whatever the text size.
                  Flexible(
                    child: Semantics(
                      label: _rateSpoken(intervalMs, reached),
                      excludeSemantics: true,
                      child: Text(rateText, style: text.labelMedium),
                    ),
                  ),
                  const Icon(
                    Icons.expand_more_rounded,
                    size: 18,
                    color: AppColors.faint,
                  ),
                ],
              ),
            ),
          ),
        );
        return LayoutBuilder(
          builder: (context, box) {
            final beside =
                !large && _fitsBeside(context, box.maxWidth, rateText);
            final line = Row(
              children: [
                toggle,
                const SizedBox(width: Space.xs),
                Expanded(child: status),
                if (beside)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                    child: rate,
                  ),
              ],
            );
            if (beside) return line;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                line,
                Align(alignment: AlignmentDirectional.centerEnd, child: rate),
              ],
            );
          },
        );
      },
    );
  }

  static String _fmt(int ms) => ms < 1000 ? '${ms / 1000}s' : '${ms ~/ 1000}s';
}

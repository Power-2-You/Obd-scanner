import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../widgets/design_system.dart';
import 'metric_detail_screen.dart';
import 'reading_feed.dart';
import 'readings.dart';

/// This trip at a glance – distance, time, moving and idling, average and
/// top speed, fuel used and average economy – added up by the app from live
/// readings since the scanner connected. Every figure opens its own page.
class TripCard extends StatelessWidget {
  const TripCard({super.key});

  /// The figures on the card, in order: two headline values, then the rest.
  static const keys = [
    'trip_distance',
    'trip_duration',
    'trip_moving_time',
    'trip_idle_time',
    'trip_avg_speed',
    'trip_max_speed',
    'trip_fuel_used',
    'trip_avg_economy',
  ];

  @override
  Widget build(BuildContext context) {
    return FeedSelector<_Trip>(
      select: _Trip.of,
      builder: (context, trip) => trip.hasData
          ? _TripFigures(trip: trip)
          : const MghCard(
              child: InfoNote(
                icon: Icons.info_outline,
                text:
                    'Your trip builds from live speed and engine readings '
                    'while the scanner is connected, starting with the first one. '
                    '$addsUp',
              ),
            ),
    );
  }

  /// Said while the trip is being added to: nobody needs to watch it on the
  /// road.
  static const addsUp =
      'It adds up by itself, so there’s no need to watch it while you drive.';
}

@immutable
class _Trip {
  const _Trip({
    required this.views,
    required this.hasData,
    required this.sofar,
    required this.distancePartial,
    required this.fuelPartial,
  });

  factory _Trip.of(Readings r) => _Trip(
    views: [for (final k in TripCard.keys) r.view(k)],
    hasData: r.trip.hasData,
    // No longer being added to: show totals as "so far", not live.
    sofar: !r.live.isUpdating,
    distancePartial: r.trip.distancePartial,
    fuelPartial: r.trip.fuelPartial,
  );

  final List<ReadingView> views;
  final bool hasData;
  final bool sofar;
  final bool distancePartial;
  final bool fuelPartial;

  @override
  bool operator ==(Object other) =>
      other is _Trip &&
      listEquals(other.views, views) &&
      other.hasData == hasData &&
      other.sofar == sofar &&
      other.distancePartial == distancePartial &&
      other.fuelPartial == fuelPartial;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(views),
    hasData,
    sofar,
    distancePartial,
    fuelPartial,
  );
}

class _TripFigures extends StatelessWidget {
  const _TripFigures({required this.trip});
  final _Trip trip;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final v = trip.views;
    final wide = MediaQuery.textScalerOf(context).scale(1) <= 1.5;
    Widget pair(Widget a, Widget b) => wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: Space.m),
              Expanded(child: b),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              a,
              const SizedBox(height: Space.s),
              b,
            ],
          );
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          pair(_Figure(view: v[0], size: 30), _Figure(view: v[1], size: 30)),
          const SizedBox(height: Space.s),
          const Divider(height: Space.l, color: AppColors.hairline),
          for (var i = 2; i < v.length; i += 2) ...[
            if (i > 2) const SizedBox(height: Space.xs),
            pair(_Figure(view: v[i]), _Figure(view: v[i + 1])),
          ],
          if (trip.distancePartial || trip.fuelPartial) ...[
            const SizedBox(height: Space.m),
            InfoNote(
              text: [
                if (trip.distancePartial)
                  'Distance leaves out stretches when speed wasn’t being '
                      'read.',
                if (trip.fuelPartial)
                  'Fuel used covers only the parts of the trip with fuel '
                      'readings.',
              ].join(' '),
            ),
          ],
          // The section above says how the trip is worked out; here only
          // whether it is still being added to.
          const SizedBox(height: Space.m),
          Text(
            trip.sofar
                ? 'Totals so far. Nothing is being added right now.'
                : TripCard.addsUp,
            style: text.bodySmall,
          ),
          const SizedBox(height: Space.xs),
        ],
      ),
    );
  }
}

/// One trip figure: its label, the value and unit, and "≈" when estimated.
class _Figure extends StatelessWidget {
  const _Figure({required this.view, this.size = 22});
  final ReadingView view;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final v = view;
    final value = v.value;
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: [v.label, v.display, 'calculated', ?v.statusLabel].join(', '),
      onTap: () => MetricDetailScreen.open(context, v.key),
      child: Pressable(
        onTap: () => MetricDetailScreen.open(context, v.key),
        pressedScale: 0.96,
        borderRadius: BorderRadius.circular(Radii.chip),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(v.label, style: text.labelMedium),
                const SizedBox(height: 2),
                if (value == null)
                  Text(
                    v.statusText ?? 'Not available',
                    style: text.bodySmall?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  )
                else
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        if (v.estimated)
                          Text('≈ ', style: text.unit(size * 0.6)),
                        Text(
                          formatReading(value, v.decimals),
                          style: text.numeral(size),
                        ),
                        const SizedBox(width: Space.xs),
                        Text(v.unit, style: text.unit(size * 0.55)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

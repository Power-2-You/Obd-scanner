import 'package:flutter/material.dart';

import '../../mechanic/fault_format.dart';
import '../../dtc/cleared_history.dart';
import '../widgets/design_system.dart';
import 'fault_widgets.dart';

/// What the car reports about the time since its fault codes were last
/// cleared – only the counters it actually sent, never a zero in place of a
/// missing one. The check-engine-light counters appear when the light is on
/// or the car reports time with it on.
class SinceClearedCard extends StatelessWidget {
  const SinceClearedCard({
    super.key,
    required this.history,
    required this.milOn,
  });

  /// Null when the car reported none of the counters.
  final ClearedHistory? history;

  /// Check-engine light at the scan; null when unknown.
  final bool? milOn;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final h = history;
    final light = milOn == true;
    final rows = <FactRow>[
      if (h?.distanceKm case final km?)
        FactRow(
          icon: Icons.route_outlined,
          label: 'Distance driven',
          value: FaultFormat.distance(km),
        ),
      if (h?.warmUps case final n?)
        FactRow(
          icon: Icons.thermostat_outlined,
          label: 'Engine warm-ups',
          detail: 'Drives long enough to fully warm the engine',
          value: FaultFormat.warmUps(n),
        ),
      if (h?.minutes case final m?)
        FactRow(
          icon: Icons.timer_outlined,
          label: 'Engine running time',
          value: FaultFormat.minutes(m),
        ),
      if (h?.milDistanceKm case final km? when light || km > 0)
        FactRow(
          icon: Icons.warning_amber_rounded,
          label: 'Distance with the check-engine light on',
          value: FaultFormat.distance(km),
        ),
      if (h?.milMinutes case final m? when light || m > 0)
        FactRow(
          icon: Icons.warning_amber_rounded,
          label: 'Running time with the check-engine light on',
          value: FaultFormat.minutes(m),
        ),
    ];

    if (rows.isEmpty) {
      return MghCard(
        child: Text(
          'Your car didn’t report how far it’s been driven, or for how '
          'long, since its codes were last cleared.',
          style: text.bodyMedium?.copyWith(color: BrandColors.muted),
        ),
      );
    }
    const rule = Divider(height: 1, color: Color(0x14FFFFFF));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MghCard(
          padding: const EdgeInsets.symmetric(horizontal: Space.l),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) rule,
                rows[i],
              ],
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, Space.m, 4, 0),
          child: InfoNote(
            text:
                'Your car starts these counts again when its codes are '
                'cleared – and on many cars when the battery is disconnected.',
          ),
        ),
      ],
    );
  }
}

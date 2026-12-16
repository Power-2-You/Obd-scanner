import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../vehicle/battery/battery_assessment.dart';
import '../../vehicle/battery/battery_test_store.dart';
import '../../vehicle/vehicle.dart';
import '../battery/battery_result_screen.dart';
import '../battery/battery_test_screen.dart';
import '../battery/battery_widgets.dart';
import '../widgets/design_system.dart';
import 'care_format.dart';

/// The vehicle's latest battery and charging test: what it found and when.
/// For the vehicle in use it opens the battery test (with its history and a
/// new test); for another vehicle, that result itself – the test always
/// measures the car in use. Nothing at all when the vehicle has no test
/// kept on this phone.
class LatestBatteryTestSection extends StatelessWidget {
  const LatestBatteryTestSection({
    super.key,
    required this.vehicle,
    required this.active,
  });

  final Vehicle vehicle;

  /// The vehicle is the one used for diagnostics.
  final bool active;

  @override
  Widget build(BuildContext context) {
    final store = Provider.of<BatteryTestStore?>(context);
    final latest = store?.latest(vehicle.id);
    if (store == null || latest == null) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final summary = BatteryAssessment.summarise(latest);
    final when = CareFormat.date(latest.testedAt);
    void open() => active
        ? BatteryTestScreen.open(context)
        : BatteryResultScreen.open(context, latest, store);
    // The dot sits level with the headline's first line at any text size.
    final line = MediaQuery.textScalerOf(context).scale(16) * 1.35;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Battery & charging'),
        MergeSemantics(
          child: MghCard(
            onTap: open,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: (line - 10) / 2),
                  child: StatusDot(summary.status),
                ),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(summary.headline, style: text.titleMedium),
                      const SizedBox(height: Space.xs),
                      Text('Last test · $when', style: text.bodySmall),
                      if (latest.simulated) ...[
                        const SizedBox(height: Space.s),
                        const Pill('Simulated', icon: Icons.science_outlined),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: Space.s),
                Padding(
                  padding: EdgeInsets.only(
                    top: ((line - 24) / 2).clamp(0.0, 40.0),
                  ),
                  child: const Icon(
                    Icons.chevron_right_rounded,
                    color: BrandColors.faint,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

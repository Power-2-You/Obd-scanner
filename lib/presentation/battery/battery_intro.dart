import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../vehicle/battery/battery_assessment.dart';
import '../../vehicle/battery/battery_test_result.dart';
import '../../vehicle/battery/battery_test_store.dart';
import '../../vehicle/vehicle_repository.dart';
import '../widgets/design_system.dart';
import 'battery_result_screen.dart';
import 'battery_widgets.dart';

/// Before a test: what it does, how to stay safe, whether the scanner is
/// ready, and the results kept from earlier tests.
class BatteryIntroView extends StatelessWidget {
  const BatteryIntroView({super.key});

  @override
  Widget build(BuildContext context) {
    final (phase, busy, simulated, linked) = context
        .select<ConnectionController, (ConnectionPhase, bool, bool, bool)>(
          (c) => (c.phase, c.isBusy, c.isSimulated, c.session != null),
        );
    final usable =
        linked &&
        (phase == ConnectionPhase.ready || phase == ConnectionPhase.noVehicle);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        Space.screen,
        Space.s,
        Space.screen,
        Space.xxl,
      ),
      children: [
        if (simulated && usable) ...[
          const SimulatedBanner(),
          const SizedBox(height: Space.l),
        ],
        const Reveal(child: _Overview()),
        if (_connectionNote(phase, busy, usable) case final note?) ...[
          const SizedBox(height: Space.l),
          note,
        ],
        const _LastTest(),
        const SectionHeader(
          title: 'Before you start',
          icon: Icons.health_and_safety_outlined,
        ),
        const Reveal(index: 2, child: _Safety()),
        const _Earlier(),
        const SizedBox(height: Space.xl),
        const InfoNote(text: BatteryAssessment.limits),
      ],
    );
  }

  static Widget? _connectionNote(ConnectionPhase phase, bool busy, bool ok) {
    if (busy) {
      return const InfoNote(
        live: true,
        icon: Icons.bluetooth_searching_rounded,
        text: 'Connecting to your IQ…',
      );
    }
    if (phase == ConnectionPhase.noVehicle && ok) {
      return const InfoNote(
        icon: Icons.key_outlined,
        text:
            'Your car isn’t answering – the ignition may be off. That’s fine: '
            'the scanner reads the battery at the port. Checks that need the '
            'car itself, like engine speed, are left out.',
      );
    }
    if (!ok) {
      return const InfoNote(
        icon: Icons.link_off_rounded,
        text:
            'Connect your IQ to run the test. It reads the battery through '
            'your car’s diagnostic port.',
      );
    }
    return null;
  }
}

class _Overview extends StatelessWidget {
  const _Overview();

  static const _steps = [
    ('Resting voltage', 'Engine off: how charged the battery is.'),
    ('Starting', 'How far the voltage dips as the engine starts.'),
    ('Charging', 'Engine idling: whether the alternator is charging.'),
    ('Under load', 'Optional: lights, fan and demister on.'),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const well = _IconWell(Icons.battery_charging_full_rounded);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('Test your battery and charging', style: text.titleLarge),
        ),
        const SizedBox(height: Space.xs),
        Text(
          'Four quick checks, parked – about two minutes.',
          style: text.bodySmall,
        ),
      ],
    );
    return MghCard(
      tone: CardTone.emphasis,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Large text: the icon sits above the words rather than squeeze
          // them.
          if (largeText(context)) ...[
            const Align(alignment: Alignment.centerLeft, child: well),
            const SizedBox(height: Space.l),
            words,
          ] else
            Row(
              children: [
                well,
                const SizedBox(width: Space.l),
                Expanded(child: words),
              ],
            ),
          const SizedBox(height: Space.xl),
          for (final (i, (title, detail)) in _steps.indexed) ...[
            if (i > 0) const SizedBox(height: Space.l),
            MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Number(i + 1),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: text.titleSmall?.copyWith(
                            color: BrandColors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(detail, style: text.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _IconWell extends StatelessWidget {
  const _IconWell(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 52,
    child: CustomPaint(
      foregroundPainter: const LitEdgePainter(
        borderRadius: BorderRadius.all(Radius.circular(26)),
        color: BrandColors.litEdgeStrong,
        fade: 24,
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: Surfaces.raised,
        ),
        child: Icon(icon, color: BrandColors.yellow, size: 26),
      ),
    ),
  );
}

class _Number extends StatelessWidget {
  const _Number(this.n);
  final int n;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);
    final d = scale.scale(24);
    return Container(
      width: d,
      height: d,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: BrandColors.surfaceHigh,
        shape: BoxShape.circle,
      ),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.6,
        child: Text(
          '$n',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: BrandColors.lightGrey,
            fontWeight: FontWeight.w600,
            fontFeatures: AppTheme.tabular,
          ),
        ),
      ),
    );
  }
}

class _Safety extends StatelessWidget {
  const _Safety();

  static const _rows = [
    (
      Icons.local_parking_rounded,
      'Park somewhere safe and open, with the handbrake on and the gearbox '
          'in Park (P) or Neutral.',
    ),
    (Icons.air_rounded, 'Never run the engine in a closed garage.'),
    (
      Icons.back_hand_outlined,
      'If the bonnet is open, keep hands, hair and loose clothing clear of '
          'the fan and belts.',
    ),
    (
      Icons.phone_iphone_rounded,
      'Stay parked for the whole test – never use your phone while driving.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      child: Column(
        children: [
          for (final (i, (icon, line)) in _rows.indexed) ...[
            if (i > 0) const SizedBox(height: Space.l),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: BrandColors.muted),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Text(
                    line,
                    style: text.bodyMedium?.copyWith(
                      color: BrandColors.lightGrey,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Results kept on the phone for the car in use – and any taken with no
/// car, or for a car since removed, so nothing kept is ever out of reach.
/// Newest first.
List<BatteryTestResult> _visibleResults(BuildContext context) {
  final store = context.watch<BatteryTestStore>();
  final garage = context.watch<VehicleRepository>();
  final active = garage.active?.id;
  final known = {for (final v in garage.vehicles) v.id};
  return [
    for (final r in store.all)
      if (r.vehicleId == active ||
          r.vehicleId == null ||
          !known.contains(r.vehicleId))
        r,
  ];
}

/// The most recent result, with its key numbers.
class _LastTest extends StatelessWidget {
  const _LastTest();

  @override
  Widget build(BuildContext context) {
    final items = _visibleResults(context);
    if (items.isEmpty) return const SizedBox.shrink();
    final r = items.first;
    final store = context.read<BatteryTestStore>();
    final text = Theme.of(context).textTheme;
    final summary = BatteryAssessment.summarise(r);
    final when = DateFormat('EEE d MMM yyyy · h:mm\u00a0a').format(r.testedAt);
    Color? tint(StepVerdict v) =>
        v.status == BatteryStatus.caution || v.status == BatteryStatus.alert
        ? batteryStatusColor(v.status)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Last test', icon: Icons.history_rounded),
        Reveal(
          index: 1,
          child: MergeSemantics(
            child: MghCard(
              onTap: () => BatteryResultScreen.open(context, r, store),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      StatusDot(summary.status),
                      const SizedBox(width: Space.m),
                      Expanded(
                        child: Text(summary.headline, style: text.titleMedium),
                      ),
                      const SizedBox(width: Space.s),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: BrandColors.faint,
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.xs),
                  Text(when, style: text.bodySmall),
                  if (r.simulated) ...[
                    const SizedBox(height: Space.s),
                    const Pill('Simulated', icon: Icons.science_outlined),
                  ],
                  const SizedBox(height: Space.l),
                  FactChips([
                    if (r.resting case final rest?)
                      StatChip(
                        value: rest.volts.toStringAsFixed(1),
                        unit: 'V',
                        label: 'Resting',
                        status: tint(BatteryAssessment.resting(rest)),
                      ),
                    if (r.crank case final crank?)
                      StatChip(
                        value: crank.lowest.toStringAsFixed(1),
                        unit: 'V',
                        label: 'Lowest starting',
                        status: tint(BatteryAssessment.crank(crank)),
                      ),
                    if (r.charging case final idle?)
                      StatChip(
                        value: idle.volts.toStringAsFixed(1),
                        unit: 'V',
                        label: 'Charging',
                        status: tint(BatteryAssessment.charging(idle)),
                      ),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Every earlier result: dates and verdicts.
class _Earlier extends StatelessWidget {
  const _Earlier();

  @override
  Widget build(BuildContext context) {
    final items = _visibleResults(context).skip(1).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    final store = context.read<BatteryTestStore>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: 'Earlier tests', count: items.length),
        MghCard(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.l,
            vertical: Space.xs,
          ),
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _HistoryRow(result: items[i], store: store),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.result, required this.store});
  final BatteryTestResult result;
  final BatteryTestStore store;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final summary = BatteryAssessment.summarise(result);
    final when = DateFormat('EEE d MMM yyyy · h:mm\u00a0a')
        .format(result.testedAt);
    final headline = text.bodyMedium?.copyWith(
      color: BrandColors.white,
      fontWeight: FontWeight.w600,
    );
    // The dot sits level with the headline's first line at any text size.
    final line = MediaQuery.textScalerOf(context).scale(15) * 1.45;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () {
            Haptics.tap();
            BatteryResultScreen.open(context, result, store);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: (line - 8) / 2),
                  child: StatusDot(summary.status, size: 8),
                ),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(summary.headline, style: headline),
                      const SizedBox(height: 2),
                      Text(when, style: text.bodySmall),
                      if (result.simulated) ...[
                        const SizedBox(height: Space.xs),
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
      ),
    );
  }
}

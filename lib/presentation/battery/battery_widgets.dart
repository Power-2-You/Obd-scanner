import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../vehicle/battery/battery_assessment.dart';
import '../widgets/design_system.dart';

/// Status colour for a check. Status only – always said in words too.
Color batteryStatusColor(BatteryStatus s) => switch (s) {
  BatteryStatus.good => AppColors.success,
  BatteryStatus.caution => AppColors.caution,
  BatteryStatus.alert => AppColors.danger,
  BatteryStatus.unknown => AppColors.muted,
};

/// A small status dot (decorative: the text beside it says the status).
class StatusDot extends StatelessWidget {
  const StatusDot(this.status, {super.key, this.size = 10});
  final BatteryStatus status;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: batteryStatusColor(status),
          shape: BoxShape.circle,
        ),
      ),
    ),
  );
}

/// Four slim segments: where the person is in the test.
class StepProgressBar extends StatelessWidget {
  const StepProgressBar({
    super.key,
    required this.current,
    required this.total,
    required this.label,
  });

  /// 1-based.
  final int current;
  final int total;

  /// The current step's name, for VoiceOver.
  final String label;

  @override
  Widget build(BuildContext context) {
    final d = Motion.of(context, Motion.base);
    return Semantics(
      container: true,
      label: 'Step $current of $total, $label',
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 1; i <= total; i++) ...[
            if (i > 1) const SizedBox(width: 6),
            Expanded(
              child: AnimatedContainer(
                duration: d,
                curve: Motion.enter,
                height: 4,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  color: i < current
                      ? AppColors.accent.withValues(alpha: 0.5)
                      : i == current
                      ? AppColors.accent
                      : AppColors.track,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The big live readout: battery voltage on an 8–16 V dial, the last
/// volt marked as a caution zone (over 15 V is over-charging).
class VoltageGauge extends StatelessWidget {
  const VoltageGauge({super.key, required this.volts, this.size = 220});

  final double? volts;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    // Its own element for VoiceOver: "Battery 12.6 V".
    container: true,
    child: ArcGauge(
      label: 'Battery',
      unit: 'V',
      min: 8,
      max: 16,
      value: volts,
      decimals: 1,
      size: size,
      unavailableText: 'Waiting for a reading',
      warnAbove: 15,
      majorTicks: 4,
      minorTicks: 3,
      tickLabel: (v) => '${v.round()}',
      live: true,
    ),
  );
}

/// Numbered instructions or next steps.
class NumberedList extends StatelessWidget {
  const NumberedList(this.items, {super.key});
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // One thing to do needs no number.
    if (items.length == 1) {
      return SizedBox(
        width: double.infinity,
        child: Text(
          items.single,
          style: text.bodyMedium?.copyWith(color: AppColors.body),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, item) in items.indexed) ...[
          if (i > 0) const SizedBox(height: Space.m),
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 26,
                  child: Text(
                    '${i + 1}',
                    style: text.bodyMedium?.copyWith(
                      color: AppColors.accent,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTheme.tabular,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    item,
                    style: text.bodyMedium?.copyWith(color: AppColors.body),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// A row of facts that wraps onto more lines when space runs out.
class FactChips extends StatelessWidget {
  const FactChips(this.chips, {super.key});
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: Space.s, runSpacing: Space.s, children: chips);
}

/// A quiet secondary action with a full 44-pt target.
class QuietButton extends StatelessWidget {
  const QuietButton({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      minimumSize: const Size(44, 48),
      foregroundColor: AppColors.body,
    ),
    child: Text(label, textAlign: TextAlign.center),
  );
}

/// Width for the live dial inside a card on this screen.
double gaugeSize(double available) => math.min(available, 236);

/// For [AnimatedSwitcher.layoutBuilder]: the cards cross-fade from the top
/// rather than centred on each other, so nothing shifts as one leaves.
Widget topAligned(Widget? current, List<Widget> previous) =>
    Stack(alignment: Alignment.topCenter, children: [...previous, ?current]);

/// Scrolls its child into view once, when it first appears, so a live
/// readout or a fresh result is never left below the fold on a small phone
/// or at large text. It moves only as far as needed (not at all when the
/// child is already in view), and jumps under Reduce Motion.
class ScrollIntoView extends StatefulWidget {
  const ScrollIntoView({super.key, required this.child});
  final Widget child;

  @override
  State<ScrollIntoView> createState() => _ScrollIntoViewState();
}

class _ScrollIntoViewState extends State<ScrollIntoView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: Motion.of(context, Motion.base),
        curve: Motion.enter,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Text is set above 150 %: side-by-side rows stack instead.
bool largeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 15;

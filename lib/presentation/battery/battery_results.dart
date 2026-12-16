import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../vehicle/battery/battery_assessment.dart';
import '../../vehicle/battery/battery_test_result.dart';
import '../../vehicle/battery/battery_thresholds.dart';
import '../widgets/design_system.dart';
import 'battery_step.dart';
import 'battery_widgets.dart';

/// A finished test: the verdict, each check, the starting dip, what to do
/// next and what a voltage test can't tell. Used straight after a test and
/// for saved results.
class BatteryResultView extends StatelessWidget {
  const BatteryResultView({
    super.key,
    required this.result,
    this.saveFailed = false,
  });

  final BatteryTestResult result;

  /// The result could not be kept on the phone (said calmly; sharing still
  /// works).
  final bool saveFailed;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final summary = BatteryAssessment.summarise(r);
    final crank = r.crank;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        Space.screen,
        Space.s,
        Space.screen,
        Space.xxl,
      ),
      children: [
        if (r.simulated) ...[
          const SimulatedBanner(),
          const SizedBox(height: Space.l),
        ],
        Reveal(
          child: _Hero(result: r, summary: summary),
        ),
        if (saveFailed) ...[
          const SizedBox(height: Space.l),
          const InfoNote(
            live: true,
            icon: Icons.error_outline_rounded,
            color: BrandColors.danger,
            text:
                'Couldn’t keep this result on your phone. You can still '
                'share it.',
          ),
        ],
        const SectionHeader(title: 'Checks'),
        Reveal(index: 1, child: _Checks(result: r)),
        if (crank != null && crank.trace.length > 1) ...[
          const SectionHeader(title: 'Starting dip'),
          Reveal(
            index: 2,
            child: MghCard(child: CrankTrace(reading: crank)),
          ),
        ],
        const SectionHeader(title: 'What to do next'),
        Reveal(
          index: 3,
          child: MghCard(child: NumberedList(summary.nextSteps)),
        ),
        if (summary.suggestJumpStarter) ...[
          const SizedBox(height: Space.m),
          const Reveal(index: 4, child: _JumpStarterNote()),
        ],
        const SizedBox(height: Space.xl),
        const InfoNote(text: BatteryAssessment.limits),
      ],
    );
  }
}

/// The result's headline with the estimated charge as a ring.
class _Hero extends StatelessWidget {
  const _Hero({required this.result, required this.summary});
  final BatteryTestResult result;
  final BatterySummary summary;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = result;
    final rest = r.resting;
    final band = rest == null ? null : ChargeBand.of(rest.volts);
    final percent = band?.percent;
    final ringColor = rest == null
        ? BrandColors.muted
        : batteryStatusColor(BatteryAssessment.resting(rest).status);
    final ring = ScoreRing(
      value: percent?.toDouble(),
      size: 88,
      color: ringColor,
      center: _RingCentre(percent: percent),
      semanticLabel: rest == null
          ? 'Charge not measured'
          : percent == null
          ? 'Charge not judged: the reading was high'
          : 'Estimated charge, about $percent percent',
    );
    final when = DateFormat('EEE d MMM yyyy, h:mm\u00a0a').format(r.testedAt);
    final car = r.vehicleName;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(summary.headline, style: text.titleLarge),
        ),
        const SizedBox(height: Space.xs),
        Text(
          car == null || car.isEmpty ? when : '$car · $when',
          style: text.bodySmall,
        ),
        if (r.simulated) ...[
          const SizedBox(height: Space.s),
          const Pill('Simulated', icon: Icons.science_outlined),
        ],
      ],
    );
    // Large text: the ring sits above the words rather than squeeze them.
    return MghCard(
      tone: CardTone.emphasis,
      child: largeText(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ring,
                const SizedBox(height: Space.l),
                words,
              ],
            )
          : Row(
              children: [
                ring,
                const SizedBox(width: Space.l + Space.xs),
                Expanded(child: words),
              ],
            ),
    );
  }
}

class _RingCentre extends StatelessWidget {
  const _RingCentre({required this.percent});
  final int? percent;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = percent;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: p == null ? '–' : '$p',
                  style: text.numeral(
                    24,
                    color: p == null ? BrandColors.muted : BrandColors.white,
                  ),
                ),
                if (p != null) TextSpan(text: '%', style: text.unit(12)),
              ],
            ),
          ),
          Text('charge', style: text.labelSmall?.copyWith(height: 1.1)),
        ],
      ),
    );
  }
}

/// Every check that was measured, with what it means.
class _Checks extends StatelessWidget {
  const _Checks({required this.result});
  final BatteryTestResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final rows = <Widget>[
      if (r.resting case final rest?)
        _CheckRow(
          label: BatteryAssessment.restingLabel,
          volts: rest.volts,
          verdict: BatteryAssessment.resting(rest),
        ),
      if (r.crank case final crank?)
        _CheckRow(
          label: BatteryAssessment.crankLabel,
          volts: crank.lowest,
          prefix: 'lowest',
          verdict: BatteryAssessment.crank(crank),
        ),
      if (r.charging case final idle?)
        _CheckRow(
          label: BatteryAssessment.chargingLabel,
          volts: idle.volts,
          verdict: BatteryAssessment.charging(idle),
        ),
      if (r.load case final loaded?)
        _CheckRow(
          label: BatteryAssessment.loadLabel,
          volts: loaded.volts,
          verdict: BatteryAssessment.load(loaded),
        ),
    ];
    return MghCard(
      padding: const EdgeInsets.symmetric(horizontal: Space.l),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.label,
    required this.volts,
    required this.verdict,
    this.prefix,
  });

  final String label;
  final double volts;
  final StepVerdict verdict;
  final String? prefix;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final name = Text(label, style: text.labelMedium);
    final value = VoltsText(volts, size: 20, prefix: prefix);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (largeText(context)) ...[
              name,
              value,
            ] else
              Row(
                children: [
                  Expanded(child: name),
                  const SizedBox(width: Space.m),
                  value,
                ],
              ),
            const SizedBox(height: Space.xs),
            Row(
              children: [
                StatusDot(verdict.status, size: 8),
                const SizedBox(width: Space.s),
                Expanded(child: Text(verdict.title, style: text.titleMedium)),
              ],
            ),
            const SizedBox(height: Space.xs),
            Text(verdict.detail, style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// The calm tie-in to the jump starter, shown when the battery looks low or
/// weak: no prices, no hard sell.
class _JumpStarterNote extends StatelessWidget {
  const _JumpStarterNote();

  @override
  Widget build(BuildContext context) {
    return MghCard(
      padding: const EdgeInsets.all(Space.l),
      child: Row(
        children: [
          const ExcludeSemantics(child: IqBadge()),
          const SizedBox(width: Space.m),
          Expanded(
            child: Text(
              BatteryAssessment.jumpStarterTip,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: BrandColors.lightGrey),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the share sheet with a plain-text copy of [result]. Nothing leaves
/// the phone unless the person picks somewhere to send it.
Future<void> shareBatteryResult(
  BuildContext buttonContext,
  BatteryTestResult result,
) async {
  final messenger = ScaffoldMessenger.maybeOf(buttonContext);
  final box = buttonContext.findRenderObject() as RenderBox?;
  final origin = box == null || !box.hasSize
      ? null
      : box.localToGlobal(Offset.zero) & box.size;
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: BatteryAssessment.shareText(result),
        subject: 'Battery & charging test',
        sharePositionOrigin: origin,
      ),
    );
  } catch (_) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Couldn’t open sharing just now.')),
    );
  }
}

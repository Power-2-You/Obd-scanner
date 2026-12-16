import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../vehicle/battery/battery_assessment.dart';
import '../../vehicle/battery/battery_test_controller.dart';
import '../../vehicle/battery/battery_thresholds.dart';
import '../widgets/design_system.dart';
import 'battery_widgets.dart';
import 'voltage_trace_chart.dart';

/// What each step says and asks for.
@immutable
class StepCopy {
  const StepCopy({
    required this.title,
    required this.short,
    required this.instructions,
    required this.action,
    required this.measuring,
    this.note,
    this.noteIcon = Icons.info_outline,
  });

  final String title;

  /// For the progress bar and VoiceOver.
  final String short;
  final List<String> instructions;

  /// The button that measures.
  final String action;

  /// Said while measuring.
  final String measuring;

  /// A tip or safety reminder under the instructions.
  final String? note;
  final IconData noteIcon;

  static StepCopy of(BatteryTestStep step) => switch (step) {
    BatteryTestStep.cranking => const StepCopy(
      title: 'Start the engine',
      short: 'Starting',
      instructions: [
        'With the engine off, sit in the driver’s seat with your foot on '
            'the brake, the gearbox in Park (P) or Neutral and the handbrake '
            'on.',
        'Tap the button below, then start the engine straight away. The '
            'scanner watches the voltage for up to 15 seconds.',
        'Leave the engine idling afterwards for the next check.',
      ],
      action: 'I’m starting the engine now',
      measuring: 'Start the engine now',
      note:
          'If the bonnet is open, keep hands, hair and loose clothing clear '
          'of the fan and belts.',
      noteIcon: Icons.back_hand_outlined,
    ),
    BatteryTestStep.charging => const StepCopy(
      title: 'Charging at idle',
      short: 'Charging',
      instructions: [
        'Leave the engine idling with the lights, fan and other accessories '
            'switched off.',
        'Stay parked with the handbrake on. This takes about 10 seconds.',
      ],
      action: 'Measure charging',
      measuring: 'Measuring – let the engine idle',
    ),
    BatteryTestStep.load => const StepCopy(
      title: 'Charging under load',
      short: 'Under load',
      instructions: [
        'With the engine idling, turn on the headlights, the heater fan on '
            'high and the rear demister.',
        'Then tap the button. This takes about 10 seconds.',
      ],
      action: 'They’re on – measure',
      measuring: 'Measuring – leave the lights, fan and demister on',
    ),
    _ => const StepCopy(
      title: 'Resting voltage',
      short: 'Resting voltage',
      instructions: [
        'Switch the engine and the ignition off – take the key out, or press '
            'the start button until the dashboard goes dark – and turn off '
            'the lights, radio and fan.',
        'Ideally the car has sat for a few hours. Within minutes of a drive '
            'a battery reads high (surface charge).',
      ],
      action: 'Engine’s off – measure',
      measuring: 'Measuring – keep everything switched off',
      note:
          'Just driven? Turn the headlights on for a minute, then off, and '
          'wait a minute before you measure.',
      noteIcon: Icons.lightbulb_outline_rounded,
    ),
  };

  /// What went wrong, and the way forward.
  static String issue(BatteryTestStep step, BatteryTestIssue issue) =>
      switch (issue) {
        BatteryTestIssue.engineRunning =>
          step == BatteryTestStep.cranking
              ? 'The engine seems to be running already, or a charger is '
                    'connected, so the starting dip couldn’t be measured. '
                    'Switch the engine off, unplug any charger, wait a moment '
                    'and try again – or skip this step.'
              : 'That’s higher than a battery at rest can read, so the engine '
                    'may be running or a charger connected. Switch the engine '
                    'off, unplug any charger, wait a minute and measure again.',
        BatteryTestIssue.engineNotRunning =>
          'The engine isn’t running. Start it, let it idle, then measure '
              'again.',
        BatteryTestIssue.noStartSeen =>
          'The scanner didn’t see the engine start. If it’s already running, '
              'switch it off first. Then tap the button just before you turn '
              'the key, and start straight away.',
        BatteryTestIssue.noReadings =>
          'Your scanner didn’t report a voltage. Check the IQ is plugged in '
              'firmly, then try again.',
        BatteryTestIssue.scannerLost =>
          'The scanner stopped answering, so the test stopped.',
      };
}

/// One measuring step: what to do, the live readout while measuring, then
/// what the reading means.
class BatteryStepView extends StatelessWidget {
  const BatteryStepView({super.key});

  @override
  Widget build(BuildContext context) {
    final (step, state, simulated, reading) = context
        .select<
          BatteryTestController,
          (BatteryTestStep, BatteryStepState, bool, StepReading?)
        >((c) => (c.step, c.state, c.isSimulated, _readingOf(c)));
    final copy = StepCopy.of(step);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        Space.screen,
        Space.s,
        Space.screen,
        Space.xxl,
      ),
      children: [
        if (simulated) ...[
          const SimulatedBanner(compact: true),
          const SizedBox(height: Space.l),
        ],
        _StepHeader(step: step, copy: copy),
        const SizedBox(height: Space.xl),
        AnimatedSwitcher(
          duration: Motion.of(context, Motion.base),
          switchInCurve: Motion.enter,
          layoutBuilder: topAligned,
          child: switch (state) {
            BatteryStepState.ready => _Instructions(
              key: ValueKey('ready-$step'),
              step: step,
              copy: copy,
              simulated: simulated,
            ),
            BatteryStepState.measuring => _LiveCard(
              key: ValueKey('live-$step'),
              copy: copy,
            ),
            BatteryStepState.done when reading != null => _StepResult(
              key: ValueKey(reading),
              reading: reading,
            ),
            _ => _Instructions(
              key: ValueKey('ready-$step'),
              step: step,
              copy: copy,
              simulated: simulated,
            ),
          },
        ),
      ],
    );
  }

  static StepReading? _readingOf(BatteryTestController c) => switch (c.step) {
    BatteryTestStep.resting => c.resting,
    BatteryTestStep.cranking => c.crank,
    BatteryTestStep.charging => c.charging,
    BatteryTestStep.load => c.load,
    _ => null,
  };
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.step, required this.copy});
  final BatteryTestStep step;
  final StepCopy copy;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final n = step.number ?? 1;
    final total = BatteryTestStep.measuring.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Text(
            step == BatteryTestStep.load
                ? 'Step $n of $total · optional'
                : 'Step $n of $total',
            style: text.labelMedium,
          ),
        ),
        const SizedBox(height: Space.s),
        StepProgressBar(current: n, total: total, label: copy.short),
        const SizedBox(height: Space.l),
        Semantics(
          header: true,
          child: Text(copy.title, style: text.headlineSmall),
        ),
      ],
    );
  }
}

class _Instructions extends StatelessWidget {
  const _Instructions({
    super.key,
    required this.step,
    required this.copy,
    required this.simulated,
  });

  final BatteryTestStep step;
  final StepCopy copy;
  final bool simulated;

  @override
  Widget build(BuildContext context) {
    final issue = context.select<BatteryTestController, BatteryTestIssue?>(
      (c) => c.issue,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (issue != null) ...[
          MghCard(
            tone: CardTone.raised,
            padding: const EdgeInsets.all(Space.l),
            child: InfoNote(
              live: true,
              icon: Icons.error_outline_rounded,
              color: BrandColors.caution,
              text: StepCopy.issue(step, issue),
            ),
          ),
          const SizedBox(height: Space.m),
        ],
        MghCard(child: NumberedList(copy.instructions)),
        if (copy.note != null) ...[
          const SizedBox(height: Space.l),
          InfoNote(icon: copy.noteIcon, text: copy.note!),
        ],
        if (simulated) ...[
          const SizedBox(height: Space.m),
          const InfoNote(
            icon: Icons.science_outlined,
            text:
                'In the demo, the simulated car does this for you when you '
                'tap.',
          ),
        ],
      ],
    );
  }
}

/// The big live readout while a step measures. It rebuilds with every
/// reading, so it is kept apart from the rest of the screen.
class _LiveCard extends StatelessWidget {
  const _LiveCard({super.key, required this.copy});
  final StepCopy copy;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<BatteryTestController>();
    final text = Theme.of(context).textTheme;
    final step = c.step;
    final cranking = step == BatteryTestStep.cranking;
    final left = c.window - c.elapsed;
    final seconds = (left.inMilliseconds / 1000).ceil().clamp(0, 999);
    final status = !cranking
        ? copy.measuring
        : c.startedAt != null
        ? 'Engine started – watching it settle'
        : c.confirmingStart
        ? 'Checking with the car whether the engine is running…'
        : copy.measuring;
    final module = c.moduleVolts;
    return MghCard(
      tone: CardTone.emphasis,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const LiveDot(),
              const SizedBox(width: Space.s),
              Expanded(
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(
                    status,
                    style: text.titleSmall?.copyWith(color: BrandColors.white),
                  ),
                ),
              ),
              // Asking the car takes as long as it takes: no countdown.
              if (!c.confirmingStart) ...[
                const SizedBox(width: Space.s),
                Text(
                  '$seconds s',
                  semanticsLabel: '$seconds seconds left',
                  style: text.labelMedium?.copyWith(
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: Space.m),
          ScrollIntoView(
            child: LayoutBuilder(
              builder: (_, box) => Center(
                child: VoltageGauge(
                  volts: c.latestVolts,
                  size: gaugeSize(box.maxWidth),
                ),
              ),
            ),
          ),
          if (step != BatteryTestStep.resting) ...[
            const SizedBox(height: Space.m),
            VoltageTraceChart(
              samples: c.samples,
              span: c.window,
              live: true,
              minY: cranking ? 8 : 12,
              maxY: 16,
              reference: cranking ? BatteryThresholds.crankGood : null,
              typical: cranking
                  ? null
                  : const TypicalBand(
                      BatteryThresholds.chargingMin,
                      BatteryThresholds.chargingMax,
                    ),
              semanticLabel: _liveSummary(c),
            ),
          ],
          if ((cranking && c.lowest != null) || module != null) ...[
            const SizedBox(height: Space.m),
            FactChips([
              if (cranking && c.lowest != null)
                StatChip(
                  value: c.lowest!.toStringAsFixed(1),
                  unit: 'V',
                  label: 'Lowest so far',
                ),
              if (module != null)
                StatChip(
                  value: roundVolts(module).toStringAsFixed(1),
                  unit: 'V',
                  label: 'Engine computer',
                ),
            ]),
          ],
        ],
      ),
    );
  }

  static String _liveSummary(BatteryTestController c) {
    final v = c.latestVolts;
    final now = v == null ? 'No reading yet.' : 'Now ${formatVolts(v)}.';
    final low = c.step == BatteryTestStep.cranking && c.lowest != null
        ? ' Lowest so far ${formatVolts(c.lowest!)}.'
        : '';
    return 'Battery voltage during this step. $now$low';
  }
}

/// What the step's reading means, right after it is taken. Built from the
/// reading itself, so it stays put while it fades out.
class _StepResult extends StatelessWidget {
  const _StepResult({super.key, required this.reading});

  final StepReading reading;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = reading;
    final (volts, verdict) = switch (r) {
      RestingReading() => (r.volts, BatteryAssessment.resting(r)),
      CrankReading() => (r.lowest, BatteryAssessment.crank(r)),
      ChargingReading() => (r.volts, BatteryAssessment.charging(r)),
      LoadReading() => (r.volts, BatteryAssessment.load(r)),
    };
    final title = Row(
      children: [
        StatusDot(verdict.status),
        const SizedBox(width: Space.m),
        Expanded(child: Text(verdict.title, style: text.titleLarge)),
      ],
    );
    final value = VoltsText(
      volts,
      size: 28,
      prefix: r is CrankReading ? 'lowest' : null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MghCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScrollIntoView(
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: MergeSemantics(
                    // Large text: the value goes under the verdict rather than
                    // squeeze it.
                    child: largeText(context)
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              title,
                              const SizedBox(height: Space.xs),
                              value,
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: title),
                              const SizedBox(width: Space.m),
                              value,
                            ],
                          ),
                  ),
                ),
              ),
              const SizedBox(height: Space.m),
              Text(
                verdict.detail,
                style: text.bodyMedium?.copyWith(color: BrandColors.lightGrey),
              ),
              if (r is CrankReading) ...[
                const SizedBox(height: Space.l),
                CrankTrace(reading: r),
              ],
              if (r is ChargingReading && r.moduleVolts != null) ...[
                const SizedBox(height: Space.l),
                FactChips([
                  if (r.portVolts != null)
                    StatChip(
                      value: r.portVolts!.toStringAsFixed(1),
                      unit: 'V',
                      label: 'At the port',
                    ),
                  StatChip(
                    value: r.moduleVolts!.toStringAsFixed(1),
                    unit: 'V',
                    label: 'Engine computer',
                  ),
                ]),
              ],
            ],
          ),
        ),
        if (r is LoadReading) ...[
          const SizedBox(height: Space.l),
          const InfoNote(
            icon: Icons.lightbulb_outline_rounded,
            text: 'You can switch the lights, fan and demister off now.',
          ),
        ],
      ],
    );
  }
}

/// "12.6 V" with the number leading.
class VoltsText extends StatelessWidget {
  const VoltsText(this.volts, {super.key, this.size = 22, this.prefix});
  final double volts;
  final double size;

  /// A quiet word before the number, e.g. "lowest".
  final String? prefix;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Text.rich(
      TextSpan(
        children: [
          if (prefix != null)
            TextSpan(text: '$prefix ', style: text.unit(size * 0.46)),
          TextSpan(
            text: roundVolts(volts).toStringAsFixed(1),
            style: text.numeral(size),
          ),
          TextSpan(text: ' V', style: text.unit(size * 0.5)),
        ],
      ),
      textAlign: TextAlign.end,
    );
  }
}

/// The starting dip: the readings, the lowest marked against the typical
/// 10 V, and the facts underneath.
class CrankTrace extends StatelessWidget {
  const CrankTrace({super.key, required this.reading});
  final CrankReading reading;

  @override
  Widget build(BuildContext context) {
    final r = reading;
    final trace = r.trace;
    final end = trace.isEmpty ? Duration.zero : trace.last.at;
    // The axis runs to the next whole second after the last reading.
    final span = Duration(
      seconds: (end.inMilliseconds / 1000).ceil().clamp(3, 15),
    );
    final crankTime = r.crankTime;
    final spoken = [
      'Battery voltage while starting.',
      if (r.before != null) 'Before starting ${formatVolts(r.before!)}.',
      'Lowest ${formatVolts(r.lowest)}.',
      if (crankTime != null)
        'Started after about ${_seconds(crankTime)} seconds.',
    ].join(' ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (trace.length > 1)
          VoltageTraceChart(
            samples: trace,
            span: span,
            markLowest: true,
            reference: BatteryThresholds.crankGood,
            semanticLabel: spoken,
          ),
        const SizedBox(height: Space.m),
        ExcludeSemantics(
          excluding: trace.length > 1,
          child: FactChips([
            if (r.before != null)
              StatChip(
                value: r.before!.toStringAsFixed(1),
                unit: 'V',
                label: 'Before starting',
              ),
            StatChip(
              value: r.lowest.toStringAsFixed(1),
              unit: 'V',
              label: 'Lowest',
              status: switch (BatteryAssessment.crank(r).status) {
                BatteryStatus.caution => BrandColors.caution,
                BatteryStatus.alert => BrandColors.danger,
                _ => null,
              },
            ),
            if (crankTime != null)
              StatChip(
                value: _seconds(crankTime),
                unit: 's',
                label: 'Time to start',
              ),
          ]),
        ),
      ],
    );
  }

  static String _seconds(Duration d) =>
      (d.inMilliseconds / 1000).toStringAsFixed(1);
}

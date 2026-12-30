import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../mechanic/current_monitor.dart';
import '../../mechanic/mechanic_guide.dart';
import '../../device/connection_controller.dart';
import '../../dtc/dtc_guidance.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../obd/live_data_controller.dart';
import '../../vehicle/vehicle_repository.dart';
import '../connect/connect_screen.dart';
import '../faults/fault_code_tile.dart';
import '../faults/fault_widgets.dart';
import '../widgets/design_system.dart';
import 'guide_answer_view.dart';

/// What's wrong, then the questions a person asks about it, each opening in
/// place. Every answer is worked out on the phone from the current scan and
/// readings: it works offline, sends nothing, and is general information,
/// not a diagnosis. Until there is a scan it offers the one next step.
///
/// Rebuilds when a scan, the connection or the vehicle changes, and when
/// something it would say about the live readings changes, not on every
/// polling cycle.
class MechanicGuideView extends StatelessWidget {
  const MechanicGuideView({
    super.key,
    required this.open,
    required this.onToggle,
    this.focusCode,
  });

  /// Questions whose answers are showing.
  final Set<GuideQuestion> open;
  final ValueChanged<GuideQuestion> onToggle;

  /// A code the person asked about elsewhere; it is explained first.
  final String? focusCode;

  /// The questions worth asking now. Before a scan most would only answer
  /// "scan first", which the page already says.
  static List<GuideQuestion> questions(GuideFacts f) => [
    for (final q in GuideQuestion.values)
      if (!f.scanning &&
          switch (q) {
            GuideQuestion.safety => true,
            GuideQuestion.checkFirst || GuideQuestion.cost => f.scanned,
            // With no codes to list, the top of the page is this answer.
            GuideQuestion.codes => f.codesKnown && f.allCodes.isNotEmpty,
            GuideQuestion.readiness => f.scanned || f.monitor != null,
            GuideQuestion.readings => f.scanned || f.readings.isNotEmpty,
          })
        q,
  ];

  @override
  Widget build(BuildContext context) {
    final connection = context.watch<ConnectionController>();
    final faults = context.watch<FaultScanController>();
    final vehicle = context.watch<VehicleRepository>().active;
    context.select<LiveDataController, String>(GuideFacts.liveDigest);
    // Live data read after the scan takes over the light and readiness.
    context.select<LiveDataController, bool>(
      (l) => CurrentMonitor.of(faults, l).live,
    );
    final facts = GuideFacts.capture(
      connection: connection,
      faults: faults,
      live: context.read<LiveDataController>(),
      vehicleName: vehicle?.displayName,
    );
    final asked = questions(facts);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (facts.scanned && !facts.scanning)
          _Finding(facts: facts, faults: faults, focusCode: focusCode)
        else
          _NextStep(facts: facts, connection: connection, faults: faults),
        if (faults.error != null) ...[
          const SizedBox(height: Space.l),
          InfoNote(
            text: faults.error!,
            icon: Icons.error_outline,
            color: AppColors.danger,
            live: true,
          ),
        ],
        const SizedBox(height: Space.xl),
        if (asked.isNotEmpty) ...[
          MghCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, q) in asked.indexed) ...[
                  if (i > 0)
                    const Divider(height: 1, thickness: 1, indent: Space.l),
                  _Question(
                    answer: MechanicGuide.answer(
                      q,
                      facts,
                      focusCode: focusCode,
                    ),
                    open: open.contains(q),
                    onToggle: () => onToggle(q),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: Space.l),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            MechanicGuide.disclaimer,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Before there is a scan: the one thing to do next.
class _NextStep extends StatelessWidget {
  const _NextStep({
    required this.facts,
    required this.connection,
    required this.faults,
  });

  final GuideFacts facts;
  final ConnectionController connection;
  final FaultScanController faults;

  @override
  Widget build(BuildContext context) {
    final c = connection;
    final t = Theme.of(context).textTheme;
    void connect() => ConnectScreen.open(context);
    final (
      String title,
      String message,
      String? action,
      VoidCallback? run,
    ) = facts.scanning
        ? (
            'Reading codes…',
            'This takes a few seconds. Keep the ignition on.',
            null,
            null,
          )
        : c.isReady
        ? (
            'Scan your car first',
            'The answers come from the codes your car has stored. Turn the '
                'ignition on. The engine can stay off.',
            'Scan for codes',
            faults.scan,
          )
        : c.isBusy
        ? (
            c.statusLabel,
            'You can scan for codes once your scanner is connected.',
            'View progress',
            connect,
          )
        : c.phase == ConnectionPhase.noVehicle
        ? (
            'Turn the ignition on',
            'Your scanner is connected, but the car isn’t answering. The '
                'engine doesn’t need to be running.',
            'View connection',
            connect,
          )
        : (
            'Find out what’s wrong',
            'Connect your OBD2 scanner and read the codes. You’ll see what '
                'they mean, what to check first and whether it’s safe to '
                'drive.',
            'Connect scanner',
            connect,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          container: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: t.headlineLarge),
              ),
              const SizedBox(height: Space.s),
              Text(message, style: t.bodyLarge),
            ],
          ),
        ),
        const SizedBox(height: Space.xl),
        if (facts.scanning)
          const ExcludeSemantics(child: LinearProgressIndicator())
        else if (action != null)
          FilledButton(onPressed: run, child: Text(action)),
      ],
    );
  }
}

/// After a scan: the code to deal with first, or plainly that there is none
/// (or that it isn't known).
class _Finding extends StatelessWidget {
  const _Finding({
    required this.facts,
    required this.faults,
    required this.focusCode,
  });

  final GuideFacts facts;
  final FaultScanController faults;
  final String? focusCode;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final f = facts;
    final count = f.allCodes.length;
    final lead = f.codesKnown
        ? MechanicGuide.leadCode(f, focusCode: focusCode)
        : null;
    final at = f.scannedAt;
    final status = [
      if (lead != null && count > 1) '1 of $count codes',
      if (f.milOn case final on?)
        on ? 'Check-engine light on' : 'Check-engine light off',
      if (at != null) 'Scanned ${DateFormat('h:mm\u00a0a, d MMM').format(at)}',
    ].join('. ');
    final line = Text(
      status,
      style: t.bodyMedium?.copyWith(color: AppColors.muted),
    );
    final answer = MechanicGuide.answer(
      GuideQuestion.codes,
      f,
      focusCode: focusCode,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lead != null) ...[
          Semantics(
            header: true,
            child: Text(
              lead.code,
              style: t.displayLarge?.copyWith(fontFeatures: AppTheme.tabular),
            ),
          ),
          const SizedBox(height: 2),
          Text(FaultCodeTile.describe(lead), style: t.titleLarge),
          const SizedBox(height: Space.s),
          UrgencyLabel(DtcGuidance.forCode(lead).level, size: 15),
          const SizedBox(height: Space.s),
          if (status.isNotEmpty) line,
          // The light or the code count changed since: the scan is out of
          // date, and the answers below say so too.
          if (f.changedSinceScan && f.crossChecks.isNotEmpty) ...[
            const SizedBox(height: Space.l),
            InfoNote(
              text: f.crossChecks.first,
              icon: Icons.report_gmailerrorred_outlined,
              color: AppColors.caution,
            ),
          ],
        ] else ...[
          Semantics(
            header: true,
            child: Text(answer.headline, style: t.headlineLarge),
          ),
          const SizedBox(height: Space.xs),
          if (status.isNotEmpty) line,
          const SizedBox(height: Space.m),
          GuideAnswerView(answer: answer, brief: true),
        ],
        if (f.connected &&
            (!f.codesKnown || f.changedSinceScan || answer.actions.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: Space.l),
            child: FilledButton(
              onPressed: faults.scan,
              child: const Text('Scan again'),
            ),
          ),
        if (!f.connected) ...[
          const SizedBox(height: Space.s),
          Text(
            'Your scanner isn’t connected, so this is from your last scan.',
            style: t.bodyMedium?.copyWith(color: AppColors.muted),
          ),
        ],
      ],
    );
  }
}

/// One question. Tap to show or hide its answer; the verdict is always
/// visible, so the page reads like a summary before anything is opened.
class _Question extends StatelessWidget {
  const _Question({
    required this.answer,
    required this.open,
    required this.onToggle,
  });

  final GuideAnswer answer;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final duration = Motion.of(context, Motion.base);
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Semantics(
              button: true,
              expanded: open,
              onTapHint: open ? 'hide the answer' : 'show the answer',
              child: InkWell(
                onTap: () {
                  Haptics.tap();
                  onToggle();
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, 14, Space.m, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              answer.question.text,
                              style: t.titleLarge?.copyWith(fontSize: 19),
                            ),
                            const SizedBox(height: 2),
                            GuideVerdict(
                              tone: answer.tone,
                              text: answer.headline,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.s),
                      AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: duration,
                        curve: Motion.glide,
                        child: const Icon(
                          Icons.expand_more_rounded,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: duration,
            curve: Motion.enter,
            alignment: Alignment.topCenter,
            child: open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.l,
                      0,
                      Space.l,
                      Space.screen,
                    ),
                    child: GuideAnswerView(answer: answer),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

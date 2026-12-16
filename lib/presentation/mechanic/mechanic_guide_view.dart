import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../mechanic/current_monitor.dart';
import '../../mechanic/mechanic_guide.dart';
import '../../device/connection_controller.dart';
import '../../dtc/dtc_guidance.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/metric_catalog.dart' as catalog;
import '../../vehicle/vehicle_repository.dart';
import '../connect/connect_screen.dart';
import '../widgets/design_system.dart';
import 'guide_answer_view.dart';

/// The built-in mechanic guide: what it is working from, and the questions
/// it answers, each opening in place. Every answer is worked out on the
/// phone from the current scan and readings – it works offline, sends
/// nothing, and is labelled as general information, not a diagnosis.
///
/// Rebuilds when a scan, the connection or the vehicle changes, and when
/// something it would say about the live readings changes – not on every
/// polling cycle.
class MechanicGuideView extends StatelessWidget {
  const MechanicGuideView({
    super.key,
    required this.open,
    required this.onToggle,
    this.focusCode,
    this.keyFor,
  });

  /// Questions whose answers are showing.
  final Set<GuideQuestion> open;
  final ValueChanged<GuideQuestion> onToggle;

  /// A code the person asked about elsewhere; it is explained first.
  final String? focusCode;

  /// Keys for the question cards, so a parent can scroll to one.
  final GlobalKey Function(GuideQuestion question)? keyFor;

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
    final answers = MechanicGuide.answerAll(facts, focusCode: focusCode);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (facts.simulated) ...[
          const SimulatedBanner(),
          const SizedBox(height: Space.m),
        ],
        _SummaryCard(facts: facts, connection: connection, faults: faults),
        if (faults.error != null) ...[
          const SizedBox(height: Space.m),
          InfoNote(
            text: faults.error!,
            icon: Icons.error_outline,
            color: BrandColors.danger,
            live: true,
          ),
        ],
        const SectionHeader(title: 'Ask the guide'),
        for (final (i, a) in answers.indexed) ...[
          if (i > 0) const SizedBox(height: Space.m),
          _QuestionCard(
            key: keyFor?.call(a.question),
            answer: a,
            open: open.contains(a.question),
            onToggle: () => onToggle(a.question),
          ),
        ],
        const SizedBox(height: Space.xl),
        const InfoNote(
          text: MechanicGuide.disclaimer,
          icon: Icons.menu_book_outlined,
        ),
      ],
    );
  }
}

/// The page's one emphasis card: what the guide is working from, and the
/// one thing to do next (connect, scan) when it needs more.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.facts,
    required this.connection,
    required this.faults,
  });

  final GuideFacts facts;
  final ConnectionController connection;
  final FaultScanController faults;

  @override
  Widget build(BuildContext context) {
    final f = facts;
    final c = connection;
    if (f.scanning) {
      return const _Panel(
        title: 'Reading your codes…',
        message: 'This takes a few seconds. Keep the ignition on.',
        live: true,
      );
    }
    if (f.scanned) return _ScanFacts(facts: f, connection: c, faults: faults);
    if (c.isReady) {
      return _Panel(
        title: 'Scan for codes',
        message:
            'The guide answers from what your car reports. Scanning only '
            'reads – nothing in your car is changed. The ignition needs to be '
            'on; the engine doesn’t need to be running.',
        action: FilledButton.icon(
          onPressed: faults.scan,
          icon: const Icon(Icons.search_rounded),
          label: const Text('Scan for codes'),
        ),
      );
    }
    if (c.isBusy) {
      return _Panel(
        title: c.statusLabel,
        message: 'The guide can answer once your scanner is connected.',
        action: OutlinedButton(
          onPressed: () => ConnectScreen.open(context),
          child: const Text('View progress'),
        ),
        live: true,
      );
    }
    if (c.phase == ConnectionPhase.noVehicle) {
      return _Panel(
        title: 'Turn the ignition on',
        message:
            'Your scanner is connected, but the car isn’t answering. Turn the '
            'ignition on – the engine doesn’t need to be running.',
        action: OutlinedButton(
          onPressed: () => ConnectScreen.open(context),
          child: const Text('View connection'),
        ),
      );
    }
    return _Panel(
      title: 'Get answers about your car',
      message:
          'Connect your IQ and scan for codes. The guide then explains them in '
          'plain English – what they mean, what to check first and whether '
          'it’s safe to drive. It works on your phone and sends nothing.',
      action: FilledButton(
        onPressed: () => ConnectScreen.open(context),
        child: const Text('Connect My IQ'),
      ),
      secondary: TextButton(
        onPressed: () => ConnectScreen.open(context, openDemo: true),
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44)),
        child: const Text('Try the demo IQ'),
      ),
    );
  }
}

/// Title, one sentence and the next step, on the emphasis surface.
class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.message,
    this.action,
    this.secondary,
    this.live = false,
  });

  final String title;
  final String message;
  final Widget? action;
  final Widget? secondary;

  /// Announce changes (progress) to a screen reader.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(title, style: t.titleLarge)),
        const SizedBox(height: Space.s),
        Text(
          message,
          style: t.bodyMedium?.copyWith(color: BrandColors.muted, height: 1.45),
        ),
      ],
    );
    return MghCard(
      tone: CardTone.emphasis,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          live
              ? Semantics(liveRegion: true, container: true, child: text)
              : text,
          if (action != null) ...[const SizedBox(height: Space.xl), action!],
          if (secondary != null) ...[
            const SizedBox(height: Space.xs),
            secondary!,
          ],
        ],
      ),
    );
  }
}

/// After a scan: the facts the answers are based on, at a glance.
class _ScanFacts extends StatelessWidget {
  const _ScanFacts({
    required this.facts,
    required this.connection,
    required this.faults,
  });

  final GuideFacts facts;
  final ConnectionController connection;
  final FaultScanController faults;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final f = facts;
    // Every code the car keeps, permanent ones too – as the Faults tab
    // counts them.
    final codes = f.allCodes;
    final worst = codes.isEmpty
        ? null
        : codes
              .map((c) => DtcGuidance.forCode(c).level)
              .reduce((a, b) => a.index >= b.index ? a : b);
    final m = f.monitor;
    final tests = m?.supportedMonitors ?? const [];
    final judged = f.readings.where((r) => r.judged).toList();
    final outside = judged.where((r) => r.outsideTypical).toList();
    final alert = outside.any((r) => r.status == catalog.MetricStatus.alert);
    final at = f.scannedAt;
    final when = at == null
        ? null
        : DateFormat('h:mm\u00a0a, d MMM').format(at);
    final subtitle = [?f.vehicleName, ?when].join(' · ');

    return MghCard(
      tone: CardTone.emphasis,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('Your scan', style: t.titleLarge),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: Space.xs),
            Text(subtitle, style: t.bodySmall),
          ],
          const SizedBox(height: Space.l),
          // An even grid, as the report shows the same facts.
          StatChipGrid(
            chips: [
              StatChip(
                value: f.codesKnown ? '${codes.length}' : '—',
                label: codes.length == 1 ? 'Fault code' : 'Fault codes',
                icon: Icons.warning_amber_rounded,
                status: worst == null
                    ? null
                    : switch (worst) {
                        GuidanceLevel.checkSoon => BrandColors.yellow,
                        GuidanceLevel.inspectPromptly => BrandColors.caution,
                        GuidanceLevel.stopAndInspect => BrandColors.danger,
                      },
              ),
              StatChip(
                value: switch (f.milOn) {
                  null => '—',
                  true => 'On',
                  false => 'Off',
                },
                label: 'Check-engine light',
                icon: Icons.lightbulb_outline_rounded,
                status: f.milOn == true ? BrandColors.danger : null,
              ),
              StatChip(
                value: m != null && m.hasReadiness && tests.isNotEmpty
                    ? '${m.readyCount}/${tests.length}'
                    : '—',
                label: 'Tests ready',
                icon: Icons.fact_check_outlined,
              ),
              StatChip(
                value: judged.isEmpty ? '—' : '${outside.length}',
                label: outside.length == 1
                    ? 'Reading to note'
                    : 'Readings to note',
                icon: Icons.speed_rounded,
                status: outside.isEmpty
                    ? null
                    : (alert ? BrandColors.danger : BrandColors.caution),
              ),
            ],
          ),
          // The light or the code count changed since: the scan is out of
          // date, and the answers below say so too.
          if (f.changedSinceScan && f.crossChecks.isNotEmpty) ...[
            const SizedBox(height: Space.l),
            InfoNote(
              text: f.crossChecks.first,
              icon: Icons.report_gmailerrorred_outlined,
              color: BrandColors.caution,
            ),
          ],
          const SizedBox(height: Space.m),
          if (connection.isReady)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                  minimumSize: const Size(44, 44),
                ),
                onPressed: faults.scan,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Scan again'),
              ),
            )
          else
            Text(
              'Your scanner isn’t connected, so the answers use this scan.',
              style: t.bodySmall,
            ),
        ],
      ),
    );
  }
}

/// One question. Tap to show or hide its answer; the verdict is always
/// visible, so the page reads like a summary before anything is opened.
class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    super.key,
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
    return MghCard(
      padding: EdgeInsets.zero,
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
                  padding: const EdgeInsets.fromLTRB(
                    Space.screen,
                    Space.l,
                    Space.m,
                    Space.l,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              answer.question.text,
                              style: t.titleMedium?.copyWith(height: 1.3),
                            ),
                            const SizedBox(height: Space.xs + 2),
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
                          color: BrandColors.muted,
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
                      Space.screen,
                      0,
                      Space.screen,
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

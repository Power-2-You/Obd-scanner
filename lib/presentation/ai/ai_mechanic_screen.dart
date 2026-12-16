import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ai/ai_mechanic_controller.dart';
import '../../ai/ai_models.dart';
import '../../ai/mechanic_guide.dart';
import '../../core/config/app_config.dart';
import '../../core/settings/settings_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../device/connection_controller.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../history/report_builder.dart';
import '../../obd/live_data_controller.dart';
import '../../vehicle/vehicle_repository.dart';
import '../account/account_screen.dart';
import '../home/home_shell.dart';
import '../motion/motion.dart';
import '../motion/reveal.dart';
import '../motion/shimmer.dart';
import '../report/report_screen.dart';
import '../widgets/common.dart';
import '../widgets/connection_pill.dart';
import '../widgets/filter_chips.dart';
import '../widgets/haptics.dart';
import '../widgets/tab_header.dart';
import 'mechanic_guide_view.dart';

const _body = TextStyle(
  fontSize: 15,
  height: 1.45,
  color: BrandColors.lightGrey,
);
const _bodyMuted = TextStyle(
  fontSize: 14,
  height: 1.45,
  color: BrandColors.muted,
);
const _caption = TextStyle(
  fontSize: 12.5,
  height: 1.4,
  color: BrandColors.muted,
);

/// What the tab is showing: the AI conversation, or the built-in guide.
enum _Mode { ai, guide }

/// The AI Mechanic tab. With an AI proxy configured it offers both the AI
/// conversation and the built-in guide; without one it is the built-in
/// guide alone, which works offline from the scan and the app's own
/// knowledge.
class AiMechanicScreen extends StatefulWidget {
  const AiMechanicScreen({super.key});

  @override
  State<AiMechanicScreen> createState() => _AiMechanicScreenState();
}

class _AiMechanicScreenState extends State<AiMechanicScreen> {
  final _input = TextEditingController();
  final _keys = <AiExchange, GlobalKey>{};
  final _guideKeys = {for (final q in GuideQuestion.values) q: GlobalKey()};
  final _open = <GuideQuestion>{};

  /// Chosen with the mode chips; only used when the AI is configured.
  _Mode _chosen = _Mode.ai;

  /// A code asked about from another screen, explained first by the guide.
  String? _focusCode;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  DiagnosticContext _context() {
    final report = ReportBuilder.snapshot(
      connection: context.read<ConnectionController>(),
      faults: context.read<FaultScanController>(),
      live: context.read<LiveDataController>(),
      vehicle: context.read<VehicleRepository>().active,
    );
    return ReportBuilder.contextFor(report);
  }

  /// Shown once, before the first question: the answer comes from a
  /// third-party AI service, so say plainly what goes to it.
  Future<bool?> _confirmDisclosure() => showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          0,
          Space.screen,
          Space.l,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Before you ask', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: Space.s),
            const Text(
              'The AI mechanic is powered by a third-party AI service. To '
              'answer, the app sends it your question and the chat so far, '
              'your vehicle\'s make, model, year and engine, and the fault '
              'codes and readings from your last scan.',
              style: _bodyMuted,
            ),
            const SizedBox(height: Space.s),
            const Text(
              'Your VIN, name and email are never sent. Please keep personal '
              'details out of your questions.',
              style: _bodyMuted,
            ),
            const SizedBox(height: Space.l),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continue'),
            ),
            const SizedBox(height: Space.s),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
                foregroundColor: BrandColors.muted,
              ),
              child: const Text('Not now'),
            ),
            Center(
              child: TextButton(
                onPressed: () => launchUrl(
                  Uri.parse(AppConfig.privacyPolicyUrl),
                  mode: LaunchMode.externalApplication,
                ),
                style: TextButton.styleFrom(
                  foregroundColor: BrandColors.muted,
                  minimumSize: const Size(44, 44),
                ),
                child: const Text('Privacy policy'),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _ask(String q) async {
    final settings = context.read<SettingsRepository>();
    if (!settings.aiDisclosureAccepted) {
      final agreed = await _confirmDisclosure();
      if (agreed != true || !mounted) return;
      await settings.acceptAiDisclosure();
      if (!mounted) return;
    }
    final ai = context.read<AiMechanicController>();
    Haptics.tap();
    _input.clear();
    FocusScope.of(context).unfocus();
    final answered = ai.ask(q, _context());
    _showLatest();
    await answered;
    _showLatest();
  }

  /// Brings the newest question to the top so its answer is read from the
  /// start rather than from the end.
  void _showLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final exchanges = context.read<AiMechanicController>().exchanges;
      if (exchanges.isEmpty) return;
      final target = _keys[exchanges.last]?.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0,
        duration: Motion.reduced(context) ? Duration.zero : Motion.base,
        curve: Motion.enter,
      );
    });
  }

  void _toggle(GuideQuestion q) {
    setState(() {
      if (!_open.remove(q)) _open.add(q);
    });
  }

  /// A question passed from another screen (e.g. "What does P0301 mean…")
  /// when there is no AI to put it to: open the guide's answers about codes,
  /// with that code first, and bring them into view.
  void _answerInGuide(String draft) {
    _focusCode = MechanicGuide.codeIn(draft);
    _open
      ..add(GuideQuestion.codes)
      ..add(GuideQuestion.checkFirst);
    _chosen = _Mode.guide;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _guideKeys[GuideQuestion.codes]!.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.05,
        duration: Motion.of(context, Motion.base),
        curve: Motion.enter,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final ai = context.watch<AiMechanicController>();
    final configured = ai.isConfigured;
    final draft = ai.takeDraft();
    if (draft != null) {
      if (configured) {
        _input.text = draft;
        _chosen = _Mode.ai;
      } else {
        _answerInGuide(draft);
      }
    }
    final mode = configured ? _chosen : _Mode.guide;
    final exchanges = ai.exchanges;
    _keys.removeWhere((ex, _) => !exchanges.contains(ex));
    // The tab bar may float over the page (Scaffold.extendBody); this is the
    // room it takes, or zero when it does not.
    final barInset = MediaQuery.paddingOf(context).bottom;

    final top = <Widget>[
      Padding(
        padding: TabHeader.margin,
        child: TabHeader(
          title: configured ? 'AI Mechanic' : 'Mechanic guide',
          subtitle: configured
              ? 'Ask about your scan in plain English.'
              : 'Plain-English answers from your scan.',
          actions: const [ConnectionPill(), AccountButton()],
        ),
      ),
      if (configured) ...[
        const SizedBox(height: Space.l),
        FilterChips<_Mode>(
          options: const [
            FilterOption(
              _Mode.ai,
              'AI mechanic',
              icon: Icons.auto_awesome_outlined,
            ),
            FilterOption(
              _Mode.guide,
              'Built-in guide',
              icon: Icons.menu_book_outlined,
            ),
          ],
          selected: mode,
          onSelected: (m) => setState(() => _chosen = m),
        ),
      ],
      const SizedBox(height: Space.xl),
    ];

    if (mode == _Mode.guide) {
      return SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: Space.xl + barInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...top,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.screen),
                child: MechanicGuideView(
                  open: _open,
                  onToggle: _toggle,
                  focusCode: _focusCode,
                  keyFor: (q) => _guideKeys[q]!,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.only(bottom: Space.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...top,
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.screen,
                    ),
                    child: _Conversation(
                      busy: ai.busy,
                      exchanges: exchanges,
                      onAsk: _ask,
                      onClear: ai.clear,
                      keyFor: (ex) => _keys.putIfAbsent(ex, GlobalKey.new),
                    ),
                  ),
                ],
              ),
            ),
          ),
          _Composer(
            controller: _input,
            enabled: !ai.busy,
            onSend: _ask,
            bottomInset: barInset,
          ),
        ],
      ),
    );
  }
}

/// The AI conversation: suggestions and what the AI will see before the
/// first question, then each question with its answer.
class _Conversation extends StatelessWidget {
  const _Conversation({
    required this.busy,
    required this.exchanges,
    required this.onAsk,
    required this.onClear,
    required this.keyFor,
  });

  final bool busy;
  final List<AiExchange> exchanges;
  final ValueChanged<String> onAsk;

  /// Starts the conversation again.
  final VoidCallback onClear;
  final GlobalKey Function(AiExchange exchange) keyFor;

  @override
  Widget build(BuildContext context) {
    // What the AI will see changes with the scan and the chosen vehicle.
    context.watch<FaultScanController>();
    final vehicle = context.watch<VehicleRepository>().active;
    final ctx = ReportBuilder.contextFor(
      ReportBuilder.snapshot(
        connection: context.read<ConnectionController>(),
        faults: context.read<FaultScanController>(),
        live: context.read<LiveDataController>(),
        vehicle: vehicle,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (exchanges.isNotEmpty)
          _ContextLine(ctx: ctx, onClear: onClear)
        else ...[
          _Suggestions(enabled: !busy, onPick: onAsk),
          const SizedBox(height: Space.xl),
          _ContextCard(ctx: ctx),
        ],
        for (final ex in exchanges)
          _ExchangeView(key: keyFor(ex), exchange: ex),
      ],
    );
  }
}

String _sentence(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

String _vehicleName(DiagnosticContext ctx) {
  final v = ctx.vehicle;
  if (v == null) return 'No vehicle selected';
  final name = [
    v['year'],
    v['make'],
    v['model'],
  ].where((e) => e != null && '$e'.isNotEmpty).join(' ');
  return name.isEmpty ? 'No vehicle selected' : name;
}

String _readingValue(Map<String, Object?> reading) {
  final v = reading['value'];
  if (v is! num) return 'No reading';
  return '${v.toStringAsFixed(1)} ${reading['unit'] ?? ''}'.trim();
}

List<Widget> _spaced(List<Widget> items, [double gap = Space.l]) => [
  for (var i = 0; i < items.length; i++) ...[
    if (i > 0) SizedBox(height: gap),
    items[i],
  ],
];

class _Suggestions extends StatelessWidget {
  const _Suggestions({required this.enabled, required this.onPick});
  final bool enabled;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(
          'Try asking',
          padding: EdgeInsets.only(bottom: Space.m),
        ),
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          children: [
            for (final q in AiMechanicController.suggestedQuestions)
              _QuestionChip(label: q, onTap: enabled ? () => onPick(q) : null),
          ],
        ),
      ],
    );
  }
}

class _QuestionChip extends StatelessWidget {
  const _QuestionChip({required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    return Material(
      color: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: StadiumBorder(
        side: BorderSide(
          color: on
              ? BrandColors.outline
              : BrandColors.outline.withValues(alpha: 0.5),
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: on
            ? () {
                Haptics.tap();
                onTap!();
              }
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                height: 1.3,
                color: on ? BrandColors.lightGrey : BrandColors.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the AI is allowed to see, shown before the first question.
class _ContextCard extends StatelessWidget {
  const _ContextCard({required this.ctx});
  final DiagnosticContext ctx;

  @override
  Widget build(BuildContext context) {
    final noCodes = ctx.faultCodes.isEmpty;
    // "No codes" only means "none found" after a scan that actually read them.
    final scanRead =
        ctx.faultScan == 'complete' || ctx.faultScan == 'storedOnly';
    final needsScan = noCodes && !scanRead;
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'What the AI will see',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: Space.s),
              Pill(
                ctx.isSimulated ? 'Simulated' : 'Live data',
                color: ctx.isSimulated
                    ? BrandColors.yellow
                    : BrandColors.success,
              ),
            ],
          ),
          const SizedBox(height: Space.m),
          _FactRow('Vehicle', _vehicleName(ctx)),
          if (!noCodes)
            _FactRow(
              'Fault codes',
              ctx.faultCodes.map((c) => '${c['code']}').join(', '),
            ),
          _FactRow('Readings', '${ctx.readings.length}'),
          const SizedBox(height: Space.s),
          if (noCodes)
            Text(switch (ctx.faultScan) {
              'unreadable' =>
                'The vehicle did not answer the fault-code request, so its '
                    'codes are unknown. Scan again with the ignition on.',
              'complete' ||
              'storedOnly' => 'The last scan found no fault codes.',
              _ =>
                ctx.readings.isEmpty
                    ? 'No scan data yet. Connect and scan for codes so answers are based on your car.'
                    : 'No fault codes scanned yet – answers will use live readings only.',
            }, style: _bodyMuted),
          if (noCodes) const SizedBox(height: Space.xs),
          const Text('VIN never shared.', style: _caption),
          if (needsScan)
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 44),
              ),
              onPressed: () => HomeTabs.of(context)?.select(HomeTabs.faults),
              icon: const Icon(Icons.search, size: 18),
              label: const Text('Go to fault scan'),
            ),
        ],
      ),
    );
  }
}

/// One quiet line standing in for the context card once a chat has started
/// – what the answers are based on – with the way to start it again.
class _ContextLine extends StatelessWidget {
  const _ContextLine({required this.ctx, required this.onClear});
  final DiagnosticContext ctx;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final n = ctx.faultCodes.length;
    final r = ctx.readings.length;
    final line = [
      _vehicleName(ctx),
      n == 0 ? 'no fault codes' : (n == 1 ? '1 fault code' : '$n fault codes'),
      r == 1 ? '1 reading' : '$r readings',
      if (ctx.isSimulated) 'simulated',
      'VIN never shared',
    ].join(' · ');
    final clear = TextButton(
      onPressed: onClear,
      style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
      child: const Text('Clear chat'),
    );
    final about = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(
            Icons.fact_check_outlined,
            size: 16,
            color: BrandColors.muted,
          ),
        ),
        const SizedBox(width: Space.s),
        Expanded(child: Text(line, style: _caption)),
      ],
    );
    // Above 150 % text the button goes under the line, which keeps the
    // card's whole width.
    if (MediaQuery.textScalerOf(context).scale(10) > 15) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          about,
          Align(alignment: AlignmentDirectional.centerEnd, child: clear),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: about),
        const SizedBox(width: Space.s),
        clear,
      ],
    );
  }
}

class _ExchangeView extends StatelessWidget {
  const _ExchangeView({super.key, required this.exchange});
  final AiExchange exchange;

  @override
  Widget build(BuildContext context) {
    final ex = exchange;
    return Padding(
      padding: const EdgeInsets.only(top: Space.section),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Question(text: ex.question),
          const SizedBox(height: Space.l),
          if (ex.pending)
            const _Thinking()
          else if (ex.error != null)
            _ErrorLine(text: ex.error!)
          else if (ex.answer != null)
            Reveal(
              offset: const Offset(0, 10),
              scale: 1,
              duration: Motion.base,
              child: _Answer(exchange: ex),
            ),
        ],
      ),
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(left: Space.xxl),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: BrandColors.surfaceHigh,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 15.5,
                height: 1.4,
                color: BrandColors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: const Text('Reviewing your scan data…', style: _bodyMuted),
        ),
        const SizedBox(height: Space.m),
        const ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FractionallySizedBox(
                widthFactor: 0.92,
                child: Shimmer(height: 14, radius: 7),
              ),
              SizedBox(height: Space.s),
              FractionallySizedBox(
                widthFactor: 0.78,
                child: Shimmer(height: 14, radius: 7),
              ),
              SizedBox(height: Space.s),
              FractionallySizedBox(
                widthFactor: 0.56,
                child: Shimmer(height: 14, radius: 7),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.error_outline,
              size: 18,
              color: BrandColors.danger,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: _body)),
        ],
      ),
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer({required this.exchange});
  final AiExchange exchange;

  static const _aiTag = _Tag('AI interpretation', icon: Icons.auto_awesome);

  @override
  Widget build(BuildContext context) {
    final a = exchange.answer!;
    final ctx = exchange.context;
    final safetyColor = switch (a.safetyLevel) {
      SafetyLevel.okToDrive => BrandColors.success,
      SafetyLevel.driveWithCaution => BrandColors.caution,
      SafetyLevel.avoidDriving => BrandColors.danger,
      SafetyLevel.stopSafely => BrandColors.danger,
      SafetyLevel.unknown => BrandColors.muted,
    };
    final unknowns = [
      ...a.unknowns,
      if (ctx.unsupported.isNotEmpty)
        'Not reported by the vehicle: ${ctx.unsupported.join(', ')}',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Align(alignment: Alignment.centerLeft, child: _aiTag),
        const SizedBox(height: Space.s),
        Text(
          a.summary,
          style: const TextStyle(
            fontSize: 18,
            height: 1.45,
            color: BrandColors.white,
          ),
        ),
        const SizedBox(height: Space.xl),
        _ConfirmedData(ctx: ctx),
        if (a.possibleCauses.isNotEmpty)
          _Block(
            title: 'Possible causes',
            tag: _aiTag,
            children: _spaced([
              for (final c in a.possibleCauses) _Cause(cause: c),
            ]),
          ),
        if (a.nextChecks.isNotEmpty)
          _Block(
            title: 'Next checks',
            tag: _aiTag,
            children: _spaced([
              for (final (i, c) in a.nextChecks.indexed)
                _NextCheck(number: i + 1, check: c),
            ]),
          ),
        _Block(
          title: 'Safety considerations',
          tag: _aiTag,
          children: [
            Row(
              children: [
                _Dot(color: safetyColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    a.safetyLevel.label,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: BrandColors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.s),
            if (a.safetyNotes.isEmpty)
              Text(a.safetyLevel.summary, style: _bodyMuted)
            else
              _Bullets(a.safetyNotes),
          ],
        ),
        if (a.costOutlook.isNotEmpty)
          _Block(
            title: 'Cost outlook',
            tag: const _Tag('AI estimate', icon: Icons.auto_awesome),
            children: [Text(a.costOutlook, style: _body)],
          ),
        if (unknowns.isNotEmpty)
          _Block(
            title: 'Unknown or unsupported',
            children: [_Bullets(unknowns)],
          ),
        const SizedBox(height: Space.xl),
        Text(a.disclaimer, style: _caption),
        const SizedBox(height: Space.s),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 44),
            ),
            onPressed: () => ReportScreen.openDraft(
              context,
              aiQuestion: exchange.question,
              aiAnswer: a,
            ),
            icon: const Icon(Icons.description_outlined, size: 18),
            label: const Text('Add to report'),
          ),
        ),
      ],
    );
  }
}

/// A titled run of plain content inside an answer. No box: space separates it.
class _Block extends StatelessWidget {
  const _Block({required this.title, required this.children, this.tag});
  final String title;
  final Widget? tag;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: Space.xl, bottom: Space.m),
          child: _BlockTitle(title, tag: tag),
        ),
        ...children,
      ],
    );
  }
}

/// A section heading with a small provenance tag. The tag sits at the right
/// when there is room and drops beneath the heading when there is not.
class _BlockTitle extends StatelessWidget {
  const _BlockTitle(this.title, {this.tag});
  final String title;
  final Widget? tag;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Space.m,
      runSpacing: Space.xs,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: BrandColors.muted,
              letterSpacing: -0.1,
            ),
          ),
        ),
        ?tag,
      ],
    );
  }
}

/// The only boxed part of an answer: facts that came from the vehicle, kept
/// visibly apart from everything the AI wrote.
class _ConfirmedData extends StatelessWidget {
  const _ConfirmedData({required this.ctx});
  final DiagnosticContext ctx;

  @override
  Widget build(BuildContext context) {
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _BlockTitle(
            'Confirmed diagnostic data',
            tag: _Tag(
              'From your vehicle',
              icon: Icons.check_circle_outline,
              color: BrandColors.success,
            ),
          ),
          const SizedBox(height: Space.m),
          if (ctx.isSimulated)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: Space.xs),
              child: Text(
                'Simulated scan – not from a real vehicle.',
                style: TextStyle(
                  color: BrandColors.yellow,
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
            ),
          if (ctx.milOn != null)
            _FactRow('Check-engine light', ctx.milOn! ? 'On' : 'Off'),
          if (ctx.faultCodes.isEmpty)
            _FactRow('Fault codes', switch (ctx.faultScan) {
              'complete' || 'storedOnly' => 'None found in this scan',
              'unreadable' => 'Could not be read',
              _ => 'Not scanned',
            }),
          for (final c in ctx.faultCodes) _CodeLine(code: c),
          for (final r in ctx.readings.take(6))
            _FactRow('${r['name']}', _readingValue(r)),
        ],
      ),
    );
  }
}

class _CodeLine extends StatelessWidget {
  const _CodeLine({required this.code});
  final Map<String, Object?> code;

  @override
  Widget build(BuildContext context) {
    final status = '${code['status'] ?? ''}';
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '${code['code']}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: BrandColors.white,
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
                if (status.isNotEmpty) ...[
                  const SizedBox(width: Space.s),
                  Text(_sentence(status), style: _caption),
                ],
              ],
            ),
            Text(
              '${code['description'] ?? 'Description not available'}',
              style: _bodyMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// Label on the left, value on the right.
class _FactRow extends StatelessWidget {
  const _FactRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(flex: 3, child: Text(label, style: _bodyMuted)),
            const SizedBox(width: Space.l),
            Flexible(
              flex: 2,
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: BrandColors.white,
                  fontFeatures: AppTheme.tabular,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Cause extends StatelessWidget {
  const _Cause({required this.cause});
  final PossibleCause cause;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                cause.cause,
                style: const TextStyle(
                  fontSize: 15.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: BrandColors.white,
                ),
              ),
            ),
            if (cause.likelihood.isNotEmpty) ...[
              const SizedBox(width: Space.m),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  _sentence(cause.likelihood.replaceAll('_', ' ')),
                  style: _caption,
                ),
              ),
            ],
          ],
        ),
        if (cause.reasoning.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(cause.reasoning, style: _bodyMuted),
        ],
      ],
    );
  }
}

class _NextCheck extends StatelessWidget {
  const _NextCheck({required this.number, required this.check});
  final int number;
  final NextCheck check;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 26,
          child: Text(
            '$number',
            style: TextStyle(
              fontSize: 15.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: BrandColors.muted,
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                check.step,
                style: const TextStyle(
                  fontSize: 15.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: BrandColors.white,
                ),
              ),
              if (check.why.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(check.why, style: _bodyMuted),
              ],
              const SizedBox(height: Space.xs),
              Text(
                check.who == 'owner'
                    ? 'You can do this'
                    : 'Best done by a workshop',
                style: _caption,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bullets extends StatelessWidget {
  const _Bullets(this.items);
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _spaced([
        for (final t in items)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(width: 16, child: Text('•', style: _bodyMuted)),
              Expanded(child: Text(t, style: _body)),
            ],
          ),
      ], Space.s),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Small icon + caption that says where a piece of content comes from.
class _Tag extends StatelessWidget {
  const _Tag(this.label, {required this.icon, this.color = BrandColors.muted});
  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(label, style: _caption.copyWith(color: color)),
        ),
      ],
    );
  }
}

/// The question box, pinned under the conversation and kept clear of a
/// floating tab bar by [bottomInset].
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.enabled,
    required this.onSend,
    required this.bottomInset,
  });
  final TextEditingController controller;

  /// False while an answer is on its way.
  final bool enabled;
  final void Function(String) onSend;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.screen,
        Space.s,
        Space.screen,
        Space.m + bottomInset,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: BrandColors.surfaceRaised,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 4, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: enabled,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 500,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.send,
                  onSubmitted: enabled ? onSend : null,
                  style: const TextStyle(fontSize: 16, height: 1.35),
                  decoration: InputDecoration(
                    filled: false,
                    counterText: '',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    hintText: enabled
                        ? 'Ask about your car…'
                        : 'Writing the answer…',
                    hintStyle: TextStyle(color: BrandColors.muted),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: Space.s),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (_, value, _) => IconButton.filled(
                  tooltip: 'Send',
                  style: IconButton.styleFrom(
                    backgroundColor: BrandColors.yellow,
                    foregroundColor: BrandColors.charcoal,
                    disabledBackgroundColor: BrandColors.surfaceHigh,
                    disabledForegroundColor: BrandColors.muted,
                    fixedSize: const Size(44, 44),
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: enabled && value.text.trim().isNotEmpty
                      ? () => onSend(value.text)
                      : null,
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

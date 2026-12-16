import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ai/ai_mechanic_controller.dart';
import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../device/connection_controller.dart';
import '../../dtc/dtc.dart';
import '../../dtc/dtc_database.dart';
import '../../dtc/dtc_guidance.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../obd/pids.dart';
import '../home/home_shell.dart';
import '../motion/reveal.dart';
import '../widgets/common.dart';
import 'fault_widgets.dart';
import 'freeze_frame_card.dart';
import 'guidance_style.dart';

class FaultDetailScreen extends StatelessWidget {
  const FaultDetailScreen({super.key, required this.dtc, required this.tabs});
  final DiagnosticTroubleCode dtc;
  final HomeTabs? tabs;

  static Future<void> open(BuildContext context, DiagnosticTroubleCode dtc) {
    final tabs = HomeTabs.of(context);
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FaultDetailScreen(dtc: dtc, tabs: tabs),
      ),
    );
  }

  /// The button that takes [code] to the mechanic tab. It names the AI only
  /// in a build that has one; otherwise the built-in guide answers.
  static String askLabel(String code) => AppConfig.aiConfigured
      ? 'Ask the AI Mechanic about $code'
      : 'Ask the mechanic guide about $code';

  @override
  Widget build(BuildContext context) {
    final g = DtcGuidance.forCode(dtc);
    final faults = context.watch<FaultScanController>();
    final simulated = faults.scannedSimulated == true;
    final frame = faults.freezeFrame;
    // The car reports a second bank's fuel trims: its frame's bank 1 trims
    // are named as bank 1's.
    final twoBanks = context.select<ConnectionController, bool>((c) {
      final supported = c.session?.supported;
      return supported != null &&
          (supported.supports(Pids.stftB2) || supported.supports(Pids.ltftB2));
    });
    var section = 2;

    return Scaffold(
      appBar: AppBar(title: const Text('Fault code')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            Space.xs,
            Space.screen,
            Space.xl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (simulated)
                const Padding(
                  padding: EdgeInsets.only(bottom: Space.m),
                  child: SimulatedBanner(),
                ),
              _Header(dtc: dtc, guidance: g),
              _Section(
                index: 0,
                title: 'What it means',
                child: _MeaningCard(dtc: dtc, guidance: g),
              ),
              _Section(
                index: 1,
                title: 'Confirmed from your vehicle',
                child: _ConfirmedCard(
                  dtc: dtc,
                  alsoPermanent: faults.isAlsoPermanent(dtc),
                ),
              ),
              if (frame != null && !frame.isEmpty)
                _Section(
                  index: section++,
                  title: FreezeFrameCard.titleFor(frame, dtc.code),
                  child: FreezeFrameCard(
                    frame: frame,
                    code: dtc.code,
                    twoBanks: twoBanks,
                  ),
                ),
              _Section(
                index: section++,
                title: 'Possible next steps',
                child: _NextStepsCard(guidance: g),
              ),
              _Section(
                index: section++,
                title: 'When to get help',
                child: _HelpBlock(guidance: g),
              ),
              const SizedBox(height: Space.xl),
              FilledButton.icon(
                onPressed: () {
                  context.read<AiMechanicController>().draft =
                      'What does ${dtc.code} mean for my car, and what should I check first?';
                  Navigator.of(context).pop();
                  tabs?.select(HomeTabs.mechanic);
                },
                icon: Icon(
                  AppConfig.aiConfigured
                      ? Icons.auto_awesome
                      : Icons.menu_book_outlined,
                ),
                label: Text(askLabel(dtc.code)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.dtc, required this.guidance});
  final DiagnosticTroubleCode dtc;
  final DtcGuidance guidance;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            dtc.code,
            style: text.displayLarge?.copyWith(fontFeatures: AppTheme.tabular),
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(
          dtc.description ?? 'Description not available',
          style: text.titleLarge?.copyWith(
            color: dtc.description == null
                ? BrandColors.muted
                : BrandColors.white,
          ),
        ),
        const SizedBox(height: Space.m),
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          children: [
            Pill(
              guidance.level.label,
              color: guidanceColor(guidance.level),
              icon: guidanceIcon(guidance.level),
            ),
            Pill(dtc.status.label),
          ],
        ),
      ],
    );
  }
}

/// A titled block that arrives with a short, staggered entrance.
class _Section extends StatelessWidget {
  const _Section({
    required this.index,
    required this.title,
    required this.child,
  });
  final int index;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Reveal(
      index: index,
      offset: const Offset(0, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [SectionTitle(title), child],
      ),
    );
  }
}

class _MeaningCard extends StatelessWidget {
  const _MeaningCard({required this.dtc, required this.guidance});
  final DiagnosticTroubleCode dtc;
  final DtcGuidance guidance;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(guidance.family, style: text.titleMedium),
          const SizedBox(height: Space.xs),
          Text(guidance.level.summary, style: text.bodyMedium),
          if (dtc.definitionType == DtcDefinitionType.manufacturer) ...[
            const SizedBox(height: Space.l),
            const InfoNote(
              icon: Icons.factory_outlined,
              color: BrandColors.caution,
              text:
                  'This is a manufacturer-specific code. Its meaning depends on '
                  'the make and model, so the app does not guess a description. '
                  'A dealer or workshop with manufacturer software can look it up.',
            ),
          ],
          const SizedBox(height: Space.l),
          Text(
            'Rule-based general information for this family of codes – '
            'not a diagnosis of your vehicle.',
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _ConfirmedCard extends StatelessWidget {
  const _ConfirmedCard({required this.dtc, this.alsoPermanent = false});
  final DiagnosticTroubleCode dtc;

  /// The car also keeps this stored or pending code as a permanent code.
  final bool alsoPermanent;

  @override
  Widget build(BuildContext context) {
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Fact(
            label: 'Status',
            value: dtc.status.label,
            note: dtc.status.description,
          ),
          if (alsoPermanent) ...[
            const SizedBox(height: Space.s),
            const AlsoPermanentLine(),
          ],
          const SizedBox(height: Space.l),
          _Fact(label: 'Reported by', value: dtc.ecuLabel),
          const SizedBox(height: Space.l),
          _Fact(
            label: 'System',
            value: dtc.system.label,
            note: dtc.system.description,
          ),
          const SizedBox(height: Space.l),
          _Fact(label: 'Area', value: dtc.subsystem),
          const SizedBox(height: Space.l),
          _Fact(
            label: 'Description source',
            value: dtc.description != null
                ? DtcDatabase.sourceLabel
                : 'Not available locally',
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value, this.note});
  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.bodySmall),
        const SizedBox(height: 2),
        Text(value, style: text.bodyMedium?.copyWith(color: BrandColors.white)),
        if (note != null) ...[
          const SizedBox(height: 2),
          Text(note!, style: text.bodySmall),
        ],
      ],
    );
  }
}

class _NextStepsCard extends StatelessWidget {
  const _NextStepsCard({required this.guidance});
  final DtcGuidance guidance;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final quickCheck = guidance.quickCheck;
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quickCheck != null) ...[
            Text('Quick check', style: text.bodySmall),
            const SizedBox(height: Space.xs),
            Text(quickCheck, style: text.bodyMedium),
            const SizedBox(height: Space.l),
          ],
          Text('Areas commonly inspected', style: text.bodySmall),
          const SizedBox(height: Space.s),
          for (final area in guidance.commonAreas) _Bullet(area),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: Space.l,
            child: Text('•', style: style?.copyWith(color: BrandColors.faint)),
          ),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }
}

class _HelpBlock extends StatelessWidget {
  const _HelpBlock({required this.guidance});
  final DtcGuidance guidance;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MghCard(child: Text(guidance.safetyNote, style: text.bodyMedium)),
        const SizedBox(height: Space.m),
        MghCard(
          color: BrandColors.surfaceRaised,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.engineering_outlined,
                  size: 20,
                  color: BrandColors.muted,
                ),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Further diagnosis required', style: text.titleMedium),
                    const SizedBox(height: Space.xs),
                    Text(DtcGuidance.diagnosisNote, style: text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

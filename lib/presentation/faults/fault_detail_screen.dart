import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../dtc/dtc.dart';
import '../../dtc/dtc_database.dart';
import '../../dtc/dtc_guidance.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../mechanic/mechanic_guide_controller.dart';
import '../mechanic/mechanic_screen.dart';
import '../widgets/design_system.dart';
import 'clear_codes_screen.dart';
import 'fault_code_tile.dart';
import 'fault_widgets.dart';
import 'freeze_frame_card.dart';

/// One code. What it means, whether to keep driving and what to check come
/// first, then what to do about it, then the technical detail.
class FaultDetailScreen extends StatelessWidget {
  const FaultDetailScreen({
    super.key,
    required this.dtc,
    this.fromGuide = false,
  });
  final DiagnosticTroubleCode dtc;

  /// Opened from the Diagnose screen, which "Diagnose" then returns to.
  final bool fromGuide;

  static Future<void> open(
    BuildContext context,
    DiagnosticTroubleCode dtc, {
    bool fromGuide = false,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => FaultDetailScreen(dtc: dtc, fromGuide: fromGuide),
    ),
  );

  /// The button that takes [code] to the Diagnose screen.
  static String askLabel(String code) => 'Diagnose $code';

  @override
  Widget build(BuildContext context) {
    final g = DtcGuidance.forCode(dtc);
    final faults = context.watch<FaultScanController>();
    final frame = faults.freezeFrame;
    final twoBanks = FreezeFrameCard.hasTwoBanks(context);
    final text = Theme.of(context).textTheme;
    final permanent = dtc.status == DtcStatus.permanent;

    return Scaffold(
      appBar: AppBar(title: const Text('Code')),
      body: SafeArea(
        top: false,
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
              Semantics(
                header: true,
                child: Text(
                  dtc.code,
                  style: text.displayLarge?.copyWith(
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                FaultCodeTile.describe(dtc),
                style: text.titleLarge?.copyWith(
                  color: dtc.description == null
                      ? AppColors.muted
                      : AppColors.ink,
                ),
              ),
              const SizedBox(height: Space.s),
              UrgencyLabel(g.level, size: 15),
              const _Heading('What it means'),
              Text(
                '${g.family}. ${DtcGuidance.diagnosisNote}',
                style: text.bodyLarge,
              ),
              if (dtc.definitionType == DtcDefinitionType.manufacturer) ...[
                const SizedBox(height: Space.m),
                Text(
                  'Only the car’s maker defines this code, so the app doesn’t '
                  'guess what it stands for. A dealer or a workshop with the '
                  'maker’s software can look it up.',
                  style: text.bodyLarge,
                ),
              ],
              const _Heading('Is it safe to drive?'),
              Text(
                g.safetyNote.startsWith('Not usually')
                    ? g.safetyNote
                    : '${g.level.summary} ${g.safetyNote}',
                style: text.bodyLarge,
              ),
              const _Heading('What to check'),
              if (g.quickCheck case final quick?) ...[
                Text(quick, style: text.bodyLarge),
                const SizedBox(height: Space.m),
                Text(
                  'A workshop usually looks at:',
                  style: text.bodyMedium?.copyWith(color: AppColors.muted),
                ),
                const SizedBox(height: Space.s),
              ],
              for (final area in g.commonAreas) BulletLine(area),
              const SizedBox(height: Space.l),
              FilledButton(
                onPressed: () {
                  context.read<MechanicGuideController>().askAbout(dtc.code);
                  fromGuide
                      ? Navigator.of(context).pop()
                      : MechanicScreen.open(context);
                },
                child: Text(askLabel(dtc.code)),
              ),
              // No scanner can clear a permanent code.
              if (!permanent) ...[
                const SizedBox(height: Space.m),
                OutlinedButton(
                  onPressed: () => ClearCodesScreen.open(context),
                  child: const Text('Clear codes'),
                ),
              ],
              if (frame != null && !frame.isEmpty) ...[
                SectionHeader(title: FreezeFrameCard.titleFor(frame, dtc.code)),
                FreezeFrameCard(
                  frame: frame,
                  code: dtc.code,
                  twoBanks: twoBanks,
                ),
              ],
              const SectionHeader(title: 'Technical details'),
              _Details(dtc: dtc, alsoPermanent: faults.isAlsoPermanent(dtc)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.xl, bottom: Space.xs),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}

/// Where the code came from, as the car reported it.
class _Details extends StatelessWidget {
  const _Details({required this.dtc, required this.alsoPermanent});
  final DiagnosticTroubleCode dtc;

  /// The car also keeps this stored or pending code as a permanent code.
  final bool alsoPermanent;

  @override
  Widget build(BuildContext context) {
    final rows = [
      _Fact('Status', dtc.status.label, note: dtc.status.description),
      _Fact('Reported by', dtc.ecuLabel),
      _Fact('System', dtc.system.label, note: dtc.system.description),
      _Fact('Area', dtc.subsystem),
      _Fact(
        'Description source',
        dtc.description != null
            ? DtcDatabase.sourceLabel
            : 'Not available locally',
      ),
    ];
    return MghCard(
      padding: const EdgeInsets.symmetric(horizontal: Space.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, thickness: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.m),
              child: i == 0 && alsoPermanent
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        row,
                        const SizedBox(height: Space.s),
                        const AlsoPermanentLine(),
                      ],
                    )
                  : row,
            ),
          ],
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.note});
  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.bodySmall),
          Text(value, style: text.bodyMedium?.copyWith(color: AppColors.ink)),
          if (note != null) Text(note!, style: text.bodySmall),
        ],
      ),
    );
  }
}

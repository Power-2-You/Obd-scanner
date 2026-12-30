import 'package:flutter/material.dart';

import '../../dtc/dtc.dart';
import '../../dtc/dtc_guidance.dart';
import '../widgets/design_system.dart';
import 'fault_detail_screen.dart';
import 'fault_widgets.dart';

/// Codes of one kind (stored, pending or permanent) as one plain list, under
/// a heading with a count and one line on what that kind means.
class FaultCodeGroup extends StatelessWidget {
  const FaultCodeGroup({
    super.key,
    required this.status,
    required this.codes,
    this.alsoPermanent,
  });

  final DtcStatus status;
  final List<DiagnosticTroubleCode> codes;

  /// Whether a code is also kept as a permanent code (see
  /// `FaultScanController.isAlsoPermanent`), so its row says so.
  final bool Function(DiagnosticTroubleCode dtc)? alsoPermanent;

  static String titleOf(DtcStatus s) => switch (s) {
    DtcStatus.stored => 'Stored codes',
    DtcStatus.pending => 'Pending codes',
    DtcStatus.permanent => 'Permanent codes',
  };

  static String meaningOf(DtcStatus s) => switch (s) {
    DtcStatus.stored => 'Confirmed by your car.',
    DtcStatus.pending => 'Seen once and not confirmed yet.',
    DtcStatus.permanent =>
      'These stay until the car’s own self-tests show the fault is fixed. '
          'A scanner can’t clear them.',
  };

  @override
  Widget build(BuildContext context) {
    // Most urgent first; the car's own order within a level.
    final sorted = [
      for (final level in GuidanceLevel.values.reversed)
        for (final c in codes)
          if (DtcGuidance.forCode(c).level == level) c,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: titleOf(status),
          count: codes.length,
          padding: const EdgeInsets.fromLTRB(4, Space.xl, 4, 2),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, Space.s),
          child: Text(
            meaningOf(status),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        MghCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, c) in sorted.indexed) ...[
                if (i > 0)
                  const Divider(height: 1, thickness: 1, indent: Space.l),
                FaultCodeTile(
                  key: ValueKey(c),
                  dtc: c,
                  alsoPermanent: alsoPermanent?.call(c) ?? false,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One code: the code itself, how urgent it is, and what it means in plain
/// words. For a stored or pending code the car also keeps as permanent, a
/// line says so. Opens the code's page.
class FaultCodeTile extends StatelessWidget {
  const FaultCodeTile({
    super.key,
    required this.dtc,
    this.alsoPermanent = false,
    this.showStatus = false,
    this.fromGuide = false,
  });
  final DiagnosticTroubleCode dtc;

  /// The car also keeps this stored or pending code as a permanent code.
  final bool alsoPermanent;

  /// Say "Pending" or "Permanent" on the row, for lists that aren't grouped.
  final bool showStatus;

  /// Shown inside an answer on the Diagnose screen, which has its own side
  /// margins; see also [FaultDetailScreen.open].
  final bool fromGuide;

  /// The code's standard title, or a plain note that the app has none.
  static String describe(DiagnosticTroubleCode dtc) =>
      dtc.description ??
      (dtc.definitionType == DtcDefinitionType.manufacturer
          ? 'Manufacturer-specific code. Its meaning depends on the make.'
          : 'This code isn’t in the app’s list of generic codes.');

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final g = DtcGuidance.forCode(dtc);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () {
            Haptics.tap();
            FaultDetailScreen.open(context, dtc, fromGuide: fromGuide);
          },
          child: Padding(
            padding: fromGuide
                ? const EdgeInsets.symmetric(vertical: Space.m)
                : const EdgeInsets.fromLTRB(Space.l, 14, Space.m, 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: Space.m,
                        runSpacing: 2,
                        children: [
                          Text(
                            dtc.code,
                            style: text.headlineSmall?.copyWith(
                              color: AppColors.ink,
                              fontFeatures: AppTheme.tabular,
                            ),
                          ),
                          UrgencyLabel(g.level),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        describe(dtc),
                        style: text.bodyMedium?.copyWith(
                          color: dtc.description == null
                              ? AppColors.muted
                              : AppColors.body,
                        ),
                      ),
                      if (showStatus && dtc.status != DtcStatus.stored) ...[
                        const SizedBox(height: 2),
                        Text('${dtc.status.label} code', style: text.bodySmall),
                      ],
                      if (alsoPermanent) ...[
                        const SizedBox(height: Space.xs),
                        const AlsoPermanentLine(),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: Space.s),
                const Icon(Icons.chevron_right_rounded, color: AppColors.faint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

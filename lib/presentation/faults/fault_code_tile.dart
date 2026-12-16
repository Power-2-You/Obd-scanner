import 'package:flutter/material.dart';

import '../../dtc/dtc.dart';
import '../../dtc/dtc_guidance.dart';
import '../widgets/design_system.dart';
import 'fault_detail_screen.dart';
import 'fault_widgets.dart';
import 'guidance_style.dart';

/// Codes of one kind (stored, pending or permanent) under a heading with a
/// count and one line on what that kind means.
class FaultCodeGroup extends StatelessWidget {
  const FaultCodeGroup({
    super.key,
    required this.status,
    required this.codes,
    this.firstIndex = 0,
    this.alsoPermanent,
  });

  final DtcStatus status;
  final List<DiagnosticTroubleCode> codes;

  /// Stagger position of the first tile, so groups arrive in sequence.
  final int firstIndex;

  /// Whether a code is also kept as a permanent code (see
  /// `FaultScanController.isAlsoPermanent`), so its tile says so.
  final bool Function(DiagnosticTroubleCode dtc)? alsoPermanent;

  static String titleOf(DtcStatus s) => switch (s) {
    DtcStatus.stored => 'Stored codes',
    DtcStatus.pending => 'Pending codes',
    DtcStatus.permanent => 'Permanent codes',
  };

  static String meaningOf(DtcStatus s) => switch (s) {
    DtcStatus.stored => 'Faults your car has confirmed and stored.',
    DtcStatus.pending => 'Detected once but not yet confirmed by the vehicle.',
    DtcStatus.permanent =>
      'Stay until the car’s own self-tests show the fault is fixed – '
          'clearing the codes doesn’t remove them.',
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: titleOf(status),
          count: codes.length,
          padding: const EdgeInsets.fromLTRB(4, Space.section, 4, Space.xs),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, Space.m),
          child: Text(
            meaningOf(status),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        for (var i = 0; i < codes.length; i++)
          FaultCodeTile(
            key: ValueKey(codes[i]),
            dtc: codes[i],
            index: firstIndex + i,
            alsoPermanent: alsoPermanent?.call(codes[i]) ?? false,
          ),
      ],
    );
  }
}

/// One code: a severity stripe in its guidance colour, the code and its
/// guidance level, the description, and the system and module that reported
/// it – and, for a stored or pending code the car also keeps as permanent,
/// a line saying so. Opens the fault detail.
class FaultCodeTile extends StatelessWidget {
  const FaultCodeTile({
    super.key,
    required this.dtc,
    this.index = 0,
    this.alsoPermanent = false,
  });
  final DiagnosticTroubleCode dtc;
  final int index;

  /// The car also keeps this stored or pending code as a permanent code.
  final bool alsoPermanent;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final g = DtcGuidance.forCode(dtc);
    final color = guidanceColor(g.level);
    final known = dtc.description != null;
    final description =
        dtc.description ??
        (dtc.definitionType == DtcDefinitionType.manufacturer
            ? 'Manufacturer-specific code – description depends on the make.'
            : 'Description not in the local database.');

    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Reveal(
        index: index,
        offset: const Offset(0, 10),
        child: MergeSemantics(
          child: MghCard(
            padding: EdgeInsets.zero,
            onTap: () => FaultDetailScreen.open(context, dtc),
            child: Stack(
              children: [
                Padding(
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
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: Space.s,
                              runSpacing: Space.xs,
                              children: [
                                Text(
                                  dtc.code,
                                  style: text.headlineSmall?.copyWith(
                                    color: BrandColors.white,
                                    fontFeatures: AppTheme.tabular,
                                  ),
                                ),
                                Pill(
                                  g.level.label,
                                  color: color,
                                  icon: guidanceIcon(g.level),
                                ),
                              ],
                            ),
                            const SizedBox(height: Space.xs),
                            Text(
                              description,
                              style: text.bodyMedium?.copyWith(
                                color: known
                                    ? BrandColors.lightGrey
                                    : BrandColors.muted,
                              ),
                            ),
                            if (alsoPermanent) ...[
                              const SizedBox(height: Space.s),
                              const AlsoPermanentLine(),
                            ],
                            const SizedBox(height: Space.s),
                            Text(
                              '${dtc.system.label} · ${dtc.ecuLabel}',
                              style: text.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.s),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: BrandColors.faint,
                      ),
                    ],
                  ),
                ),
                // The severity stripe; the pill says the same in words.
                PositionedDirectional(
                  start: 0,
                  top: 0,
                  bottom: 0,
                  width: 4,
                  child: ColoredBox(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

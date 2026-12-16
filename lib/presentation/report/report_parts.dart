import 'package:flutter/material.dart';

import '../../ai/ai_models.dart';
import '../../dtc/dtc.dart';
import '../../dtc/dtc_guidance.dart';
import '../../history/diagnostic_report.dart';
import '../../history/report_builder.dart';
import '../../history/report_content.dart';
import '../widgets/category_icons.dart';
import '../widgets/design_system.dart';
import 'report_section.dart';

/// Same colours as the Faults tab: gold to check soon, orange to inspect
/// promptly, red to stop.
Color _guidanceColor(GuidanceLevel l) => switch (l) {
  GuidanceLevel.checkSoon => BrandColors.yellow,
  GuidanceLevel.inspectPromptly => BrandColors.caution,
  GuidanceLevel.stopAndInspect => BrandColors.danger,
};

/// The check-engine light, every code with its guidance, the permanent
/// codes, and honest notes where the picture is incomplete.
class FaultCodesCard extends StatelessWidget {
  const FaultCodesCard({super.key, required this.report});
  final DiagnosticReport report;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = report;
    final codes = [...r.storedCodes, ...r.pendingCodes];
    final note = text.bodyMedium?.copyWith(color: BrandColors.muted);
    return MghCard(
      padding: const EdgeInsets.symmetric(horizontal: Space.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: divided([
          if (r.milOn != null)
            InfoRow(
              label: 'Check-engine light',
              value: r.milOn! ? 'On' : 'Off',
              valueColor: r.milOn! ? BrandColors.caution : BrandColors.success,
            ),
          if (codes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.l),
              child: Text(ReportBuilder.faultCodesNote(r), style: note),
            )
          else if (!r.faultScan.pendingKnown)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.l),
              child: Text('Pending codes could not be read.', style: note),
            ),
          for (final c in codes) _CodeRow(dtc: c),
          if (ReportContent(r).permanentSummary case final p?)
            InfoRow(
              label: 'Permanent codes',
              value: p,
              valueColor: r.permanentCodes.isEmpty ? null : BrandColors.caution,
              detail: r.permanentCodes.isEmpty
                  ? null
                  : ReportContent.permanentNote,
            ),
          for (final n in r.crossChecks)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.l),
              child: InfoNote(
                text: n,
                icon: Icons.warning_amber_rounded,
                color: BrandColors.caution,
              ),
            ),
        ]),
      ),
    );
  }
}

class _CodeRow extends StatelessWidget {
  const _CodeRow({required this.dtc});
  final DiagnosticTroubleCode dtc;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final g = DtcGuidance.forCode(dtc);
    final code = Text(
      dtc.code,
      style: text.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        fontFeatures: AppTheme.tabular,
      ),
    );
    final pill = Pill(g.level.label, color: _guidanceColor(g.level));
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // At very large text the guidance goes under the code so
            // neither is cut short.
            if (largeText(context)) ...[
              code,
              const SizedBox(height: Space.xs),
              pill,
            ] else
              Row(
                children: [
                  code,
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: Align(alignment: Alignment.centerRight, child: pill),
                  ),
                ],
              ),
            const SizedBox(height: Space.xs),
            Text(
              dtc.description ?? 'Description not available',
              style: text.bodyMedium?.copyWith(
                color: dtc.description == null
                    ? BrandColors.muted
                    : BrandColors.lightGrey,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${dtc.status.label} · ${dtc.ecuLabel}',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// The self-tests the car has: a segmented ring of how many are ready, then
/// each one with why an unfinished test may still be running.
class ReadinessCard extends StatelessWidget {
  const ReadinessCard({super.key, required this.report});
  final DiagnosticReport report;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = ReportContent(report);
    final r = report.readiness!;
    final fitted = r.fitted.length;
    final lead = MergeSemantics(
      child: Row(
        children: [
          if (fitted > 0) ...[
            ScoreRing(
              value: r.readyCount.toDouble(),
              max: fitted.toDouble(),
              segments: fitted,
              size: 56,
              semanticLabel: '${r.readyCount} of $fitted ready',
            ),
            const SizedBox(width: Space.l),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.readinessSummary!, style: text.titleMedium),
                const SizedBox(height: 2),
                Text(r.ignition.label, style: text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FactCard(lead: lead, facts: c.readinessFacts),
        const SizedBox(height: Space.m),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: InfoNote(text: ReportContent.readinessNote),
        ),
      ],
    );
  }
}

/// Every reading in one card, grouped by kind under small headings.
class ReadingsCard extends StatelessWidget {
  const ReadingsCard({super.key, required this.groups});
  final List<ReadingGroup> groups;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, g) in groups.indexed) ...[
            if (i > 0) const Divider(height: Space.xl, thickness: 1),
            Padding(
              padding: const EdgeInsets.only(top: Space.m, bottom: Space.xs),
              child: Semantics(
                header: true,
                child: Row(
                  children: [
                    Icon(
                      g.category == null
                          ? Icons.more_horiz_rounded
                          : categoryIcon(g.category!),
                      size: 16,
                      color: BrandColors.muted,
                    ),
                    const SizedBox(width: Space.s),
                    Expanded(
                      child: Text(
                        g.title,
                        style: text.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ...divided([for (final f in g.facts) FactRow(f)]),
          ],
        ],
      ),
    );
  }
}

/// The AI's words, clearly marked as interpretation and never as a diagnosis.
class AiExplanationCard extends StatelessWidget {
  const AiExplanationCard({super.key, required this.report});
  final DiagnosticReport report;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final a = report.aiAnswer!;
    final safetyColor = switch (a.safetyLevel) {
      SafetyLevel.okToDrive => BrandColors.success,
      SafetyLevel.driveWithCaution => BrandColors.caution,
      SafetyLevel.avoidDriving => BrandColors.danger,
      SafetyLevel.stopSafely => BrandColors.danger,
      SafetyLevel.unknown => BrandColors.muted,
    };
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome,
                size: 14,
                color: BrandColors.muted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'AI interpretation · not a diagnosis',
                  style: text.bodySmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.m),
          if (report.aiQuestion != null) ...[
            Text(
              '“${report.aiQuestion}”',
              style: text.bodyMedium?.copyWith(
                color: BrandColors.muted,
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: Space.m),
          ],
          Text(
            a.summary,
            style: text.bodyLarge?.copyWith(color: BrandColors.white),
          ),
          const SizedBox(height: Space.l),
          Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: safetyColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Safety: ${a.safetyLevel.label}',
                  style: text.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: BrandColors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.m),
          Text(a.disclaimer, style: text.bodySmall),
        ],
      ),
    );
  }
}

/// Rule-based next steps, numbered.
class NextStepsCard extends StatelessWidget {
  const NextStepsCard({super.key, required this.steps});
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, s) in steps.indexed) ...[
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
                        color: BrandColors.muted,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                  ),
                  Expanded(child: Text(s, style: text.bodyMedium)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

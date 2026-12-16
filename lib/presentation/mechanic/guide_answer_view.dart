import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../mechanic/mechanic_guide.dart';
import '../../dtc/dtc.dart';
import '../../dtc/dtc_guidance.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../obd/metric_catalog.dart' as catalog;
import '../battery/battery_test_screen.dart';
import '../connect/connect_screen.dart';
import '../dashboard/metric_detail_screen.dart';
import '../faults/fault_detail_screen.dart';
import '../report/report_screen.dart';
import '../widgets/design_system.dart';

/// Colour of an answer's status dot. Colour is never the only signal: the
/// headline next to it always says the same thing in words.
Color guideToneColor(GuideTone tone) => switch (tone) {
  GuideTone.good => BrandColors.success,
  GuideTone.neutral => BrandColors.muted,
  GuideTone.notice => BrandColors.yellow,
  GuideTone.caution => BrandColors.caution,
  GuideTone.alert => BrandColors.danger,
};

/// The same colours the Faults tab gives each guidance level.
Color _levelColor(GuidanceLevel level) => switch (level) {
  GuidanceLevel.checkSoon => BrandColors.yellow,
  GuidanceLevel.inspectPromptly => BrandColors.caution,
  GuidanceLevel.stopAndInspect => BrandColors.danger,
};

/// A status dot and a few words: an answer at a glance.
class GuideVerdict extends StatelessWidget {
  const GuideVerdict({super.key, required this.tone, required this.text});
  final GuideTone tone;
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: BrandColors.lightGrey, height: 1.35);
    // Centres the dot on the first line at any text size.
    final line =
        MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 15) * 1.35;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: (line - 8) / 2),
          child: _Dot(color: guideToneColor(tone)),
        ),
        const SizedBox(width: Space.s + 2),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}

/// "Built-in guide – general information, not a diagnosis", on every answer.
class GuideLabel extends StatelessWidget {
  const GuideLabel({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(
            Icons.menu_book_outlined,
            size: 15,
            color: BrandColors.muted,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            MechanicGuide.label,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
      ],
    );
  }
}

/// The body of one answer: summary, sections, notes, next steps and where
/// the answer came from.
class GuideAnswerView extends StatelessWidget {
  const GuideAnswerView({super.key, required this.answer});
  final GuideAnswer answer;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final a = answer;
    final summary = Text(
      a.summary,
      style: t.bodyLarge?.copyWith(color: BrandColors.white, height: 1.45),
    );
    final score = a.score;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const GuideLabel(),
        const SizedBox(height: Space.l),
        if (score == null)
          summary
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ScoreRing(
                value: score.value.toDouble(),
                max: score.max.toDouble(),
                segments: score.max,
                size: 64,
                caption: 'ready',
                semanticLabel: '${score.value} of ${score.max} ready',
              ),
              const SizedBox(width: Space.l),
              Expanded(child: summary),
            ],
          ),
        for (final note in a.notes)
          Padding(
            padding: const EdgeInsets.only(top: Space.m),
            child: InfoNote(
              text: note,
              icon: Icons.report_gmailerrorred_outlined,
              color: BrandColors.caution,
            ),
          ),
        for (final s in a.sections) _SectionView(section: s),
        if (a.footnote != null) ...[
          const SizedBox(height: Space.xl),
          Text(a.footnote!, style: t.bodySmall?.copyWith(height: 1.45)),
        ],
        if (a.actions.isNotEmpty) ...[
          const SizedBox(height: Space.m),
          Wrap(
            spacing: Space.s,
            children: [for (final x in a.actions) _ActionButton(action: x)],
          ),
        ],
        if (a.basedOn.isNotEmpty) ...[
          SizedBox(height: a.actions.isEmpty ? Space.l : Space.xs),
          Text(
            a.basedOn.join(' · '),
            style: t.labelMedium?.copyWith(fontSize: 12.5),
          ),
        ],
      ],
    );
  }
}

class _SectionView extends StatelessWidget {
  const _SectionView({required this.section});
  final GuideSection section;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    var step = 0;
    final items = <Widget>[];
    for (final item in section.items) {
      items.add(switch (item) {
        GuideCodeItem() => _CodeEntry(item: item),
        GuideStepItem() => _StepEntry(number: ++step, item: item),
        GuideFactItem() => InfoRow(
          label: item.label,
          value: item.value,
          padding: const EdgeInsets.symmetric(vertical: 6),
        ),
        GuideReadingItem() => _ReadingEntry(item: item),
        GuideTextItem() => _TextEntry(item: item),
        GuideBulletItem() => _Bullet(text: item.text),
      });
    }
    return Padding(
      padding: const EdgeInsets.only(top: Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              section.title,
              style: t.titleSmall?.copyWith(color: BrandColors.muted),
            ),
          ),
          const SizedBox(height: Space.m),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              SizedBox(height: _gap(section.items[i - 1], section.items[i])),
            items[i],
          ],
        ],
      ),
    );
  }

  /// Facts sit tight like a list (each row has its own padding), bullets
  /// close together, everything else with room to breathe.
  static double _gap(GuideItem a, GuideItem b) {
    if (a is GuideFactItem && b is GuideFactItem) return 0;
    if (a is GuideBulletItem && b is GuideBulletItem) return Space.s;
    return Space.m;
  }
}

/// One fault code: tap for the full fault page.
class _CodeEntry extends StatelessWidget {
  const _CodeEntry({required this.item});
  final GuideCodeItem item;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = item.code;
    final g = item.guidance;
    return MergeSemantics(
      child: MghCard(
        tone: CardTone.raised,
        radius: Radii.control,
        padding: const EdgeInsets.fromLTRB(Space.l, 14, Space.s, 14),
        onTap: () => FaultDetailScreen.open(context, c),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: Space.s,
                    runSpacing: Space.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        c.code,
                        style: t.titleMedium?.copyWith(
                          color: BrandColors.white,
                          fontFeatures: AppTheme.tabular,
                        ),
                      ),
                      _Badge(g.level.label, color: _levelColor(g.level)),
                      if (c.status != DtcStatus.stored) _Badge(c.status.label),
                    ],
                  ),
                  const SizedBox(height: Space.xs + 2),
                  Text(
                    item.meaning,
                    style: t.bodyMedium?.copyWith(
                      color: item.described
                          ? BrandColors.lightGrey
                          : BrandColors.muted,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    '${g.family} · ${g.level.summary}',
                    style: t.bodySmall?.copyWith(height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.xs),
            const Icon(Icons.chevron_right_rounded, color: BrandColors.faint),
          ],
        ),
      ),
    );
  }
}

/// A numbered check, with who it is for.
class _StepEntry extends StatelessWidget {
  const _StepEntry({required this.number, required this.item});
  final int number;
  final GuideStepItem item;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 26,
            child: Text(
              '$number',
              style: t.titleMedium?.copyWith(
                color: BrandColors.muted,
                fontFeatures: AppTheme.tabular,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title, style: t.titleMedium?.copyWith(height: 1.35)),
                if (item.detail != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.detail!,
                    style: t.bodyMedium?.copyWith(
                      color: BrandColors.muted,
                      height: 1.45,
                    ),
                  ),
                ],
                const SizedBox(height: Space.xs),
                Text(
                  item.who.label,
                  style: t.labelMedium?.copyWith(
                    color: item.who == GuideWho.you
                        ? BrandColors.lightGrey
                        : BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A current reading outside (or inside) what is typical: tap to learn more.
class _ReadingEntry extends StatelessWidget {
  const _ReadingEntry({required this.item});
  final GuideReadingItem item;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = item.reading;
    final (color, word) = switch (r.status) {
      catalog.MetricStatus.alert => (BrandColors.danger, 'Alert'),
      catalog.MetricStatus.unusual => (BrandColors.caution, 'Unusual'),
      catalog.MetricStatus.typical => (BrandColors.success, 'Typical'),
      catalog.MetricStatus.unknown => (BrandColors.muted, 'No verdict'),
    };
    return MergeSemantics(
      child: MghCard(
        tone: CardTone.raised,
        radius: Radii.control,
        padding: const EdgeInsets.fromLTRB(Space.l, 14, Space.s, 14),
        onTap: () => MetricDetailScreen.open(context, r.key),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.info.title, style: t.titleMedium),
                  const SizedBox(height: Space.xs),
                  Wrap(
                    spacing: Space.s,
                    runSpacing: Space.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(r.valueText, style: t.numeral(20, color: color)),
                      _Badge(word, color: color),
                    ],
                  ),
                  const SizedBox(height: Space.s),
                  Text(
                    item.note,
                    style: t.bodyMedium?.copyWith(
                      color: BrandColors.lightGrey,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    r.info.typical,
                    style: t.bodySmall?.copyWith(height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.xs),
            const Icon(Icons.chevron_right_rounded, color: BrandColors.faint),
          ],
        ),
      ),
    );
  }
}

class _TextEntry extends StatelessWidget {
  const _TextEntry({required this.item});
  final GuideTextItem item;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final body = Text(
      item.text,
      style: t.bodyMedium?.copyWith(color: BrandColors.lightGrey, height: 1.45),
    );
    if (item.title == null) return body;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.title!, style: t.titleMedium?.copyWith(height: 1.35)),
          const SizedBox(height: 3),
          body,
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final style = t.bodyMedium?.copyWith(
      color: BrandColors.lightGrey,
      height: 1.45,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: SizedBox(
            width: 18,
            child: Text('•', style: style?.copyWith(color: BrandColors.muted)),
          ),
        ),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}

/// A quiet next step. The page's one gold button lives in the summary card.
class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.action});
  final GuideAction action;

  @override
  Widget build(BuildContext context) {
    final faults = context.read<FaultScanController>();
    final (icon, label, onTap) = switch (action) {
      GuideAction.connect => (
        Icons.bluetooth_searching_rounded,
        'Connect My IQ',
        () => ConnectScreen.open(context),
      ),
      GuideAction.demo => (
        Icons.science_outlined,
        'Try the demo IQ',
        () => ConnectScreen.open(context, openDemo: true),
      ),
      GuideAction.scan => (Icons.search_rounded, 'Scan for codes', faults.scan),
      GuideAction.report => (
        Icons.description_outlined,
        'Create diagnostic report',
        () => ReportScreen.openDraft(context),
      ),
      GuideAction.batteryTest => (
        Icons.battery_charging_full_rounded,
        'Run the battery test',
        () => BatteryTestScreen.open(context),
      ),
    };
    return TextButton.icon(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: Space.xs),
        minimumSize: const Size(44, 44),
      ),
      onPressed: () {
        Haptics.tap();
        onTap();
      },
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }
}

/// A [Pill] that stops growing at 160 % text, like the design system's other
/// badges, so a level such as "Inspect promptly" stays whole on a small phone.
class _Badge extends StatelessWidget {
  const _Badge(this.label, {this.color = BrandColors.muted});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.6,
    child: Pill(label, color: color),
  );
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

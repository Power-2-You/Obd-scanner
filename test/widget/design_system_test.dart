import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/presentation/widgets/connection_pill.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/vehicle/health_score.dart';
import 'package:provider/provider.dart';

import 'app_flow_test.dart' show NoRadioGateway;

/// The shared components every screen is built from: they render, speak
/// sensibly to VoiceOver, honour Reduce Motion, and survive 200 % text on
/// the smallest phone.
void main() {
  // One theme for every test: a new ThemeData would animate the change.
  final theme = AppTheme.dark();

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    double text = 1,
    bool reduceMotion = false,
    Size size = const Size(393, 852),
    Widget? bottomBar,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(text),
            disableAnimations: reduceMotion,
          ),
          child: app!,
        ),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(Space.screen),
            children: [child],
          ),
          bottomNavigationBar: bottomBar,
        ),
      ),
    );
    await tester.pump();
  }

  double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  group('theme', () {
    test('muted text stays above 4.5:1 on every surface tone', () {
      for (final bg in [
        BrandColors.charcoal,
        BrandColors.cardTop,
        BrandColors.cardBottom,
        BrandColors.raisedTop,
        BrandColors.raisedBottom,
        BrandColors.emphasisTop,
        BrandColors.emphasisBottom,
        BrandColors.sheet,
        BrandColors.surfaceHigh,
      ]) {
        expect(
          contrast(BrandColors.muted, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'muted on $bg',
        );
      }
      expect(
        contrast(BrandColors.charcoal, BrandColors.yellow),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('text roles derive from the theme text styles', () {
      final t = theme.textTheme;
      final n = t.numeral(28);
      expect(n.fontFamily, t.displayMedium!.fontFamily);
      expect(n.fontSize, 28);
      expect(n.fontFeatures, AppTheme.tabular);
      expect(n.letterSpacing, lessThan(0));
      expect(t.unit(14).color, BrandColors.muted);
      expect(t.labelMedium!.fontSize, 13);
      expect(t.titleSmall!.fontWeight, FontWeight.w600);
    });

    test('radii and lit-edge surfaces are tokens', () {
      expect(AppTheme.radius, Radii.card);
      expect(AppTheme.radiusControl, Radii.control);
      expect(theme.bottomSheetTheme.shape, isA<LitEdgeBorder>());
      expect(theme.dialogTheme.shape, isA<LitEdgeBorder>());
      expect(theme.snackBarTheme.shape, isA<LitEdgeBorder>());
      expect(theme.popupMenuTheme.shape, isA<LitEdgeBorder>());
    });

    test('LitEdgeBorder scales, lerps and copies', () {
      const a = LitEdgeBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
      );
      final b = a.copyWith(edge: BrandColors.litEdgeGold);
      expect(b.edge, BrandColors.litEdgeGold);
      expect(a.scale(2), isA<LitEdgeBorder>());
      final mid = a.lerpTo(b, 0.5)! as LitEdgeBorder;
      expect(mid.edge, Color.lerp(a.edge, b.edge, 0.5));
      expect(
        a,
        const LitEdgeBorder(
          borderRadius: BorderRadius.all(Radius.circular(10)),
        ),
      );
    });
  });

  group('MghCard and Pressable', () {
    testWidgets('a tappable card is a button and taps once', (tester) async {
      var taps = 0;
      final handle = tester.ensureSemantics();
      await show(
        tester,
        MghCard(onTap: () => taps++, child: const Text('Work ute')),
      );
      await tester.tap(find.text('Work ute'));
      await tester.pump(Motion.quick);
      expect(taps, 1);
      expect(
        tester.getSemantics(find.text('Work ute')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('highlight is the emphasis tone with a gold lit edge', (
      tester,
    ) async {
      await show(tester, const MghCard(highlight: true, child: Text('A')));
      final edges = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.foregroundPainter)
          .whereType<LitEdgePainter>();
      expect(edges.map((p) => p.color), contains(BrandColors.litEdgeGold));
    });

    testWidgets('presses scale, or dim under Reduce Motion', (tester) async {
      await show(tester, Pressable(onTap: () {}, child: const Text('Tap')));
      expect(find.byType(AnimatedScale), findsOneWidget);
      await show(
        tester,
        Pressable(onTap: () {}, child: const Text('Tap')),
        reduceMotion: true,
      );
      expect(find.byType(AnimatedScale), findsNothing);
      expect(find.byType(AnimatedOpacity), findsOneWidget);
    });

    testWidgets('keyboard activation taps', (tester) async {
      var taps = 0;
      var longs = 0;
      await show(
        tester,
        Pressable(
          onTap: () => taps++,
          onLongPress: () => longs++,
          child: const Text('Tap'),
        ),
      );
      Actions.invoke(tester.element(find.text('Tap')), const ActivateIntent());
      expect(taps, 1);
      await tester.longPress(find.text('Tap'));
      expect(longs, 1);
    });
  });

  group('ArcGauge', () {
    testWidgets('speaks label, value and unit; caution when above', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        const ArcGauge(
          label: 'Engine',
          unit: 'rpm',
          min: 0,
          max: 8000,
          value: 6400,
          warnAbove: 6000,
        ),
      );
      expect(find.bySemanticsLabel('Engine 6400 rpm, caution'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('unavailable shows the reason, never a zero', (tester) async {
      await show(
        tester,
        const ArcGauge(
          label: 'Speed',
          unit: 'km/h',
          min: 0,
          max: 240,
          unavailableText: 'Not supported by vehicle',
        ),
      );
      expect(find.text('Not supported by vehicle'), findsOneWidget);
      expect(find.text('0'), findsNothing);
    });

    testWidgets('numbered ticks move the label to the foot; live pulses '
        'only without Reduce Motion', (tester) async {
      Widget gauge() => ArcGauge(
        label: 'Engine',
        unit: 'rpm',
        min: 0,
        max: 8000,
        value: 2450,
        warnAbove: 6000,
        tickLabel: (v) => '${(v / 1000).round()}',
        live: true,
      );
      await show(tester, gauge());
      expect(find.text('Engine'), findsOneWidget);
      expect(find.byType(LiveDot), findsOneWidget);
      expect(tester.hasRunningAnimations, isTrue);

      await show(tester, gauge(), reduceMotion: true);
      await tester.pump(const Duration(seconds: 2));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('MetricTile', () {
    testWidgets('reads "label, value unit, status"', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        const SizedBox(
          height: 112,
          child: MetricTile(
            label: 'Oil temp',
            unit: '°C',
            value: 124,
            status: MetricStatus.caution,
            scale: ReadingScale(
              min: 0,
              max: 150,
              typical: TypicalBand(90, 115),
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Oil temp, 124 °C, caution'), findsOne);
      expect(find.byType(RangeBar), findsOneWidget);
      handle.dispose();
    });

    testWidgets('calculated values say so', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        const SizedBox(
          height: 112,
          child: MetricTile(
            label: 'Fuel use',
            unit: 'L/100 km',
            value: 8.4,
            decimals: 1,
            calculated: true,
            history: [9, 8.8, 8.4],
          ),
        ),
      );
      expect(find.text('≈ calc'), findsOneWidget);
      expect(find.byType(Sparkline), findsOneWidget);
      expect(
        find.bySemanticsLabel('Fuel use, 8.4 L/100 km, calculated'),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('no value: the reason, no trend', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        const SizedBox(
          height: 112,
          child: MetricTile(
            label: 'Throttle',
            unit: '%',
            statusText: 'Out of date',
            history: [12, 14, 13],
          ),
        ),
      );
      expect(find.text('Out of date'), findsOneWidget);
      expect(find.byType(Sparkline), findsNothing);
      expect(find.bySemanticsLabel('Throttle, Out of date'), findsOne);
      handle.dispose();
    });

    testWidgets('legacy accent still tints and is spoken', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await show(
        tester,
        SizedBox(
          height: 112,
          child: MetricTile(
            icon: Icons.warning_rounded,
            label: 'Check engine',
            unit: 'codes',
            value: 3,
            accent: BrandColors.danger,
            onTap: () => taps++,
          ),
        ),
      );
      final node = tester.getSemantics(
        find.bySemanticsLabel('Check engine, 3 codes, alert'),
      );
      expect(node, isSemantics(isButton: true, hasTapAction: true));
      await tester.tap(find.text('Check engine'));
      expect(taps, 1);
      handle.dispose();
    });

    testWidgets('shows each reading as it arrives – no counting up', (
      tester,
    ) async {
      Widget tile(double v) => SizedBox(
        height: 112,
        child: MetricTile(label: 'Coolant', unit: '°C', value: v),
      );
      await show(tester, tile(38));
      expect(find.text('38'), findsOneWidget);
      await show(tester, tile(45));
      expect(find.text('45'), findsOneWidget);
    });

    testWidgets('works without a fixed height (in a list)', (tester) async {
      await show(
        tester,
        const MetricTile(label: 'Battery', unit: 'V', value: 12.6, decimals: 1),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('12.6'), findsOneWidget);
    });
  });

  group('RangeBar', () {
    const scale = ReadingScale(
      min: -40,
      max: 130,
      typical: TypicalBand(80, 105),
    );

    testWidgets('says where the value sits against typical', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        const RangeBar(
          label: 'Coolant',
          scale: scale,
          value: 112,
          unit: '°C',
          showLabels: true,
        ),
      );
      expect(
        find.bySemanticsLabel(
          'Coolant: 112 °C, above typical (typical 80 to 105 °C)',
        ),
        findsOne,
      );
      expect(find.text('Typical 80–105 °C'), findsOneWidget);
      await show(tester, const RangeBar(label: 'Coolant', scale: scale));
      expect(
        find.bySemanticsLabel('Coolant: no reading, typical 80 to 105'),
        findsOne,
      );
      handle.dispose();
    });
  });

  group('LiveLineChart', () {
    final now = DateTime(2026, 10, 26, 10);
    DateTime ago(int s) => now.subtract(Duration(seconds: s));

    test('relative time labels', () {
      String l(int s) => LiveLineChart.relativeLabel(Duration(seconds: s));
      expect(l(0), 'now');
      expect(l(45), '45 s ago');
      expect(l(300), '5 min ago');
      expect(l(150), '2.5 min ago');
      expect(l(3600), '1 h ago');
      expect(l(5400), '1.5 h ago');
    });

    testWidgets('summarises latest, lowest, highest and typical', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        LiveLineChart(
          label: 'Coolant temperature',
          unit: '°C',
          now: now,
          window: const Duration(minutes: 5),
          typical: const TypicalBand(80, 105),
          // Deliberately out of order: the chart sorts them.
          points: [
            ChartPoint(ago(10), 91),
            ChartPoint(ago(200), 64),
            ChartPoint(ago(100), 95),
            ChartPoint(ago(0), 90),
          ],
        ),
      );
      expect(
        find.bySemanticsLabel(
          'Coolant temperature chart, last 5 minutes. Latest 90 °C. '
          'Lowest 64, highest 95. Typical 80 to 105 °C.',
        ),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('gaps stay gaps and a stopped reading is not current', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        LiveLineChart(
          label: 'Battery',
          unit: 'V',
          decimals: 1,
          now: now,
          window: const Duration(minutes: 2),
          points: [
            ChartPoint(ago(100), 12.6),
            ChartPoint(ago(90), 12.5),
            ChartPoint.gap(ago(60)),
            ChartPoint(ago(40), 14.1),
            ChartPoint.gap(ago(30)),
          ],
        ),
      );
      expect(
        find.bySemanticsLabel(RegExp('Latest 14.1 V, 40 s ago.*No current')),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('empty and single-point charts', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        LiveLineChart(label: 'Boost', unit: 'kPa', now: now, points: const []),
      );
      expect(find.bySemanticsLabel(RegExp('No readings yet')), findsOne);
      await show(
        tester,
        LiveLineChart(
          label: 'Boost',
          unit: 'kPa',
          now: now,
          points: [ChartPoint(now, 101)],
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel(RegExp('Latest 101 kPa')), findsOne);
      handle.dispose();
    });
  });

  group('ScoreRing, StatChip, InfoRow', () {
    testWidgets('rings speak their score; unknown is not zero', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        const Row(
          children: [
            ScoreRing(value: 92, color: BrandColors.success),
            ScoreRing(value: 5, max: 6, segments: 6),
            ScoreRing(value: null),
          ],
        ),
      );
      expect(find.bySemanticsLabel('92 out of 100'), findsOne);
      expect(find.bySemanticsLabel('5 of 6'), findsOne);
      expect(find.bySemanticsLabel('No score yet'), findsOne);
      expect(find.text('5/6'), findsOneWidget);
      expect(find.text('–'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('rings fill at once under Reduce Motion', (tester) async {
      await show(tester, const ScoreRing(value: 80), reduceMotion: true);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('stat chips read "label, value unit" and are 44 pt', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        const Align(
          alignment: Alignment.centerLeft,
          child: StatChip(value: '14.1', unit: 'V', label: 'Battery'),
        ),
      );
      expect(find.bySemanticsLabel('Battery, 14.1 V'), findsOne);
      expect(
        tester.getSize(find.byType(StatChip)).height,
        greaterThanOrEqualTo(44),
      );
      handle.dispose();
    });

    testWidgets('info rows read label and value together', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await show(
        tester,
        MghCard(
          child: InfoRow(
            label: 'Fuel system',
            value: 'Closed loop',
            onTap: () => taps++,
          ),
        ),
      );
      expect(
        tester.getSemantics(find.text('Fuel system')),
        isSemantics(
          label: 'Fuel system\nClosed loop',
          isButton: true,
          hasTapAction: true,
        ),
      );
      await tester.tap(find.text('Closed loop'));
      expect(taps, 1);
      handle.dispose();
    });
  });

  group('headers, chips and banners', () {
    testWidgets('section header: heading with count, 44-pt action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var seen = 0;
      await show(
        tester,
        SectionHeader(
          title: 'Stored codes',
          count: 3,
          actionLabel: 'See all',
          onAction: () => seen++,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Stored codes, 3')),
        isSemantics(isHeader: true),
      );
      final action = find.widgetWithText(TextButton, 'See all');
      expect(tester.getSize(action).height, greaterThanOrEqualTo(44));
      await tester.tap(action);
      expect(seen, 1);
      handle.dispose();
    });

    testWidgets('SectionTitle still works', (tester) async {
      await show(
        tester,
        const SectionTitle('Recent reports', trailing: Text('Latest 5')),
      );
      expect(find.text('Recent reports'), findsOneWidget);
      expect(find.text('Latest 5'), findsOneWidget);
    });

    testWidgets('filter chips: one selected, announced, 44-pt targets', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      String? picked;
      await show(
        tester,
        FilterChips<String>(
          selected: 'all',
          onSelected: (v) => picked = v,
          options: const [
            FilterOption('all', 'All', count: 24),
            FilterOption('engine', 'Engine', icon: Icons.speed_rounded),
          ],
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('All, 24')),
        isSemantics(
          isSelected: true,
          isButton: true,
          isInMutuallyExclusiveGroup: true,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Engine')),
        isSemantics(isSelected: false),
      );
      expect(
        tester.getSize(find.bySemanticsLabel('Engine')).height,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(find.text('All'));
      expect(picked, isNull, reason: 'already selected');
      await tester.tap(find.text('Engine'));
      expect(picked, 'engine');
      handle.dispose();
    });

    testWidgets('simulated banner is slim but says so in full', (tester) async {
      final handle = tester.ensureSemantics();
      // Wide enough for the square test font to fit one line.
      await show(tester, const SimulatedBanner(), size: const Size(900, 600));
      expect(find.textContaining('Simulated data'), findsOneWidget);
      expect(find.bySemanticsLabel(SimulatedBanner.spokenText), findsOne);
      expect(tester.getSize(find.byType(SimulatedBanner)).height, lessThan(48));
      handle.dispose();
    });

    testWidgets('empty state has a heading and its action', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        EmptyState(
          icon: Icons.history_rounded,
          title: 'No trips yet',
          message: 'Drive with the IQ connected.',
          action: FilledButton(onPressed: () {}, child: const Text('Connect')),
        ),
      );
      expect(
        tester.getSemantics(find.text('No trips yet')),
        isSemantics(isHeader: true),
      );
      expect(find.text('Connect'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('glass blurs only when asked', (tester) async {
      await show(tester, const GlassPanel(child: Text('Glass')));
      expect(find.byType(BackdropFilter), findsOneWidget);
      await show(tester, const GlassPanel(blur: 0, child: Text('Glass')));
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('FloatingNavBar', () {
    Widget bar(int index, ValueChanged<int> onSelect) => FloatingNavBar(
      index: index,
      onSelect: onSelect,
      items: const [
        NavItem('Dashboard', Icons.speed_outlined, Icons.speed),
        NavItem(
          'Faults',
          Icons.warning_amber_outlined,
          Icons.warning,
          badge: true,
        ),
        NavItem('AI Mechanic', Icons.auto_awesome_outlined, Icons.auto_awesome),
        NavItem('Shop', Icons.storefront_outlined, Icons.storefront_rounded),
        NavItem('Garage', Icons.garage_outlined, Icons.garage),
      ],
    );

    testWidgets('tabs are buttons; the active one is selected; badges say '
        'they need attention', (tester) async {
      final handle = tester.ensureSemantics();
      int? tapped;
      await show(
        tester,
        const SizedBox(),
        bottomBar: bar(0, (i) => tapped = i),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Dashboard')),
        isSemantics(isButton: true, isSelected: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Faults')),
        isSemantics(isSelected: false, value: 'Needs attention'),
      );
      await tester.tap(find.text('Garage'));
      expect(tapped, 4);
      handle.dispose();
    });

    testWidgets('the gold pill glides, or jumps under Reduce Motion', (
      tester,
    ) async {
      await show(tester, const SizedBox(), bottomBar: bar(1, (_) {}));
      expect(
        tester
            .widget<AnimatedPositioned>(find.byType(AnimatedPositioned))
            .duration,
        Motion.base,
      );
      await show(
        tester,
        const SizedBox(),
        bottomBar: bar(1, (_) {}),
        reduceMotion: true,
      );
      expect(
        tester
            .widget<AnimatedPositioned>(find.byType(AnimatedPositioned))
            .duration,
        Duration.zero,
      );
    });
  });

  group('HealthCard', () {
    testWidgets('score, how it was worked out, and the details sheet', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final health = HealthScore.compute(
        const HealthInputs(
          milOn: false,
          storedCodes: 0,
          pendingCodes: 0,
          coolantC: 92,
          rpm: 800,
          batteryV: 14.1,
        ),
      );
      await show(tester, HealthCard(health: health));
      expect(find.text('Looking healthy'), findsOneWidget);
      expect(find.text('Calculated from 3 live checks'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp(
            '^Vehicle health. Looking healthy, '
            'score 100 out of 100',
          ),
        ),
        findsOne,
      );
      await tester.tap(find.text('Looking healthy'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Score 100/100 from 3 checks.'), findsOneWidget);
      handle.dispose();
    });
  });

  group('large text and the newer options', () {
    // The smallest phone, and a size above the 150 % point where side-by-side
    // layouts stack.
    const small = Size(320, 568);

    testWidgets('info rows stack label, value and detail above 150% text', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      const rows = MghCard(
        padding: EdgeInsets.symmetric(horizontal: Space.l),
        child: Column(
          children: [
            InfoRow(
              icon: Icons.route_outlined,
              label: 'Distance driven',
              value: '1,204 km',
              detail: 'Since the codes were cleared',
              trailing: Icon(Icons.chevron_right_rounded),
            ),
            InfoRow(
              label: 'Fuel system',
              value: 'Closed loop (using oxygen sensor)',
              stacked: true,
            ),
            InfoRow(label: 'Lowest', value: '38 °C', sideBySide: true),
          ],
        ),
      );
      Rect at(String text) => tester.getRect(find.text(text));

      // Side by side at 150 %: the value is right of its label.
      await show(tester, rows, text: 1.5, size: small);
      expect(at('1,204 km').left, greaterThan(at('Distance driven').right));
      expect(find.byIcon(Icons.route_outlined), findsOneWidget);
      // A phrase goes under its label at any size.
      expect(
        at('Closed loop (using oxygen sensor)').top,
        greaterThanOrEqualTo(at('Fuel system').bottom),
      );

      // One under another above it, each from the same left edge, the
      // decorative icon left out and the chevron kept on the right.
      await show(tester, rows, text: 1.6, size: small);
      expect(tester.takeException(), isNull);
      final label = at('Distance driven');
      final value = at('1,204 km');
      final detail = at('Since the codes were cleared');
      expect(value.top, greaterThanOrEqualTo(label.bottom));
      expect(detail.top, greaterThanOrEqualTo(value.bottom));
      expect(value.left, label.left);
      expect(detail.left, label.left);
      expect(find.byIcon(Icons.route_outlined), findsNothing);
      // A short pair that always fits keeps its line.
      expect(at('38 °C').left, greaterThan(at('Lowest').right));
      expect(
        tester.getRect(find.byIcon(Icons.chevron_right_rounded)).left,
        greaterThan(label.right),
      );
      // Still read as one fact.
      expect(
        tester.getSemantics(find.text('Fuel system')),
        isSemantics(label: 'Fuel system\nClosed loop (using oxygen sensor)'),
      );
      handle.dispose();
    });

    testWidgets('pills stop growing at 160% and wrap instead of cutting the '
        'state short', (tester) async {
      await show(
        tester,
        const Align(
          alignment: Alignment.centerLeft,
          child: Pill(
            'Check-engine light on',
            color: BrandColors.danger,
            icon: Icons.error_outline_rounded,
          ),
        ),
        text: 2,
        size: small,
      );
      final words = find.text('Check-engine light on');
      final label = tester.widget<Text>(words);
      expect(
        label.textScaler?.scale(10),
        closeTo(10 * Pill.maxTextScale, 1e-9),
      );
      expect(label.maxLines, 2);
      final paragraph = tester.renderObject<RenderParagraph>(words);
      expect(paragraph.didExceedMaxLines, isFalse, reason: 'nothing is cut');
      // The icon grows with the (clamped) text.
      expect(
        tester.getSize(find.byIcon(Icons.error_outline_rounded)).width,
        closeTo(13 * Pill.maxTextScale, 0.01),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('estimated tiles say so, and say "estimated"', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        const SizedBox(
          height: 112,
          child: MetricTile(
            label: 'Fuel flow',
            unit: 'L/h',
            value: 3.1,
            decimals: 1,
            calculated: true,
            estimated: true,
            history: [2.9, 3.0, 3.1],
          ),
        ),
      );
      expect(find.text('≈ est.'), findsOneWidget);
      expect(find.text('≈ calc'), findsNothing);
      expect(find.bySemanticsLabel('Fuel flow, 3.1 L/h, estimated'), findsOne);
      handle.dispose();
    });

    testWidgets('stat chips: their own spoken words, compact density, and '
        'centred when stretched', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        const SizedBox(
          height: 120,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: StatChip(
                  icon: Icons.fact_check_outlined,
                  value: '5/6',
                  label: 'Self-tests ready',
                  semanticLabel: 'Self-tests ready, 5 of 6',
                ),
              ),
              SizedBox(width: Space.s),
              Expanded(
                child: StatChip(
                  icon: Icons.battery_charging_full_rounded,
                  value: '14.1',
                  unit: 'V',
                  label: 'Battery',
                  compact: true,
                ),
              ),
            ],
          ),
        ),
      );
      expect(find.bySemanticsLabel('Self-tests ready, 5 of 6'), findsOne);
      expect(find.bySemanticsLabel('Battery, 14.1 V'), findsOne);
      for (final (value, label) in [
        ('5/6', 'Self-tests ready'),
        ('14.1 V', 'Battery'),
      ]) {
        final chip = tester.getRect(
          find.ancestor(of: find.text(label), matching: find.byType(StatChip)),
        );
        final middle =
            (tester.getRect(find.text(value)).top +
                tester.getRect(find.text(label)).bottom) /
            2;
        expect(chip.height, 120);
        expect(middle, closeTo(chip.center.dy, 1), reason: label);
      }
      // Compact: less room before the words.
      double inset(String label) =>
          tester.getRect(find.text(label)).left -
          tester
              .getRect(
                find.ancestor(
                  of: find.text(label),
                  matching: find.byType(StatChip),
                ),
              )
              .left;
      expect(inset('Battery'), lessThan(inset('Self-tests ready')));
      handle.dispose();
    });

    for (final scale in [1.3, 1.4, 1.5]) {
      testWidgets('a section header with a count and a long action fits at '
          '${(scale * 100).round()}% on a 320-point phone', (tester) async {
        await show(
          tester,
          const SectionHeader(
            title: 'Since codes were cleared',
            icon: Icons.history_rounded,
            count: 12,
            actionLabel: 'All reminders and history',
            onAction: _noop,
          ),
          text: scale,
          size: small,
        );
        expect(tester.takeException(), isNull);
        final action = find.widgetWithText(
          TextButton,
          'All reminders and history',
        );
        expect(tester.getSize(action).height, greaterThanOrEqualTo(44));
        // Too long to share the row: it sits under the title instead.
        expect(
          tester.getRect(action).top,
          greaterThanOrEqualTo(
            tester.getRect(find.text('Since codes were cleared')).bottom - 1,
          ),
        );
      });
    }

    testWidgets('a short action stays beside the title', (tester) async {
      await show(
        tester,
        const SectionHeader(
          title: 'Pinned',
          icon: Icons.push_pin_outlined,
          count: 4,
          actionLabel: 'Edit',
          onAction: _noop,
        ),
        text: 1.3,
        size: small,
      );
      final title = tester.getRect(find.text('Pinned'));
      final action = tester.getRect(find.widgetWithText(TextButton, 'Edit'));
      expect(action.left, greaterThan(title.right));
      expect(action.center.dy, closeTo(title.center.dy, 12));
    });

    testWidgets('a gauge is its own VoiceOver node, never merged into its '
        'parent', (tester) async {
      final handle = tester.ensureSemantics();
      await show(
        tester,
        Semantics(
          container: true,
          child: const Column(
            children: [
              Text('Live data'),
              ArcGauge(
                label: 'Engine',
                unit: 'rpm',
                min: 0,
                max: 8000,
                value: 2450,
              ),
            ],
          ),
        ),
      );
      expect(find.bySemanticsLabel('Engine 2450 rpm'), findsOne);
      expect(find.bySemanticsLabel('Live data'), findsOne);
      handle.dispose();
    });

    testWidgets('the health card puts its ring above the words at 200% text', (
      tester,
    ) async {
      final health = HealthScore.compute(
        const HealthInputs(
          milOn: true,
          storedCodes: 2,
          pendingCodes: 1,
          coolantC: 109,
          rpm: 800,
          batteryV: 12.9,
        ),
      );
      await show(tester, HealthCard(health: health), text: 2, size: small);
      expect(tester.takeException(), isNull);
      final ring = tester.getRect(find.byType(ScoreRing));
      final heading = tester.getRect(find.text('Vehicle health'));
      expect(heading.top, greaterThanOrEqualTo(ring.bottom));
      expect(heading.left, ring.left);
      // Every word is shown: nothing is cut to two lines.
      for (final p in tester.renderObjectList<RenderParagraph>(
        find.descendant(
          of: find.byType(HealthCard),
          matching: find.byType(RichText),
        ),
      )) {
        expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
      }

      // Beside the words at standard text.
      await show(tester, HealthCard(health: health));
      expect(
        tester.getRect(find.text('Vehicle health')).left,
        greaterThan(tester.getRect(find.byType(ScoreRing)).right),
      );
    });

    testWidgets('the connection pill says "Disconnecting" while it does', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final log = DiagnosticLog();
      final connection = ConnectionController(
        gateway: NoRadioGateway(),
        settings: SettingsRepository(MemoryDocumentStore()),
        log: log,
        telemetry: Telemetry(log: log),
      )..phase = ConnectionPhase.disconnecting;
      addTearDown(connection.dispose);
      await show(
        tester,
        ChangeNotifierProvider.value(
          value: connection,
          child: const Align(
            alignment: Alignment.centerLeft,
            child: ConnectionPill(),
          ),
        ),
        reduceMotion: true,
      );
      expect(find.text('Disconnecting'), findsOneWidget);
      expect(find.text('Connecting'), findsNothing);
      expect(
        find.bySemanticsLabel('Scanner connection: Disconnecting…'),
        findsOne,
      );
      handle.dispose();
    });
  });

  group('motion', () {
    testWidgets('live dots and the backdrop hold still under Reduce Motion', (
      tester,
    ) async {
      await show(tester, const LiveDot(), reduceMotion: true);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.hasRunningAnimations, isFalse);

      await show(
        tester,
        const SizedBox(
          height: 200,
          child: MghBackdrop(intensity: 1.5, child: SizedBox()),
        ),
        reduceMotion: true,
      );
      expect(tester.hasRunningAnimations, isFalse);
      await show(
        tester,
        const SizedBox(height: 200, child: MghBackdrop(child: SizedBox())),
      );
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  // Everything at once, at the system's largest text size, on the smallest
  // supported phone: any overflow fails here.
  for (final reduceMotion in [false, true]) {
    testWidgets('every component fits at 200% text on a 320-point phone'
        '${reduceMotion ? ' with Reduce Motion' : ''}', (tester) async {
      final now = DateTime(2026, 10, 26, 10);
      // takeException() only gives a one-line summary; keep the full report
      // so a failure names the widget that overflowed.
      final reports = <FlutterErrorDetails>[];
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        reports.add(details);
        original?.call(details);
      };
      addTearDown(() => FlutterError.onError = original);
      await show(
        tester,
        size: const Size(320, 568),
        text: 2,
        reduceMotion: reduceMotion,
        bottomBar: FloatingNavBar(
          index: 2,
          onSelect: (_) {},
          items: const [
            NavItem('Dashboard', Icons.speed_outlined, Icons.speed),
            NavItem('Faults', Icons.warning_amber_outlined, Icons.warning),
            NavItem('AI Mechanic', Icons.auto_awesome, Icons.auto_awesome),
            NavItem('Shop', Icons.storefront_outlined, Icons.storefront),
            NavItem('Garage', Icons.garage_outlined, Icons.garage),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SimulatedBanner(),
            const SectionHeader(
              title: 'Engine & electrical',
              icon: Icons.bolt_rounded,
              count: 12,
              actionLabel: 'See all',
              onAction: _noop,
            ),
            MghCard(
              child: Row(
                children: [
                  for (final numbered in [false, true])
                    Expanded(
                      child: LayoutBuilder(
                        builder: (_, box) => ArcGauge(
                          label: 'Engine',
                          unit: 'rpm',
                          min: 0,
                          max: 8000,
                          value: 2450,
                          size: box.maxWidth,
                          warnAbove: 6000,
                          live: true,
                          tickLabel: numbered
                              ? (v) => '${(v / 1000).round()}'
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Space.m),
            GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: Space.m,
                crossAxisSpacing: Space.m,
                mainAxisExtent: 112 * 2,
              ),
              children: const [
                MetricTile(
                  label: 'Coolant temperature',
                  unit: '°C',
                  value: 92,
                  categoryIcon: Icons.thermostat_rounded,
                  scale: ReadingScale(
                    min: -40,
                    max: 130,
                    typical: TypicalBand(80, 105),
                  ),
                ),
                MetricTile(
                  label: 'Fuel use',
                  unit: 'L/100 km',
                  value: 18.4,
                  decimals: 1,
                  calculated: true,
                  status: MetricStatus.caution,
                  history: [9, 12, 18.4],
                ),
                MetricTile(
                  label: 'Intake air',
                  unit: '°C',
                  statusText: 'Not supported by vehicle',
                ),
                MetricTile(
                  icon: Icons.warning_rounded,
                  label: 'Check engine',
                  unit: 'codes',
                  value: 3,
                  accent: BrandColors.danger,
                ),
              ],
            ),
            const SizedBox(height: Space.m),
            MghCard(
              child: LiveLineChart(
                label: 'Coolant temperature',
                unit: '°C',
                now: now,
                window: const Duration(minutes: 5),
                typical: const TypicalBand(80, 105),
                points: [
                  for (var s = 300; s >= 0; s -= 10)
                    ChartPoint(
                      now.subtract(Duration(seconds: s)),
                      60 + (300 - s) / 10,
                    ),
                ],
              ),
            ),
            const SizedBox(height: Space.m),
            const Wrap(
              spacing: Space.s,
              runSpacing: Space.s,
              children: [
                ScoreRing(value: 92, color: BrandColors.success),
                ScoreRing(value: 5, max: 6, segments: 6, caption: 'ready'),
                StatChip(
                  icon: Icons.battery_charging_full_rounded,
                  value: '14.1',
                  unit: 'V',
                  label: 'Battery voltage',
                ),
              ],
            ),
            FilterChips<int>(
              selected: 0,
              onSelected: (_) {},
              options: const [
                FilterOption(0, 'All', count: 24),
                FilterOption(1, 'Electrical', icon: Icons.bolt_rounded),
              ],
            ),
            const MghCard(
              child: Column(
                children: [
                  InfoRow(
                    label: 'Intake manifold absolute pressure',
                    value: 'Not supported by vehicle',
                  ),
                  RangeBar(
                    scale: ReadingScale(
                      min: -40,
                      max: 130,
                      typical: TypicalBand(80, 105),
                    ),
                    value: 92,
                    unit: '°C',
                    showLabels: true,
                  ),
                ],
              ),
            ),
            HealthCard(
              health: HealthScore.compute(
                const HealthInputs(
                  milOn: true,
                  storedCodes: 2,
                  pendingCodes: 1,
                  coolantC: 109,
                  rpm: 800,
                  batteryV: 12.9,
                ),
              ),
            ),
            const EmptyState(
              icon: Icons.history_rounded,
              title: 'No trips yet',
              message: 'Drive with the IQ connected and trips appear here.',
            ),
            const GlassPanel(child: Text('Floating')),
          ],
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      final error = tester.takeException();
      FlutterError.onError = original;
      expect(
        error,
        isNull,
        reason: reports
            .map((d) => d.toDiagnosticsNode().toStringDeep())
            .join('\n'),
      );
    });
  }
}

void _noop() {}

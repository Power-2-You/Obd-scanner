import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_garage_hero_iq/core/settings/settings_repository.dart';
import 'package:my_garage_hero_iq/core/telemetry/diagnostic_log.dart';
import 'package:my_garage_hero_iq/core/telemetry/telemetry.dart';
import 'package:my_garage_hero_iq/device/connection_controller.dart';
import 'package:my_garage_hero_iq/presentation/home/home_shell.dart';
import 'package:my_garage_hero_iq/presentation/widgets/connection_pill.dart';
import 'package:my_garage_hero_iq/presentation/widgets/design_system.dart';
import 'package:my_garage_hero_iq/storage/document_store.dart';
import 'package:my_garage_hero_iq/transport/simulated/simulated_vehicle.dart';
import 'package:my_garage_hero_iq/vehicle/health_score.dart';
import 'package:provider/provider.dart';

import '../widget/app_flow_test.dart'
    show NoRadioGateway, boot, settle, shutdown;
import 'screenshot_support.dart';

/// Renders the design-system gallery and the main screens to
/// build/screenshots/ds-*.png (see screenshot_support.dart). Skipped unless
/// --dart-define=SCREENSHOTS=true.
void main() {
  setUpAll(loadScreenshotFonts);

  // iPhone 15/16/17-sized (393 x 852 points).
  void phone(WidgetTester tester, {Size points = const Size(393, 852)}) {
    tester.view.physicalSize = points * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, Widget page, {double text = 1}) async {
    // A fresh tree each time, so a gallery starts at the top.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: page,
      ),
    );
    await settle(tester, steps: 12);
  }

  testWidgets('gallery: instruments', (tester) async {
    phone(tester);
    await show(tester, const _Page(index: 0, children: _instruments));
    await captureScreen(tester, 'ds-gallery-instruments');
  }, skip: skipScreenshots);

  testWidgets('gallery: detail', (tester) async {
    phone(tester);
    await show(tester, const _Page(index: 1, children: _detail));
    await captureScreen(tester, 'ds-gallery-detail');
    await _scroll(tester, double.infinity);
    await captureScreen(tester, 'ds-gallery-detail-end');
  }, skip: skipScreenshots);

  testWidgets('gallery: lists and chrome', (tester) async {
    phone(tester);
    await show(tester, const _Page(index: 4, children: _chrome));
    await captureScreen(tester, 'ds-gallery-chrome');
    await _scroll(tester, double.infinity);
    await captureScreen(tester, 'ds-gallery-chrome-end');
  }, skip: skipScreenshots);

  testWidgets('gallery: 200% text on a 320-point phone', (tester) async {
    phone(tester, points: const Size(320, 568));
    await show(tester, const _Page(index: 0, children: _instruments), text: 2);
    await captureScreen(tester, 'ds-gallery-instruments-200');
    await _scroll(tester, 700);
    await captureScreen(tester, 'ds-gallery-instruments-200-tiles');
    await show(tester, const _Page(index: 1, children: _detail), text: 2);
    await _scroll(tester, 1150);
    await captureScreen(tester, 'ds-gallery-detail-200');
    await _scroll(tester, double.infinity);
    await captureScreen(tester, 'ds-gallery-detail-200-end');
    await show(tester, const _Page(index: 4, children: _chrome), text: 2);
    await captureScreen(tester, 'ds-gallery-chrome-200');
    for (final (i, offset) in [
      (2, 560.0),
      (3, 1100.0),
      (4, 1700.0),
      (5, double.infinity),
    ]) {
      await _scroll(tester, offset);
      await captureScreen(tester, 'ds-gallery-chrome-200-$i');
    }
  }, skip: skipScreenshots);

  testWidgets('gallery: headers with long actions between 130% and 150%', (
    tester,
  ) async {
    phone(tester, points: const Size(320, 568));
    for (final text in [1.0, 1.4]) {
      await show(tester, const _Page(index: 0, children: _headers), text: text);
      await captureScreen(tester, 'ds-gallery-headers-${(text * 100).round()}');
    }
  }, skip: skipScreenshots);

  testWidgets('gallery: connection pill states', (tester) async {
    for (final (size, text, name) in [
      (const Size(393, 852), 1.0, 'ds-connection-pills'),
      (const Size(320, 568), 2.0, 'ds-connection-pills-200'),
    ]) {
      phone(tester, points: size);
      await show(tester, const _ConnectionPills(), text: text);
      await captureScreen(tester, name);
    }
  }, skip: skipScreenshots);

  testWidgets('main screens', (tester) async {
    final s = await boot(tester);
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    await settle(tester, steps: 10);
    await captureScreen(tester, 'ds-onboarding');

    await s.settings.completeOnboarding();
    // Steady-state shots: the one-time "For your safety" card has been
    // read (safety_support_shots_test.dart shoots it).
    await s.settings.acknowledgeLiveDataSafety();
    await s.vehicles.add(
      make: 'Toyota',
      model: 'HiLux SR5',
      year: 2019,
      engine: '2.8L turbo diesel',
      nickname: 'Work ute',
    );
    await settle(tester, steps: 12);
    await captureScreen(tester, 'ds-dashboard-disconnected');

    unawaited(s.connection.connectSimulated(SimulationScenario.healthyDriving));
    await settle(tester, steps: 40);
    await captureScreen(tester, 'ds-dashboard-healthy');

    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -600),
    );
    await settle(tester, steps: 8);
    await captureScreen(tester, 'ds-dashboard-scrolled');
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 900),
    );
    await settle(tester, steps: 8);

    final health = find.byType(HealthCard);
    if (health.evaluate().isNotEmpty) {
      await tester.tap(health);
      await settle(tester, steps: 10);
      await captureScreen(tester, 'ds-health-sheet');
      await tester.tapAt(const Offset(20, 60));
      await settle(tester, steps: 8);
    }

    Future<void> tab(String label) async {
      await tester.tap(find.text(label).last);
      await settle(tester, steps: 12);
    }

    await tab('Garage');
    await captureScreen(tester, 'ds-garage');
    await tab('Shop');
    await captureScreen(tester, 'ds-shop');
    await tab(HomeTabs.mechanicLabel);
    await captureScreen(tester, 'ds-ai-mechanic');
    await tab('Faults');
    await captureScreen(tester, 'ds-faults-before-scan');
    await tab('Dashboard');
    await shutdown(tester, s);
  }, skip: skipScreenshots);

  testWidgets('check-engine screens', (tester) async {
    final s = await boot(tester);
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    await s.settings.completeOnboarding();
    // Steady-state shots: the one-time "For your safety" card has been
    // read (safety_support_shots_test.dart shoots it).
    await s.settings.acknowledgeLiveDataSafety();
    unawaited(s.connection.connectSimulated(SimulationScenario.checkEngine));
    await settle(tester, steps: 40);
    await captureScreen(tester, 'ds-dashboard-check-engine');

    await tester.tap(find.text('Faults').last);
    await settle(tester, steps: 12);
    final scan = find.text('Scan for codes');
    if (scan.evaluate().isNotEmpty) {
      await tester.ensureVisible(scan);
      await tester.tap(scan);
    }
    await settle(tester, steps: 40);
    await captureScreen(tester, 'ds-faults-check-engine');

    final code = find.text('P0301');
    if (code.evaluate().isNotEmpty) {
      await tester.ensureVisible(code.first);
      await tester.tap(code.first);
      await settle(tester, steps: 20);
      await captureScreen(tester, 'ds-fault-detail');
    }
    await shutdown(tester, s);
  }, skip: skipScreenshots);
}

/// A gallery page laid out like a tab: backdrop, safe area, the floating
/// nav bar.
class _Page extends StatelessWidget {
  const _Page({required this.index, required this.children});
  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: MghBackdrop(
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.m,
              Space.screen,
              Space.xxl,
            ),
            children: children,
          ),
        ),
      ),
      bottomNavigationBar: FloatingNavBar(
        index: index,
        onSelect: (_) {},
        items: [
          const NavItem('Dashboard', Icons.speed_outlined, Icons.speed),
          const NavItem(
            'Faults',
            Icons.warning_amber_outlined,
            Icons.warning_amber_rounded,
            badge: true,
          ),
          // The app's own mechanic tab, named for this build.
          HomeTabs.mechanicItem,
          const NavItem(
            'Shop',
            Icons.storefront_outlined,
            Icons.storefront_rounded,
          ),
          const NavItem('Garage', Icons.garage_outlined, Icons.garage),
        ],
      ),
    );
  }
}

String? _rpmLabel(double v) {
  final k = (v / 1000).round();
  return k.isEven ? '$k' : null;
}

String? _speedLabel(double v) => '${v.round()}';

const _instruments = <Widget>[
  SimulatedBanner(),
  SizedBox(height: Space.m),
  _Gauges(),
  SectionHeader(
    title: 'Engine & electrical',
    icon: Icons.bolt_rounded,
    count: 6,
    actionLabel: 'See all',
    onAction: _noop,
  ),
  _Tiles(),
];

void _noop() {}

class _Gauges extends StatelessWidget {
  const _Gauges();

  @override
  Widget build(BuildContext context) {
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.m, Space.l, Space.m, Space.m),
      child: LayoutBuilder(
        builder: (context, box) {
          final size = (box.maxWidth / 2).clamp(0.0, 190.0);
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              ArcGauge(
                label: 'Engine',
                unit: 'rpm',
                min: 0,
                max: 8000,
                value: 2450,
                size: size,
                warnAbove: 6000,
                tickLabel: _rpmLabel,
                live: true,
              ),
              ArcGauge(
                label: 'Speed',
                unit: 'km/h',
                min: 0,
                max: 240,
                value: 62,
                size: size,
                majorTicks: 6,
                minorTicks: 3,
                tickLabel: _speedLabel,
                live: true,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Tiles extends StatelessWidget {
  const _Tiles();

  @override
  Widget build(BuildContext context) {
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: Space.m,
        crossAxisSpacing: Space.m,
        mainAxisExtent:
            112 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
      ),
      children: [
        MetricTile(
          label: 'Coolant',
          unit: '°C',
          value: 92,
          categoryIcon: Icons.thermostat_rounded,
          scale: const ReadingScale(
            min: -40,
            max: 130,
            typical: TypicalBand(80, 105),
          ),
          onTap: () {},
        ),
        MetricTile(
          label: 'Battery',
          unit: 'V',
          value: 14.1,
          decimals: 1,
          categoryIcon: Icons.battery_charging_full_rounded,
          history: const [
            13.8, 13.9, 14.0, 14.0, 14.2, 14.1, 14.0, //
            14.1, 14.2, 14.2, 14.1, 14.0, 14.1,
          ],
          onTap: () {},
        ),
        MetricTile(
          label: 'Fuel use',
          unit: 'L/100 km',
          value: 8.4,
          decimals: 1,
          calculated: true,
          categoryIcon: Icons.local_gas_station_rounded,
          history: const [9.6, 9.1, 8.8, 8.9, 8.6, 8.5, 8.7, 8.4, 8.3, 8.4],
        ),
        MetricTile(
          label: 'Fuel flow',
          unit: 'L/h',
          value: 3.1,
          decimals: 1,
          calculated: true,
          estimated: true,
          categoryIcon: Icons.local_gas_station_rounded,
          history: const [2.6, 2.9, 3.4, 3.2, 3.0, 3.1],
        ),
        const MetricTile(
          label: 'Boost',
          unit: 'kPa',
          value: 42,
          calculated: true,
          categoryIcon: Icons.air_rounded,
          history: [12, 30, 55, 48, 42],
        ),
        const MetricTile(
          label: 'Oil temp',
          unit: '°C',
          value: 124,
          status: MetricStatus.caution,
          categoryIcon: Icons.oil_barrel_outlined,
          scale: ReadingScale(min: 0, max: 150, typical: TypicalBand(90, 115)),
        ),
        const MetricTile(
          label: 'Intake air',
          unit: '°C',
          categoryIcon: Icons.air_rounded,
          statusText: 'Not supported by vehicle',
        ),
        const MetricTile(
          label: 'Throttle',
          unit: '%',
          categoryIcon: Icons.tune_rounded,
          statusText: 'Out of date',
          history: [12, 14, 13, 18],
        ),
      ],
    );
  }
}

final _now = DateTime(2026, 10, 26, 10);

List<ChartPoint> _coolant() {
  final out = <ChartPoint>[];
  for (var s = 300; s >= 0; s -= 3) {
    final t = _now.subtract(Duration(seconds: s));
    // Readings stopped for half a minute in the middle.
    if (s < 175 && s > 150) {
      if (s == 174) out.add(ChartPoint.gap(t));
      continue;
    }
    final x = (300 - s) / 300;
    final v = 63 + 29 * (1 - (1 - x) * (1 - x)) + 0.7 * math.sin(s / 9);
    out.add(ChartPoint(t, v));
  }
  return out;
}

const _detail = <Widget>[
  SectionHeader(title: 'Coolant temperature', icon: Icons.thermostat_rounded),
  _Chart(),
  SectionHeader(title: 'Scores and progress'),
  _Rings(),
  SizedBox(height: Space.l),
  _Stats(),
  SectionHeader(title: 'Where it sits'),
  MghCard(
    child: RangeBar(
      label: 'Coolant',
      scale: ReadingScale(min: -40, max: 130, typical: TypicalBand(80, 105)),
      value: 92,
      unit: '°C',
      showLabels: true,
    ),
  ),
];

class _Chart extends StatelessWidget {
  const _Chart();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('91', style: text.numeral(40)),
                  const SizedBox(width: Space.xs),
                  Text('°C', style: text.unit(16)),
                ],
              ),
              const Spacer(),
              const LiveDot(),
              const SizedBox(width: Space.s),
              Text('Live', style: text.labelMedium),
            ],
          ),
          const SizedBox(height: Space.m),
          LiveLineChart(
            label: 'Coolant temperature',
            unit: '°C',
            points: _coolant(),
            now: _now,
            window: const Duration(minutes: 5),
            typical: const TypicalBand(80, 105),
            gapAfter: const Duration(seconds: 10),
          ),
        ],
      ),
    );
  }
}

class _Rings extends StatelessWidget {
  const _Rings();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget ring(Widget r, String label) => Column(
      children: [
        r,
        const SizedBox(height: Space.s),
        Text(label, style: text.labelMedium),
      ],
    );
    return MghCard(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          ring(
            const ScoreRing(value: 92, size: 76, color: BrandColors.success),
            'Health',
          ),
          ring(
            const ScoreRing(
              value: 5,
              max: 6,
              segments: 6,
              size: 76,
              caption: 'ready',
            ),
            'Readiness',
          ),
          ring(const ScoreRing(value: null, size: 76), 'No data yet'),
        ],
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats();

  static const _row = [
    StatChip(
      icon: Icons.fact_check_outlined,
      value: '5/6',
      label: 'Self-tests ready',
      semanticLabel: 'Self-tests ready, 5 of 6',
    ),
    StatChip(
      icon: Icons.battery_charging_full_rounded,
      value: '14.1',
      unit: 'V',
      label: 'Battery',
    ),
    StatChip(
      icon: Icons.warning_amber_rounded,
      value: '0',
      label: 'Fault codes',
      compact: true,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _StatWrap(),
        const SizedBox(height: Space.m),
        // As the dashboard's status row: three across, stretched to the
        // tallest (content stays centred) while each has room for its
        // words; otherwise one under another.
        LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            if ((box.maxWidth - 2 * Space.s) / 3 < 108 * scale) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, c) in _row.indexed) ...[
                    if (i > 0) const SizedBox(height: Space.s),
                    c,
                  ],
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, c) in _row.indexed) ...[
                    if (i > 0) const SizedBox(width: Space.s),
                    Expanded(child: c),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _StatWrap extends StatelessWidget {
  const _StatWrap();

  @override
  Widget build(BuildContext context) {
    return const Wrap(
      spacing: Space.s,
      runSpacing: Space.s,
      children: [
        StatChip(
          icon: Icons.battery_charging_full_rounded,
          value: '14.1',
          unit: 'V',
          label: 'Battery',
        ),
        StatChip(
          icon: Icons.thermostat_rounded,
          value: '92',
          unit: '°C',
          label: 'Coolant',
        ),
        StatChip(
          icon: Icons.warning_amber_rounded,
          value: '3',
          label: 'Fault codes',
          status: BrandColors.danger,
        ),
      ],
    );
  }
}

final _health = HealthScore.compute(
  const HealthInputs(
    milOn: false,
    storedCodes: 0,
    pendingCodes: 1,
    coolantC: 92,
    rpm: 820,
    batteryV: 14.1,
  ),
);

class _Health extends StatelessWidget {
  const _Health();

  @override
  Widget build(BuildContext context) => HealthCard(health: _health);
}

class _Filters extends StatefulWidget {
  const _Filters();

  @override
  State<_Filters> createState() => _FiltersState();
}

class _FiltersState extends State<_Filters> {
  String _v = 'all';

  @override
  Widget build(BuildContext context) {
    return FilterChips<String>(
      padding: EdgeInsets.zero,
      selected: _v,
      onSelected: (v) => setState(() => _v = v),
      options: const [
        FilterOption('all', 'All', count: 24),
        FilterOption('engine', 'Engine', icon: Icons.speed_rounded),
        FilterOption('electrical', 'Electrical', icon: Icons.bolt_rounded),
        FilterOption('fuel', 'Fuel & air', icon: Icons.local_gas_station),
        FilterOption('temps', 'Temperatures'),
      ],
    );
  }
}

const _headers = <Widget>[
  SectionHeader(
    title: 'Since codes were cleared',
    icon: Icons.history_rounded,
    count: 12,
    actionLabel: 'All reminders',
    onAction: _noop,
  ),
  SectionHeader(
    title: 'Pinned',
    icon: Icons.push_pin_outlined,
    count: 4,
    actionLabel: 'Edit',
    onAction: _noop,
  ),
  SectionHeader(
    title: 'Up next',
    icon: Icons.event_repeat_rounded,
    actionLabel: 'See all',
    onAction: _noop,
  ),
];

/// The scanner capsule in each state, at the size the page headers use it
/// (labels stop growing at 130 % there).
class _ConnectionPills extends StatelessWidget {
  const _ConnectionPills();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: MghBackdrop(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(Space.screen),
            children: [
              for (final phase in [
                ConnectionPhase.idle,
                ConnectionPhase.connecting,
                ConnectionPhase.ready,
                ConnectionPhase.noVehicle,
                ConnectionPhase.failed,
                ConnectionPhase.disconnecting,
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.s),
                  child: _PillIn(phase),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PillIn extends StatefulWidget {
  const _PillIn(this.phase);
  final ConnectionPhase phase;

  @override
  State<_PillIn> createState() => _PillInState();
}

class _PillInState extends State<_PillIn> {
  late final _log = DiagnosticLog();
  late final _connection = ConnectionController(
    gateway: NoRadioGateway(),
    settings: SettingsRepository(MemoryDocumentStore()),
    log: _log,
    telemetry: Telemetry(log: _log),
  )..phase = widget.phase;

  @override
  void dispose() {
    _connection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
    value: _connection,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(
              widget.phase.name,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
          const ConnectionPill(),
        ],
      ),
    ),
  );
}

const _chrome = <Widget>[
  _Health(),
  SectionHeader(
    title: 'All readings',
    icon: Icons.tune_rounded,
    count: 24,
    actionLabel: 'See all',
    onAction: _noop,
  ),
  _Filters(),
  SizedBox(height: Space.m),
  MghCard(
    padding: EdgeInsets.symmetric(horizontal: Space.l),
    child: Column(
      children: [
        InfoRow(label: 'Fuel system', value: 'Closed loop'),
        Divider(height: 1),
        InfoRow(label: 'Intake pressure', value: '34 kPa'),
        Divider(height: 1),
        InfoRow(
          label: 'Control module',
          value: '14.9 V · high',
          valueColor: BrandColors.caution,
        ),
        Divider(height: 1),
        InfoRow(
          label: 'Engine run time',
          value: '12 min',
          detail: 'Since start',
        ),
        Divider(height: 1),
        InfoRow(
          icon: Icons.warning_amber_rounded,
          label: 'Distance with the check-engine light on',
          value: '148 km',
          detail: 'Since the codes were last cleared',
          trailing: Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: BrandColors.faint,
          ),
        ),
        Divider(height: 1),
        InfoRow(
          label: 'Fuel system status',
          value: 'Closed loop (using oxygen sensor)',
          stacked: true,
        ),
      ],
    ),
  ),
  SizedBox(height: Space.m),
  SimulatedBanner(compact: true),
  SizedBox(height: Space.m),
  Wrap(
    spacing: Space.s,
    runSpacing: Space.s,
    children: [
      Pill('Active', color: BrandColors.yellow),
      Pill('Inspect promptly', color: BrandColors.caution),
      Pill('Stored'),
      Pill(
        'Check-engine light on',
        color: BrandColors.danger,
        icon: Icons.error_outline_rounded,
      ),
      Pill('Example'),
      // In a narrow spot a pill takes a second line rather than cut words.
      SizedBox(
        width: 170,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Pill(
            'Not ready – needs a longer drive',
            color: BrandColors.caution,
            icon: Icons.timelapse_rounded,
          ),
        ),
      ),
    ],
  ),
  EmptyState(
    icon: Icons.history_rounded,
    title: 'No trips yet',
    message: 'Drive with the IQ connected and your trips appear here.',
  ),
];

/// Scrolls the gallery's list to [offset] (clamped to its length).
Future<void> _scroll(WidgetTester tester, double offset) async {
  final list = tester.state<ScrollableState>(find.byType(Scrollable).first);
  list.position.jumpTo(offset.clamp(0, list.position.maxScrollExtent));
  await settle(tester, steps: 4);
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_services.dart';
import '../../app/preview_harness.dart';
import '../../core/config/app_config.dart';
import '../../core/settings/settings_repository.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../vehicle/vehicle_repository.dart';
import '../battery/battery_test_screen.dart';
import '../dashboard/metric_detail_screen.dart';
import '../garage/vehicle_detail_screen.dart';
import '../developer/developer_screen.dart';
import '../account/account_screen.dart';
import '../faults/fault_detail_screen.dart';
import '../report/report_screen.dart';
import '../ai/ai_mechanic_screen.dart';
import '../connect/connect_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../faults/faults_screen.dart';
import '../customer/profile_nudge.dart';
import '../garage/garage_screen.dart';
import '../shop/shop_screen.dart';
import '../widgets/floating_nav.dart';
import '../motion/motion.dart';
import '../widgets/backdrop.dart';
import '../widgets/haptics.dart';

/// Lets nested screens switch tabs (e.g. "Ask the mechanic guide" from a
/// fault).
class HomeTabs extends InheritedWidget {
  const HomeTabs({super.key, required this.select, required super.child});
  final void Function(int index) select;

  static const dashboard = 0, faults = 1, mechanic = 2, shop = 3, garage = 4;

  /// The mechanic tab's name. Only a build with the AI proxy calls it "AI
  /// Mechanic"; without one the tab is the built-in mechanic guide, so it is
  /// "Mechanic" with a book icon and never mentions an AI.
  static String get mechanicLabel =>
      AppConfig.aiConfigured ? 'AI Mechanic' : 'Mechanic';

  /// The mechanic tab in the tab bar: [mechanicLabel] and its icons.
  static NavItem get mechanicItem => AppConfig.aiConfigured
      ? NavItem(mechanicLabel, Icons.auto_awesome_outlined, Icons.auto_awesome)
      : NavItem(mechanicLabel, Icons.menu_book_outlined, Icons.menu_book);

  static HomeTabs? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeTabs>();

  @override
  bool updateShouldNotify(HomeTabs old) => false;
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = PreviewHarness.initialTab;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final settings = context.read<SettingsRepository>();
      if (settings.openConnectOnHome && mounted) {
        settings.openConnectOnHome = false;
        ConnectScreen.open(context);
      }
      if (PreviewHarness.enabled && mounted) _openPreviewRoute();
      // If the phone's storage could not be opened the app still runs, but
      // nothing saved this session will be kept: say so once, calmly.
      if (mounted && context.read<AppServices>().takeStorageNotice()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open this phone\'s storage, so anything you save '
              'this session will not be kept.',
            ),
          ),
        );
      }
    });
  }

  void _openPreviewRoute() {
    final faults = context.read<FaultScanController>();
    switch (PreviewHarness.screen) {
      case 'connect':
        ConnectScreen.open(context);
      case 'developer':
        DeveloperScreen.open(context);
      case 'account':
        AccountScreen.open(context);
      case 'report':
        ReportScreen.openDraft(context);
      case 'battery':
        BatteryTestScreen.open(context);
      case 'metric':
        MetricDetailScreen.open(
          context,
          PreviewHarness.params['metric'] ?? 'coolant_temp',
        );
      case 'vehicle':
        final active = context.read<VehicleRepository>().active;
        if (active != null) VehicleDetailScreen.open(context, active.id);
      case 'fault':
        if (faults.allCodes.isNotEmpty) {
          FaultDetailScreen.open(context, faults.allCodes.first);
        }
    }
  }

  static const _names = [
    'dashboard',
    'faults',
    'ai_mechanic',
    'shop',
    'garage',
  ];

  void _select(int i) {
    if (i == _index) return;
    Haptics.select();
    if (i == HomeTabs.shop) context.read<AppServices>().shop.start();
    context.read<AppServices>().telemetry.count('screen.view', {
      'screen': _names[i],
    });
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final hasCodes = context.select<FaultScanController, bool>(
      (f) => f.allCodes.isNotEmpty,
    );
    final pages = const [
      DashboardScreen(),
      FaultsScreen(),
      AiMechanicScreen(),
      ShopScreen(),
      GarageScreen(),
    ];
    return HomeTabs(
      select: _select,
      child: CustomerMoments(
        child: Scaffold(
          // Content scrolls on under the glass tab bar. The Scaffold reports
          // the bar's height as the body's bottom padding, and every tab pads
          // its scroll view by MediaQuery.paddingOf(context).bottom.
          extendBody: true,
          body: MghBackdrop(
            child: IndexedStack(
              index: _index,
              children: [
                for (var i = 0; i < pages.length; i++)
                  _TabPage(active: i == _index, child: pages[i]),
              ],
            ),
          ),
          bottomNavigationBar: FloatingNavBar(
            index: _index,
            onSelect: _select,
            items: [
              const NavItem('Dashboard', Icons.speed_outlined, Icons.speed),
              NavItem(
                'Faults',
                Icons.warning_amber_outlined,
                Icons.warning_amber_rounded,
                badge: hasCodes,
              ),
              HomeTabs.mechanicItem,
              const NavItem(
                'Shop',
                Icons.storefront_outlined,
                Icons.storefront_rounded,
              ),
              const NavItem('Garage', Icons.garage_outlined, Icons.garage),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fades a tab's content in each time the tab is selected. No movement.
class _TabPage extends StatefulWidget {
  const _TabPage({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_TabPage> createState() => _TabPageState();
}

class _TabPageState extends State<_TabPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final CurvedAnimation _fade = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOut,
  );

  @override
  void didUpdateWidget(covariant _TabPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active && !Motion.reduced(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _fade,
    // Hidden tabs stay mounted (IndexedStack): pause their animations so
    // only the tab on screen spends frames.
    child: TickerMode(enabled: widget.active, child: widget.child),
  );
}

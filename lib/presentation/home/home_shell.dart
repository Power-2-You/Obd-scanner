import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_services.dart';
import '../../core/settings/settings_repository.dart';
import '../../dtc/fault_scan_controller.dart';
import '../connect/connect_screen.dart';
import '../customer/profile_nudge.dart';
import '../dashboard/dashboard_screen.dart';
import '../faults/faults_screen.dart';
import '../garage/garage_screen.dart';
import '../widgets/app_tab_bar.dart';
import '../widgets/haptics.dart';
import 'scan_screen.dart';

/// Lets nested screens switch tabs (e.g. "View codes" from the Scan tab).
class HomeTabs extends InheritedWidget {
  const HomeTabs({super.key, required this.select, required super.child});
  final void Function(int index) select;

  static const scan = 0, codes = 1, live = 2, garage = 3;

  static const labels = ['Scan', 'Codes', 'Live data', 'Garage'];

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
  int _index = HomeTabs.scan;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final settings = context.read<SettingsRepository>();
      if (settings.openConnectOnHome && mounted) {
        settings.openConnectOnHome = false;
        ConnectScreen.open(context);
      }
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

  /// Screen names as telemetry has always counted them.
  static const _names = ['scan', 'faults', 'dashboard', 'garage'];

  void _select(int i) {
    if (i == _index) return;
    Haptics.select();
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
    const pages = [
      ScanScreen(),
      FaultsScreen(),
      DashboardScreen(),
      GarageScreen(),
    ];
    return HomeTabs(
      select: _select,
      child: CustomerMoments(
        child: Scaffold(
          body: IndexedStack(
            index: _index,
            children: [
              // Hidden tabs stay mounted: pause their animations so only the
              // tab on screen spends frames.
              for (var i = 0; i < pages.length; i++)
                TickerMode(enabled: i == _index, child: pages[i]),
            ],
          ),
          bottomNavigationBar: AppTabBar(
            index: _index,
            onSelect: _select,
            items: [
              NavItem(
                HomeTabs.labels[HomeTabs.scan],
                Icons.cable_outlined,
                Icons.cable_rounded,
              ),
              NavItem(
                HomeTabs.labels[HomeTabs.codes],
                Icons.report_gmailerrorred_outlined,
                Icons.report_rounded,
                badge: hasCodes,
              ),
              NavItem(
                HomeTabs.labels[HomeTabs.live],
                Icons.speed_outlined,
                Icons.speed_rounded,
              ),
              NavItem(
                HomeTabs.labels[HomeTabs.garage],
                Icons.directions_car_outlined,
                Icons.directions_car_filled_rounded,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

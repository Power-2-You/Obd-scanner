import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../dtc/dtc.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../vehicle/vehicle_repository.dart';
import '../account/account_screen.dart';
import '../battery/battery_test_screen.dart';
import '../connect/connect_screen.dart';
import '../faults/clear_codes_screen.dart';
import '../garage/up_next_card.dart';
import '../mechanic/mechanic_screen.dart';
import '../report/report_screen.dart';
import '../widgets/design_system.dart';
import 'home_shell.dart';
import 'last_scan_card.dart';

/// The Scan tab, where the app opens: the scanner's state and the one next
/// step (connect, scan, view codes), then everything the scanner can do as a
/// plain list, the way a handheld scan tool lays out its menu.
class ScanScreen extends StatelessWidget {
  const ScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectionController>();
    final f = context.watch<FaultScanController>();
    final count = f.hasResult ? f.allCodes.length : null;
    void tab(int i) => HomeTabs.of(context)?.select(i);

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: Space.xl),
        children: [
          const Padding(
            padding: TabHeader.margin,
            child: TabHeader(
              title: 'OBD2 scanner',
              subtitle: 'by My Garage Hero',
              actions: [AccountButton()],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.m,
              Space.screen,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ScannerPanel(connection: c, faults: f),
                const SizedBox(height: Space.l),
                ToolList(
                  children: [
                    ToolRow(
                      icon: Icons.manage_search_rounded,
                      title: 'Read codes',
                      detail: 'See fault codes in plain English',
                      count: count == 0 ? null : count,
                      onTap: () => tab(HomeTabs.codes),
                    ),
                    ToolRow(
                      icon: Icons.troubleshoot_rounded,
                      title: 'Diagnose',
                      detail: 'What’s wrong and what to check first',
                      onTap: () => MechanicScreen.open(context),
                    ),
                    ToolRow(
                      icon: Icons.restart_alt_rounded,
                      title: 'Clear codes',
                      detail: 'Turn off the check-engine light',
                      onTap: () => ClearCodesScreen.open(context),
                    ),
                    ToolRow(
                      icon: Icons.speed_rounded,
                      title: 'Live data',
                      detail: 'Engine, temperatures and voltage',
                      onTap: () => tab(HomeTabs.live),
                    ),
                  ],
                ),
                const SizedBox(height: Space.l),
                ToolList(
                  children: [
                    ToolRow(
                      icon: Icons.battery_charging_full_rounded,
                      title: 'Battery test',
                      detail: 'Battery, starting and charging',
                      onTap: () => BatteryTestScreen.open(context),
                    ),
                    ToolRow(
                      icon: Icons.description_outlined,
                      title: 'Diagnostic report',
                      detail: 'Save it or send it to your mechanic',
                      onTap: () => ReportScreen.openDraft(context),
                    ),
                  ],
                ),
                const LastScanCard(),
                const Padding(
                  padding: EdgeInsets.only(top: Space.l),
                  child: UpNextCard(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The scanner itself: the one dark block on the page. It shows the car's
/// OBD2 socket, whose pins light as the scanner connects, says what is
/// going on in a few words, and carries the single next step.
class ScannerPanel extends StatelessWidget {
  const ScannerPanel({
    super.key,
    required this.connection,
    required this.faults,
  });
  final ConnectionController connection;
  final FaultScanController faults;

  static double _lit(ConnectionController c) => switch (c.phase) {
    ConnectionPhase.connecting => 0.25,
    ConnectionPhase.identifying => 0.5,
    ConnectionPhase.initialising => 0.63,
    ConnectionPhase.detectingVehicle => 0.88,
    ConnectionPhase.ready => 1,
    ConnectionPhase.noVehicle => 0.75,
    _ => 0,
  };

  @override
  Widget build(BuildContext context) {
    final c = connection;
    final f = faults;
    final text = Theme.of(context).textTheme;
    final vehicle = context.watch<VehicleRepository>().active?.displayName;
    final codes = f.allCodes.length;
    final read = f.hasResult && f.state != FaultScanState.unreadable;
    final scanned = f.scannedAt;
    void connect() => ConnectScreen.open(context);

    final (
      String title,
      String detail,
      String action,
      VoidCallback? run,
    ) = switch (c.phase) {
      ConnectionPhase.ready when f.busy => (
        f.clearing ? 'Clearing codes' : 'Reading codes',
        'Keep the ignition on. This takes a few seconds.',
        f.clearing ? 'Clearing…' : 'Reading…',
        null,
      ),
      ConnectionPhase.ready when read && codes > 0 => (
        codes == 1 ? '1 code found' : '$codes codes found',
        'Scanned at ${DateFormat('h:mm\u00a0a').format(scanned!)}. See what '
            '${codes == 1 ? 'it means' : 'they mean'} and what to check first.',
        codes == 1 ? 'View code' : 'View codes',
        () => HomeTabs.of(context)?.select(HomeTabs.codes),
      ),
      ConnectionPhase.ready when f.hasResult => (
        f.state == FaultScanState.complete && f.crossChecks.isEmpty
            ? 'No codes found'
            : 'Scan incomplete',
        f.state == FaultScanState.complete && f.crossChecks.isEmpty
            ? 'Scanned at ${DateFormat('h:mm\u00a0a').format(scanned!)}.'
            : 'Your car didn’t answer everything, so this isn’t an '
                  'all-clear. Check the ignition is on and scan again.',
        'Scan again',
        f.scan,
      ),
      ConnectionPhase.ready => (
        'Ready to scan',
        vehicle == null
            ? 'Scanner connected and talking to your car.'
            : 'Scanner connected to $vehicle.',
        'Scan for codes',
        f.scan,
      ),
      ConnectionPhase.noVehicle => (
        'Turn the ignition on',
        'The scanner is connected but your car isn’t answering yet.',
        'Fix connection',
        connect,
      ),
      ConnectionPhase.failed => (
        'Couldn’t connect',
        c.error?.userMessage ??
            'Check the scanner is plugged in and try again.',
        'Try again',
        connect,
      ),
      ConnectionPhase.disconnecting => (
        'Disconnecting',
        'Closing the connection to the scanner.',
        'Disconnecting…',
        null,
      ),
      _ when c.isBusy => (
        'Connecting',
        c.statusLabel,
        'View progress',
        connect,
      ),
      _ => (
        'Connect your OBD2 scanner',
        'Plug it into the port under the dash, turn the ignition on, then '
            'connect over Bluetooth.',
        'Connect scanner',
        connect,
      ),
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.s),
                child: ObdPort(
                  width: 208,
                  lit: _lit(c),
                  busy: c.isBusy || f.busy,
                  onDark: true,
                ),
              ),
            ),
            const SizedBox(height: Space.l),
            Semantics(
              liveRegion: true,
              child: Text(
                title,
                style: text.headlineSmall?.copyWith(color: AppColors.onAccent),
              ),
            ),
            const SizedBox(height: Space.xs),
            Text(
              detail,
              style: text.bodyMedium?.copyWith(color: AppColors.onInkMuted),
            ),
            const SizedBox(height: Space.l),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: AppColors.ink,
                disabledBackgroundColor: const Color(0xFF2B3036),
                disabledForegroundColor: AppColors.onInkMuted,
              ),
              onPressed: run,
              child: Text(action),
            ),
            if (c.isReady && !f.busy && read && codes > 0)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.onAccent,
                  minimumSize: const Size(44, 44),
                ),
                onPressed: f.scan,
                child: const Text('Scan again'),
              ),
          ],
        ),
      ),
    );
  }
}

/// A plain grouped list of [ToolRow]s with a line between each.
class ToolList extends StatelessWidget {
  const ToolList({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => MghCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const Divider(height: 1, thickness: 1, indent: 56),
          child,
        ],
      ],
    ),
  );
}

/// One thing the scanner can do: what it is called and what it is for.
class ToolRow extends StatelessWidget {
  const ToolRow({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
    this.count,
  });
  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;

  /// Codes found, shown in red beside the title.
  final int? count;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () {
            Haptics.tap();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 14, Space.m, 14),
            child: Row(
              children: [
                Icon(icon, size: 24, color: AppColors.ink),
                const SizedBox(width: Space.l),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: text.titleLarge?.copyWith(fontSize: 19),
                      ),
                      const SizedBox(height: 1),
                      Text(detail, style: text.bodySmall),
                    ],
                  ),
                ),
                if (count case final n?) ...[
                  const SizedBox(width: Space.s),
                  Text(
                    '$n',
                    semanticsLabel: n == 1 ? '1 code found' : '$n codes found',
                    style: text.numeral(22, color: AppColors.danger),
                  ),
                ],
                const SizedBox(width: Space.xs),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: AppColors.faint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

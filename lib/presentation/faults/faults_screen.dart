import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../dtc/dtc.dart';
import '../../dtc/fault_scan_controller.dart';
import '../account/account_screen.dart';
import '../connect/connect_screen.dart';
import '../home/scan_screen.dart' show ToolList, ToolRow;
import '../mechanic/mechanic_screen.dart';
import '../report/report_screen.dart';
import '../widgets/connection_pill.dart';
import '../widgets/design_system.dart';
import 'clear_codes_screen.dart';
import 'fault_code_tile.dart';
import 'fault_summary_card.dart';
import 'fault_widgets.dart';
import 'readiness_card.dart';
import 'scan_check_screen.dart';

export 'guidance_style.dart' show guidanceColor;

/// The Codes tab. Before a scan: one button. After one: the codes, then what
/// to do about them (diagnose, clear, scan again), then the scan's other
/// checks as rows that open their own page.
class FaultsScreen extends StatelessWidget {
  const FaultsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectionController>();
    final f = context.watch<FaultScanController>();
    // Content may scroll under the tab bar; the shell reports its height as
    // bottom padding.
    final bottom = MediaQuery.paddingOf(context).bottom;

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: Space.section + bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: TabHeader.margin,
              child: TabHeader(
                title: 'Codes',
                actions: [ConnectionPill(), AccountButton()],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.screen,
                Space.l,
                Space.screen,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FaultSummaryCard(connection: c, faults: f),
                  if (f.error case final error?)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.l),
                      child: InfoNote(
                        text: error,
                        icon: Icons.error_outline,
                        color: AppColors.danger,
                        live: true,
                      ),
                    ),
                  if (f.hasResult && !f.busy) ..._results(context, c, f),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _results(
    BuildContext context,
    ConnectionController c,
    FaultScanController f,
  ) {
    final codes = f.allCodes;
    return [
      for (final status in DtcStatus.values)
        if (codes.any((d) => d.status == status))
          FaultCodeGroup(
            key: ValueKey(status),
            status: status,
            codes: [
              for (final d in codes)
                if (d.status == status) d,
            ],
            // A stored or pending code the car also keeps as permanent says
            // so on its row, rather than being listed twice.
            alsoPermanent: f.isAlsoPermanent,
          ),
      _ScanNotes(faults: f),
      const SizedBox(height: Space.l),
      _Actions(connection: c, faults: f),
      const SectionHeader(title: 'Also from this scan'),
      ToolList(
        children: [
          for (final check in ScanCheck.values)
            if (check != ScanCheck.freezeFrame ||
                !(f.freezeFrame?.isEmpty ?? true))
              ToolRow(
                icon: check.icon,
                title: check.title,
                detail: check.summary(context),
                onTap: () => ScanCheckScreen.open(context, check),
              ),
          ToolRow(
            icon: Icons.description_outlined,
            title: 'Diagnostic report',
            detail: 'Save it or send it to your mechanic',
            onTap: () => ReportScreen.openDraft(context),
          ),
        ],
      ),
    ];
  }
}

/// What to do next, right under the codes: diagnose them, clear them or scan
/// again. With nothing found, scanning again is all there is.
class _Actions extends StatelessWidget {
  const _Actions({required this.connection, required this.faults});
  final ConnectionController connection;
  final FaultScanController faults;

  @override
  Widget build(BuildContext context) {
    final ready = connection.isReady;
    final again = OutlinedButton(
      onPressed: ready ? faults.scan : () => ConnectScreen.open(context),
      child: Text(ready ? 'Scan again' : 'Connect scanner'),
    );
    if (faults.allCodes.isEmpty) return again;
    // No scanner can clear a permanent code.
    final clearable = faults.allCodes.any(
      (c) => c.status != DtcStatus.permanent,
    );
    final clear = OutlinedButton(
      onPressed: () => ClearCodesScreen.open(context),
      child: const Text('Clear codes'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          onPressed: () => MechanicScreen.open(context),
          child: const Text('Diagnose'),
        ),
        const SizedBox(height: Space.m),
        if (!clearable)
          again
        else if (largeText(context)) ...[
          clear,
          const SizedBox(height: Space.m),
          again,
        ] else
          Row(
            children: [
              Expanded(child: clear),
              const SizedBox(width: Space.m),
              Expanded(child: again),
            ],
          ),
      ],
    );
  }
}

/// Cautions under the code list: what the scan couldn't read, and where the
/// car's own report and the codes don't add up. The light and the code
/// count are the newest reading (see [watchMonitor]), so this alone
/// rebuilds when live data re-reads them.
class _ScanNotes extends StatelessWidget {
  const _ScanNotes({required this.faults});
  final FaultScanController faults;

  @override
  Widget build(BuildContext context) {
    final f = faults;
    final state = f.state;
    final notes = [
      if (state == FaultScanState.storedOnly && f.allCodes.isNotEmpty)
        'Pending codes could not be read, so there may be more than the '
            'codes shown here.',
      ...watchMonitor(context).notes(
        state: state,
        storedCount: f.stored?.codes.length ?? 0,
        pendingCount: f.pending?.codes.length ?? 0,
      ),
      if (state != FaultScanState.unreadable) ...f.problems,
    ];
    return Column(
      children: [
        for (final n in notes)
          Padding(
            padding: const EdgeInsets.only(top: Space.l),
            child: InfoNote(
              text: n,
              icon: Icons.report_gmailerrorred_outlined,
              color: AppColors.caution,
            ),
          ),
      ],
    );
  }
}

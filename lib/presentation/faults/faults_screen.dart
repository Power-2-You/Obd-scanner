import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../dtc/dtc.dart';
import '../../dtc/fault_scan_controller.dart';
import '../account/account_screen.dart';
import '../report/report_screen.dart';
import '../widgets/connection_pill.dart';
import '../widgets/design_system.dart';
import 'fault_code_tile.dart';
import 'fault_summary_card.dart';
import 'readiness_card.dart';
import 'since_cleared_card.dart';
import 'used_car_card.dart';
import 'used_car_check.dart';

export 'guidance_style.dart' show guidanceColor;

/// The Faults tab: what's wrong and whether to worry. Before a scan it
/// explains what the scan reads; after one it shows the codes grouped by
/// kind (stored, pending, permanent), a used-car verdict, emissions
/// readiness and what the car reports since its codes were last cleared.
/// Read-only – nothing is ever cleared.
class FaultsScreen extends StatelessWidget {
  const FaultsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectionController>();
    final f = context.watch<FaultScanController>();
    // Content may scroll under the floating tab bar; the shell reports its
    // height as bottom padding.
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
                title: 'Fault codes',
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
              child: _body(context, c, f),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    ConnectionController c,
    FaultScanController f,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Labels a scan of the demo scanner's codes.
        if (f.hasResult && f.scannedSimulated == true)
          const Padding(
            padding: EdgeInsets.only(bottom: Space.m),
            child: SimulatedBanner(),
          ),
        FaultSummaryCard(connection: c, faults: f),
        if (f.error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: Space.m),
            child: InfoNote(
              text: error,
              icon: Icons.error_outline,
              color: BrandColors.danger,
              live: true,
            ),
          ),
        if (f.hasResult) ..._results(context, f),
        const SizedBox(height: Space.xl),
        const InfoNote(
          icon: Icons.lock_outline,
          text:
              'This app never clears codes. Leaving them stored helps your '
              'mechanic diagnose the fault, and clearing also resets the '
              'emissions self-tests.',
        ),
      ],
    );
  }

  List<Widget> _results(BuildContext context, FaultScanController f) {
    final codes = f.allCodes;
    final groups = [
      for (final status in DtcStatus.values)
        (
          status,
          [
            for (final d in codes)
              if (d.status == status) d,
          ],
        ),
    ].where((g) => g.$2.isNotEmpty).toList();
    // Tiles arrive one after another, then the cards below them.
    var next = 0;
    final firsts = <int>[];
    for (final g in groups) {
      firsts.add(next);
      next += g.$2.length;
    }

    Widget section(String title, Key key, Widget child) => Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: title),
        Reveal(index: next++, offset: const Offset(0, 10), child: child),
      ],
    );

    return [
      for (var g = 0; g < groups.length; g++)
        FaultCodeGroup(
          key: ValueKey(groups[g].$1),
          status: groups[g].$1,
          codes: groups[g].$2,
          firstIndex: firsts[g],
          // A stored or pending code the car also keeps as permanent says
          // so on its tile, rather than being listed twice.
          alsoPermanent: f.isAlsoPermanent,
        ),
      _ScanNotes(faults: f),
      section(
        'Used-car check',
        const ValueKey('used-car'),
        const _UsedCarSection(),
      ),
      section(
        'Emissions readiness',
        const ValueKey('readiness'),
        const _ReadinessSection(),
      ),
      section(
        'Since codes were cleared',
        const ValueKey('since-cleared'),
        SinceClearedCard(history: f.sinceCleared, milOn: f.monitor?.milOn),
      ),
      Padding(
        padding: const EdgeInsets.only(top: Space.xl),
        child: Reveal(
          index: next,
          offset: const Offset(0, 10),
          child: OutlinedButton.icon(
            onPressed: () => ReportScreen.openDraft(context),
            icon: const Icon(Icons.description_outlined),
            label: const Text('Create diagnostic report'),
          ),
        ),
      ),
    ];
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
    if (notes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.s),
      child: Column(children: [for (final n in notes) _Note(n)]),
    );
  }
}

/// A calm caution under the code list.
class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.s, bottom: Space.s),
    child: InfoNote(
      text: text,
      icon: Icons.report_gmailerrorred_outlined,
      color: BrandColors.caution,
    ),
  );
}

/// Rebuilds with readiness and the scan's counters only, not with every
/// live reading.
class _UsedCarSection extends StatelessWidget {
  const _UsedCarSection();

  @override
  Widget build(BuildContext context) {
    final readiness = watchMonitor(context);
    // Each scan replaces these results rather than changing them, so this
    // rebuilds only when a scan finishes or is cleared.
    context.select<FaultScanController, Object>(
      (f) => (f.sinceCleared, f.stored, f.pending, f.permanent),
    );
    final f = context.read<FaultScanController>();
    return UsedCarCard(
      check: UsedCarCheck.evaluate(
        readiness: readiness.status,
        sinceCleared: f.sinceCleared,
        codes: f.allCodes.length,
        permanent: f.permanentKnown
            ? [for (final c in f.permanentCodes) c.code]
            : null,
        listed: [
          for (final c in [...?f.stored?.codes, ...?f.pending?.codes]) c.code,
        ],
      ),
    );
  }
}

class _ReadinessSection extends StatelessWidget {
  const _ReadinessSection();

  @override
  Widget build(BuildContext context) =>
      ReadinessCard(monitor: watchMonitor(context));
}

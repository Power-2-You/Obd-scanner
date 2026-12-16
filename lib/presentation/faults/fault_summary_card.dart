import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../device/connection_controller.dart';
import '../../dtc/dtc.dart';
import '../../dtc/dtc_guidance.dart';
import '../../dtc/fault_scan_controller.dart';
import '../connect/connect_screen.dart';
import '../widgets/design_system.dart';
import 'fault_widgets.dart';
import 'guidance_style.dart';
import 'readiness_card.dart' show watchMonitor;

/// The Faults tab's lead card. Before a scan it explains what the scan
/// checks; after one it sums up the result – codes found, the check-engine
/// light, when it was read and how urgent the worst code is – above the
/// scan button.
class FaultSummaryCard extends StatelessWidget {
  const FaultSummaryCard({
    super.key,
    required this.connection,
    required this.faults,
  });

  final ConnectionController connection;
  final FaultScanController faults;

  @override
  Widget build(BuildContext context) {
    final f = faults;
    return MghCard(
      tone: CardTone.emphasis,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (f.hasResult) _Result(faults: f) else const _Explainer(),
          const SizedBox(height: Space.xl),
          _ScanButton(connection: connection, faults: f),
          if (f.scanning) ...[
            const SizedBox(height: Space.m),
            const InfoNote(
              live: true,
              icon: Icons.hourglass_top_rounded,
              text:
                  'Reading codes, readiness and the freeze frame. This takes '
                  'a few seconds – keep the ignition on.',
            ),
          ] else if (!f.hasResult) ...[
            const SizedBox(height: Space.m),
            Text(
              connection.isReady
                  ? 'Turn the ignition on. The engine can stay off – if it’s '
                        'running, stay parked with the handbrake on.'
                  : 'Plug your IQ into the car’s diagnostic port, usually '
                        'under the dash on the driver’s side, then connect.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// What a scan reads, before the first one.
class _Explainer extends StatelessWidget {
  const _Explainer();

  static const _checks = [
    (
      Icons.warning_amber_rounded,
      'Stored, pending and permanent codes',
      'What each one means and how urgent it is.',
    ),
    (
      Icons.fact_check_outlined,
      'Emissions readiness',
      'Whether your car’s emissions self-tests have finished.',
    ),
    (
      Icons.photo_camera_outlined,
      'Freeze frame',
      'The readings your car saved when it stored a code.',
    ),
    (
      Icons.history_rounded,
      'Since codes were cleared',
      'Distance and warm-ups since then – handy when buying a used car.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LeadingLayout(
          leading: const StatusIconWell(icon: Icons.search_rounded),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Check for fault codes', style: text.titleLarge),
              const SizedBox(height: 2),
              Text(
                'Reads what your car has stored. Nothing is changed.',
                style: text.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.l),
        const Divider(height: 1, color: Color(0x14FFFFFF)),
        const SizedBox(height: Space.s),
        for (final (icon, title, detail) in _checks)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s),
            child: MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(icon, size: 20, color: BrandColors.muted),
                  ),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: text.bodyMedium?.copyWith(
                            color: BrandColors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(detail, style: text.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The last scan in brief: the result, when it was read, the check-engine
/// light, and one plain statement of what it means. The light is the newest
/// reading (see [watchMonitor]), so a light that came on after the scan is
/// shown on, and the scan is never presented as an all-clear.
class _Result extends StatelessWidget {
  const _Result({required this.faults});
  final FaultScanController faults;

  @override
  Widget build(BuildContext context) {
    final f = faults;
    final text = Theme.of(context).textTheme;
    final codes = f.allCodes;
    final count = codes.length;
    final state = f.state;
    final current = watchMonitor(context);
    final mil = current.milOn;
    final changed = current.changedSinceScan;
    final checks = current.notes(
      state: state,
      storedCount: f.stored?.codes.length ?? 0,
      pendingCount: f.pending?.codes.length ?? 0,
    );
    final scanned = f.scannedAt;
    final clean =
        state == FaultScanState.complete && checks.isEmpty && mil != true;
    final worst = mostUrgent(codes);
    // Only permanent codes: none stored or pending, but the car still keeps
    // a fault its self-tests haven't confirmed fixed. Never "no codes".
    final permanentOnly =
        count > 0 && codes.every((c) => c.status == DtcStatus.permanent);

    final title = state == FaultScanState.unreadable
        ? 'Result unknown'
        : count == 0
        ? (changed
              ? 'Scan out of date'
              : clean
              ? 'Scan complete'
              : 'Scan incomplete')
        : permanentOnly
        ? (count == 1 ? '1 permanent code' : '$count permanent codes')
        : count == 1
        ? '1 code found'
        : '$count codes found';
    // Green only when nothing qualifies the all-clear: no codes, a full
    // answer, and no self-tests still to run.
    final unfinished = (current.status?.notReadyCount ?? 0) > 0;
    final caveat = unfinished
        ? ' Some of its self-tests haven’t finished, so a fault may not have '
              'shown up yet – see Emissions readiness below.'
        : '';
    final (icon, color) = state == FaultScanState.unreadable
        ? (Icons.help_outline_rounded, null)
        : permanentOnly
        ? (Icons.lock_clock_outlined, BrandColors.caution)
        : worst != null
        ? (guidanceIcon(worst), guidanceColor(worst))
        : clean
        ? (Icons.verified_outlined, unfinished ? null : BrandColors.success)
        : (Icons.info_outline_rounded, BrandColors.caution);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LeadingLayout(
          leading: StatusIconWell(icon: icon, color: color),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Announced when a scan finishes or its result changes.
              Semantics(
                liveRegion: true,
                child: Text(title, style: text.titleLarge),
              ),
              if (scanned != null) ...[
                const SizedBox(height: 2),
                Text(
                  'Last scan ${DateFormat('h:mm\u00a0a, d MMM').format(scanned)}',
                  style: text.bodySmall,
                ),
              ],
            ],
          ),
        ),
        if (mil != null) ...[
          const SizedBox(height: Space.l),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: StatusTag(
              mil ? 'Check-engine light on' : 'Check-engine light off',
              color: mil ? BrandColors.danger : BrandColors.success,
            ),
          ),
        ],
        const SizedBox(height: Space.l),
        // Stored codes that couldn't be read stay "unknown", even when the
        // car did report permanent codes.
        if (worst != null &&
            !(permanentOnly && state == FaultScanState.unreadable))
          permanentOnly
              ? _Panel(
                  title: Text(
                    state == FaultScanState.complete
                        ? 'No stored or pending codes'
                        : 'No stored codes',
                  ),
                  body: _permanentOnly(state, codes) + caveat,
                )
              : _Urgency(level: worst, codes: codes)
        // "No fault codes" is only for a scan the vehicle actually
        // answered. No answer is "unknown", never "all clear".
        else if (state == FaultScanState.unreadable)
          const _Panel(
            title: Text('Couldn’t read the codes'),
            body:
                'The vehicle didn’t answer the fault-code request, so we can’t '
                'say whether it has any stored codes. This is not an '
                'all-clear. Make sure the ignition is on, then scan again.',
          )
        else if (clean)
          _Panel(
            title: const Text('No fault codes'),
            body:
                'The vehicle did not report any stored or pending '
                'emission-related codes.$caveat',
          )
        else
          _Panel(
            title: const Text('No codes returned'),
            body: state == FaultScanState.storedOnly
                ? 'No stored codes were reported, but the vehicle didn’t '
                      'answer the pending-code request, so pending codes are '
                      'unknown.'
                : 'No stored or pending codes were returned. See the note '
                      'below before relying on that.',
          ),
      ],
    );
  }
}

/// What a scan with only permanent codes found: no stored (or pending)
/// code, but the car still keeps a fault its self-tests haven't cleared.
String _permanentOnly(FaultScanState state, List<DiagnosticTroubleCode> codes) {
  final list = {for (final c in codes) c.code}.toList();
  final which = list.length == 1
      ? 'a permanent code, ${list.single} – a fault its own self-tests '
            'haven’t yet confirmed is fixed.'
      : '${list.length} permanent codes, '
            '${list.sublist(0, list.length - 1).join(', ')} and ${list.last} '
            '– faults its own self-tests haven’t yet confirmed are fixed.';
  final none = state == FaultScanState.complete
      ? 'The vehicle didn’t report any stored or pending codes'
      : 'The vehicle didn’t report any stored codes and didn’t answer the '
            'pending-code request';
  return '$none, but it still keeps $which';
}

/// How urgent the worst code is, from the rule-based guidance.
class _Urgency extends StatelessWidget {
  const _Urgency({required this.level, required this.codes});
  final GuidanceLevel level;
  final List<DiagnosticTroubleCode> codes;

  @override
  Widget build(BuildContext context) {
    final at = {
      for (final c in codes)
        if (DtcGuidance.forCode(c).level == level) c.code,
    }.toList();
    final which = at.length == 1
        ? at.single
        : '${at.sublist(0, at.length - 1).join(', ')} and ${at.last}';
    return _Panel(
      title: Text.rich(
        TextSpan(
          children: [
            const TextSpan(
              text: 'Most urgent: ',
              style: TextStyle(color: BrandColors.muted),
            ),
            TextSpan(
              text: level.label,
              style: TextStyle(color: guidanceColor(level)),
            ),
          ],
        ),
      ),
      body: '${level.summary} Applies to $which.',
      footnote: 'General guidance for these codes, not a diagnosis.',
    );
  }
}

/// A raised panel holding one statement about the scan.
class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.body, this.footnote});
  final Widget title;
  final String body;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = BorderRadius.circular(Radii.control);
    return MergeSemantics(
      child: CustomPaint(
        foregroundPainter: LitEdgePainter(borderRadius: r, fade: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: Surfaces.raised, borderRadius: r),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 14, Space.l, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DefaultTextStyle.merge(style: text.titleMedium, child: title),
                const SizedBox(height: Space.xs),
                Text(
                  body,
                  style: text.bodyMedium?.copyWith(
                    color: BrandColors.lightGrey,
                  ),
                ),
                if (footnote case final note?) ...[
                  const SizedBox(height: Space.s),
                  Text(note, style: text.bodySmall),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.connection, required this.faults});
  final ConnectionController connection;
  final FaultScanController faults;

  @override
  Widget build(BuildContext context) {
    final f = faults;
    if (!connection.isReady) {
      return OutlinedButton.icon(
        onPressed: () => ConnectScreen.open(context),
        icon: const Icon(Icons.bluetooth_searching),
        label: const Text('Connect your IQ to scan'),
      );
    }
    return FilledButton.icon(
      onPressed: f.scanning ? null : f.scan,
      icon: f.scanning
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: BrandColors.muted,
              ),
            )
          : const Icon(Icons.search_rounded),
      label: Text(
        f.scanning
            ? 'Reading codes…'
            : (f.hasResult ? 'Scan again' : 'Scan for codes'),
      ),
    );
  }
}

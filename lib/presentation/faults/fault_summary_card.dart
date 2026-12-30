import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../device/connection_controller.dart';
import '../../dtc/dtc.dart';
import '../../dtc/fault_scan_controller.dart';
import '../connect/connect_screen.dart';
import '../widgets/design_system.dart';
import 'readiness_card.dart' show watchMonitor;

/// The top of the Codes tab. Before a scan: one line on what it does and one
/// button. During one: progress. After one: how many codes, the check-engine
/// light and when it was read, so the list below starts near the top.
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
    if (faults.busy) return _Reading(clearing: faults.clearing);
    if (faults.hasResult) return _Result(faults: faults);
    return _Start(connection: connection, faults: faults);
  }
}

/// A headline and what it means, straight on the page.
class _Headline extends StatelessWidget {
  const _Headline({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // Announced when a scan finishes or its result changes.
      Semantics(
        liveRegion: true,
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.headlineLarge),
      ),
      ...children,
    ],
  );
}

class _Start extends StatelessWidget {
  const _Start({required this.connection, required this.faults});
  final ConnectionController connection;
  final FaultScanController faults;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ready = connection.isReady;
    return _Headline(
      title: 'Read your car’s codes',
      children: [
        const SizedBox(height: Space.s),
        Text(
          'A scan reads the codes your car has stored and tells you what each '
          'one means. It takes a few seconds and changes nothing.',
          style: text.bodyLarge,
        ),
        const SizedBox(height: Space.xl),
        FilledButton(
          onPressed: ready ? faults.scan : () => ConnectScreen.open(context),
          child: Text(ready ? 'Scan for codes' : 'Connect scanner'),
        ),
        const SizedBox(height: Space.m),
        Text(
          ready
              ? 'Turn the ignition on. The engine can stay off. If it’s '
                    'running, stay parked with the handbrake on.'
              : 'Plug your OBD2 scanner into the port under the dash, usually '
                    'on the driver’s side, and turn the ignition on.',
          style: text.bodyMedium?.copyWith(color: AppColors.muted),
        ),
      ],
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({required this.clearing});
  final bool clearing;

  @override
  Widget build(BuildContext context) => _Headline(
    title: clearing ? 'Clearing codes…' : 'Reading codes…',
    children: [
      const SizedBox(height: Space.s),
      Text(
        'This takes a few seconds. Keep the ignition on.',
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      const SizedBox(height: Space.xl),
      const ExcludeSemantics(child: LinearProgressIndicator()),
    ],
  );
}

/// The last scan in brief. The light is the newest reading (see
/// [watchMonitor]), so a light that came on after the scan is shown on, and
/// anything short of a full, clean answer is never presented as an all-clear.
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
    final checks = current.notes(
      state: state,
      storedCount: f.stored?.codes.length ?? 0,
      pendingCount: f.pending?.codes.length ?? 0,
    );
    final clean =
        state == FaultScanState.complete && checks.isEmpty && mil != true;
    // Only permanent codes: none stored or pending, but the car still keeps
    // a fault its self-tests haven't confirmed fixed. Never "no codes".
    final permanentOnly =
        count > 0 && codes.every((c) => c.status == DtcStatus.permanent);
    final caveat = (current.status?.notReadyCount ?? 0) > 0
        ? ' Some of its self-tests haven’t finished, so a fault may not have '
              'shown up yet.'
        : '';

    final title = state == FaultScanState.unreadable
        ? 'Couldn’t read the codes'
        : count == 0
        ? (current.changedSinceScan
              ? 'Scan out of date'
              : clean
              ? 'No codes found'
              : 'Scan incomplete')
        : permanentOnly
        ? (count == 1 ? '1 permanent code' : '$count permanent codes')
        : count == 1
        ? '1 code found'
        : '$count codes found';

    // "No codes" is only for a scan the car actually answered. No answer is
    // "unknown", never "all clear".
    final body = state == FaultScanState.unreadable
        ? 'Your car didn’t answer, so we can’t say whether it has any codes. '
              'This is not an all-clear. Check the ignition is on, then scan '
              'again.'
        : permanentOnly
        ? _permanentOnly(state, codes) + caveat
        : count > 0
        ? null
        : clean
        ? 'Your car didn’t report any stored or pending codes.$caveat'
        : state == FaultScanState.storedOnly
        ? 'No stored codes were reported, but your car didn’t answer the '
              'request for pending codes, so pending codes are unknown.'
        : 'No stored or pending codes came back. See the note below before '
              'relying on that.';
    final scanned = f.scannedAt;

    return _Headline(
      title: title,
      children: [
        if (mil != null) ...[const SizedBox(height: Space.s), _Light(on: mil)],
        if (scanned != null) ...[
          const SizedBox(height: Space.xs),
          Text(
            'Scanned ${DateFormat('h:mm\u00a0a, d MMM').format(scanned)}',
            style: text.bodyMedium?.copyWith(color: AppColors.muted),
          ),
        ],
        if (body != null) ...[
          const SizedBox(height: Space.m),
          Text(body, style: text.bodyLarge),
        ],
      ],
    );
  }
}

/// The check-engine light, in words beside its colour.
class _Light extends StatelessWidget {
  const _Light({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final color = on ? AppColors.danger : AppColors.success;
    return Row(
      children: [
        Icon(
          on ? Icons.error_rounded : Icons.check_circle_rounded,
          size: 20,
          color: color,
        ),
        const SizedBox(width: Space.s),
        Flexible(
          child: Text(
            on ? 'Check-engine light on' : 'Check-engine light off',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: color),
          ),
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
      ? 'a permanent code, ${list.single}. That’s a fault its own self-tests '
            'haven’t confirmed is fixed yet.'
      : '${list.length} permanent codes, '
            '${list.sublist(0, list.length - 1).join(', ')} and ${list.last}. '
            'Those are faults its own self-tests haven’t confirmed are fixed '
            'yet.';
  final none = state == FaultScanState.complete
      ? 'Your car didn’t report any stored or pending codes'
      : 'Your car didn’t report any stored codes and didn’t answer the '
            'request for pending codes';
  return '$none, but it still keeps $which';
}

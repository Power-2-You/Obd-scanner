import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../dtc/dtc.dart';
import '../../dtc/fault_scan_controller.dart';
import '../connect/connect_screen.dart';
import '../report/report_screen.dart';
import '../widgets/design_system.dart';
import 'fault_code_tile.dart';
import 'fault_widgets.dart';

/// Clears the car's stored codes (OBD2 mode 04). It says exactly what goes,
/// what stays and how the car must be set before the button is offered, asks
/// once more, then shows what a fresh scan found.
class ClearCodesScreen extends StatefulWidget {
  const ClearCodesScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const ClearCodesScreen()));

  @override
  State<ClearCodesScreen> createState() => _ClearCodesScreenState();
}

class _ClearCodesScreenState extends State<ClearCodesScreen> {
  ClearCodesResult? _result;

  Future<void> _clear(FaultScanController f, int count) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(count == 1 ? 'Clear 1 code?' : 'Clear $count codes?'),
        content: const Text(
          'This can’t be undone. If the fault isn’t fixed, the code and the '
          'light will come back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear codes'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _result = null);
    final result = await f.clearCodes();
    if (!mounted) return;
    result is CodesCleared ? Haptics.success() : Haptics.warn();
    setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectionController>();
    final f = context.watch<FaultScanController>();
    // Permanent codes can't be cleared by any scanner.
    final codes = [
      for (final d in f.allCodes)
        if (d.status != DtcStatus.permanent) d,
    ];
    final permanent = f.permanentCodes.length;
    final unread = f.hasResult && f.state == FaultScanState.unreadable;
    final canClear = f.hasResult && !unread && codes.isNotEmpty;
    // The car cleared them and nothing came back: all that's left is to say
    // so and what to expect next.
    final cleared = switch (_result) {
      CodesCleared() => true,
      ClearedWithRemaining(:final onlyPermanent) => onlyPermanent,
      _ => false,
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Clear codes')),
      bottomNavigationBar: PinnedActionBar(
        children: [
          if (cleared && !f.busy)
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            )
          else if (!c.isReady)
            FilledButton(
              onPressed: () => ConnectScreen.open(context),
              child: const Text('Connect scanner'),
            )
          else if (f.busy)
            FilledButton(
              onPressed: null,
              child: Text(f.clearing ? 'Clearing codes…' : 'Reading codes…'),
            )
          else if (canClear)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: AppColors.onAccent,
              ),
              onPressed: () => _clear(f, codes.length),
              child: Text(
                codes.length == 1
                    ? 'Clear 1 code'
                    : 'Clear ${codes.length} codes',
              ),
            )
          else
            FilledButton(
              onPressed: () {
                setState(() => _result = null);
                f.scan();
              },
              child: Text(f.hasResult ? 'Scan again' : 'Scan for codes'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          Space.s,
          Space.screen,
          Space.xl,
        ),
        children: [
          if (_result case final r?) ...[
            _ResultCard(result: r),
            const SizedBox(height: Space.xl),
          ],
          if (f.error case final error?) ...[
            InfoNote(
              text: error,
              icon: Icons.error_outline,
              color: AppColors.danger,
              live: true,
            ),
            const SizedBox(height: Space.l),
          ],
          if (cleared) ...[
            const SectionHeader(title: 'What happens now'),
            const BulletLine('If the fault isn’t fixed, the code comes back.'),
            const BulletLine(
              'Your car reruns its emissions self-tests as you drive. That '
              'can take several days, so wait before an inspection.',
            ),
          ] else if (!c.isReady)
            const _Lead(
              title: 'Connect your scanner first',
              body:
                  'Clearing codes turns off the check-engine light once a '
                  'fault is fixed. The app reads your codes first so you can '
                  'see what will be cleared.',
            )
          else if (!f.hasResult)
            const _Lead(
              title: 'Read the codes first',
              body:
                  'A scan takes a few seconds and shows what will be cleared.',
            )
          else if (unread)
            const _Lead(
              title: 'Couldn’t read the codes',
              body:
                  'Your car didn’t answer the last scan, so there is nothing '
                  'safe to clear. Check the ignition is on and scan again.',
            )
          else if (codes.isEmpty)
            _Lead(
              title: 'Nothing to clear',
              body: permanent > 0
                  ? 'Your car only has permanent codes. No scanner can clear '
                        'those: they go once the car’s own self-tests confirm '
                        'the repair.'
                  : 'The last scan found no codes your scanner can clear.',
            )
          else ...[
            const _Lead(
              title: 'Fix the fault first',
              body:
                  'Clearing removes the code and turns off the light. It '
                  'doesn’t repair anything, so an unfixed fault comes back.',
            ),
            const SectionHeader(title: 'Codes to clear'),
            MghCard(
              padding: const EdgeInsets.symmetric(horizontal: Space.l),
              child: Column(
                children: [
                  for (final (i, d) in codes.indexed) ...[
                    if (i > 0) const Divider(height: 1, thickness: 1),
                    _CodeRow(d),
                  ],
                ],
              ),
            ),
            if (permanent > 0) ...[
              const SizedBox(height: Space.m),
              InfoNote(
                text: permanent == 1
                    ? '1 permanent code will stay until your car’s own '
                          'self-tests confirm the repair.'
                    : '$permanent permanent codes will stay until your car’s '
                          'own self-tests confirm the repair.',
              ),
            ],
            const SectionHeader(title: 'Before you clear'),
            const BulletLine('Park with the handbrake on.'),
            const BulletLine('Turn the engine off, but leave the ignition on.'),
            const SectionHeader(title: 'Clearing also resets'),
            const BulletLine('The freeze frame your car saved with the fault.'),
            const BulletLine(
              'The emissions self-tests. They can take several days of driving '
              'to finish, so don’t clear codes just before an inspection.',
            ),
            const SizedBox(height: Space.s),
            OutlinedButton(
              onPressed: () => ReportScreen.openDraft(context),
              child: const Text('Save a report first'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Lead extends StatelessWidget {
  const _Lead({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: text.headlineSmall)),
        const SizedBox(height: Space.s),
        Text(body, style: text.bodyLarge),
      ],
    );
  }
}

class _CodeRow extends StatelessWidget {
  const _CodeRow(this.dtc);
  final DiagnosticTroubleCode dtc;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final code = Text(
      dtc.code,
      style: text.titleLarge?.copyWith(fontFeatures: AppTheme.tabular),
    );
    final what = Text(FaultCodeTile.describe(dtc), style: text.bodyMedium);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.m),
        child: largeText(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [code, what],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  SizedBox(width: 68, child: code),
                  Expanded(child: what),
                ],
              ),
      ),
    );
  }
}

/// How the last attempt ended, in the result's own words.
class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});
  final ClearCodesResult result;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (icon, color, title) = switch (result) {
      CodesCleared() => (
        Icons.check_circle_rounded,
        AppColors.success,
        'Codes cleared',
      ),
      ClearedWithRemaining(onlyPermanent: true) => (
        Icons.check_circle_rounded,
        AppColors.success,
        'Codes cleared',
      ),
      ClearedWithRemaining() => (
        Icons.error_rounded,
        AppColors.caution,
        'Some codes came back',
      ),
      ClearEngineRunning() => (
        Icons.error_rounded,
        AppColors.caution,
        'Engine is running',
      ),
      ClearRefused() ||
      ClearFailed() ||
      ClearDisconnected(
        requestSent: false,
      ) => (Icons.cancel_rounded, AppColors.danger, 'Codes not cleared'),
      ClearNotConfirmed() || ClearDisconnected() => (
        Icons.help_rounded,
        AppColors.caution,
        'Not confirmed',
      ),
    };
    // The title has already said so.
    final message = result.message.replaceFirst('Codes cleared. ', '');
    return MghCard(
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(width: Space.m),
                Expanded(child: Text(title, style: text.headlineSmall)),
              ],
            ),
            const SizedBox(height: Space.s),
            Text(message, style: text.bodyLarge),
          ],
        ),
      ),
    );
  }
}

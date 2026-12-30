import 'package:flutter/material.dart';

import '../../core/config/app_config.dart';
import '../../core/telemetry/redactor.dart';
import '../../device/connection_controller.dart';
import '../../device/discovered_device.dart';
import '../account/legal_links.dart';
import '../widgets/design_system.dart';

// The pieces of the connect flow: the car's socket at the top, the three steps
// before searching, device rows, the connection steps and the help list. The
// screen itself (connect_screen.dart) decides which to show.

/// What is happening now, under the car's OBD2 socket. The socket's pins
/// sweep while the app searches and light up as the scanner connects.
class ConnectHeader extends StatelessWidget {
  const ConnectHeader({
    super.key,
    this.title,
    this.subtitle,
    this.lit = 0,
    this.busy = false,
    this.portWidth = 280,
  });

  final String? title;
  final String? subtitle;
  final double lit;
  final bool busy;
  final double portWidth;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.m),
            child: ObdPort(width: portWidth, lit: lit, busy: busy),
          ),
        ),
        const SizedBox(height: Space.m),
        if (title != null)
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(title!, style: text.headlineSmall),
          ),
        if (subtitle != null) ...[
          const SizedBox(height: Space.xs),
          Text(
            subtitle!,
            style: text.bodyMedium?.copyWith(color: AppColors.muted),
          ),
        ],
      ],
    );
  }
}

/// What to do, in order: a plain numbered list. Read as one sentence by
/// VoiceOver.
class ConnectSteps extends StatelessWidget {
  const ConnectSteps({super.key, this.wifiOnly = false});

  /// No Bluetooth here, so the last step is to join a Wi-Fi scanner.
  final bool wifiOnly;

  static const _plugIn = (
    'Plug the scanner in',
    'Park first. Push it in until it sits firmly.',
  );
  static const _ignition = ('Turn the ignition on', 'The engine can stay off.');
  static const _choose = (
    'Choose your scanner',
    'Search below, then tap it in the list.',
  );
  static const _join = (
    'Join the scanner’s Wi-Fi',
    'In your phone’s Settings, then come back here.',
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final steps = [_plugIn, _ignition, wifiOnly ? _join : _choose];
    return Semantics(
      container: true,
      label: steps.indexed
          .map((e) => 'Step ${e.$1 + 1}. ${e.$2.$1}. ${e.$2.$2}')
          .join(' '),
      excludeSemantics: true,
      child: Column(
        children: [
          for (final (i, (title, detail)) in steps.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 40),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.m),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _StepNumber(i + 1),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: text.titleMedium?.copyWith(
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(detail, style: text.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StepNumber extends StatelessWidget {
  const _StepNumber(this.number);
  final int number;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 40,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: Text(
        '$number',
        style: Theme.of(context).textTheme
            .numeral(26, color: AppColors.ink)
            .copyWith(height: 1),
      ),
    ),
  );
}

/// Rows on one white sheet, separated by hairlines.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => MghCard(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const Divider(height: 1, indent: 52),
          child,
        ],
      ],
    ),
  );
}

/// One tappable row: icon, title, optional second line, and something on the
/// right (signal, a chevron). At least 56 pt tall.
class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.trailing = const RowChevron(),
    this.padding = const EdgeInsets.symmetric(
      horizontal: Space.l,
      vertical: Space.m,
    ),
    this.titleStyle,
  });

  final String title;
  final VoidCallback onTap;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final TextStyle? titleStyle;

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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: padding,
              child: Row(
                children: [
                  if (leading != null) ...[
                    ExcludeSemantics(child: leading!),
                    const SizedBox(width: Space.m),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style:
                              titleStyle ??
                              text.titleMedium?.copyWith(color: AppColors.ink),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          DefaultTextStyle.merge(
                            style: text.bodySmall,
                            child: subtitle!,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: Space.s),
                    trailing!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RowChevron extends StatelessWidget {
  const RowChevron({super.key});

  @override
  Widget build(BuildContext context) =>
      const Icon(Icons.chevron_right_rounded, color: AppColors.faint);
}

/// A nearby Bluetooth device: its name, whether it looks like a scanner, and
/// how strong its signal is. Every scanner looks the same here, whoever
/// made it.
class DeviceRow extends StatelessWidget {
  const DeviceRow({
    super.key,
    required this.device,
    required this.onTap,
    this.showId = false,
  });
  final DiscoveredDevice device;
  final VoidCallback onTap;

  /// Adds the shortened ID, to tell two devices with the same name apart.
  final bool showId;

  @override
  Widget build(BuildContext context) {
    final kind = device.compatibility;
    // With large text the signal moves under the name, so the name keeps
    // the width it needs.
    final roomy = MediaQuery.textScalerOf(context).scale(1) <= 1.5;
    final signal = SignalBars(bars: device.signalBars, rssi: device.rssi);
    return ActionRow(
      leading: kind == DeviceCompatibility.unknown
          ? const Icon(
              Icons.bluetooth_rounded,
              size: 22,
              color: AppColors.muted,
            )
          : const Icon(
              Icons.electrical_services_rounded,
              size: 22,
              color: AppColors.ink,
            ),
      title: device.name,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(kind.label),
          if (showId) Text('ID ${Redactor.deviceId(device.id)}'),
          if (!roomy) ...[const SizedBox(height: Space.xs), signal],
        ],
      ),
      trailing: roomy
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                signal,
                const SizedBox(width: Space.xs),
                const RowChevron(),
              ],
            )
          : const RowChevron(),
      onTap: onTap,
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color, this.size = 7});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Four rising bars, lit for the signal's strength. VoiceOver hears
/// "Signal strength 3 of 4".
class SignalBars extends StatelessWidget {
  const SignalBars({super.key, required this.bars, required this.rssi});
  final int bars;
  final int? rssi;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: rssi == null ? 'Signal unknown' : 'Signal strength $bars of 4',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 4; i++)
              Container(
                margin: const EdgeInsets.only(left: 2),
                width: 4,
                height: 6.0 + i * 4,
                decoration: BoxDecoration(
                  color: i < bars ? AppColors.body : AppColors.track,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder rows while the first results arrive.
class ScanSkeleton extends StatelessWidget {
  const ScanSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Looking for scanners',
      child: const ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.all(Space.l),
          child: Row(
            children: [
              Shimmer(width: 22, height: 22, radius: 6),
              SizedBox(width: Space.m),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Shimmer(width: 140, height: 14, radius: 7),
                  SizedBox(height: Space.s),
                  Shimmer(width: 96, height: 11, radius: 6),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- progress

/// The connection's progress in words: what is happening, with which scanner,
/// what went wrong if it stopped, and each step with its state.
class ConnectionProgress extends StatelessWidget {
  const ConnectionProgress({
    super.key,
    required this.deviceName,
    required this.status,
    required this.steps,
    this.footer,
  });

  final String? deviceName;
  final String status;
  final List<ConnectionStep> steps;

  /// What went wrong, above the steps.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(status, style: text.headlineSmall),
        ),
        const SizedBox(height: Space.xs),
        Text(
          deviceName ?? 'Scanner',
          style: text.bodyMedium?.copyWith(color: AppColors.muted),
        ),
        if (footer != null) ...[const SizedBox(height: Space.m), footer!],
        const SizedBox(height: Space.xl),
        StepList(steps: steps),
      ],
    );
  }
}

/// Each connection step down a thin rail, its marker saying done, in
/// progress, failed or waiting (in words for VoiceOver).
class StepList extends StatelessWidget {
  const StepList({super.key, required this.steps});
  final List<ConnectionStep> steps;

  @override
  Widget build(BuildContext context) {
    // Centre the marker on the first line of text, whatever the text scale.
    final line = MediaQuery.textScalerOf(context).scale(15) * 1.3;
    final markerTop = ((line - _StepMarker.size) / 2).clamp(0.0, 12.0);
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          _StepRow(
            step: steps[i],
            last: i == steps.length - 1,
            markerTop: markerTop,
          ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.last,
    required this.markerTop,
  });
  final ConnectionStep step;
  final bool last;
  final double markerTop;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final pending =
        step.state == ProgressState.pending ||
        step.state == ProgressState.skipped;
    final rail = step.state == ProgressState.done
        ? AppColors.success.withValues(alpha: 0.35)
        : AppColors.track;
    return MergeSemantics(
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: _StepMarker.size,
              child: Column(
                children: [
                  SizedBox(height: markerTop),
                  _StepMarker(state: step.state),
                  if (!last)
                    Expanded(
                      child: Container(
                        width: 1.5,
                        margin: const EdgeInsets.symmetric(vertical: Space.xs),
                        color: rail,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: Space.m),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: last ? 0 : Space.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      step.title,
                      style: text.bodyMedium?.copyWith(
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: pending ? AppColors.muted : AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepMarker extends StatelessWidget {
  const _StepMarker({required this.state});
  final ProgressState state;

  static const size = 20.0;

  @override
  Widget build(BuildContext context) {
    final (label, child) = switch (state) {
      ProgressState.done => (
        'Done',
        const _Mark(color: AppColors.success, icon: Icons.check_rounded),
      ),
      ProgressState.failed => (
        'Failed',
        const _Mark(color: AppColors.danger, icon: Icons.close_rounded),
      ),
      ProgressState.running => (
        'In progress',
        Motion.reduced(context)
            ? const StatusDot(color: AppColors.accent, size: 10)
            : const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.accent,
                ),
              ),
      ),
      _ => (
        'Waiting',
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.faint, width: 1.5),
          ),
        ),
      ),
    };
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark({required this.color, required this.icon});
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 20,
    height: 20,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: Icon(icon, size: 14, color: AppColors.onAccent),
  );
}

// --------------------------------------------------------------------- help

const _tips = [
  (
    'Check the ignition is on',
    'Most cars only answer a scanner with the ignition on or the engine '
        'running. Stay parked with the handbrake on.',
  ),
  (
    'Push the scanner all the way in',
    'The socket is usually under the dash, near the steering column. A loose '
        'plug can still light up.',
  ),
  (
    'Close other scanner apps',
    'A scanner talks to one app at a time. Fully close any other OBD2 app.',
  ),
  (
    'Don’t pair it in Settings',
    'Bluetooth LE scanners connect here in the app, not in your phone’s '
        'Bluetooth settings.',
  ),
  (
    'Check Bluetooth is allowed',
    'If nothing appears, check Settings › ${AppConfig.displayName} › '
        'Bluetooth is turned on.',
  ),
  (
    'Restart the scanner',
    'Unplug it for 10 seconds, plug it back in, then search again.',
  ),
];

/// What to try when the scanner will not connect, ending with a way to reach
/// a person.
class ConnectTips extends StatelessWidget {
  const ConnectTips({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (title, body) in _tips) _Tip(title, body),
      const _StillStuck(),
    ],
  );
}

class _Tip extends StatelessWidget {
  const _Tip(this.title, this.body);
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: text.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(body, style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// The last tip: our contact page, in the browser. The whole row is the
/// link, at least 44 pt tall.
class _StillStuck extends StatelessWidget {
  const _StillStuck();

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      link: true,
      hint: 'Opens in your browser',
      child: InkWell(
        onTap: () {
          Haptics.tap();
          LegalLinks.open(LegalLinks.support);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: const Row(
            children: [
              Expanded(
                child: _Tip(
                  'Still stuck? Contact us',
                  'Our contact page opens in your browser.',
                ),
              ),
              SizedBox(width: Space.s),
              Icon(Icons.north_east_rounded, size: 18, color: AppColors.muted),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A collapsed section: one quiet row that opens to reveal its content.
class Disclosure extends StatelessWidget {
  const Disclosure({
    super.key,
    required this.title,
    required this.children,
    this.initiallyExpanded = false,
  });
  final String title;
  final List<Widget> children;

  /// Starts open, when what it holds is what the person needs next.
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: Space.m),
    shape: const Border(),
    collapsedShape: const Border(),
    iconColor: AppColors.muted,
    collapsedIconColor: AppColors.muted,
    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    initiallyExpanded: initiallyExpanded,
    minTileHeight: 52,
    title: Text(title, style: quietRowStyle(context)),
    children: children,
  );
}

/// How the quiet rows at the foot of the screen are written.
TextStyle? quietRowStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: AppColors.body, fontWeight: FontWeight.w500);

/// A quiet row at the foot of the screen that does something.
class QuietRow extends StatelessWidget {
  const QuietRow({super.key, required this.title, required this.onTap});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ActionRow(
    title: title,
    titleStyle: quietRowStyle(context),
    trailing: null,
    padding: const EdgeInsets.symmetric(vertical: Space.m),
    onTap: onTap,
  );
}

/// A full-width, low-emphasis text action.
class QuietButton extends StatelessWidget {
  const QuietButton({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: AppColors.muted,
        minimumSize: const Size.fromHeight(48),
      ),
      child: Text(label),
    );
  }
}

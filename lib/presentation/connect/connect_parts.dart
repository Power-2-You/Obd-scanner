import 'package:flutter/material.dart';

import '../../core/telemetry/redactor.dart';
import '../../device/connection_controller.dart';
import '../../device/discovered_device.dart';
import '../../transport/simulated/simulated_vehicle.dart';
import '../account/legal_links.dart';
import '../widgets/design_system.dart';

// The pieces of the connect flow: the IQ at the top, the checklist before
// searching, device rows with signal and type, the connection steps, and the
// help list. The screen itself (connect_screen.dart) decides which to show.

/// The IQ calling out at the top of the screen. Its rings move while the app
/// searches or connects (still under Reduce Motion); once connected it glows
/// and carries a tick.
class ConnectHero extends StatelessWidget {
  const ConnectHero({
    super.key,
    required this.title,
    this.subtitle,
    this.moving = false,
    this.connected = false,
    this.size = 128,
  });

  final String title;
  final String? subtitle;
  final bool moving;
  final bool connected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        ExcludeSemantics(
          child: SizedBox.square(
            dimension: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                IqHeroGraphic(size: size, animate: moving, active: connected),
                Positioned(
                  right: size * 0.2,
                  bottom: size * 0.17,
                  child: AnimatedScale(
                    scale: connected ? 1 : 0,
                    duration: Motion.of(context, Motion.base),
                    curve: Motion.pop,
                    child: const _ConnectedBadge(),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.l),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: text.headlineSmall,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: Space.s),
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: BrandColors.muted),
          ),
        ],
      ],
    );
  }
}

class _ConnectedBadge extends StatelessWidget {
  const _ConnectedBadge();

  @override
  Widget build(BuildContext context) => Container(
    width: 30,
    height: 30,
    decoration: BoxDecoration(
      color: BrandColors.success,
      shape: BoxShape.circle,
      border: Border.all(color: BrandColors.charcoal, width: 3),
    ),
    child: const Icon(
      Icons.check_rounded,
      size: 17,
      color: BrandColors.charcoal,
    ),
  );
}

/// What to do before searching: three numbered steps joined by a thin line,
/// like a pairing guide. With large text or on a narrow phone they become a
/// list.
class BeforeYouStart extends StatelessWidget {
  const BeforeYouStart({super.key});

  static const steps = [
    'Park, handbrake on',
    'Plug in the scanner',
    'Turn the ignition on',
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final label = text.bodySmall?.copyWith(color: BrandColors.lightGrey);
    return Semantics(
      container: true,
      label:
          'Before you search: '
          '${steps.indexed.map((e) => '${e.$1 + 1}. ${e.$2}').join('. ')}.',
      excludeSemantics: true,
      child: MghCard(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.l, Space.m, Space.l),
        child: LayoutBuilder(
          builder: (context, box) {
            final across =
                box.maxWidth >= 280 &&
                MediaQuery.textScalerOf(context).scale(1) <= 1.3;
            if (!across) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, step) in steps.indexed) ...[
                    if (i > 0) const SizedBox(height: Space.m),
                    Row(
                      children: [
                        _StepNumber(i + 1),
                        const SizedBox(width: Space.m),
                        Expanded(child: Text(step, style: label)),
                      ],
                    ),
                  ],
                ],
              );
            }
            return Stack(
              children: [
                // The line that joins the numbers, behind them.
                Positioned(
                  left: box.maxWidth / 6,
                  right: box.maxWidth / 6,
                  top: _StepNumber.size / 2,
                  child: Container(height: 1, color: BrandColors.track),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, step) in steps.indexed)
                      Expanded(
                        child: Column(
                          children: [
                            _StepNumber(i + 1),
                            const SizedBox(height: Space.s),
                            Text(
                              step,
                              textAlign: TextAlign.center,
                              style: label,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StepNumber extends StatelessWidget {
  const _StepNumber(this.number);
  final int number;

  static const size = 26.0;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: Surfaces.raised,
      ),
      child: Center(
        child: MediaQuery.withNoTextScaling(
          child: Text(
            '$number',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: BrandColors.white,
              fontWeight: FontWeight.w600,
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ),
      ),
    ),
  );
}

/// "Searching" with a breathing dot, beside the nearby-scanners heading.
class SearchingLabel extends StatelessWidget {
  const SearchingLabel({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const LiveDot(),
      const SizedBox(width: Space.s),
      Text('Searching', style: Theme.of(context).textTheme.labelMedium),
    ],
  );
}

/// A round raised well for a row's symbol.
class RowWell extends StatelessWidget {
  const RowWell({super.key, required this.child, this.size = 40});
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      foregroundPainter: LitEdgePainter(
        borderRadius: BorderRadius.circular(size / 2),
        fade: 16,
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: Surfaces.raised,
        ),
        child: Center(child: child),
      ),
    ),
  );
}

/// A row's symbol: a muted icon in a [RowWell].
class RowIcon extends StatelessWidget {
  const RowIcon(this.icon, {super.key});
  final IconData icon;

  @override
  Widget build(BuildContext context) =>
      RowWell(child: Icon(icon, size: 20, color: BrandColors.lightGrey));
}

/// Rows on one card, separated by hairlines that start after the symbol.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children, this.tone});
  final List<Widget> children;
  final CardTone? tone;

  @override
  Widget build(BuildContext context) {
    return MghCard(
      tone: tone ?? CardTone.base,
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 72, endIndent: Space.l),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One tappable row: symbol, title, optional second line, and something on
/// the right (signal, a chevron). At least 64 pt tall.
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
  });

  final String title;
  final VoidCallback onTap;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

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
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: padding,
              child: Row(
                children: [
                  if (leading != null) ...[
                    leading!,
                    const SizedBox(width: Space.l),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: text.titleMedium?.copyWith(
                            color: BrandColors.white,
                          ),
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
      const Icon(Icons.chevron_right_rounded, color: BrandColors.faint);
}

/// A nearby Bluetooth device: what kind it is, how strong its signal is, and
/// its shortened ID.
class DeviceRow extends StatelessWidget {
  const DeviceRow({super.key, required this.device, required this.onTap});
  final DiscoveredDevice device;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kind = device.compatibility;
    final (Widget symbol, Color? dot) = switch (kind) {
      DeviceCompatibility.iq => (const MghMark(size: 22), BrandColors.success),
      DeviceCompatibility.documentedProfile => (
        const Icon(
          Icons.electrical_services_rounded,
          size: 20,
          color: BrandColors.lightGrey,
        ),
        BrandColors.success,
      ),
      DeviceCompatibility.likelyScanner => (
        const Icon(
          Icons.electrical_services_rounded,
          size: 20,
          color: BrandColors.lightGrey,
        ),
        null,
      ),
      DeviceCompatibility.unknown => (
        const Icon(Icons.bluetooth_rounded, size: 20, color: BrandColors.muted),
        null,
      ),
    };
    // With large text the signal moves under the name, so the name keeps
    // the width it needs.
    final roomy = MediaQuery.textScalerOf(context).scale(1) <= 1.5;
    final signal = SignalBars(bars: device.signalBars, rssi: device.rssi);
    return ActionRow(
      leading: ExcludeSemantics(child: RowWell(child: symbol)),
      title: device.name,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (dot != null) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: StatusDot(color: dot),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  '${kind.label} · ID ${Redactor.deviceId(device.id)}',
                ),
              ),
            ],
          ),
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
                  color: i < bars ? BrandColors.lightGrey : BrandColors.track,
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
      label: 'Looking for your IQ',
      child: const ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.all(Space.l),
          child: Row(
            children: [
              Shimmer(width: 40, height: 40, radius: 20),
              SizedBox(width: Space.l),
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

/// The connection's progress: which scanner, a bar for how far along it is,
/// and each step with its state.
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

  /// The error, under the steps.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final done = steps.where((s) => s.state == ProgressState.done).length;
    final failed = steps.any((s) => s.state == ProgressState.failed);
    final running = steps.any((s) => s.state == ProgressState.running);
    // The step under way (or the one that failed) counts as half done.
    final fraction = steps.isEmpty
        ? 0.0
        : (done + (running || failed ? 0.5 : 0)) / steps.length;
    return MghCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const ExcludeSemantics(
                child: RowIcon(Icons.electrical_services_rounded),
              ),
              const SizedBox(width: Space.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      deviceName ?? 'Scanner',
                      style: text.titleMedium?.copyWith(
                        color: BrandColors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$status · step ${(done + (running || failed ? 1 : 0)).clamp(1, steps.isEmpty ? 1 : steps.length)} of ${steps.length}',
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.l),
          ExcludeSemantics(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: fraction),
              duration: Motion.of(context, Motion.base),
              curve: Motion.enter,
              builder: (_, v, _) => LinearProgressIndicator(
                value: v,
                color: failed ? BrandColors.danger : BrandColors.yellow,
              ),
            ),
          ),
          const SizedBox(height: Space.xl),
          StepList(steps: steps),
          if (footer != null) ...[const SizedBox(height: Space.l), footer!],
        ],
      ),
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
        ? BrandColors.success.withValues(alpha: 0.35)
        : BrandColors.track;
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
                        color: pending ? BrandColors.muted : BrandColors.white,
                      ),
                    ),
                    if (step.detail != null && step.state == ProgressState.done)
                      Text(step.detail!, style: text.bodySmall),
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
        const _Mark(color: BrandColors.success, icon: Icons.check_rounded),
      ),
      ProgressState.failed => (
        'Failed',
        const _Mark(color: BrandColors.danger, icon: Icons.close_rounded),
      ),
      ProgressState.running => (
        'In progress',
        Motion.reduced(context)
            ? const StatusDot(color: BrandColors.yellow, size: 10)
            : const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: BrandColors.yellow,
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
            border: Border.all(color: BrandColors.faint, width: 1.5),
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
    child: Icon(icon, size: 14, color: BrandColors.charcoal),
  );
}

// --------------------------------------------------------------------- help

const _tips = [
  (
    Icons.key_rounded,
    'Ignition on',
    'Most cars only answer diagnostic requests with the ignition on or the '
        'engine running. Stay parked with the handbrake on.',
  ),
  (
    Icons.power_rounded,
    'Firmly connected',
    'The OBD⁠-⁠II port is usually under the dashboard near the '
        'steering column. Make sure the scanner\'s connector is pushed fully '
        'in.',
  ),
  (
    Icons.apps_rounded,
    'Close other apps',
    'Bluetooth scanners accept one connection at a time. Fully close Mini '
        'OBDII or any other OBD app.',
  ),
  (
    Icons.bluetooth_disabled_rounded,
    'Don\'t pair in Settings',
    'Bluetooth LE scanners connect from inside the app – they do not need '
        'pairing in iOS Settings.',
  ),
  (
    Icons.lock_open_rounded,
    'Bluetooth permission',
    'If nothing appears, check Settings › Garage Hero IQ › Bluetooth is '
        'allowed.',
  ),
  (
    Icons.restart_alt_rounded,
    'Power cycle',
    'Unplug the scanner for 10 seconds, plug it back in, then search again.',
  ),
];

/// What to try when the scanner will not connect, one card of short tips,
/// ending with a way to reach a person.
class ConnectTips extends StatelessWidget {
  const ConnectTips({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
      child: Column(
        children: [
          for (final (i, (icon, title, body)) in _tips.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 36),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.m),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(icon, size: 20, color: BrandColors.muted),
                    ),
                    const SizedBox(width: Space.l),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: text.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: BrandColors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(body, style: text.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const Divider(height: 1, indent: 36),
          const _StillStuck(),
        ],
      ),
    );
  }
}

/// The last tip: our contact page, in the browser. The whole row is the
/// link, at least 44 pt tall.
class _StillStuck extends StatelessWidget {
  const _StillStuck();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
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
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.m),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.support_agent_outlined,
                      size: 20,
                      color: BrandColors.muted,
                    ),
                  ),
                  const SizedBox(width: Space.l),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Still stuck? Contact us',
                          style: text.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: BrandColors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Our contact page opens in your browser.',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.s),
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.north_east_rounded,
                      size: 16,
                      color: BrandColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A collapsed section: one quiet heading that opens to reveal its content.
class Disclosure extends StatelessWidget {
  const Disclosure({
    super.key,
    required this.title,
    required this.children,
    this.icon,
    this.initiallyExpanded = false,
  });
  final String title;
  final IconData? icon;
  final List<Widget> children;

  /// Starts open, when what it holds is what the person needs next.
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 4),
        childrenPadding: const EdgeInsets.only(bottom: Space.s),
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: BrandColors.muted,
        collapsedIconColor: BrandColors.muted,
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        initiallyExpanded: initiallyExpanded,
        leading: icon == null
            ? null
            : Icon(icon, size: 20, color: BrandColors.muted),
        minTileHeight: 48,
        title: Text(
          title,
          style: text.titleSmall?.copyWith(color: BrandColors.muted),
        ),
        children: children,
      ),
    );
  }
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
        foregroundColor: BrandColors.muted,
        minimumSize: const Size.fromHeight(48),
      ),
      child: Text(label),
    );
  }
}

/// A symbol for each demo scenario, so the list scans at a glance. Muted:
/// the scenarios are choices, not statuses.
IconData scenarioIcon(SimulationScenario s) => switch (s) {
  SimulationScenario.healthyDriving => Icons.directions_car_rounded,
  SimulationScenario.checkEngine => Icons.warning_amber_rounded,
  SimulationScenario.multiModule => Icons.account_tree_rounded,
  SimulationScenario.legacyIso9141 => Icons.history_rounded,
  SimulationScenario.ignitionOff => Icons.key_off_rounded,
  SimulationScenario.recentlyCleared => Icons.restart_alt_rounded,
  SimulationScenario.turboDiesel => Icons.local_shipping_rounded,
};

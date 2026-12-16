import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../device/connection_controller.dart';
import '../connect/connect_screen.dart';
import '../motion/motion.dart';
import 'haptics.dart';

/// Always-visible connection indicator; tapping opens the connect screen.
/// A raised capsule with a lit edge and a status dot – the dot only moves
/// while the scanner is connecting.
class ConnectionPill extends StatefulWidget {
  const ConnectionPill({super.key});

  static Color colorFor(ConnectionController c) => switch (c.phase) {
    ConnectionPhase.ready =>
      c.isSimulated ? BrandColors.yellow : BrandColors.success,
    ConnectionPhase.noVehicle => BrandColors.caution,
    ConnectionPhase.failed => BrandColors.danger,
    ConnectionPhase.idle => BrandColors.faint,
    _ => BrandColors.info,
  };

  @override
  State<ConnectionPill> createState() => _ConnectionPillState();
}

class _ConnectionPillState extends State<ConnectionPill> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  void _open() {
    Haptics.tap();
    ConnectScreen.open(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectionController>();
    final color = ConnectionPill.colorFor(c);
    final label = switch (c.phase) {
      ConnectionPhase.ready => c.isSimulated ? 'Demo' : 'Connected',
      ConnectionPhase.noVehicle => 'No vehicle',
      ConnectionPhase.failed => 'Retry',
      ConnectionPhase.idle => 'Connect',
      ConnectionPhase.disconnecting => 'Disconnecting',
      _ => 'Connecting',
    };
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: 'Scanner connection: ${c.statusLabel}',
      onTap: _open,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: _open,
        child: ConstrainedBox(
          // The capsule is smaller than a fingertip; the tap area is not.
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            widthFactor: 1,
            child: AnimatedOpacity(
              opacity: _down ? 0.6 : 1,
              duration: Motion.quick,
              child: CustomPaint(
                foregroundPainter: const LitEdgePainter(
                  borderRadius: BorderRadius.all(Radius.circular(Radii.pill)),
                  fade: 16,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: Surfaces.raised,
                    borderRadius: BorderRadius.circular(Radii.pill),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.m,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Dot(color: color, pulse: c.isBusy),
                        const SizedBox(width: Space.s),
                        // Shortened only if a header is squeezed narrower
                        // than any phone; VoiceOver hears the whole status.
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: BrandColors.white,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Flat status dot (no glow). Fades in and out only while [pulse] is set and
/// the system is not asking for reduced motion.
class _Dot extends StatefulWidget {
  const _Dot({required this.color, required this.pulse});
  final Color color;
  final bool pulse;

  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: 1,
  );
  late final Animation<double> _opacity = Tween(
    begin: 0.35,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _c, curve: Motion.loop));

  void _sync() {
    final run = widget.pulse && !Motion.reduced(context);
    if (run && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!run && _c.isAnimating) {
      _c
        ..stop()
        ..value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _Dot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      ),
    );
  }
}

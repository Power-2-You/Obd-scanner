import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';

/// The canvas behind a screen: near-black charcoal with one faint, warm gold
/// light high up behind the content – an instrument cluster at night. At the
/// default intensity it is static. Only when `intensity` is raised above
/// [animateAbove] (onboarding) does the light drift, slowly, in one cheap
/// isolated layer. Held still under Reduce Motion.
///
/// The foot of the canvas is plain charcoal, so it meets the tab bar and the
/// Scaffold's own background without a seam.
class MghBackdrop extends StatefulWidget {
  const MghBackdrop({super.key, required this.child, this.intensity = 0.5});
  final Widget child;
  final double intensity;

  /// Intensities above this value animate the light.
  static const animateAbove = 1.0;

  @override
  State<MghBackdrop> createState() => _MghBackdropState();
}

class _MghBackdropState extends State<MghBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );

  void _sync() {
    final animate =
        widget.intensity > MghBackdrop.animateAbove && !Motion.reduced(context);
    if (animate) {
      if (!_c.isAnimating) _c.repeat();
    } else if (_c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant MghBackdrop old) {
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
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: BrandColors.charcoal),
        RepaintBoundary(
          child: CustomPaint(
            painter: _LightPainter(animation: _c, intensity: widget.intensity),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _LightPainter extends CustomPainter {
  _LightPainter({required this.animation, required this.intensity})
    : super(repaint: animation);
  final Animation<double> animation;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final a = animation.value * math.pi * 2;
    // 1 at the default intensity; raised intensities brighten gently.
    final s = intensity <= 0.5
        ? (intensity / 0.5).clamp(0.0, 1.0)
        : 1 + (intensity - 0.5) * 0.6;
    final w = size.width;
    void light(Offset c, double r, List<double> alphas, List<double> stops) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              for (final alpha in alphas)
                BrandColors.yellow.withValues(alpha: (alpha * s).clamp(0, 1)),
            ],
            stops: stops,
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    // The key light: centred above the top edge, so only its lower half
    // falls on the screen – warm behind the header and the first card.
    light(
      Offset(w * (0.5 + 0.08 * math.sin(a)), -w * 0.38),
      w * 1.12,
      const [0.15, 0.085, 0.03, 0],
      const [0, 0.32, 0.62, 1],
    );

    // A second, fainter light joins in only when the backdrop is raised.
    if (intensity > MghBackdrop.animateAbove) {
      light(
        Offset(
          w * (0.1 + 0.06 * math.cos(a + 1.3)),
          size.height * (0.86 + 0.04 * math.sin(a + 0.6)),
        ),
        w * 0.8,
        const [0.04, 0.015, 0],
        const [0, 0.5, 1],
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LightPainter old) =>
      old.intensity != intensity || old.animation != animation;
}

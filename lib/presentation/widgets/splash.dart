import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';
import 'brand.dart';
import 'haptics.dart';

/// First thing the user sees. A short, calm brand moment, like a cluster
/// waking up: a warm light comes up, a dial ring draws in around the
/// official house-and-wrench mark and its gold arc sweeps once, the mark
/// settles, the lettering rises beneath it and the tagline arrives last.
/// Tap to skip; with Reduce Motion it shows the final frame.
class MghSplash extends StatefulWidget {
  const MghSplash({super.key, required this.onDone, this.duration = total});
  final VoidCallback onDone;

  /// How long the intro plays. First launch gets the full moment; people who
  /// open the app every day get a quick one ([returning]).
  final Duration duration;

  static const total = Duration(milliseconds: 2200);
  static const returning = Duration(milliseconds: 1100);

  @override
  State<MghSplash> createState() => _MghSplashState();
}

class _MghSplashState extends State<MghSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  Timer? _haptic;
  bool _done = false;
  bool _reduced = false;

  void _finish() {
    if (_done) return;
    _done = true;
    widget.onDone();
  }

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s != AnimationStatus.completed) return;
      // Reduce Motion shows only the final frame, so hold it long enough to
      // read before moving on.
      final hold = Duration(milliseconds: _reduced ? 900 : 200);
      Future<void>.delayed(hold, () {
        if (mounted) _finish();
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.isCompleted) return;
    _reduced = Motion.reduced(context);
    if (_reduced) {
      _c.value = 1;
    } else {
      _c.forward();
      // The settle lands just under half-way through the intro.
      _haptic = Timer(
        Duration(milliseconds: (widget.duration.inMilliseconds * 0.45).round()),
        Haptics.success,
      );
    }
  }

  @override
  void dispose() {
    _haptic?.cancel();
    _c.dispose();
    super.dispose();
  }

  double _seg(double a, double b, [Curve curve = Curves.linear]) =>
      curve.transform(((_c.value - a) / (b - a)).clamp(0.0, 1.0));

  static const _mark = 88.0;
  static const _dial = 176.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      // A Material (not a bare ColoredBox) so text takes the theme's style
      // rather than the framework's fallback style.
      child: Material(
        color: BrandColors.charcoal,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) {
            final light = _seg(0, 0.45, Curves.easeOutCubic);
            final ring = _seg(0.04, 0.3, Curves.easeOut);
            final sweep = _seg(0.1, 0.52, Curves.easeInOutCubic);
            final settle = _seg(0.52, 0.78, Curves.easeOut);
            final markFade = _seg(0.08, 0.3, Curves.easeOut);
            final markScale = _seg(0.08, 0.46, Motion.pop);
            final word = _seg(0.36, 0.66, Motion.enter);
            final tag = _seg(0.62, 0.9, Curves.easeOut);
            return Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(painter: _LightPainter(light)),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: _dial,
                      child: CustomPaint(
                        painter: _DialPainter(
                          ring: ring,
                          sweep: sweep,
                          settle: settle,
                        ),
                        child: Center(
                          child: Opacity(
                            opacity: markFade,
                            child: Transform.scale(
                              scale: 0.82 + 0.18 * markScale,
                              child: const MghMark(size: _mark),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.l),
                    Opacity(
                      opacity: word,
                      child: Transform.translate(
                        offset: Offset(0, 14 * (1 - word)),
                        child: const ExcludeSemantics(
                          child: MghWordmark(height: 20),
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.m),
                    Opacity(
                      opacity: tag,
                      child: Text(
                        'Diagnostics, made clear.',
                        style: text.bodyMedium?.copyWith(
                          color: BrandColors.muted,
                          fontSize: 14,
                          letterSpacing: 0,
                        ),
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

/// The warm light the app's canvas has (high, behind the content), coming
/// up, with a soft gold bloom behind the dial. Radial gradients only.
class _LightPainter extends CustomPainter {
  _LightPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    void glow(Offset c, double r, double alpha) => canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            BrandColors.yellow.withValues(alpha: alpha * t),
            BrandColors.yellow.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    final w = size.width;
    // Key light above the top edge, as on every tab.
    glow(Offset(w / 2, -w * 0.38), w * 1.12, 0.13);
    // Bloom behind the dial (the column sits a little above centre).
    final centre = size.center(Offset(0, -size.height * 0.05));
    glow(centre, size.shortestSide * 0.62 * (0.7 + 0.3 * t), 0.14);
  }

  @override
  bool shouldRepaint(covariant _LightPainter old) => old.t != t;
}

/// A 270° dial around the mark: its track and ticks draw in ([ring]), the
/// gold arc sweeps once ([sweep]) with a bright, glowing head, then settles
/// into a soft gold ring ([settle]). Decorative.
class _DialPainter extends CustomPainter {
  _DialPainter({required this.ring, required this.sweep, required this.settle});

  final double ring;
  final double sweep;
  final double settle;

  static const _start = math.pi * 0.75;
  static const _span = math.pi * 1.5;
  static const _lead = 0.25;

  @override
  void paint(Canvas canvas, Size size) {
    if (ring <= 0) return;
    final c = size.center(Offset.zero);
    const stroke = 3.0;
    final r = size.width / 2 - 10;
    final rect = Rect.fromCircle(center: c, radius: r);
    Offset dir(double a) => Offset(math.cos(a), math.sin(a));

    canvas.drawArc(
      rect,
      _start,
      _span,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = BrandColors.track.withValues(alpha: ring),
    );

    // Minor ticks inside the track, every major one a little longer.
    const ticks = 24;
    for (var i = 0; i <= ticks; i++) {
      final major = i % 4 == 0;
      final d = dir(_start + _span * i / ticks);
      final outer = r - stroke * 2.4;
      canvas.drawLine(
        c + d * outer,
        c + d * (outer - (major ? 7 : 4)),
        Paint()
          ..strokeWidth = major ? 1.4 : 1
          ..strokeCap = StrokeCap.round
          ..color = Color.fromRGBO(255, 255, 255, (major ? 0.3 : 0.14) * ring),
      );
    }

    if (sweep <= 0) return;
    final angle = _span * sweep;
    // The arc rests a little softer once it has swept.
    final alpha = 1 - 0.42 * settle;
    canvas.drawArc(
      rect,
      _start,
      angle,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        // Starts a little before the arc so the round start cap takes the
        // start colour, as on the gauges.
        ..shader = SweepGradient(
          startAngle: _lead,
          endAngle: _lead + math.max(angle, 0.01),
          colors: [
            for (final g in Surfaces.goldSweep) g.withValues(alpha: alpha),
          ],
          stops: const [0, 0.7, 1],
          transform: const GradientRotation(_start - _lead),
        ).createShader(rect),
    );

    // The head glows while it moves and fades as the arc settles.
    final headAlpha = 1 - settle;
    if (headAlpha <= 0) return;
    final head = c + dir(_start + angle) * r;
    const glowR = 14.0;
    canvas.drawCircle(
      head,
      glowR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            BrandColors.yellow.withValues(alpha: 0.55 * headAlpha),
            BrandColors.yellow.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: head, radius: glowR)),
    );
    canvas.drawCircle(
      head,
      2.2,
      Paint()..color = BrandColors.yellowBright.withValues(alpha: headAlpha),
    );
  }

  @override
  bool shouldRepaint(covariant _DialPainter old) =>
      old.ring != ring || old.sweep != sweep || old.settle != settle;
}

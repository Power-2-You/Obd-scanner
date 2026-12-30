import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';

/// The car's OBD2 socket (SAE J1962): a wide-topped shell with two rows of
/// eight pins. It shows people what to look for under the dash, and it is
/// the app's connection indicator – pins turn gold as the scanner connects,
/// and all sixteen are lit once it is ready.
class ObdPort extends StatefulWidget {
  const ObdPort({
    super.key,
    this.width = 200,
    this.lit = 0,
    this.busy = false,
    this.onDark = false,
  });

  final double width;

  /// How much of the connector is lit, 0 to 1.
  final double lit;

  /// Sweeps a light along the pins while searching or connecting. Still
  /// under Reduce Motion.
  final bool busy;

  /// Drawn on the ink scanner panel rather than on a light surface.
  final bool onDark;

  /// Height for each unit of width.
  static const aspect = 0.42;

  @override
  State<ObdPort> createState() => _ObdPortState();
}

class _ObdPortState extends State<ObdPort> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  void _sync() {
    if (widget.busy && !Motion.reduced(context)) {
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
  void didUpdateWidget(covariant ObdPort old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: widget.width,
      height: widget.width * ObdPort.aspect,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.lit.clamp(0, 1)),
        duration: Motion.of(context, Motion.slow),
        curve: Motion.enter,
        builder: (_, lit, _) => AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(
            painter: _PortPainter(
              lit: lit,
              sweep: widget.busy ? _c.value : null,
              onDark: widget.onDark,
            ),
          ),
        ),
      ),
    ),
  );
}

class _PortPainter extends CustomPainter {
  const _PortPainter({
    required this.lit,
    required this.sweep,
    required this.onDark,
  });
  final double lit;
  final double? sweep;
  final bool onDark;

  /// A trapezium with rounded corners: wider at the top, as the socket is.
  Path _shell(Rect r, double slant, double radius) {
    final points = [
      r.topLeft,
      r.topRight,
      Offset(r.right - slant, r.bottom),
      Offset(r.left + slant, r.bottom),
    ];
    final path = Path();
    for (var i = 0; i < 4; i++) {
      final p = points[i];
      final prev = points[(i + 3) % 4];
      final next = points[(i + 1) % 4];
      final a = p + (prev - p) / (prev - p).distance * radius;
      final b = p + (next - p) / (next - p).distance * radius;
      if (i == 0) {
        path.moveTo(a.dx, a.dy);
      } else {
        path.lineTo(a.dx, a.dy);
      }
      path.quadraticBezierTo(p.dx, p.dy, b.dx, b.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final line = w * 0.012;
    final outer = _shell(
      (Offset.zero & size).deflate(line / 2),
      w * 0.075,
      w * 0.05,
    );
    canvas.drawPath(
      outer,
      Paint()
        ..color = onDark ? const Color(0xFF22272C) : const Color(0xFF2B3036),
    );
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = line
        ..color = onDark ? const Color(0xFF4A525B) : AppColors.ink,
    );
    // The recess the plug goes into.
    canvas.drawPath(
      _shell(
        Rect.fromLTRB(w * 0.055, h * 0.13, w * 0.945, h * 0.87),
        w * 0.058,
        w * 0.035,
      ),
      Paint()..color = const Color(0xFF0D0F11),
    );
    // The key between the rows.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w / 2, h * 0.5),
          width: w * 0.56,
          height: h * 0.05,
        ),
        Radius.circular(h * 0.025),
      ),
      Paint()..color = const Color(0xFF2B3036),
    );

    final pin = Size(w * 0.036, h * 0.17);
    for (var row = 0; row < 2; row++) {
      final span = row == 0 ? w * 0.72 : w * 0.64;
      final y = h * (row == 0 ? 0.32 : 0.68);
      for (var i = 0; i < 8; i++) {
        final x = w / 2 - span / 2 + span * i / 7;
        // Fills left to right, both rows together.
        final on = lit * 8 >= i + 0.999 || lit >= 0.999;
        var glow = on ? 1.0 : 0.0;
        if (sweep case final t?) {
          final d = (t * 10 - 1 - i).abs();
          glow = glow > 0 ? glow : (1 - d / 1.8).clamp(0.0, 1.0);
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(x, y),
              width: pin.width,
              height: pin.height,
            ),
            Radius.circular(pin.width * 0.3),
          ),
          Paint()
            ..color = Color.lerp(
              const Color(0xFF565E67),
              AppColors.gold,
              glow,
            )!,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PortPainter old) =>
      old.lit != lit || old.sweep != sweep || old.onDark != onDark;
}

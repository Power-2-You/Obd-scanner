import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';

/// A small status dot. With [pulse] a soft halo breathes around it to say
/// "updating right now"; Reduce Motion holds the halo still. The halo draws
/// outside the dot's box, so it never changes layout.
class LiveDot extends StatefulWidget {
  const LiveDot({
    super.key,
    this.color = BrandColors.yellow,
    this.size = 7,
    this.pulse = true,
    this.semanticLabel,
  });

  final Color color;
  final double size;
  final bool pulse;

  /// Read by VoiceOver, e.g. "Live". Decorative (silent) when null.
  final String? semanticLabel;

  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
    value: 0.5,
  );
  late final CurvedAnimation _breath = CurvedAnimation(
    parent: _c,
    curve: Motion.loop,
  );

  void _sync() {
    final run = widget.pulse && !Motion.reduced(context);
    if (run && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!run && _c.isAnimating) {
      _c
        ..stop()
        ..value = 0.5;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant LiveDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _breath.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dot = RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          painter: _DotPainter(
            animation: _breath,
            color: widget.color,
            halo: widget.pulse,
          ),
        ),
      ),
    );
    final label = widget.semanticLabel;
    return label == null
        ? ExcludeSemantics(child: dot)
        : Semantics(label: label, child: dot);
  }
}

class _DotPainter extends CustomPainter {
  _DotPainter({
    required this.animation,
    required this.color,
    required this.halo,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;
  final bool halo;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    if (halo) {
      final t = animation.value;
      final hr = r * (2.0 + 0.9 * t);
      canvas.drawCircle(
        c,
        hr,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: 0.42 * (1 - 0.6 * t)),
              color.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: hr)),
      );
    }
    canvas.drawCircle(c, r, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _DotPainter old) =>
      old.color != color || old.halo != halo || old.animation != animation;
}

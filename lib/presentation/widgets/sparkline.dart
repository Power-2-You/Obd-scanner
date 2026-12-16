import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// A tiny trend line under a reading: gold at low alpha, a faint fill
/// beneath and a dot on the latest sample. Points are joined with straight
/// lines (no curve fitting), so it never suggests a value that was not read.
/// Draws nothing for fewer than two points. Decorative: the tile that holds
/// it speaks the value.
class Sparkline extends StatelessWidget {
  const Sparkline({
    super.key,
    required this.values,
    this.height = 18,
    this.color = BrandColors.yellow,
    this.showLatest = true,
  });

  /// Oldest first.
  final List<double> values;
  final double height;
  final Color color;

  /// Mark the newest sample with a dot.
  final bool showLatest;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: SparklinePainter(
            values: values,
            color: color,
            showLatest: showLatest,
          ),
        ),
      ),
    );
  }
}

/// Paints a [Sparkline]; usable directly inside other painters' layouts.
class SparklinePainter extends CustomPainter {
  const SparklinePainter({
    required this.values,
    this.color = BrandColors.yellow,
    this.showLatest = true,
  });

  final List<double> values;
  final Color color;
  final bool showLatest;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || size.isEmpty) return;
    var lo = values.reduce(math.min);
    var hi = values.reduce(math.max);
    if ((hi - lo).abs() < 1e-6) {
      lo -= 1;
      hi += 1;
    }
    // Room for the stroke and the end dot.
    const inset = 2.5;
    final w = size.width - inset;
    final h = size.height - inset * 2;
    Offset at(int i) => Offset(
      w * i / (values.length - 1),
      inset + h - (values[i] - lo) / (hi - lo) * h,
    );

    final line = Path();
    for (var i = 0; i < values.length; i++) {
      final p = at(i);
      i == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
    }
    final last = at(values.length - 1);
    final fill = Path.from(line)
      ..lineTo(last.dx, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.16), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.6),
    );
    if (showLatest) {
      canvas.drawCircle(last, 2.2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant SparklinePainter old) =>
      old.color != color ||
      old.showLatest != showLatest ||
      !listEquals(old.values, values);
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';
import 'reading_scale.dart';

/// A circular score: the vehicle-health score out of 100, or readiness
/// monitors complete (5 of 6) as separate [segments]. The fill sweeps in
/// from the top; the number sits in the middle.
///
/// Null [value] means "no score yet": an empty track and a dash – never a
/// zero, which would read as a result.
class ScoreRing extends StatelessWidget {
  const ScoreRing({
    super.key,
    required this.value,
    this.max = 100,
    this.size = 64,
    this.strokeWidth,
    this.color = AppColors.accent,
    this.segments,
    this.center,
    this.caption,
    this.semanticLabel,
  });

  final double? value;
  final double max;
  final double size;

  /// Defaults to 9 % of [size].
  final double? strokeWidth;

  /// A status colour when the ring means status (health); ink when it is
  /// simply progress.
  final Color color;

  /// Draw the ring as this many separate segments, one per item (e.g. 6
  /// readiness monitors). [value] is then the number complete.
  final int? segments;

  /// Replaces the number in the middle.
  final Widget? center;

  /// Small text under the number, e.g. "ready".
  final String? caption;

  /// What VoiceOver reads. Defaults to "92 out of 100" / "5 of 6".
  final String? semanticLabel;

  String get _number {
    final v = value;
    if (v == null) return '–';
    return segments != null ? '${v.round()}/${segments!}' : formatReading(v, 0);
  }

  String get _spoken {
    final v = value;
    if (v == null) return 'No score yet';
    return segments != null
        ? '${v.round()} of ${segments!}'
        : '${formatReading(v, 0)} out of ${formatReading(max, 0)}';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final stroke = strokeWidth ?? size * 0.09;
    final target = value == null ? 0.0 : (value! / max).clamp(0.0, 1.0);
    final hasValue = value != null;
    final label =
        center ??
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _number,
                style: text.numeral(
                  size * (segments != null ? 0.26 : 0.32),
                  color: hasValue ? AppColors.ink : AppColors.muted,
                ),
              ),
              if (caption != null)
                Text(caption!, style: text.labelSmall?.copyWith(height: 1.1)),
            ],
          ),
        );

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: semanticLabel ?? _spoken,
      child: SizedBox.square(
        dimension: size,
        child: RepaintBoundary(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: target),
            duration: Motion.of(context, Motion.slow),
            curve: Motion.enter,
            builder: (_, f, child) => CustomPaint(
              painter: _RingPainter(
                fraction: f,
                color: color,
                stroke: stroke,
                segments: segments,
              ),
              child: child,
            ),
            child: Padding(
              // Keeps the number inside the ring at any text size.
              padding: EdgeInsets.all(stroke * 1.9),
              child: Center(child: label),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.fraction,
    required this.color,
    required this.stroke,
    required this.segments,
  });

  final double fraction;
  final Color color;
  final double stroke;
  final int? segments;

  static const _top = -math.pi / 2;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - stroke / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    Paint ring(Color color, {StrokeCap cap = StrokeCap.round}) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = cap
      ..color = color;

    final n = segments;
    if (n != null && n > 0) {
      // Round caps reach into the gap, so the gap allows for them.
      final gap = (stroke + math.max(3.0, stroke * 0.5)) / r;
      final each = math.pi * 2 / n;
      final filled = fraction * n;
      for (var i = 0; i < n; i++) {
        final start = _top + each * i + gap / 2;
        final sweep = each - gap;
        canvas.drawArc(rect, start, sweep, false, ring(AppColors.track));
        final amount = (filled - i).clamp(0.0, 1.0);
        if (amount > 0) {
          canvas.drawArc(rect, start, sweep * amount, false, ring(color));
        }
      }
      return;
    }

    canvas.drawCircle(c, r, ring(AppColors.track));
    if (fraction <= 0) return;
    final sweep = math.pi * 2 * fraction;
    canvas.drawArc(
      rect,
      _top,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.stroke != stroke ||
      old.segments != segments;
}

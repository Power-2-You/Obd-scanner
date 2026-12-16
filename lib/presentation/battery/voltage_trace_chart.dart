import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../vehicle/battery/battery_test_result.dart';
import '../widgets/design_system.dart';

/// Voltage through one step of the battery test, on a fixed time axis that
/// starts when the step did ("0 s" … "15 s"). The line grows left to right
/// while measuring, so a 15-second window reads like a stopwatch – unlike
/// [LiveLineChart], whose right edge is always "now".
///
/// Same visual language as [LiveLineChart]: straight segments between real
/// readings (nothing smoothed or filled in), the typical band shaded and
/// labelled, the lowest reading marked, the latest one lit while live.
class VoltageTraceChart extends StatelessWidget {
  const VoltageTraceChart({
    super.key,
    required this.samples,
    required this.span,
    required this.semanticLabel,
    this.minY = 8,
    this.maxY = 16,
    this.typical,
    this.reference,
    this.markLowest = false,
    this.live = false,
    this.height = 132,
  });

  /// Readings timed from the start of the step.
  final List<VoltageSample> samples;

  /// Length of the time axis.
  final Duration span;

  /// One sentence for VoiceOver; the chart itself is drawn.
  final String semanticLabel;
  final double minY;
  final double maxY;

  /// Shaded and labelled "Typical".
  final TypicalBand? typical;

  /// A dashed line with its value, e.g. 10 V for a strong start.
  final double? reference;
  final bool markLowest;

  /// Light the latest reading (it is still coming in).
  final bool live;
  final double height;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final axis = text.labelSmall ?? const TextStyle(fontSize: 11.5);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: semanticLabel,
      child: RepaintBoundary(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _TracePainter(
              samples: List.of(samples),
              span: span,
              minY: minY,
              maxY: maxY,
              typical: typical,
              reference: reference,
              markLowest: markLowest,
              live: live,
              axisStyle: axis,
              markerStyle: axis.copyWith(color: BrandColors.lightGrey),
              scaler: MediaQuery.textScalerOf(context)
                  .clamp(maxScaleFactor: 1.4),
            ),
          ),
        ),
      ),
    );
  }
}

class _TracePainter extends CustomPainter {
  const _TracePainter({
    required this.samples,
    required this.span,
    required this.minY,
    required this.maxY,
    required this.typical,
    required this.reference,
    required this.markLowest,
    required this.live,
    required this.axisStyle,
    required this.markerStyle,
    required this.scaler,
  });

  final List<VoltageSample> samples;
  final Duration span;
  final double minY;
  final double maxY;
  final TypicalBand? typical;
  final double? reference;
  final bool markLowest;
  final bool live;
  final TextStyle axisStyle;
  final TextStyle markerStyle;
  final TextScaler scaler;

  TextPainter _text(String s, TextStyle style) => TextPainter(
    text: TextSpan(text: s, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();

  static String _num(double v) =>
      v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

  @override
  void paint(Canvas canvas, Size size) {
    final mid = (minY + maxY) / 2;
    final yLabels = [
      for (final v in [minY, mid, maxY]) _text(_num(v), axisStyle),
    ];
    final yw = yLabels.map((t) => t.width).reduce(math.max);
    final seconds = span.inMilliseconds / 1000;
    final xEnd = _text('${_num(seconds)} s', axisStyle);
    final plot = Rect.fromLTRB(
      yw + 10,
      8,
      size.width - 6,
      size.height - xEnd.height - 10,
    );
    if (plot.width <= 0 || plot.height <= 0) return;

    double y(double v) =>
        plot.bottom -
        (v.clamp(minY, maxY) - minY) / (maxY - minY) * plot.height;
    final total = math.max(1, span.inMicroseconds);
    double x(Duration t) =>
        plot.left + t.inMicroseconds.clamp(0, total) / total * plot.width;

    // Grid with its values.
    final grid = Paint()
      ..color = BrandColors.grid
      ..strokeWidth = 1;
    for (var i = 0; i < 3; i++) {
      final gy = plot.bottom - plot.height * i / 2;
      canvas.drawLine(Offset(plot.left, gy), Offset(plot.right, gy), grid);
      final t = yLabels[i];
      t.paint(canvas, Offset(yw - t.width, gy - t.height / 2));
    }

    // Typical band.
    final band = typical;
    if (band != null) {
      final top = y(band.high);
      final bottom = y(band.low);
      if (bottom > top) {
        canvas.drawRect(
          Rect.fromLTRB(plot.left, top, plot.right, bottom),
          Paint()..color = const Color(0x0DFFFFFF),
        );
        final t = _text('Typical', axisStyle);
        if (bottom - top >= t.height + 4) {
          t.paint(canvas, Offset(plot.left + 6, top + 2));
        }
      }
    }

    // Reference line, dashed, with its value at the right.
    final ref = reference;
    if (ref != null && ref > minY && ref < maxY) {
      final ry = y(ref);
      final dash = Paint()
        ..color = BrandColors.faint
        ..strokeWidth = 1;
      for (var dx = plot.left; dx < plot.right; dx += 7) {
        canvas.drawLine(
          Offset(dx, ry),
          Offset(math.min(dx + 3.5, plot.right), ry),
          dash,
        );
      }
      final t = _text('${_num(ref)} V', axisStyle);
      t.paint(canvas, Offset(plot.right - t.width, ry + 2));
    }

    // Time axis: the start of the step, halfway, the end of the window.
    final first = _text('0 s', axisStyle);
    final half = _text('${_num(seconds / 2)} s', axisStyle);
    final ly = plot.bottom + 8;
    first.paint(canvas, Offset(plot.left, ly));
    xEnd.paint(canvas, Offset(plot.right - xEnd.width, ly));
    final mx = plot.center.dx - half.width / 2;
    if (mx > plot.left + first.width + 12 &&
        mx + half.width < plot.right - xEnd.width - 12) {
      half.paint(canvas, Offset(mx, ly));
    }

    if (samples.isEmpty) return;

    // The readings, joined by straight lines.
    final pts = [for (final s in samples) Offset(x(s.at), y(s.volts))];
    canvas.save();
    canvas.clipRect(plot.inflate(4));
    const color = BrandColors.yellow;
    if (pts.length == 1) {
      canvas.drawCircle(pts.first, 2.5, Paint()..color = color);
    } else {
      final line = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        line.lineTo(p.dx, p.dy);
      }
      final area = Path.from(line)
        ..lineTo(pts.last.dx, plot.bottom)
        ..lineTo(pts.first.dx, plot.bottom)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: 0.2), color.withValues(alpha: 0)],
          ).createShader(plot),
      );
      canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }
    canvas.restore();

    if (markLowest && samples.length > 1) {
      var low = samples.first;
      for (final s in samples) {
        if (s.volts < low.volts) low = s;
      }
      _marker(canvas, plot, Offset(x(low.at), y(low.volts)), low.volts);
    }

    if (live) {
      final lp = pts.last;
      canvas.drawCircle(
        lp,
        10,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: 0.4), color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: lp, radius: 10)),
      );
      canvas.drawCircle(lp, 3.6, Paint()..color = BrandColors.yellowBright);
    }
  }

  void _marker(Canvas canvas, Rect plot, Offset at, double volts) {
    canvas.drawCircle(at, 3.6, Paint()..color = BrandColors.cardBottom);
    canvas.drawCircle(
      at,
      3.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = BrandColors.lightGrey.withValues(alpha: 0.85),
    );
    final t = _text('low ${volts.toStringAsFixed(1)}', markerStyle);
    const pad = EdgeInsets.symmetric(horizontal: 5, vertical: 1.5);
    final w = t.width + pad.horizontal;
    final h = t.height + pad.vertical;
    // Beside the point, flipped to stay inside the plot.
    var left = at.dx + 8;
    if (left + w > plot.right) left = at.dx - 8 - w;
    left = left.clamp(plot.left, math.max(plot.left, plot.right - w));
    final double top = (at.dy - h / 2).clamp(
      plot.top,
      math.max(plot.top, plot.bottom - h),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, w, h),
        const Radius.circular(6),
      ),
      Paint()..color = BrandColors.cardBottom.withValues(alpha: 0.9),
    );
    t.paint(canvas, Offset(left + pad.left, top + pad.top));
  }

  @override
  bool shouldRepaint(covariant _TracePainter old) =>
      !listEquals(old.samples, samples) ||
      old.span != span ||
      old.minY != minY ||
      old.maxY != maxY ||
      old.typical != typical ||
      old.reference != reference ||
      old.markLowest != markLowest ||
      old.live != live ||
      old.axisStyle != axisStyle ||
      old.markerStyle != markerStyle ||
      old.scaler != scaler;
}

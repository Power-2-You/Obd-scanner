import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'reading_scale.dart';

/// One sample on a [LiveLineChart]. A null [value] marks a gap – the reading
/// stopped, went stale or was not supported – and breaks the line there.
@immutable
class ChartPoint {
  const ChartPoint(this.time, this.value);
  const ChartPoint.gap(this.time) : value = null;

  final DateTime time;
  final double? value;

  bool get isGap => value == null;

  @override
  bool operator ==(Object other) =>
      other is ChartPoint && other.time == time && other.value == value;

  @override
  int get hashCode => Object.hash(time, value);

  @override
  String toString() => 'ChartPoint($time, $value)';
}

/// A reading over time, for a metric's detail page: a gold line with a soft
/// fill, a faint grid with three values, the typical band shaded, the lowest
/// and highest readings marked, and the latest reading lit.
///
/// Honest by construction: samples are joined with straight lines (nothing is
/// smoothed or filled in), gaps stay gaps, and the right edge is always
/// "now" – so a reading that stopped updating visibly stops short of it.
///
/// Pure `CustomPainter`; repaints only when its inputs change. VoiceOver
/// hears a one-sentence summary (latest, lowest, highest, typical, gaps).
class LiveLineChart extends StatelessWidget {
  const LiveLineChart({
    super.key,
    required this.points,
    required this.label,
    this.unit = '',
    this.decimals = 0,
    this.now,
    this.window,
    this.typical,
    this.minY,
    this.maxY,
    this.gapAfter,
    this.height = 200,
    this.color = BrandColors.yellow,
    this.showMinMax = true,
    this.emptyText = 'No readings yet',
  });

  /// Samples, oldest first (sorted here if not).
  final List<ChartPoint> points;

  /// What is plotted, for VoiceOver ("Coolant temperature").
  final String label;
  final String unit;

  /// Decimal places for marker values and the summary.
  final int decimals;

  /// The right edge. Defaults to the current time; pass it from the same
  /// clock as the samples (and in tests).
  final DateTime? now;

  /// How much history to show, ending at [now]. Defaults to everything
  /// since the first sample.
  final Duration? window;

  /// Shaded behind the line and labelled "Typical".
  final TypicalBand? typical;

  /// Fixed vertical range. Fitted to the data (and band) when null.
  final double? minY;
  final double? maxY;

  /// Break the line when two samples are further apart than this.
  final Duration? gapAfter;
  final double height;
  final Color color;

  /// Mark the lowest and highest samples in view.
  final bool showMinMax;

  /// Shown (and spoken) when there is nothing to plot.
  final String emptyText;

  /// "now", "45 s ago", "5 min ago", "2.5 min ago", "1 h ago".
  static String relativeLabel(Duration d) {
    final s = d.inSeconds;
    if (s < 1) return 'now';
    if (s < 60) return '$s s ago';
    String n(double v) =>
        v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
    if (s < 3600) return '${n(s / 60)} min ago';
    return '${n(s / 3600)} h ago';
  }

  static String _spokenSpan(Duration d) {
    final s = d.inSeconds;
    String unit(num v, String one) => '$v $one${v == 1 ? '' : 's'}';
    String n(double v) =>
        v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
    if (s < 60) return unit(s, 'second');
    if (s < 3600) {
      final m = n(s / 60);
      return '$m minute${m == '1' ? '' : 's'}';
    }
    final h = n(s / 3600);
    return '$h hour${h == '1' ? '' : 's'}';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final data = _ChartData.from(
      points: points,
      end: now ?? DateTime.now(),
      window: window,
      gapAfter: gapAfter,
      typical: typical,
      minY: minY,
      maxY: maxY,
      decimals: decimals,
    );
    final axis = text.labelSmall ?? const TextStyle(fontSize: 11.5);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: _summary(data),
      child: RepaintBoundary(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _ChartPainter(
              data: data,
              color: color,
              showMinMax: showMinMax,
              emptyText: emptyText,
              axisStyle: axis,
              markerStyle: axis.copyWith(color: BrandColors.lightGrey),
              emptyStyle: (text.labelMedium ?? axis).copyWith(
                color: BrandColors.muted,
              ),
              // Axis labels follow the text size, within reason, so they
              // never crowd the plot.
              scaler: MediaQuery.textScalerOf(context)
                  .clamp(maxScaleFactor: 1.4),
            ),
          ),
        ),
      ),
    );
  }

  String _summary(_ChartData d) {
    final u = unit.isEmpty ? '' : ' $unit';
    String f(double v) => formatReading(v, decimals);
    final span = _spokenSpan(d.end.difference(d.start));
    if (d.latest == null) return '$label chart, last $span. $emptyText.';
    final parts = <String>[
      '$label chart, last $span.',
      'Latest ${f(d.latest!.value!)}$u'
          '${d.endsInGap ? ', ${relativeLabel(d.end.difference(d.latest!.time))}' : ''}.',
      if (d.low != null && d.high != null && d.low!.value != d.high!.value)
        'Lowest ${f(d.low!.value!)}, highest ${f(d.high!.value!)}.',
      if (typical != null)
        'Typical ${f(typical!.low)} to ${f(typical!.high)}$u.',
      if (d.endsInGap) 'No current reading.',
      if (d.hasGaps && !d.endsInGap) 'Some readings are missing.',
    ];
    return parts.join(' ');
  }
}

/// Everything the painter needs, worked out once per build.
@immutable
class _ChartData {
  const _ChartData({
    required this.points,
    required this.start,
    required this.end,
    required this.segments,
    required this.lo,
    required this.step,
    required this.axisDecimals,
    required this.typical,
    required this.low,
    required this.high,
    required this.latest,
    required this.hasGaps,
    required this.endsInGap,
    required this.decimals,
    required this.gapAfter,
  });

  factory _ChartData.from({
    required List<ChartPoint> points,
    required DateTime end,
    required Duration? window,
    required Duration? gapAfter,
    required TypicalBand? typical,
    required double? minY,
    required double? maxY,
    required int decimals,
  }) {
    final sorted = [...points]..sort((a, b) => a.time.compareTo(b.time));
    var start = window != null
        ? end.subtract(window)
        : (sorted.isEmpty ? end : sorted.first.time);
    if (end.difference(start) < const Duration(seconds: 1)) {
      start = end.subtract(const Duration(minutes: 1));
    }

    // In view, plus the sample just before the left edge so the line
    // enters from the edge instead of starting mid-air.
    final inView = <ChartPoint>[];
    ChartPoint? before;
    for (final p in sorted) {
      if (p.time.isAfter(end)) break;
      if (p.time.isBefore(start)) {
        before = p;
      } else {
        inView.add(p);
      }
    }
    final drawn = [?before, ...inView];

    var hasGaps = false;
    final segments = <List<ChartPoint>>[];
    var current = <ChartPoint>[];
    for (final p in drawn) {
      if (p.isGap) {
        if (current.isNotEmpty) segments.add(current);
        current = [];
        hasGaps = true;
        continue;
      }
      if (current.isNotEmpty &&
          gapAfter != null &&
          p.time.difference(current.last.time) > gapAfter) {
        segments.add(current);
        current = [];
        hasGaps = true;
      }
      current.add(p);
    }
    if (current.isNotEmpty) segments.add(current);

    final real = inView.where((p) => !p.isGap).toList();
    ChartPoint? low, high;
    for (final p in real) {
      if (low == null || p.value! < low.value!) low = p;
      if (high == null || p.value! > high.value!) high = p;
    }
    final latest = real.isEmpty ? null : real.last;
    final endsInGap =
        latest != null &&
        (inView.last.isGap ||
            (gapAfter != null && end.difference(latest.time) > gapAfter));

    // Vertical range: fixed, or fitted to the readings and the band.
    double lo, step;
    var axisDecimals = decimals;
    if (minY != null && maxY != null && maxY > minY) {
      lo = minY;
      step = (maxY - minY) / 2;
    } else {
      var a = low?.value ?? typical?.low ?? 0;
      var b = high?.value ?? typical?.high ?? 1;
      if (typical != null) {
        a = math.min(a, typical.low);
        b = math.max(b, typical.high);
      }
      if ((b - a).abs() < 1e-9) {
        final pad = math.max(a.abs() * 0.05, 1.0);
        a -= pad;
        b += pad;
      }
      (lo, step) = _niceAxis(a, b);
      axisDecimals = 0;
      while (axisDecimals < 3 &&
          ((step * math.pow(10, axisDecimals)) -
                      (step * math.pow(10, axisDecimals)).roundToDouble())
                  .abs() >
              1e-6) {
        axisDecimals++;
      }
    }

    return _ChartData(
      points: sorted,
      start: start,
      end: end,
      segments: segments,
      lo: lo,
      step: step,
      axisDecimals: axisDecimals,
      typical: typical,
      low: low,
      high: high,
      latest: latest,
      hasGaps: hasGaps,
      endsInGap: endsInGap,
      decimals: decimals,
      gapAfter: gapAfter,
    );
  }

  /// The smallest "nice" step (1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8 × 10ⁿ)
  /// whose three gridlines cover [a]..[b].
  static (double, double) _niceAxis(double a, double b) {
    final span = b - a;
    final first = (math.log(span / 2) / math.ln10).floor() - 1;
    const mult = [1.0, 1.2, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0];
    for (var e = first; e < first + 4; e++) {
      final p = math.pow(10, e).toDouble();
      for (final m in mult) {
        final step = m * p;
        final lo = (a / step).floor() * step;
        if (lo + 2 * step >= b - 1e-9) return (lo, step);
      }
    }
    return (a, span / 2);
  }

  final List<ChartPoint> points;
  final DateTime start;
  final DateTime end;
  final List<List<ChartPoint>> segments;
  final double lo;
  final double step;
  final int axisDecimals;
  final TypicalBand? typical;
  final ChartPoint? low;
  final ChartPoint? high;
  final ChartPoint? latest;
  final bool hasGaps;
  final bool endsInGap;
  final int decimals;
  final Duration? gapAfter;

  double get hi => lo + 2 * step;
  bool get isEmpty => latest == null;

  @override
  bool operator ==(Object other) =>
      other is _ChartData &&
      other.start == start &&
      other.end == end &&
      other.lo == lo &&
      other.step == step &&
      other.typical == typical &&
      other.decimals == decimals &&
      other.gapAfter == gapAfter &&
      listEquals(other.points, points);

  @override
  int get hashCode =>
      Object.hash(start, end, lo, step, typical, decimals, gapAfter);
}

class _ChartPainter extends CustomPainter {
  const _ChartPainter({
    required this.data,
    required this.color,
    required this.showMinMax,
    required this.emptyText,
    required this.axisStyle,
    required this.markerStyle,
    required this.emptyStyle,
    required this.scaler,
  });

  final _ChartData data;
  final Color color;
  final bool showMinMax;
  final String emptyText;
  final TextStyle axisStyle;
  final TextStyle markerStyle;
  final TextStyle emptyStyle;
  final TextScaler scaler;

  TextPainter _text(String s, TextStyle style) => TextPainter(
    text: TextSpan(text: s, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final d = data;
    final grid = Paint()
      ..color = BrandColors.grid
      ..strokeWidth = 1;

    // Axis labels decide the plot's insets.
    final yLabels = [
      for (var i = 0; i < 3; i++)
        _text(formatReading(d.lo + d.step * i, d.axisDecimals), axisStyle),
    ];
    final now = _text('now', axisStyle);
    final yw = d.isEmpty ? 0.0 : yLabels.map((t) => t.width).reduce(math.max);
    final plot = Rect.fromLTRB(
      d.isEmpty ? 0 : yw + 10,
      8,
      size.width - 6,
      size.height - now.height - 10,
    );
    if (plot.width <= 0 || plot.height <= 0) return;

    double y(double v) =>
        plot.bottom - (v - d.lo) / (d.hi - d.lo) * plot.height;
    final span = d.end.difference(d.start).inMicroseconds.toDouble();
    double x(DateTime t) =>
        plot.left + t.difference(d.start).inMicroseconds / span * plot.width;

    // Grid and its values.
    for (var i = 0; i < 3; i++) {
      final gy = plot.bottom - plot.height * i / 2;
      canvas.drawLine(Offset(plot.left, gy), Offset(plot.right, gy), grid);
      if (!d.isEmpty) {
        final t = yLabels[i];
        t.paint(canvas, Offset(yw - t.width, gy - t.height / 2));
      }
    }

    if (d.isEmpty) {
      final t = TextPainter(
        text: TextSpan(text: emptyText, style: emptyStyle),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        textScaler: scaler,
      )..layout(maxWidth: size.width);
      t.paint(
        canvas,
        Offset((size.width - t.width) / 2, plot.center.dy - t.height / 2),
      );
      return;
    }

    // Typical band.
    final band = d.typical;
    if (band != null) {
      final top = y(band.high).clamp(plot.top, plot.bottom);
      final bottom = y(band.low).clamp(plot.top, plot.bottom);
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

    // X axis: where the window starts, halfway, now.
    final first = _text(
      LiveLineChart.relativeLabel(d.end.difference(d.start)),
      axisStyle,
    );
    final mid = _text(
      LiveLineChart.relativeLabel(d.end.difference(d.start) ~/ 2),
      axisStyle,
    );
    final ly = plot.bottom + 8;
    first.paint(canvas, Offset(plot.left, ly));
    now.paint(canvas, Offset(plot.right - now.width, ly));
    final mx = plot.center.dx - mid.width / 2;
    if (mx > plot.left + first.width + 12 &&
        mx + mid.width < plot.right - now.width - 12) {
      mid.paint(canvas, Offset(mx, ly));
    }

    // The line, one segment at a time; gaps stay gaps.
    canvas.save();
    canvas.clipRect(plot.inflate(4));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = color;
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
      ).createShader(plot);
    for (final seg in d.segments) {
      final pts = [for (final p in seg) Offset(x(p.time), y(p.value!))];
      if (pts.length == 1) {
        canvas.drawCircle(pts.first, 2.5, Paint()..color = color);
        continue;
      }
      final line = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        line.lineTo(p.dx, p.dy);
      }
      final area = Path.from(line)
        ..lineTo(pts.last.dx, plot.bottom)
        ..lineTo(pts.first.dx, plot.bottom)
        ..close();
      canvas.drawPath(area, fill);
      canvas.drawPath(line, stroke);
    }
    canvas.restore();

    // Lowest and highest in view.
    final low = d.low;
    final high = d.high;
    if (showMinMax && low != null && high != null && low.value != high.value) {
      _marker(canvas, plot, Offset(x(high.time), y(high.value!)), 'high', high);
      _marker(canvas, plot, Offset(x(low.time), y(low.value!)), 'low', low);
    }

    // The latest reading, lit.
    final latest = d.latest!;
    final lp = Offset(x(latest.time), y(latest.value!));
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

  void _marker(Canvas canvas, Rect plot, Offset at, String name, ChartPoint p) {
    canvas.drawCircle(at, 3.6, Paint()..color = BrandColors.cardBottom);
    canvas.drawCircle(
      at,
      3.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = BrandColors.lightGrey.withValues(alpha: 0.85),
    );
    final t = _text(
      '$name ${formatReading(p.value!, data.decimals)}',
      markerStyle,
    );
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
    final box = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, w, h),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      box,
      Paint()..color = BrandColors.cardBottom.withValues(alpha: 0.9),
    );
    t.paint(canvas, Offset(left + pad.left, top + pad.top));
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) =>
      old.data != data ||
      old.color != color ||
      old.showMinMax != showMinMax ||
      old.emptyText != emptyText ||
      old.axisStyle != axisStyle ||
      old.markerStyle != markerStyle ||
      old.emptyStyle != emptyStyle ||
      old.scaler != scaler;
}

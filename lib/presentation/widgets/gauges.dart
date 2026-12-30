import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';
import 'haptics.dart';
import 'live_dot.dart';
import 'range_bar.dart';
import 'sparkline.dart';

export 'reading_scale.dart';

/// An instrument-cluster dial: a 270° track with minor and major ticks
/// (optionally numbered), a caution zone (the end of the track tinted
/// orange, with orange ticks), and the value as a solid arc. Label above, big
/// tabular number, unit below; on a numbered dial the label sits in the
/// open foot of the dial instead.
///
/// With no value it shows the reason ([unavailableText]) and an empty track –
/// never a zero. The arc eases between readings; the number is always the
/// reading itself. Text scales down inside the dial rather than overflow.
class ArcGauge extends StatelessWidget {
  const ArcGauge({
    super.key,
    required this.label,
    required this.unit,
    required this.min,
    required this.max,
    this.value,
    this.decimals = 0,
    this.size = 180,
    this.unavailableText = 'Unavailable',
    this.warnAbove,
    this.majorTicks = 8,
    this.minorTicks = 1,
    this.tickLabel,
    this.live = false,
  });

  final String label;
  final String unit;
  final double min;
  final double max;
  final double? value;
  final int decimals;

  /// Width of the dial; its height is 86 % of this.
  final double size;
  final String unavailableText;

  /// Marks the scale from here to [max] as a caution zone; a value inside it
  /// turns the arc and number caution-orange.
  final double? warnAbove;

  /// Divisions between numbered (major) ticks: 8 gives 9 ticks.
  final int majorTicks;

  /// Unnumbered ticks between each pair of major ticks.
  final int minorTicks;

  /// Text for the major tick at [value], or null to leave it unnumbered.
  /// E.g. rpm in thousands: `(v) => '${(v / 1000).round()}'`. When set, the
  /// [label] moves from above the number to the dial's open foot.
  final String? Function(double value)? tickLabel;

  /// Show a softly pulsing dot in the dial's foot while readings stream in
  /// (held still under Reduce Motion). Only shown with a value.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final available = value != null;
    final span = max - min;
    final fraction = available && span > 0
        ? ((value! - min) / span).clamp(0.0, 1.0)
        : 0.0;
    final warn = available && warnAbove != null && value! >= warnAbove!;
    final warnFraction = warnAbove == null || span <= 0
        ? null
        : ((warnAbove! - min) / span).clamp(0.0, 1.0);
    final small = math.max(12.0, size * 0.075);
    final labels = tickLabel == null
        ? null
        : [
            for (var i = 0; i <= majorTicks; i++)
              tickLabel!(min + span * i / majorTicks),
          ];
    // With numbered ticks the label moves to the dial's open foot and the
    // number shrinks a touch, so nothing ever meets the numbers on the dial.
    final numbered = labels != null;
    final accent = warn ? AppColors.caution : AppColors.accent;

    final readout = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!numbered) ...[
          Text(label, style: text.labelMedium?.copyWith(fontSize: small)),
          SizedBox(height: size * 0.015),
        ],
        if (available) ...[
          Text(
            formatReading(value!, decimals),
            style: text.numeral(
              size * (numbered ? 0.18 : 0.22),
              color: warn ? AppColors.caution : AppColors.ink,
            ),
          ),
          // Long units ("L/100 km") shrink rather than reach the scale.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: size * 0.18),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(unit, style: text.unit(small)),
            ),
          ),
        ] else
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: size * 0.5),
            child: Text(
              unavailableText,
              textAlign: TextAlign.center,
              maxLines: 3,
              style: text.labelMedium?.copyWith(
                fontSize: small,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );

    final foot = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (live && available)
          LiveDot(size: math.max(5.0, size * 0.032), color: accent),
        if (live && available && numbered) SizedBox(width: size * 0.035),
        if (numbered)
          Text(label, style: text.labelMedium?.copyWith(fontSize: small)),
      ],
    );

    // The readout is centred on the dial (not on the shorter box) and
    // fitted inside the ring, so large text scales down instead of
    // spilling over the scale.
    final readoutBox = Rect.fromCenter(
      center: Offset(size / 2, size * (numbered ? 0.565 : 0.5)),
      width: size * (numbered ? 0.46 : 0.56),
      height: size * (numbered ? 0.33 : 0.46),
    );
    final footBox = Rect.fromCenter(
      center: Offset(size / 2, size * 0.8),
      width: size * 0.52,
      height: size * 0.11,
    );

    // Its own node, so the reading is never merged into a parent's label.
    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          '$label ${available ? '${formatReading(value!, decimals)} $unit' : unavailableText}'
          '${warn ? ', caution' : ''}',
      child: SizedBox(
        width: size,
        height: size * 0.86,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // The dial never changes with the value, so it is cached apart
            // from the arc that animates over it.
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _DialPainter(
                    majorTicks: math.max(1, majorTicks),
                    minorTicks: math.max(0, minorTicks),
                    warnFraction: warnFraction,
                    labels: labels,
                    labelStyle: (text.labelSmall ?? const TextStyle()).copyWith(
                      fontSize: math.max(9.0, size * 0.058),
                      fontFeatures: AppTheme.tabular,
                      letterSpacing: 0,
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: RepaintBoundary(
                child: TweenAnimationBuilder<double>(
                  // begin: 0 sweeps the arc up from zero the first time.
                  tween: Tween(begin: 0, end: fraction),
                  duration: Motion.of(context, Motion.hero),
                  curve: Motion.enter,
                  builder: (_, f, _) => CustomPaint(
                    painter: _ValuePainter(
                      fraction: f,
                      available: available,
                      warn: warn,
                    ),
                  ),
                ),
              ),
            ),
            // The dial is an instrument graphic: its text keeps the dial's
            // proportions (numbered dials) or grows only a little, and then
            // fits the ring. VoiceOver reads the whole reading regardless.
            Positioned.fromRect(
              rect: readoutBox,
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: numbered ? 1 : 1.35,
                child: FittedBox(fit: BoxFit.scaleDown, child: readout),
              ),
            ),
            if (numbered || (live && available))
              Positioned.fromRect(
                rect: footBox,
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: numbered ? 1 : 1.35,
                  child: FittedBox(fit: BoxFit.scaleDown, child: foot),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Geometry shared by the dial and the value arc.
abstract final class _Arc {
  static const start = math.pi * 0.75;
  static const sweep = math.pi * 1.5;
  static double stroke(Size s) => s.width * 0.058;
  static Offset center(Size s) => Offset(s.width / 2, s.width / 2);

  /// Leaves room outside the track for the head's glow.
  static double radius(Size s) => s.width / 2 - stroke(s) * 1.25;
  static Offset dir(double a) => Offset(math.cos(a), math.sin(a));
}

class _DialPainter extends CustomPainter {
  const _DialPainter({
    required this.majorTicks,
    required this.minorTicks,
    required this.warnFraction,
    required this.labels,
    required this.labelStyle,
  });

  final int majorTicks;
  final int minorTicks;
  final double? warnFraction;
  final List<String?>? labels;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = _Arc.stroke(size);
    final c = _Arc.center(size);
    final r = _Arc.radius(size);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      _Arc.start,
      _Arc.sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = AppColors.track,
    );

    final warn = warnFraction;
    final tickOuter = r - stroke * 0.8;
    final majorLen = stroke * 0.85;
    final minorLen = stroke * 0.45;

    // The caution zone: the end of the track itself, tinted. Its start cap
    // begins exactly at [warn]; its end cap lies over the track's own.
    if (warn != null && warn < 1) {
      final cap = stroke / 2 / r;
      final from = _Arc.start + _Arc.sweep * warn + cap;
      final sweep = _Arc.sweep * (1 - warn) - cap;
      if (sweep > 0) {
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: r),
          from,
          sweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.round
            ..color = AppColors.caution.withValues(alpha: 0.3),
        );
      }
    }

    final total = majorTicks * (minorTicks + 1);
    for (var i = 0; i <= total; i++) {
      final f = i / total;
      final major = i % (minorTicks + 1) == 0;
      final inWarn = warn != null && f >= warn - 1e-9;
      final d = _Arc.dir(_Arc.start + _Arc.sweep * f);
      canvas.drawLine(
        c + d * tickOuter,
        c + d * (tickOuter - (major ? majorLen : minorLen)),
        Paint()
          ..strokeWidth = major ? 1.6 : 1
          ..strokeCap = StrokeCap.round
          ..color = inWarn
              ? AppColors.caution.withValues(alpha: major ? 0.9 : 0.5)
              : Color.fromRGBO(255, 255, 255, major ? 0.34 : 0.15),
      );
    }

    final names = labels;
    if (names == null) return;
    for (var j = 0; j <= majorTicks && j < names.length; j++) {
      final name = names[j];
      if (name == null || name.isEmpty) continue;
      final f = j / majorTicks;
      final inWarn = warn != null && f >= warn - 1e-9;
      final tp = TextPainter(
        text: TextSpan(
          text: name,
          style: inWarn
              ? labelStyle.copyWith(color: AppColors.caution)
              : labelStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final d = _Arc.dir(_Arc.start + _Arc.sweep * f);
      final reach = tickOuter - majorLen - stroke * 0.4;
      final at = c + d * (reach - math.max(tp.width, tp.height) / 2);
      tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _DialPainter old) =>
      old.majorTicks != majorTicks ||
      old.minorTicks != minorTicks ||
      old.warnFraction != warnFraction ||
      old.labelStyle != labelStyle ||
      !_sameLabels(old.labels, labels);

  static bool _sameLabels(List<String?>? a, List<String?>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _ValuePainter extends CustomPainter {
  const _ValuePainter({
    required this.fraction,
    required this.available,
    required this.warn,
  });

  final double fraction;
  final bool available;
  final bool warn;

  @override
  void paint(Canvas canvas, Size size) {
    if (!available) return;
    final stroke = _Arc.stroke(size);
    final c = _Arc.center(size);
    final r = _Arc.radius(size);
    final sweep = _Arc.sweep * fraction;
    final color = warn ? AppColors.caution : AppColors.accent;
    final head = c + _Arc.dir(_Arc.start + sweep) * r;

    if (sweep > 0.002) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        _Arc.start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    } else {
      // A real zero: the needle rests at the start of the scale.
      canvas.drawCircle(head, stroke / 2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _ValuePainter old) =>
      old.fraction != fraction ||
      old.available != available ||
      old.warn != warn;
}

/// One reading as a line in a list: its name on the left, a slim trend or
/// typical range beside it, and the number large on the right. Put several
/// in one white group with a hairline between them.
///
/// Status is never colour alone: a [status] other than normal tints the
/// number and says so in words under the name ([statusLabel], or "Caution" /
/// "Alert") beside a warning shape. A value worked out from other readings is
/// marked "≈ calc" ([calculated]); one that also rests on assumptions
/// "≈ est." ([estimated]). Without a value the row says why ([statusText]:
/// "Not supported by vehicle", "Out of date", "Reading…") and draws no trend.
/// A reading that is words rather than a number ("Petrol") passes [text].
///
/// The number is always the latest reading: it never counts up or eases
/// between readings. Above 130 % text, or on a very narrow phone, the number
/// moves under the name so both are read in full.
/// VoiceOver reads "label, value unit, status".
class MetricRow extends StatelessWidget {
  const MetricRow({
    super.key,
    required this.label,
    this.unit = '',
    this.value,
    this.text,
    this.decimals = 0,
    this.history,
    this.statusText,
    this.onTap,
    this.calculated = false,
    this.estimated = false,
    this.status = MetricStatus.normal,
    this.scale,
    this.statusLabel,
    this.padding = const EdgeInsets.symmetric(
      horizontal: Space.l,
      vertical: Space.m,
    ),
  });

  final String label;
  final String unit;
  final double? value;

  /// The reading when it is a word or phrase rather than a number.
  final String? text;
  final int decimals;

  /// Recent readings, oldest first, for the sparkline.
  final Iterable<double>? history;

  /// Why there is no value. Shown only when there is none.
  final String? statusText;
  final VoidCallback? onTap;

  /// Worked out from other readings rather than reported by the vehicle.
  final bool calculated;

  /// Worked out on assumptions as well (fuel use from airflow): marked
  /// "≈ est." and spoken as "estimated" instead of "calculated".
  final bool estimated;
  final MetricStatus status;

  /// Draws a [RangeBar] (scale, typical band, marker) instead of the
  /// sparkline.
  final ReadingScale? scale;

  /// Shown and spoken instead of "caution" / "alert", e.g. "running hot".
  final String? statusLabel;
  final EdgeInsets padding;

  /// Rows stack the number under the name above this text size.
  static const stackAbove = 1.3;

  /// Room for the trend beside the name and number, at 100 % text.
  static const _trendFrom = 300.0;
  static const _trendWidth = 64.0;

  String get _why =>
      statusText == null || statusText!.isEmpty ? 'Unavailable' : statusText!;

  String? get _statusSpoken => statusLabel ?? status.spoken;

  String get _spoken => [
    label,
    if (text != null)
      text!
    else if (value == null)
      _why
    else
      '${formatReading(value!, decimals)} $unit'.trim(),
    if (estimated) 'estimated' else if (calculated) 'calculated',
    if (value != null && _statusSpoken != null) _statusSpoken!,
  ].join(', ');

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context).scale(10) / 10;
    final tint = value == null ? null : status.color;
    final flagged = tint != null && _statusSpoken != null;

    final name = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.bodyLarge?.copyWith(color: AppColors.ink)),
        if (flagged)
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 14 * scaler.clamp(1.0, 1.6),
                color: tint,
              ),
              const SizedBox(width: Space.xs),
              Flexible(
                child: Text(
                  _sentence(_statusSpoken!),
                  style: t.bodySmall?.copyWith(
                    color: tint,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          )
        else if (estimated || calculated)
          Text(estimated ? '≈ est.' : '≈ calc', style: t.bodySmall),
      ],
    );

    Widget reading({required bool stacked}) {
      final align = stacked ? TextAlign.start : TextAlign.end;
      if (text != null) {
        return Text(text!, textAlign: align, style: t.titleMedium);
      }
      if (value == null) {
        return Text(
          _why,
          textAlign: align,
          style: t.bodyMedium?.copyWith(color: AppColors.muted),
        );
      }
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: stacked ? Alignment.centerLeft : Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              formatReading(value!, decimals),
              style: t.numeral(26, color: tint),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: Space.xs),
              Text(unit, style: t.unit(14)),
            ],
          ],
        ),
      );
    }

    final Widget? trend = value == null || text != null
        ? null
        : scale != null
        ? RangeBar(
            scale: scale!,
            value: value,
            unit: unit,
            decimals: decimals,
            status: tint,
          )
        : history != null
        ? Sparkline(values: history!.toList(), color: tint ?? AppColors.accent)
        : null;

    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: padding,
        child: LayoutBuilder(
          builder: (context, box) {
            if (scaler > stackAbove || box.maxWidth < 220 * scaler) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  name,
                  const SizedBox(height: Space.xs),
                  reading(stacked: true),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: name),
                if (trend != null && box.maxWidth >= _trendFrom * scaler) ...[
                  const SizedBox(width: Space.m),
                  SizedBox(width: _trendWidth, child: trend),
                ],
                const SizedBox(width: Space.m),
                // Numbers line up on the right; words may take half the row.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: value == null
                        ? 0
                        : math.min(116 * scaler, box.maxWidth * 0.5),
                    maxWidth: box.maxWidth * 0.5,
                  ),
                  child: Align(
                    alignment: Alignment.centerRight,
                    widthFactor: 1,
                    heightFactor: 1,
                    child: reading(stacked: false),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );

    return Semantics(
      container: true,
      excludeSemantics: true,
      button: onTap != null,
      label: _spoken,
      onTap: onTap == null ? null : _tap,
      child: Material(
        type: MaterialType.transparency,
        child: onTap == null ? row : InkWell(onTap: _tap, child: row),
      ),
    );
  }

  void _tap() {
    Haptics.tap();
    onTap!();
  }

  static String _sentence(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';
import 'common.dart';
import 'haptics.dart';
import 'live_dot.dart';
import 'range_bar.dart';
import 'sparkline.dart';

export 'reading_scale.dart';

/// An instrument-cluster dial: a 270° track with minor and major ticks
/// (optionally numbered), a caution zone (the end of the track tinted
/// orange, with orange ticks), and the value as a gold arc that
/// is brightest – and softly glowing – at its head. Label above, big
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
    final accent = warn ? BrandColors.caution : BrandColors.yellow;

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
              color: warn ? BrandColors.caution : BrandColors.white,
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
        ..color = BrandColors.track,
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
            ..color = BrandColors.caution.withValues(alpha: 0.3),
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
              ? BrandColors.caution.withValues(alpha: major ? 0.9 : 0.5)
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
              ? labelStyle.copyWith(color: BrandColors.caution)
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
    final colors = warn
        ? const [Color(0xFFB8702C), BrandColors.caution, Color(0xFFFFCB94)]
        : Surfaces.goldSweep;
    final head = c + _Arc.dir(_Arc.start + sweep) * r;

    if (sweep > 0.002) {
      // The gradient starts a little before the arc so the round start cap
      // takes the start colour.
      const lead = 0.25;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        _Arc.start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
            startAngle: lead,
            endAngle: lead + sweep,
            colors: colors,
            stops: const [0, 0.72, 1],
            transform: const GradientRotation(_Arc.start - lead),
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    } else {
      // A real zero: the needle rests at the start of the scale.
      canvas.drawCircle(head, stroke / 2, Paint()..color = colors[1]);
    }

    // A small soft glow at the head only, and a bright tip.
    final glow = stroke * 1.7;
    canvas.drawCircle(
      head,
      glow,
      Paint()
        ..shader = RadialGradient(
          colors: [
            colors[1].withValues(alpha: 0.5),
            colors[1].withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: head, radius: glow)),
    );
    canvas.drawCircle(head, stroke * 0.24, Paint()..color = colors[2]);
  }

  @override
  bool shouldRepaint(covariant _ValuePainter old) =>
      old.fraction != fraction ||
      old.available != available ||
      old.warn != warn;
}

/// A reading on a card: optional muted category icon and the label, a big
/// tabular value with its unit, and a quiet visual along the bottom – a
/// [RangeBar] when [scale] is given, else a [Sparkline] of [history].
///
/// Status shows only when there is one: [status] caution / alert (or a
/// status [accent]) adds a dot and tints the value. A value worked out from
/// other readings is marked [calculated] ("≈ calc"); one that also rests on
/// assumptions is marked [estimated] ("≈ est."). Without a value the tile
/// says why ([statusText]: "Not supported by vehicle", "Out of date",
/// "Reading…") and draws no trend.
///
/// The label is always read in full, on up to two lines: on a narrow tile
/// or at large text the category icon steps aside and the badge shortens to
/// "≈" to give it room (see [TileLabelRow]).
///
/// The number is always the latest reading – it never counts up or eases
/// between readings. Tiles grow with the text size; in a grid, size cells
/// as `60 + 70 × text scale (1–2)`, which leaves room for a two-line label.
/// VoiceOver reads "label, value unit, status".
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.label,
    required this.unit,
    this.icon,
    this.value,
    this.decimals = 0,
    this.history,
    this.statusText,
    this.accent,
    this.onTap,
    this.categoryIcon,
    this.calculated = false,
    this.estimated = false,
    this.status = MetricStatus.normal,
    this.scale,
    this.statusLabel,
  });

  final String label;
  final String unit;

  /// A status icon at the top right, tinted with the status colour.
  final IconData? icon;
  final double? value;
  final int decimals;

  /// Recent readings, oldest first, for the sparkline.
  final Iterable<double>? history;

  /// Why there is no value. Shown only when [value] is null.
  final String? statusText;

  /// A status colour (caution / danger). Prefer [status].
  final Color? accent;
  final VoidCallback? onTap;

  /// A muted icon before the label saying what kind of reading this is.
  final IconData? categoryIcon;

  /// Worked out from other readings rather than reported by the vehicle.
  final bool calculated;

  /// Worked out on assumptions as well (fuel use from airflow): marked
  /// "≈ est." and spoken as "estimated" instead of "calculated".
  final bool estimated;
  final MetricStatus status;

  /// Draws a [RangeBar] (scale, typical band, marker) instead of the
  /// sparkline.
  final ReadingScale? scale;

  /// Spoken instead of "caution" / "alert", e.g. "running hot".
  final String? statusLabel;

  Color? get _statusColor => status.color ?? accent;

  String? get _statusSpoken =>
      statusLabel ??
      status.spoken ??
      (accent == BrandColors.danger
          ? 'alert'
          : accent == BrandColors.caution
          ? 'caution'
          : null);

  String get _spoken {
    final v = value;
    final why = statusText == null || statusText!.isEmpty
        ? 'Unavailable'
        : statusText!;
    return [
      label,
      v == null ? why : '${formatReading(v, decimals)} $unit'.trim(),
      if (estimated) 'estimated' else if (calculated) 'calculated',
      if (v != null && _statusSpoken != null) _statusSpoken!,
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final available = value != null;
    final statusColor = _statusColor;
    final tint = available ? statusColor : null;

    final valueArea = available
        ? FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  formatReading(value!, decimals),
                  style: text.numeral(28, color: tint),
                ),
                const SizedBox(width: Space.xs),
                Text(unit, style: text.unit(14)),
              ],
            ),
          )
        : Text(
            statusText == null || statusText!.isEmpty
                ? 'Unavailable'
                : statusText!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: BrandColors.muted,
              height: 1.3,
            ),
          );

    final Widget? visual = scale != null
        ? RangeBar(
            scale: scale!,
            value: value,
            unit: unit,
            decimals: decimals,
            status: tint,
          )
        : history != null && available
        ? Sparkline(
            values: history!.toList(),
            color: tint ?? BrandColors.yellow,
          )
        : null;

    final card = MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, 14, Space.l, Space.m),
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, box) {
          final bounded = box.hasBoundedHeight;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: bounded ? MainAxisSize.max : MainAxisSize.min,
            children: [
              TileLabelRow(
                label: label,
                width: box.maxWidth,
                categoryIcon: categoryIcon,
                calculated: calculated,
                estimated: estimated,
                statusIcon: icon,
                // A dot of the status colour when there is no icon.
                statusColor: icon != null ? statusColor : tint,
              ),
              const SizedBox(height: Space.s),
              if (bounded)
                Expanded(
                  child: Align(
                    alignment: available
                        ? Alignment.bottomLeft
                        : Alignment.topLeft,
                    child: valueArea,
                  ),
                )
              else
                valueArea,
              const SizedBox(height: Space.s),
              SizedBox(height: 18, width: double.infinity, child: visual),
            ],
          );
        },
      ),
    );

    return Semantics(
      container: true,
      excludeSemantics: true,
      button: onTap != null,
      label: _spoken,
      onTap: onTap == null
          ? null
          : () {
              Haptics.tap();
              onTap!();
            },
      child: card,
    );
  }
}

/// The top of a reading tile: the category icon and the label, then the
/// "≈ calc" / "≈ est." badge and a status shape. The label is always read
/// in full, on up to two lines. On a narrow tile or at large text the
/// category icon steps aside (always above 150 %, for every tile alike),
/// and the badge says only "≈" whenever the label needs its room;
/// VoiceOver still hears "calculated" or "estimated" from the tile.
class TileLabelRow extends StatelessWidget {
  const TileLabelRow({
    super.key,
    required this.label,
    required this.width,
    this.categoryIcon,
    this.calculated = false,
    this.estimated = false,
    this.statusIcon,
    this.statusColor,
  });

  final String label;

  /// The tile's width inside its padding.
  final double width;
  final IconData? categoryIcon;
  final bool calculated;
  final bool estimated;

  /// The status shape after the badge: [statusIcon] tinted [statusColor],
  /// or – without an icon – a dot of [statusColor].
  final IconData? statusIcon;
  final Color? statusColor;

  /// Lines a tile label may take.
  static const maxLines = 2;

  /// The category icon shows only while the label keeps at least this many
  /// points (at 100 % text) beside it and a status icon – a rule that
  /// depends only on the tile's width and the text size, so the tiles of a
  /// grid all show it or none do.
  static const minLabelWidth = 80.0;

  /// The category icon, a status icon and their gaps.
  static const _iconsWidth = 15.0 + 6 + 6 + 17;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style
        .merge(Theme.of(context).textTheme.labelMedium);
    final scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(10) / 10;
    final showIcon =
        categoryIcon != null &&
        scale <= 1.5 &&
        (width - _iconsWidth) / scale >= minLabelWidth;
    final markWidth = statusIcon != null
        ? 17.0
        : statusColor != null
        ? _StatusDot.size
        : null;
    // The full badge while the label still fits on its lines beside it.
    var compact = scale > 1.35;
    if ((calculated || estimated) && !compact) {
      final room =
          width -
          (showIcon ? 15 + 6 : 0) -
          (markWidth == null ? 0 : 6 + markWidth) -
          6 -
          _CalcBadge.widthOf(context, estimated: estimated);
      final p = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: maxLines,
      )..layout(maxWidth: room > 0 ? room : 0);
      compact = room <= 0 || p.didExceedMaxLines;
      p.dispose();
    }
    // The first line's height: icon, badge and status sit centred on it, so
    // they stay level with the label's first word when it wraps.
    final line = scaler.scale(style.fontSize ?? 13) * (style.height ?? 1.34);
    Widget level(Widget child) => SizedBox(
      height: line,
      child: Center(child: child),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showIcon) ...[
          level(Icon(categoryIcon, size: 15, color: BrandColors.muted)),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            label,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        if (calculated || estimated) ...[
          const SizedBox(width: 6),
          level(
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: _CalcBadge.maxScale,
              child: _CalcBadge(estimated: estimated, compact: compact),
            ),
          ),
        ],
        if (statusIcon != null) ...[
          const SizedBox(width: 6),
          level(
            Icon(statusIcon, size: 17, color: statusColor ?? BrandColors.muted),
          ),
        ] else if (statusColor != null) ...[
          const SizedBox(width: 6),
          level(_StatusDot(color: statusColor!)),
        ],
      ],
    );
  }
}

class _CalcBadge extends StatelessWidget {
  const _CalcBadge({this.estimated = false, this.compact = false});
  final bool estimated;
  final bool compact;

  /// Badges stop growing at 160 % text.
  static const maxScale = 1.6;
  static const _padding = 6.0;

  static String _text({required bool estimated, required bool compact}) =>
      compact
      ? '≈'
      : estimated
      ? '≈ est.'
      : '≈ calc';

  static TextStyle? _style(BuildContext context) =>
      Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 10.5);

  /// The full badge's width at the text size in use.
  static double widthOf(BuildContext context, {required bool estimated}) {
    final p = TextPainter(
      text: TextSpan(
        text: _text(estimated: estimated, compact: false),
        style: DefaultTextStyle.of(context).style.merge(_style(context)),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context)
          .clamp(maxScaleFactor: maxScale),
      maxLines: 1,
    )..layout();
    final width = p.width + 2 * _padding;
    p.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: _padding, vertical: 1.5),
      decoration: BoxDecoration(
        color: const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        _text(estimated: estimated, compact: compact),
        maxLines: 1,
        style: _style(context),
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.color});
  final Color color;

  static const size = 7.0;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

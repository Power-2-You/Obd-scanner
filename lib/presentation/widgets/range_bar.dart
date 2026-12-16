import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';
import 'reading_scale.dart';

export 'reading_scale.dart';

/// Where a value sits on its scale: a slim track, the typical band shaded a
/// little lighter, and a gold marker at the value. With no value (unknown,
/// stale, unsupported) there is no marker – the scale alone is shown.
///
/// VoiceOver hears the value and whether it is within, below or above the
/// typical band. Inside a `MetricTile` the tile speaks instead.
class RangeBar extends StatelessWidget {
  const RangeBar({
    super.key,
    required this.scale,
    this.value,
    this.unit = '',
    this.decimals = 0,
    this.status,
    this.showLabels = false,
    this.label,
  });

  final ReadingScale scale;
  final double? value;
  final String unit;
  final int decimals;

  /// A status colour (caution / danger) for the marker. Null means gold.
  final Color? status;

  /// Show min, max and the typical band's numbers under the bar (detail
  /// pages). Off inside tiles.
  final bool showLabels;

  /// What is measured, for VoiceOver ("Coolant").
  final String? label;

  /// Height of the bar itself, without labels.
  static const barHeight = 12.0;

  String get _spoken {
    final u = unit.isEmpty ? '' : ' $unit';
    final what = label == null ? '' : '$label: ';
    final band = scale.typical;
    final v = value;
    final reading = v == null
        ? 'no reading'
        : '${formatReading(v, decimals)}$u';
    if (band == null) return '$what$reading';
    final range =
        'typical ${formatReading(band.low, decimals)} to '
        '${formatReading(band.high, decimals)}$u';
    if (v == null) return '$what$reading, $range';
    final where = v < band.low
        ? 'below typical'
        : v > band.high
        ? 'above typical'
        : 'within typical';
    return '$what$reading, $where ($range)';
  }

  @override
  Widget build(BuildContext context) {
    Widget paint(double? marker) => CustomPaint(
      painter: _RangePainter(
        typicalLow: scale.typical == null
            ? null
            : scale.fraction(scale.typical!.low),
        typicalHigh: scale.typical == null
            ? null
            : scale.fraction(scale.typical!.high),
        marker: marker,
        markerColor: status ?? BrandColors.yellow,
      ),
    );
    final bar = SizedBox(
      height: barHeight,
      width: double.infinity,
      // The marker glides between readings; with no reading there is none.
      // Its own layer, so a glide repaints only the bar.
      child: RepaintBoundary(
        child: value == null
            ? paint(null)
            : TweenAnimationBuilder<double>(
                tween: Tween(end: scale.fraction(value!)),
                duration: Motion.of(context, Motion.base),
                curve: Motion.enter,
                builder: (_, f, _) => paint(f),
              ),
      ),
    );
    return Semantics(
      container: true,
      label: _spoken,
      excludeSemantics: true,
      child: showLabels ? _withLabels(context, bar) : bar,
    );
  }

  Widget _withLabels(BuildContext context, Widget bar) {
    final style = Theme.of(context).textTheme.labelSmall;
    final band = scale.typical;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        bar,
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(formatReading(scale.min, decimals), style: style),
            // A gap either side, so at large text the numbers never run
            // together ("-40Typical 80–105130").
            const SizedBox(width: Space.s),
            Expanded(
              child: band == null
                  ? const SizedBox.shrink()
                  : Text(
                      'Typical ${formatReading(band.low, decimals)}–'
                      '${formatReading(band.high, decimals)}'
                      '${unit.isEmpty ? '' : ' $unit'}',
                      textAlign: TextAlign.center,
                      style: style,
                    ),
            ),
            const SizedBox(width: Space.s),
            Text(formatReading(scale.max, decimals), style: style),
          ],
        ),
      ],
    );
  }
}

class _RangePainter extends CustomPainter {
  const _RangePainter({
    required this.typicalLow,
    required this.typicalHigh,
    required this.marker,
    required this.markerColor,
  });

  final double? typicalLow;
  final double? typicalHigh;
  final double? marker;
  final Color markerColor;

  static const _track = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final r = Radius.circular(_track / 2);
    // Keep the marker inside the box at both ends.
    final left = size.height / 2;
    final right = size.width - size.height / 2;
    final w = right - left;
    final track = RRect.fromLTRBR(
      left - _track / 2,
      cy - _track / 2,
      right + _track / 2,
      cy + _track / 2,
      r,
    );
    canvas.drawRRect(track, Paint()..color = BrandColors.track);

    final lo = typicalLow;
    final hi = typicalHigh;
    if (lo != null && hi != null) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          left + w * lo - _track / 2,
          cy - _track / 2,
          left + w * hi + _track / 2,
          cy + _track / 2,
          r,
        ),
        Paint()..color = const Color(0x40FFFFFF),
      );
    }

    final m = marker;
    if (m == null) return;
    final c = Offset(left + w * m, cy);
    // A ring in the card's colour cuts the marker out of the track.
    canvas.drawCircle(c, 5.5, Paint()..color = BrandColors.cardBottom);
    canvas.drawCircle(c, 3.75, Paint()..color = markerColor);
  }

  @override
  bool shouldRepaint(covariant _RangePainter old) =>
      old.typicalLow != typicalLow ||
      old.typicalHigh != typicalHigh ||
      old.marker != marker ||
      old.markerColor != markerColor;
}

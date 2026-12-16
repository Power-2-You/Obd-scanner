import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart';

/// Default lit edge: white at 7 %.
const Color kLitEdge = Color(0x12FFFFFF);

/// Strokes the 1-px "lit" edge of a rounded surface: full strength along the
/// top, fading to nothing [fade] logical pixels down the sides – as if the
/// surface were lit softly from above. This is how the app shows depth
/// instead of outlines or drop shadows.
void paintLitEdge(
  Canvas canvas,
  RRect rrect, {
  Color color = kLitEdge,
  double fade = 40,
  double width = 1,
}) {
  if (color.a == 0 || rrect.height <= 0) return;
  final rect = rrect.outerRect;
  final stop = (fade / rect.height).clamp(0.02, 1.0);
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..isAntiAlias = true
    ..shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [color, color.withValues(alpha: 0)],
      stops: [0, stop],
    ).createShader(rect);
  canvas.drawRRect(rrect.deflate(width / 2), paint);
}

/// [CustomPainter] form of [paintLitEdge] for any rounded box. Use it as a
/// `foregroundPainter` so the edge sits on top of the surface's fill.
class LitEdgePainter extends CustomPainter {
  const LitEdgePainter({
    required this.borderRadius,
    this.color = kLitEdge,
    this.fade = 40,
    this.width = 1,
  });

  final BorderRadius borderRadius;
  final Color color;

  /// Distance from the top, in logical pixels, over which the edge fades out.
  final double fade;
  final double width;

  @override
  void paint(Canvas canvas, Size size) => paintLitEdge(
    canvas,
    borderRadius.toRRect(Offset.zero & size),
    color: color,
    fade: fade,
    width: width,
  );

  @override
  bool shouldRepaint(covariant LitEdgePainter old) =>
      old.borderRadius != borderRadius ||
      old.color != color ||
      old.fade != fade ||
      old.width != width;
}

/// A rounded-rectangle [ShapeBorder] whose "border" is a lit top edge rather
/// than an outline. The theme gives it to sheets, dialogs, menus and snack
/// bars so every Material surface shares the cards' depth cue.
class LitEdgeBorder extends OutlinedBorder {
  const LitEdgeBorder({
    this.borderRadius = BorderRadius.zero,
    this.edge = kLitEdge,
    this.fade = 40,
  }) : super(side: BorderSide.none);

  final BorderRadiusGeometry borderRadius;

  /// Colour of the lit edge at the very top.
  final Color edge;

  /// Distance from the top over which the edge fades out.
  final double fade;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  RRect _rrect(Rect rect, TextDirection? textDirection) =>
      borderRadius.resolve(textDirection).toRRect(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_rrect(rect, textDirection));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_rrect(rect, textDirection));

  @override
  bool get preferPaintInterior => true;

  @override
  void paintInterior(
    Canvas canvas,
    Rect rect,
    Paint paint, {
    TextDirection? textDirection,
  }) => canvas.drawRRect(_rrect(rect, textDirection), paint);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) =>
      paintLitEdge(
        canvas,
        _rrect(rect, textDirection),
        color: edge,
        fade: fade,
      );

  @override
  LitEdgeBorder copyWith({
    BorderSide? side,
    BorderRadiusGeometry? borderRadius,
    Color? edge,
    double? fade,
  }) => LitEdgeBorder(
    borderRadius: borderRadius ?? this.borderRadius,
    edge: edge ?? this.edge,
    fade: fade ?? this.fade,
  );

  @override
  ShapeBorder scale(double t) =>
      LitEdgeBorder(borderRadius: borderRadius * t, edge: edge, fade: fade * t);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    if (a is LitEdgeBorder) {
      return LitEdgeBorder(
        borderRadius: BorderRadiusGeometry.lerp(
          a.borderRadius,
          borderRadius,
          t,
        )!,
        edge: Color.lerp(a.edge, edge, t)!,
        fade: lerpDouble(a.fade, fade, t)!,
      );
    }
    return super.lerpFrom(a, t);
  }

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    if (b is LitEdgeBorder) {
      return LitEdgeBorder(
        borderRadius: BorderRadiusGeometry.lerp(
          borderRadius,
          b.borderRadius,
          t,
        )!,
        edge: Color.lerp(edge, b.edge, t)!,
        fade: lerpDouble(fade, b.fade, t)!,
      );
    }
    return super.lerpTo(b, t);
  }

  @override
  bool operator ==(Object other) =>
      other is LitEdgeBorder &&
      other.borderRadius == borderRadius &&
      other.edge == edge &&
      other.fade == fade;

  @override
  int get hashCode => Object.hash(borderRadius, edge, fade);

  @override
  String toString() => 'LitEdgeBorder($borderRadius, $edge, fade: $fade)';
}

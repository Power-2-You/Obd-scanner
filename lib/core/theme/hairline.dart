import 'package:flutter/rendering.dart';

/// The 1-px line around every card, sheet and control.
const Color kHairline = Color(0xFFDDE1E6);

/// Strokes the 1-px outline of a rounded surface, just inside its edge.
void paintHairline(
  Canvas canvas,
  RRect rrect, {
  Color color = kHairline,
  double width = 1,
}) {
  if (color.a == 0 || rrect.height <= 0) return;
  canvas.drawRRect(
    rrect.deflate(width / 2),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color,
  );
}

/// [CustomPainter] form of [paintHairline]. Use it as a `foregroundPainter`
/// so the line sits on top of the surface's fill.
class HairlinePainter extends CustomPainter {
  const HairlinePainter({
    required this.borderRadius,
    this.color = kHairline,
    this.width = 1,
  });

  final BorderRadius borderRadius;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) => paintHairline(
    canvas,
    borderRadius.toRRect(Offset.zero & size),
    color: color,
    width: width,
  );

  @override
  bool shouldRepaint(covariant HairlinePainter old) =>
      old.borderRadius != borderRadius ||
      old.color != color ||
      old.width != width;
}

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Frosted, translucent surface for floating chrome only: the nav bar, a
/// floating action bar, a header pinned over scrolling content. It blurs
/// whatever passes beneath it and carries a brighter lit edge than a card.
///
/// A blur is expensive. Never put a GlassPanel inside a scrolling list or on
/// every tile – content sits on [MghCard].
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(Radii.card)),
    this.padding = EdgeInsets.zero,
    this.blur = 24,
    this.tint,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;

  /// Blur strength (sigma). 0 skips the blur.
  final double blur;

  /// A flat translucent fill instead of [Surfaces.glass].
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    Widget surface = CustomPaint(
      foregroundPainter: LitEdgePainter(
        borderRadius: borderRadius,
        color: BrandColors.litEdgeStrong,
        fade: 26,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tint,
          gradient: tint == null ? Surfaces.glass : null,
          borderRadius: borderRadius,
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
    if (blur > 0) {
      surface = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: surface,
      );
    }
    return ClipRRect(borderRadius: borderRadius, child: surface);
  }
}

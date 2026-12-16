import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Actions pinned to the foot of a screen, so the next step is never below
/// the fold on a short phone. Use it as `Scaffold.bottomNavigationBar`.
///
/// The bar sits on the canvas colour, and content scrolling up to it
/// dissolves into the canvas just above it – as it does above the tab bar –
/// rather than being cut off mid-line.
class PinnedActionBar extends StatelessWidget {
  const PinnedActionBar({super.key, required this.children});

  /// Top to bottom, stretched to the bar's width.
  final List<Widget> children;

  /// Height of the scroll-edge fade above the bar.
  static const fade = 24.0;

  @override
  Widget build(BuildContext context) {
    const canvas = BrandColors.charcoal;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: -fade,
          height: fade,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [canvas.withValues(alpha: 0), canvas],
                ),
              ),
            ),
          ),
        ),
        ColoredBox(
          color: canvas,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.screen,
                Space.s,
                Space.screen,
                Space.s,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

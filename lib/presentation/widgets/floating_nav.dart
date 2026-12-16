import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';
import 'glass_panel.dart';

class NavItem {
  const NavItem(this.label, this.icon, this.selectedIcon, {this.badge = false});
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Draws an attention dot (e.g. fault codes present).
  final bool badge;
}

/// The tab bar: a floating glass capsule inset from the screen's sides and
/// sitting just above the home indicator. The active tab is a gold icon and
/// label over a soft gold pill that glides between tabs (it jumps under
/// Reduce Motion).
///
/// Use it as `Scaffold.bottomNavigationBar`. With `extendBody: true` content
/// scrolls under the glass (tab pages then pad their scroll content by
/// `MediaQuery.paddingOf(context).bottom`, which the Scaffold sets to the
/// bar's height); without it, content fades out just above the bar.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.onSelect,
  });

  final List<NavItem> items;
  final int index;
  final ValueChanged<int> onSelect;

  /// Height of the capsule itself. Gaps and the home-indicator area are
  /// added around it.
  static const height = 64.0;

  /// Gap between the capsule and the screen's sides.
  static const sideInset = Space.l;

  /// Gap above the capsule.
  static const topGap = Space.s;

  /// Gap under the capsule for a bottom safe-area inset of [safeBottom]:
  /// just above the home indicator, or a small margin without one.
  static double bottomGap(double safeBottom) =>
      safeBottom > 0 ? math.max(Space.s, safeBottom - 14) : Space.m;

  static const _fade = 28.0;
  static const _pillWidth = 54.0;
  static const _pillHeight = 28.0;

  /// Distance from the capsule's top to the icon's top.
  static const _iconTop = 11.0;
  static const _iconSize = 24.0;

  @override
  Widget build(BuildContext context) {
    final below = bottomGap(MediaQuery.paddingOf(context).bottom);
    final glide = Motion.of(context, Motion.base);
    final underlaid = Scaffold.maybeOf(context)?.widget.extendBody ?? false;
    const canvas = BrandColors.charcoal;

    // The bar is a fixed height, like iOS's own, so its labels stop growing
    // at 130% while the rest of the app follows the system size.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Padding(
        padding: EdgeInsets.fromLTRB(sideInset, topGap, sideInset, below),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Scroll edge: content dissolves into the canvas before it meets
            // the bar, or dims under the glass when it scrolls beneath it.
            Positioned(
              left: -sideInset,
              right: -sideInset,
              top: -topGap - _fade,
              height: underlaid ? null : _fade,
              bottom: underlaid ? -below : null,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: underlaid
                          ? [
                              canvas.withValues(alpha: 0),
                              canvas.withValues(alpha: 0.55),
                              canvas.withValues(alpha: 0.85),
                            ]
                          : [canvas.withValues(alpha: 0), canvas],
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: height,
              width: double.infinity,
              child: GlassPanel(
                borderRadius: BorderRadius.circular(height / 2),
                // Keeps the end labels clear of the capsule's round ends.
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: LayoutBuilder(
                  builder: (_, box) {
                    final slot = box.maxWidth / items.length;
                    return Stack(
                      children: [
                        AnimatedPositioned(
                          duration: glide,
                          curve: Motion.glide,
                          left: slot * index + (slot - _pillWidth) / 2,
                          top: _iconTop + (_iconSize - _pillHeight) / 2,
                          width: _pillWidth,
                          height: _pillHeight,
                          child: const IgnorePointer(child: _Pill()),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < items.length; i++)
                              Expanded(
                                child: _NavButton(
                                  item: items[i],
                                  selected: i == index,
                                  onTap: () => onSelect(i),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The soft gold pill behind the active icon.
class _Pill extends StatelessWidget {
  const _Pill();

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(Radii.pill);
    return CustomPaint(
      foregroundPainter: LitEdgePainter(
        borderRadius: r,
        color: BrandColors.yellow.withValues(alpha: 0.28),
        fade: 14,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              BrandColors.yellow.withValues(alpha: 0.22),
              BrandColors.yellow.withValues(alpha: 0.12),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatefulWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });
  final NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_NavButton> createState() => _NavButtonState();
}

class _NavButtonState extends State<_NavButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final selected = widget.selected;
    final duration = Motion.of(context, Motion.base);
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      value: item.badge ? 'Needs attention' : null,
      child: InkResponse(
        onTap: widget.onTap,
        onHighlightChanged: (v) => setState(() => _down = v),
        containedInkWell: true,
        highlightShape: BoxShape.rectangle,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        child: ExcludeSemantics(
          child: AnimatedOpacity(
            opacity: _down ? 0.55 : 1,
            duration: Motion.quick,
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(
                end: selected ? BrandColors.yellow : BrandColors.muted,
              ),
              duration: duration,
              builder: (_, color, _) => Padding(
                padding: const EdgeInsets.only(top: FloatingNavBar._iconTop),
                // Fills the slot, so the whole capsule height is the target.
                child: Column(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          selected ? item.selectedIcon : item.icon,
                          size: FloatingNavBar._iconSize,
                          color: color,
                        ),
                        Positioned(
                          right: -4,
                          top: -1,
                          child: AnimatedScale(
                            scale: item.badge ? 1 : 0,
                            duration: duration,
                            curve: Motion.pop,
                            child: Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: BrandColors.danger,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFF24272C),
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    // Labels stay visible: they shrink a touch rather than clip
                    // at large text sizes or on narrow screens.
                    MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.2,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            item.label,
                            maxLines: 1,
                            softWrap: false,
                            style: text.labelSmall?.copyWith(
                              fontSize: 11,
                              letterSpacing: 0,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: color,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

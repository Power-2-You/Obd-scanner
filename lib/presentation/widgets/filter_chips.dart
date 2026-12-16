import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../motion/motion.dart';
import 'haptics.dart';
import 'pressable.dart';

/// One choice in [FilterChips].
@immutable
class FilterOption<T> {
  const FilterOption(this.value, this.label, {this.icon, this.count});
  final T value;
  final String label;
  final IconData? icon;

  /// How many items this choice shows, e.g. readings in a category.
  final int? count;
}

/// A horizontally scrolling row of single-select chips for filtering a list
/// ("All · Engine · Electrical · Fuel & air"). The selected chip is gold;
/// the rest are raised. Each chip is a 44-pt target and is announced as
/// selected / not selected. The row scrolls the selected chip into view –
/// only the row: the page it sits on stays where the person left it.
class FilterChips<T> extends StatefulWidget {
  const FilterChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: Space.screen),
  });

  final List<FilterOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;

  /// Inset of the first and last chip. The row itself runs edge to edge, so
  /// chips scroll off the screen edge rather than being cut at the margin.
  final EdgeInsetsGeometry padding;

  @override
  State<FilterChips<T>> createState() => _FilterChipsState<T>();
}

class _FilterChipsState<T> extends State<FilterChips<T>> {
  final _keys = <int, GlobalKey>{};

  /// The row's own scroll position. Centring a chip moves this alone –
  /// `Scrollable.ensureVisible` would also scroll every scroll view the row
  /// sits in, pulling the whole page about under the person's finger.
  final _row = ScrollController();

  GlobalKey _key(int i) => _keys.putIfAbsent(i, GlobalKey.new);

  @override
  void dispose() {
    _row.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant FilterChips<T> old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      final i = widget.options.indexWhere((o) => o.value == widget.selected);
      if (i < 0) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final chip = _keys[i]?.currentContext?.findRenderObject();
        if (!mounted || chip == null || !chip.attached || !_row.hasClients) {
          return;
        }
        _row.position.ensureVisible(
          chip,
          alignment: 0.5,
          duration: Motion.of(context, Motion.base),
          curve: Motion.enter,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _row,
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      child: Row(
        children: [
          for (var i = 0; i < widget.options.length; i++) ...[
            if (i > 0) const SizedBox(width: Space.s),
            _Chip<T>(
              key: _key(i),
              option: widget.options[i],
              selected: widget.options[i].value == widget.selected,
              onTap: () {
                final v = widget.options[i].value;
                if (v == widget.selected) return;
                Haptics.select();
                widget.onSelected(v);
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _Chip<T> extends StatelessWidget {
  const _Chip({
    super.key,
    required this.option,
    required this.selected,
    required this.onTap,
  });
  final FilterOption<T> option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = BorderRadius.circular(Radii.chip);
    final fg = selected ? BrandColors.charcoal : BrandColors.lightGrey;
    final count = option.count;
    final chip = AnimatedContainer(
      duration: Motion.of(context, Motion.quick),
      curve: Motion.enter,
      constraints: const BoxConstraints(minHeight: 36),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: selected ? BrandColors.yellow : null,
        gradient: selected ? null : Surfaces.raised,
        borderRadius: r,
      ),
      foregroundDecoration: selected
          ? null
          : _LitEdgeDecoration(borderRadius: r),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (option.icon != null) ...[
            Icon(option.icon, size: 16, color: fg),
            const SizedBox(width: 6),
          ],
          Text(
            option.label,
            style: text.labelLarge?.copyWith(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: fg,
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 6),
            Text(
              '$count',
              style: text.labelLarge?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                fontFeatures: AppTheme.tabular,
                color: selected
                    ? BrandColors.charcoal.withValues(alpha: 0.72)
                    : BrandColors.muted,
              ),
            ),
          ],
        ],
      ),
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: count == null ? option.label : '${option.label}, $count',
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        haptic: false,
        pressedScale: 0.94,
        borderRadius: r,
        // The visible chip is 36 pt; the target is 44.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(widthFactor: 1, child: chip),
        ),
      ),
    );
  }
}

/// The lit edge as a [Decoration], so it can ride on [AnimatedContainer].
class _LitEdgeDecoration extends Decoration {
  const _LitEdgeDecoration({required this.borderRadius});
  final BorderRadius borderRadius;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _LitEdgeBoxPainter(borderRadius);

  @override
  bool operator ==(Object other) =>
      other is _LitEdgeDecoration && other.borderRadius == borderRadius;

  @override
  int get hashCode => borderRadius.hashCode;
}

class _LitEdgeBoxPainter extends BoxPainter {
  _LitEdgeBoxPainter(this.borderRadius);
  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    paintLitEdge(canvas, borderRadius.toRRect(offset & size), fade: 20);
  }
}

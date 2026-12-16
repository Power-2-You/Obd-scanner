import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../shop/product.dart';
import '../motion/motion.dart';
import '../motion/reveal.dart';
import '../motion/shimmer.dart';
import '../widgets/brand.dart';
import '../widgets/haptics.dart';

final _money = NumberFormat.currency(symbol: r'$', decimalDigits: 2);
final _dollars = NumberFormat.currency(symbol: r'$', decimalDigits: 0);

/// "$349", "$18" or "$24.95": whole dollars without cents, at any price –
/// as the garage shows money too.
String money(double v) =>
    v == v.roundToDouble() ? _dollars.format(v) : _money.format(v);

/// The store's product type, as the line over a product's name: in the
/// app's own words for the types it knows (the store's spelling isn't
/// always right), others as the store has them. Null when there is none.
String? productTypeLabel(String type) {
  final t = type.trim();
  if (t.isEmpty) return null;
  return _typeLabels[t.toLowerCase()] ?? t;
}

const _typeLabels = {
  'muti-function jump starter & tyre inflator': 'Jump starter & tyre inflator',
  'multi-function jump starter & tyre inflator': 'Jump starter & tyre inflator',
};

/// Product photo on a clean white tile. The store's studio shots have pure
/// white backgrounds, so the tile is white too and a barely-there vignette is
/// painted over the top (photo and tile together) – the product floats with no
/// visible photo edge.
class ProductImage extends StatelessWidget {
  const ProductImage({
    super.key,
    required this.image,
    this.fit = BoxFit.contain,
    this.padding = const EdgeInsets.all(16),
    this.px = 600,
    this.radius = 20,
    this.parallax = 0,
    this.semanticLabel,
  });

  final ShopImage? image;
  final BoxFit fit;
  final EdgeInsets padding;
  final int px;
  final double radius;

  /// -1..1 horizontal shift for carousel parallax.
  final double parallax;

  /// Read out by screen readers. Leave null when the title sits next to the
  /// photo, so the product is not announced twice.
  final String? semanticLabel;

  static const _ink = Color(0xFF9AA1A9);

  @override
  Widget build(BuildContext context) {
    final fade = Motion.reduced(context) ? Duration.zero : Motion.slow;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: Colors.white,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              radius: 0.85,
              colors: [Color(0x00000000), Color(0x12000000)],
              stops: [0.65, 1],
            ),
          ),
          child: image == null
              ? const Center(
                  child: Icon(Icons.image_not_supported_outlined, color: _ink),
                )
              : Padding(
                  padding: padding,
                  child: Transform.translate(
                    offset: Offset(parallax * 16, 0),
                    child: Image.network(
                      image!.sized(px),
                      fit: fit,
                      filterQuality: FilterQuality.medium,
                      semanticLabel: semanticLabel,
                      excludeFromSemantics: semanticLabel == null,
                      frameBuilder: (_, child, frame, sync) => AnimatedOpacity(
                        opacity: frame == null && !sync ? 0 : 1,
                        duration: fade,
                        curve: Curves.easeOut,
                        child: child,
                      ),
                      loadingBuilder: (_, child, progress) => progress == null
                          ? child
                          : const Center(
                              child: SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.5,
                                  color: Color(0xFFC9CDD2),
                                ),
                              ),
                            ),
                      errorBuilder: (_, _, _) => const _OfflinePhoto(),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Stands in for a product photo that could not load (usually no
/// connection on a first launch, when the Shop shows the products that came
/// with the app): the brand mark and a plain reason, not an empty tile.
class _OfflinePhoto extends StatelessWidget {
  const _OfflinePhoto();

  @override
  Widget build(BuildContext context) => Center(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MghMark(size: 40),
          const SizedBox(height: 8),
          Text(
            'Photo shows when you’re online',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: const Color(0xFF5C636B),
              fontSize: 13,
              fontWeight: FontWeight.w500,
              fontFamily: Theme.of(context).textTheme.bodySmall?.fontFamily,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Small, quiet label that sits on a photo tile or beside a price.
class _Tag extends StatelessWidget {
  const _Tag(this.label, {required this.background});
  final String label;
  final Color background;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: 3),
      child: Text(
        label,
        maxLines: 1,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: BrandColors.white, fontSize: 12, height: 1.25),
      ),
    ),
  );
}

/// "Save 20%". `onLight` is for use over a white photo tile (dark chip); on the
/// dark canvas it becomes a tonal chip instead.
class SaleBadge extends StatelessWidget {
  const SaleBadge(this.percent, {super.key, this.onLight = true});
  final int percent;
  final bool onLight;

  @override
  Widget build(BuildContext context) => _Tag(
    'Save $percent%',
    background: onLight ? BrandColors.charcoal : BrandColors.surfaceHigh,
  );
}

/// Price in one calm line: "From" for multi-variant products, and a muted
/// strike-through for the previous price when on sale.
class PriceLine extends StatelessWidget {
  const PriceLine(this.product, {super.key, this.large = false});
  final Product product;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final v = product.hasVariants
        ? product.variants.reduce((a, b) => a.price <= b.price ? a : b)
        : product.firstVariant;
    final price = money(v.price);
    final was = v.onSale ? money(v.compareAt!) : null;
    final small = large ? 17.0 : 13.0;

    return Semantics(
      label: [
        if (product.hasVariants) 'From',
        price,
        if (was != null) 'was $was',
      ].join(' '),
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          children: [
            if (product.hasVariants)
              TextSpan(
                text: 'From ',
                style: TextStyle(color: BrandColors.muted, fontSize: small),
              ),
            TextSpan(
              text: price,
              style: TextStyle(
                color: BrandColors.white,
                fontSize: large ? 28 : 15,
                fontWeight: large ? FontWeight.w700 : FontWeight.w600,
                letterSpacing: large ? -0.4 : 0,
                fontFeatures: AppTheme.tabular,
              ),
            ),
            if (was != null) ...[
              const TextSpan(text: '  '),
              TextSpan(
                text: was,
                style: TextStyle(
                  color: BrandColors.muted,
                  fontSize: small,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: BrandColors.muted,
                  fontFeatures: AppTheme.tabular,
                ),
              ),
            ],
          ],
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// Wraps a tappable tile: a small press-down scale, a haptic tick, and a
/// single "button" announcement made from everything inside it.
class TapScale extends StatefulWidget {
  const TapScale({
    super.key,
    required this.onTap,
    required this.child,
    this.pressedScale = 0.97,
  });
  final VoidCallback onTap;
  final Widget child;
  final double pressedScale;

  @override
  State<TapScale> createState() => _TapScaleState();
}

class _TapScaleState extends State<TapScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final pressed = _down && !Motion.reduced(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _set(true),
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          onTap: () {
            Haptics.tap();
            widget.onTap();
          },
          child: AnimatedScale(
            scale: pressed ? widget.pressedScale : 1,
            duration: Motion.quick,
            curve: Curves.easeOut,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Grid tile: photo on white, title (two lines at most), price. No card chrome.
class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product, required this.onTap});
  final Product product;
  final VoidCallback onTap;

  static const _titleSize = 14.0;
  static const _titleHeight = 1.3;

  @override
  Widget build(BuildContext context) {
    final off = product.discountPercent;
    // Reserve two lines so prices line up across a row at any text size.
    final twoLines =
        MediaQuery.textScalerOf(context).scale(_titleSize) * _titleHeight * 2;
    return TapScale(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Hero(
                  tag: 'product-${product.id}',
                  child: ProductImage(
                    image: product.image,
                    px: 480,
                    radius: 18,
                  ),
                ),
                if (!product.available)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                if (!product.available)
                  const Positioned(
                    left: 10,
                    top: 10,
                    child: _Tag('Sold out', background: BrandColors.charcoal),
                  )
                else if (off != null)
                  Positioned(left: 10, top: 10, child: SaleBadge(off)),
              ],
            ),
          ),
          const SizedBox(height: Space.m),
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: twoLines),
            child: Text(
              product.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontSize: _titleSize,
                height: _titleHeight,
                color: BrandColors.lightGrey,
              ),
            ),
          ),
          const SizedBox(height: Space.xs),
          PriceLine(product),
        ],
      ),
    );
  }
}

/// Two-column product grid. Rows size themselves, so nothing can overflow at
/// large text sizes or on a narrow screen.
class SliverProductGrid extends StatelessWidget {
  const SliverProductGrid({
    super.key,
    required this.products,
    required this.onOpen,
    this.keyPrefix = '',
  });
  final List<Product> products;
  final void Function(Product product, String heroTag) onOpen;

  /// Changes when the list is re-filtered, so tiles ease in again.
  final String keyPrefix;

  Widget _cell(int i) {
    final p = products[i];
    return Reveal(
      key: ValueKey('$keyPrefix-${p.id}'),
      index: i % 4,
      step: const Duration(milliseconds: 50),
      offset: const Offset(0, 12),
      child: ProductCard(product: p, onTap: () => onOpen(p, 'product-${p.id}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SliverList.separated(
      itemCount: (products.length + 1) ~/ 2,
      separatorBuilder: (_, _) => const SizedBox(height: Space.xl),
      itemBuilder: (_, row) {
        final a = row * 2;
        final b = a + 1;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _cell(a)),
            const SizedBox(width: Space.l),
            Expanded(
              child: b < products.length ? _cell(b) : const SizedBox.shrink(),
            ),
          ],
        );
      },
    );
  }
}

class ProductGridSkeleton extends StatelessWidget {
  const ProductGridSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var row = 0; row < 2; row++) ...[
        if (row > 0) const SizedBox(height: Space.xl),
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _SkeletonCell()),
            SizedBox(width: Space.l),
            Expanded(child: _SkeletonCell()),
          ],
        ),
      ],
    ],
  );
}

class _SkeletonCell extends StatelessWidget {
  const _SkeletonCell();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AspectRatio(
        aspectRatio: 1,
        child: Shimmer(radius: 18, height: double.infinity),
      ),
      SizedBox(height: Space.m),
      FractionallySizedBox(widthFactor: 0.85, child: Shimmer(height: 12)),
      SizedBox(height: Space.s),
      FractionallySizedBox(widthFactor: 0.4, child: Shimmer(height: 14)),
    ],
  );
}

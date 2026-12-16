import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../shop/product.dart';
import '../motion/motion.dart';
import '../widgets/haptics.dart';
import 'product_widgets.dart';

const _titleSize = 16.0;
const _priceSize = 15.0;
const _titleHeight = 1.3;

/// The flagship products, one large photo at a time. The photo drifts a few
/// pixels against the swipe; there is no auto-advance and nothing loops.
class FeaturedCarousel extends StatefulWidget {
  const FeaturedCarousel({
    super.key,
    required this.products,
    required this.onOpen,
  });
  final List<Product> products;
  final void Function(Product product, String heroTag) onOpen;

  @override
  State<FeaturedCarousel> createState() => _FeaturedCarouselState();
}

class _FeaturedCarouselState extends State<FeaturedCarousel> {
  final _controller = PageController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _page => _controller.hasClients ? (_controller.page ?? 0) : 0;

  @override
  Widget build(BuildContext context) {
    final n = widget.products.length;
    final reduced = Motion.reduced(context);
    final scaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(
      builder: (context, box) {
        // Photo tile is slightly shorter than wide; the text below it is one
        // title line and a price, sized for the user's text scale. The tile
        // absorbs any difference, so nothing can overflow.
        final tile = (box.maxWidth - Space.screen * 2) * 0.88;
        final text =
            Space.m +
            scaler.scale(_titleSize) * _titleHeight +
            Space.xs +
            scaler.scale(_priceSize) * 1.4;

        return Column(
          children: [
            SizedBox(
              height: tile + text,
              child: PageView.builder(
                controller: _controller,
                itemCount: n,
                onPageChanged: (_) => Haptics.select(),
                itemBuilder: (_, i) => AnimatedBuilder(
                  animation: _controller,
                  builder: (_, _) {
                    final d = reduced ? 0.0 : (_page - i).clamp(-1.0, 1.0);
                    return Opacity(
                      opacity: 1 - 0.5 * d.abs(),
                      child: _Slide(
                        product: widget.products[i],
                        parallax: d,
                        onTap: () => widget.onOpen(
                          widget.products[i],
                          'feat-${widget.products[i].id}',
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            if (n > 1) ...[
              const SizedBox(height: Space.m),
              ListenableBuilder(
                listenable: _controller,
                builder: (_, _) {
                  final now = _page.round().clamp(0, n - 1);
                  return Semantics(
                    label: 'Featured product ${now + 1} of $n',
                    excludeSemantics: true,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < n; i++)
                          AnimatedContainer(
                            duration: reduced ? Duration.zero : Motion.base,
                            curve: Motion.enter,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == now ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: i == now
                                  ? BrandColors.yellow
                                  : BrandColors.surfaceHigh,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Slide extends StatelessWidget {
  const _Slide({
    required this.product,
    required this.parallax,
    required this.onTap,
  });
  final Product product;
  final double parallax;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final off = product.discountPercent;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.screen),
      child: TapScale(
        onTap: onTap,
        pressedScale: 0.985,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(
                    tag: 'feat-${product.id}',
                    child: ProductImage(
                      image: product.image,
                      px: 800,
                      radius: 28,
                      parallax: parallax,
                      padding: const EdgeInsets.all(Space.xl),
                    ),
                  ),
                  if (off != null)
                    Positioned(left: 14, top: 14, child: SaleBadge(off)),
                ],
              ),
            ),
            const SizedBox(height: Space.m),
            Text(
              product.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: BrandColors.white, height: _titleHeight),
            ),
            const SizedBox(height: Space.xs),
            PriceLine(product),
          ],
        ),
      ),
    );
  }
}

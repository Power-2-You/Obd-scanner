import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../shop/product.dart';
import '../../shop/shop_controller.dart';
import '../widgets/design_system.dart';
import 'product_widgets.dart';

class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({
    super.key,
    required this.product,
    required this.heroTag,
    this.placement = 'shop',
  });
  final Product product;
  final String heroTag;
  final String placement;

  static Future<void> open(
    BuildContext context,
    Product p, {
    required String heroTag,
    String placement = 'shop',
  }) {
    context.read<ShopController>().telemetry.count('product.view', {
      'handle': p.handle,
      'placement': placement,
    });
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 480),
        reverseTransitionDuration: const Duration(milliseconds: 360),
        pageBuilder: (_, _, _) => ProductDetailScreen(
          product: p,
          heroTag: heroTag,
          placement: placement,
        ),
        transitionsBuilder: (_, a, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  late ProductVariant _variant = widget.product.variants.firstWhere(
    (v) => v.available,
    orElse: () => widget.product.firstVariant,
  );
  final _gallery = PageController();
  int _img = 0;
  bool _expanded = false;

  Product get p => widget.product;

  @override
  void dispose() {
    _gallery.dispose();
    super.dispose();
  }

  Future<void> _buy() async {
    Haptics.success();
    final shop = context.read<ShopController>();
    final messenger = ScaffoldMessenger.of(context);
    // A product from the copy that ships with the app goes to its page on the
    // website, which shows the current price and stock: its variant may no
    // longer exist, so a straight-to-cart link could fail.
    final ok = p.bundled
        ? await shop.openProduct(p, placement: widget.placement)
        : await shop.buy(p, _variant, placement: widget.placement);
    if (!ok) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open the browser. Visit mygaragehero.com to order.',
          ),
        ),
      );
    }
  }

  Future<void> _share(BuildContext ctx) async {
    final box = ctx.findRenderObject() as RenderBox?;
    final shop = context.read<ShopController>();
    final messenger = ScaffoldMessenger.maybeOf(ctx);
    shop.telemetry.count('product.shared', {'handle': p.handle});
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: '${p.title} – ${shop.productUri(p, placement: 'share')}',
          sharePositionOrigin: box == null || !box.hasSize
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Could not open sharing. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.read<ShopController>();
    final images = p.images.isEmpty ? <ShopImage?>[null] : p.images;
    final long = p.description.length > 260;
    final reduced = Motion.reduced(context);
    final text = Theme.of(context).textTheme;
    // At large text sizes the payment note moves from the pinned bar into
    // the page, so the bar never crowds out the product.
    final noteInBar = MediaQuery.textScalerOf(context).scale(1) <= 1.3;

    return Scaffold(
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.m,
                vertical: Space.xs,
              ),
              child: Row(
                children: [
                  _RoundButton(
                    icon: Icons.arrow_back_ios_new_rounded,
                    label: 'Back',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  const MghMark(size: 26, tone: LogoTone.white),
                  const Spacer(),
                  Builder(
                    builder: (ctx) => _RoundButton(
                      icon: Icons.ios_share_rounded,
                      label: 'Share',
                      onTap: () => _share(ctx),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: Space.s, bottom: Space.xl),
              children: [
                _gallerySection(images),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.screen,
                    Space.xl,
                    Space.screen,
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Reveal(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (productTypeLabel(p.type) case final type?) ...[
                              Text(
                                type,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.labelMedium,
                              ),
                              const SizedBox(height: Space.xs),
                            ],
                            Semantics(
                              header: true,
                              child: Text(p.title, style: text.headlineSmall),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: Space.m),
                      Reveal(index: 1, child: _price(reduced)),
                      if (p.bundled) ...[
                        const SizedBox(height: Space.m),
                        const InfoNote(
                          text:
                              'This price is from when the app was made and '
                              'may have changed. Our website shows the current '
                              'price before you pay.',
                          icon: Icons.info_outline,
                        ),
                      ],
                      if (p.hasVariants) ...[
                        const SizedBox(height: Space.l),
                        Wrap(
                          spacing: Space.s,
                          runSpacing: Space.s,
                          children: [
                            for (final v in p.variants)
                              _VariantChip(
                                label: v.title,
                                selected: v.id == _variant.id,
                                enabled: v.available,
                                onTap: () {
                                  Haptics.select();
                                  setState(() => _variant = v);
                                },
                              ),
                          ],
                        ),
                      ],
                      if (p.description.isNotEmpty) ...[
                        const SizedBox(height: Space.xl),
                        Reveal(index: 2, child: _description(long, reduced)),
                      ],
                      if (p.bullets.isNotEmpty) ...[
                        const SectionTitle(
                          'Highlights',
                          padding: EdgeInsets.fromLTRB(
                            0,
                            Space.section,
                            0,
                            Space.s,
                          ),
                        ),
                        Reveal(
                          index: 3,
                          child: Column(
                            children: [
                              for (final b in p.bullets)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Padding(
                                        padding: EdgeInsets.only(top: 2),
                                        child: Icon(
                                          Icons.check_rounded,
                                          size: 18,
                                          color: BrandColors.muted,
                                        ),
                                      ),
                                      const SizedBox(width: Space.m),
                                      Expanded(
                                        child: Text(
                                          b,
                                          style: text.bodyMedium?.copyWith(
                                            color: BrandColors.lightGrey,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: Space.l),
                      TextButton.icon(
                        onPressed: () =>
                            shop.openProduct(p, placement: widget.placement),
                        style: _quietLink(context).copyWith(
                          foregroundColor: const WidgetStatePropertyAll(
                            BrandColors.muted,
                          ),
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: const Text('View full page on the website'),
                      ),
                      if (!noteInBar && _variant.available) ...[
                        const SizedBox(height: Space.m),
                        const _PaymentNote(),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          _BuyBar(
            variant: _variant,
            onBuy: _variant.available ? _buy : null,
            showNote: noteInBar,
            showPrice: !p.bundled,
          ),
        ],
      ),
    );
  }

  /// Square white tile with the product photos; dots sit below it.
  Widget _gallerySection(List<ShopImage?> images) {
    return Column(
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final side = box.maxWidth - Space.screen * 2;
            return SizedBox(
              height: side,
              child: Padding(
                // Pages carry 6pt each side, so photos have a gap when swiped.
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.screen - 6,
                ),
                child: PageView.builder(
                  controller: _gallery,
                  itemCount: images.length,
                  onPageChanged: (i) {
                    Haptics.select();
                    setState(() => _img = i);
                  },
                  itemBuilder: (_, i) {
                    final img = ProductImage(
                      image: images[i],
                      px: 900,
                      radius: 28,
                      padding: const EdgeInsets.all(Space.xl),
                      semanticLabel: images.length > 1
                          ? '${p.title}, photo ${i + 1} of ${images.length}'
                          : p.title,
                    );
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: i == 0
                          ? Hero(tag: widget.heroTag, child: img)
                          : img,
                    );
                  },
                ),
              ),
            );
          },
        ),
        if (images.length > 1) ...[
          const SizedBox(height: Space.m),
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < images.length; i++)
                  AnimatedContainer(
                    duration: Motion.reduced(context)
                        ? Duration.zero
                        : Motion.base,
                    curve: Motion.enter,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _img ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _img
                          ? BrandColors.yellow
                          : BrandColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Description, clamped to five lines until "Read more".
  Widget _description(bool long, bool reduced) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          p.description,
          maxLines: _expanded || !long ? null : 5,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: BrandColors.muted, height: 1.55),
        ),
        if (long)
          TextButton(
            onPressed: () => setState(() => _expanded = !_expanded),
            style: _quietLink(context),
            child: Text(_expanded ? 'Show less' : 'Read more'),
          ),
      ],
    );
    // AnimatedSize cannot run with a zero duration, so under Reduce Motion the
    // text simply expands.
    return reduced
        ? body
        : AnimatedSize(
            duration: Motion.base,
            curve: Motion.enter,
            alignment: Alignment.topCenter,
            child: body,
          );
  }

  /// Price for the chosen variant: AUD, with the previous price struck through
  /// and a small badge when it is on sale.
  Widget _price(bool reduced) {
    final v = _variant;
    final was = v.onSale ? money(v.compareAt!) : null;
    final percent = v.onSale ? ((1 - v.price / v.compareAt!) * 100).round() : 0;
    return Wrap(
      spacing: Space.m,
      runSpacing: Space.s,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        AnimatedSwitcher(
          duration: reduced ? Duration.zero : Motion.base,
          child: Semantics(
            key: ValueKey(v.id),
            label: [
              'Price ${money(v.price)} Australian dollars',
              if (was != null) 'was $was',
            ].join(', '),
            excludeSemantics: true,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: money(v.price),
                    style: Theme.of(context).textTheme.numeral(
                      30,
                      weight: FontWeight.w700,
                      color: BrandColors.white,
                    ),
                  ),
                  if (was != null) ...[
                    const TextSpan(text: '  '),
                    TextSpan(
                      text: was,
                      style: TextStyle(
                        color: BrandColors.muted,
                        fontSize: 17,
                        decoration: TextDecoration.lineThrough,
                        decorationColor: BrandColors.muted,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                  ],
                  TextSpan(
                    text: '  AUD',
                    style: Theme.of(context).textTheme.unit(12),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (percent > 0) SaleBadge(percent, onLight: false),
      ],
    );
  }

  static ButtonStyle _quietLink(BuildContext context) => TextButton.styleFrom(
    foregroundColor: BrandColors.white,
    padding: EdgeInsets.zero,
    minimumSize: const Size(44, 44),
    alignment: Alignment.centerLeft,
    textStyle: Theme.of(context).textTheme.labelLarge
        ?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
  );
}

/// Sticky bar: the one gold action on the screen, and the payment promise.
/// It sits on the sheet surface with a lit top edge, like the app's sheets.
class _BuyBar extends StatelessWidget {
  const _BuyBar({
    required this.variant,
    required this.onBuy,
    required this.showNote,
    this.showPrice = true,
  });
  final ProductVariant variant;
  final VoidCallback? onBuy;

  /// The payment note sits here unless large text moved it into the page.
  final bool showNote;

  /// Off for a product from the copy that ships with the app: the button
  /// would state a price that may no longer be right. It then names no web
  /// address either, so at large text sizes it never breaks mid-word.
  final bool showPrice;

  static const _top = BorderRadius.vertical(top: Radius.circular(Radii.sheet));

  @override
  Widget build(BuildContext context) {
    return Reveal(
      index: 3,
      offset: const Offset(0, 24),
      child: CustomPaint(
        foregroundPainter: const LitEdgePainter(
          borderRadius: _top,
          color: BrandColors.litEdgeStrong,
          fade: 28,
        ),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(
            Space.screen,
            Space.l,
            Space.screen,
            Space.m + MediaQuery.paddingOf(context).bottom,
          ),
          decoration: const BoxDecoration(
            color: BrandColors.sheet,
            borderRadius: _top,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                onPressed: onBuy,
                child: Text(
                  !variant.available
                      ? 'Sold out'
                      : showPrice
                      ? 'Buy on mygaragehero.com · ${money(variant.price)}'
                      : 'Buy on our website',
                  textAlign: TextAlign.center,
                ),
              ),
              if (variant.available && showNote) ...[
                const SizedBox(height: Space.s),
                const _PaymentNote(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The promise that payment happens on the website, never in the app.
class _PaymentNote extends StatelessWidget {
  const _PaymentNote();

  @override
  Widget build(BuildContext context) => Text.rich(
    const TextSpan(
      children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: EdgeInsets.only(right: Space.xs + 2),
            child: Icon(
              Icons.lock_outline_rounded,
              size: 14,
              color: BrandColors.muted,
            ),
          ),
        ),
        TextSpan(
          text:
              'You check out securely on our website. '
              'This app never sees your payment details.',
        ),
      ],
    ),
    textAlign: TextAlign.center,
    style: Theme.of(context).textTheme.bodySmall,
  );
}

/// An option chip like the app's filter chips: gold when chosen, raised with a
/// lit edge otherwise, struck through when sold out.
class _VariantChip extends StatelessWidget {
  const _VariantChip({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = !enabled
        ? BrandColors.muted
        : selected
        ? BrandColors.charcoal
        : BrandColors.lightGrey;
    final r = BorderRadius.circular(Radii.control);
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: enabled ? label : '$label, sold out',
      excludeSemantics: true,
      child: Pressable(
        onTap: enabled ? onTap : null,
        haptic: false,
        pressedScale: 0.95,
        borderRadius: r,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: CustomPaint(
            foregroundPainter: selected
                ? null
                : LitEdgePainter(borderRadius: r, fade: 20),
            child: AnimatedContainer(
              duration: Motion.of(context, Motion.quick),
              decoration: BoxDecoration(
                color: selected ? BrandColors.yellow : null,
                gradient: selected ? null : Surfaces.raised,
                borderRadius: r,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: Space.l,
                vertical: Space.m,
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: fg,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  decoration: enabled ? null : TextDecoration.lineThrough,
                  decorationColor: fg,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  static const _round = BorderRadius.all(Radius.circular(22));

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      pressedScale: 0.92,
      borderRadius: _round,
      child: SizedBox.square(
        dimension: 44,
        child: CustomPaint(
          foregroundPainter: const LitEdgePainter(
            borderRadius: _round,
            fade: 18,
          ),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: Surfaces.raised,
              borderRadius: _round,
            ),
            child: Icon(icon, size: 18, color: BrandColors.white),
          ),
        ),
      ),
    ),
  );
}

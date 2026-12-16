import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/pids.dart';
import '../../shop/product.dart';
import '../../shop/shop_controller.dart';
import '../account/account_screen.dart';
import '../customer/profile_nudge.dart';
import '../widgets/design_system.dart';
import 'featured_carousel.dart';
import 'product_detail_screen.dart';
import 'product_widgets.dart';

class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  bool _searching = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(Product p, String tag, {String placement = 'shop'}) {
    ProductDetailScreen.open(context, p, heroTag: tag, placement: placement);
  }

  /// The one suggestion the car's own current readings justify, if any.
  static ShopPick? _pickFor(ShopController shop, LiveDataController live) {
    final picks = shop.recommend(
      // A product suggestion based on battery health must rest on a current
      // reading, not on the last number the scanner happened to give.
      batteryV: live.freshValue(Pids.moduleVoltage) ?? live.freshAdapterVoltage,
      rpm: live.freshValue(Pids.rpm),
    );
    return picks.isEmpty ? null : picks.first;
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopController>();
    // This tab stays mounted behind the others, so it watches only what it
    // shows: whether a real car is connected, and the suggestion itself –
    // not every reading, which arrive twice per polling cycle.
    final realCar = context.select<ConnectionController, bool>(
      (c) => c.isReady && !c.isSimulated,
    );
    final pick = context.select<LiveDataController, ShopPick?>(
      (live) => realCar ? _pickFor(shop, live) : null,
    );

    final visible = shop.visible;
    final firstLoad = shop.loading && !shop.hasProducts;
    final showFeatured =
        shop.featured.isNotEmpty &&
        shop.query.isEmpty &&
        shop.category == ShopCategory.all;
    final hasLead = showFeatured || pick != null;
    final reduced = Motion.reduced(context);
    // The tab bar floats over the page (the Scaffold extends its body under
    // it), so the end of the list keeps clear of it.
    final bottomBar = MediaQuery.paddingOf(context).bottom;
    final searchField = _searching
        ? Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.m,
              Space.screen,
              0,
            ),
            child: TextField(
              controller: _search,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: shop.setQuery,
              decoration: const InputDecoration(
                hintText: 'Search products',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          )
        : const SizedBox(width: double.infinity);

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: BrandColors.yellow,
        backgroundColor: BrandColors.surfaceRaised,
        onRefresh: () => shop.refresh(force: true),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: TabHeader.margin,
              sliver: SliverToBoxAdapter(
                child: TabHeader(
                  title: 'Shop',
                  // Under the title at full width, so the web address never
                  // breaks at large text sizes.
                  subtitle: 'Genuine gear from mygaragehero.com',
                  actions: [
                    IconButton(
                      tooltip: _searching ? 'Close search' : 'Search',
                      color: BrandColors.muted,
                      onPressed: () => setState(() {
                        _searching = !_searching;
                        if (!_searching) {
                          _search.clear();
                          shop.setQuery('');
                        }
                      }),
                      icon: Icon(
                        _searching ? Icons.close_rounded : Icons.search_rounded,
                      ),
                    ),
                    const AccountButton(),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              // AnimatedSize cannot run with a zero duration, so under Reduce
              // Motion the field simply appears.
              child: reduced
                  ? searchField
                  : AnimatedSize(
                      duration: Motion.base,
                      curve: Motion.enter,
                      alignment: Alignment.topCenter,
                      child: searchField,
                    ),
            ),
            if (firstLoad)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  Space.screen,
                  Space.xl,
                  Space.screen,
                  Space.xxl + bottomBar,
                ),
                sliver: const SliverToBoxAdapter(child: ProductGridSkeleton()),
              )
            else if (!shop.hasProducts)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.only(bottom: bottomBar),
                  child: Center(
                    child: EmptyState(
                      icon: Icons.storefront_outlined,
                      title: 'The shop is taking a breather',
                      message: shop.error ?? 'Pull down to try again.',
                      action: FilledButton.icon(
                        onPressed: () => shop.refresh(force: true),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Try again'),
                      ),
                    ),
                  ),
                ),
              )
            else ...[
              // Above every price, so it is read first: these are not the
              // store's prices right now.
              if (shop.stale)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.screen,
                    Space.l,
                    Space.screen,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: InfoNote(
                      text: shop.bundled
                          ? 'We can’t reach mygaragehero.com right now, so '
                                'these are the products that came with the '
                                'app. Prices may have changed – our website '
                                'shows the current price before you buy. '
                                'Pull down to try again.'
                          : 'Showing the catalogue saved on your phone. '
                                'Prices refresh when the store is reachable.',
                      icon: Icons.cloud_off_outlined,
                    ),
                  ),
                ),
              if (showFeatured)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: Space.xl),
                    child: Reveal(
                      index: 1,
                      child: FeaturedCarousel(
                        products: shop.featured,
                        onOpen: (p, tag) =>
                            _open(p, tag, placement: 'featured'),
                      ),
                    ),
                  ),
                ),
              if (pick != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.screen,
                    Space.xl,
                    Space.screen,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Reveal(
                      index: 2,
                      child: _ForYourCar(
                        pick: pick,
                        onTap: () => _open(
                          pick.product,
                          'pick-${pick.product.id}',
                          placement: 'for_your_car',
                        ),
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(
                    top: hasLead ? Space.section : Space.l,
                  ),
                  child: Reveal(index: 3, child: _CategoryBar(shop: shop)),
                ),
              ),
              if (visible.isEmpty)
                const SliverToBoxAdapter(
                  child: EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'Nothing matches',
                    message: 'Try a different search or category.',
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.screen,
                    Space.l,
                    Space.screen,
                    0,
                  ),
                  sliver: SliverProductGrid(
                    products: visible,
                    keyPrefix: shop.category.name,
                    onOpen: _open,
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  Space.screen,
                  Space.xxl,
                  Space.screen,
                  Space.xxl + bottomBar,
                ),
                sliver: SliverToBoxAdapter(child: _Footer(shop: shop)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The categories as the app's filter chips: one row that scrolls edge to
/// edge, the chosen category in gold.
class _CategoryBar extends StatelessWidget {
  const _CategoryBar({required this.shop});
  final ShopController shop;

  @override
  Widget build(BuildContext context) {
    return FilterChips<ShopCategory>(
      selected: shop.category,
      onSelected: shop.setCategory,
      options: [for (final c in ShopCategory.values) FilterOption(c, c.label)],
    );
  }
}

/// One suggestion, shown only when the car's own readings justify it – the
/// screen's emphasis card, because it is about your car.
class _ForYourCar extends StatelessWidget {
  const _ForYourCar({required this.pick, required this.onTap});
  final ShopPick pick;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: MghCard(
          tone: CardTone.emphasis,
          onTap: onTap,
          padding: const EdgeInsets.all(Space.m),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 76,
                child: Hero(
                  tag: 'pick-${pick.product.id}',
                  child: ProductImage(
                    image: pick.product.image,
                    px: 240,
                    radius: Radii.control,
                    padding: const EdgeInsets.all(6),
                  ),
                ),
              ),
              const SizedBox(width: Space.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.battery_charging_full_rounded,
                          size: 15,
                          color: BrandColors.muted,
                        ),
                        const SizedBox(width: Space.xs),
                        Flexible(
                          child: Text(
                            'For your car',
                            style: text.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      pick.product.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(
                        color: BrandColors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pick.reason,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: BrandColors.faint),
            ],
          ),
        ),
      ),
    );
  }
}

/// Email sign-up, the official lockup, a quiet link to the website and the
/// payment-safety note.
class _Footer extends StatelessWidget {
  const _Footer({required this.shop});
  final ShopController shop;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const EmailCaptureCard(source: 'shop'),
        const SizedBox(height: Space.xl),
        const MghLockup(width: 104),
        const SizedBox(height: Space.s),
        TextButton.icon(
          onPressed: () {
            Haptics.tap();
            shop.openStore();
          },
          style: TextButton.styleFrom(
            foregroundColor: BrandColors.lightGrey,
            minimumSize: const Size(44, 44),
          ),
          icon: const Icon(Icons.open_in_new_rounded, size: 16),
          label: const Text(
            'Browse everything at mygaragehero.com',
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(
          'Prices in AUD. You check out securely on our website – '
          'the app never handles payment details.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

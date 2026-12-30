import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/privacy/consent_repository.dart';
import '../widgets/design_system.dart';
import '../../customer/customer_models.dart';
import '../../customer/customer_repository.dart';
import '../../shop/product.dart';
import '../../shop/shop_controller.dart';
import '../shop/product_widgets.dart';
import 'customer_widgets.dart';

/// Add a product you own, or edit one already on your list.
///
/// Only the product itself is needed. Serial number, purchase date, where it
/// was bought and the order number are all optional.
///
/// It is called registering only when the product reaches My Garage Hero
/// (signed in with account backup on, see [productsReachUs]). Otherwise the
/// details are saved on this phone, and the screen says exactly that.
class RegisterProductScreen extends StatefulWidget {
  const RegisterProductScreen({
    super.key,
    this.product,
    this.scanner = false,
    this.source = 'profile',
  });

  /// Set to edit (or remove) a product that is already on the list.
  final OwnedProduct? product;

  /// Starts with the scanner chosen.
  final bool scanner;

  /// Where the person came from (`profile`, `settings`). Goes into the
  /// non-personal product.registered counter.
  final String source;

  static Future<void> open(
    BuildContext context, {
    OwnedProduct? product,
    String source = 'profile',
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => RegisterProductScreen(product: product, source: source),
    ),
  );

  /// The scanner's own details: the entry already on the list to change, or a
  /// new one with the scanner chosen.
  static Future<void> openScanner(BuildContext context) {
    final saved = readOptional<CustomerRepository>(context)?.products
        .where((p) => p.productName == scannerProductName)
        .firstOrNull;
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RegisterProductScreen(
          product: saved,
          scanner: true,
          source: 'settings',
        ),
      ),
    );
  }

  @override
  State<RegisterProductScreen> createState() => _RegisterProductScreenState();
}

enum _Pick { none, scanner, catalogue, other }

class _RegisterProductScreenState extends State<RegisterProductScreen> {
  static final _dateFormat = DateFormat('d MMM yyyy');

  final _name = TextEditingController();
  final _serial = TextEditingController();
  final _order = TextEditingController();
  final _nameFocus = FocusNode();
  final _productKey = GlobalKey();

  _Pick _pick = _Pick.none;
  Product? _catalogueProduct;
  DateTime? _bought;
  PurchaseSource? _from;
  bool _busy = false;
  String? _problem;

  /// Set when "Save product" was tapped before a product was chosen.
  String? _missing;

  /// The name box is on screen (Other is chosen, or there is no catalogue).
  bool _nameShown = false;
  _Outcome? _outcome;

  bool get _editing => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    final shop = readOptional<ShopController>(context);
    if (shop != null && !shop.hasProducts) shop.start();
    if (p == null) {
      if (widget.scanner) _pick = _Pick.scanner;
      return;
    }
    _serial.text = p.serialNumber ?? '';
    _order.text = p.orderNumber ?? '';
    _bought = p.purchaseDate;
    _from = p.purchasedFrom;
    final handle = p.productHandle;
    final fromShop = handle == null ? null : shop?.byHandle(handle);
    if (fromShop != null) {
      _pick = _Pick.catalogue;
      _catalogueProduct = fromShop;
    } else if (p.productName == scannerProductName) {
      _pick = _Pick.scanner;
    } else {
      _pick = _Pick.other;
      _name.text = p.productName;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _serial.dispose();
    _order.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  /// Everything in the shop that can be owned (not spare parts), best-sellers
  /// first.
  List<Product> _catalogue(ShopController? shop) {
    if (shop == null) return const [];
    final featured = shop.featured;
    return [
      ...featured,
      for (final p in shop.products)
        if (!p.isSpare && !featured.contains(p)) p,
    ];
  }

  String? get _resolvedName => switch (_pick) {
    _Pick.scanner => scannerProductName,
    _Pick.catalogue => _catalogueProduct?.title,
    _Pick.other => _name.text.trim().isEmpty ? null : _name.text.trim(),
    _Pick.none => null,
  };

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = await showDatePicker(
      context: context,
      initialDate: _bought ?? today,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    if (d != null && mounted) setState(() => _bought = d);
  }

  String? _optional(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  /// Chooses [pick] and drops any "choose a product" reminder.
  void _choose(_Pick pick, {Product? product}) => setState(() {
    _pick = pick;
    _catalogueProduct = product ?? _catalogueProduct;
    _missing = null;
  });

  /// Tapped with no product chosen: say what is missing, right where it is,
  /// and take the person to it.
  void _explainMissingProduct() {
    Haptics.warn();
    if (_nameShown) {
      setState(() => _missing = 'Enter the name of your product to continue.');
      _nameFocus.requestFocus();
      return;
    }
    setState(
      () => _missing =
          'Choose the product you own, or choose Other and type its name.',
    );
    final box = _productKey.currentContext;
    if (box != null) {
      Scrollable.ensureVisible(
        box,
        duration: Motion.reduced(context) ? Duration.zero : Motion.quick,
        alignment: 0.1,
      );
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    final name = _resolvedName;
    if (name == null) {
      _explainMissingProduct();
      return;
    }
    final repo = context.read<CustomerRepository>();
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _problem = null;
    });
    final handle = _pick == _Pick.catalogue ? _catalogueProduct?.handle : null;
    final editing = widget.product;
    _Outcome? outcome;
    String? problem;
    if (editing == null) {
      final before = {for (final p in repo.products) p.id};
      final saved = await repo.registerProduct(
        productName: name,
        productHandle: handle,
        serialNumber: _optional(_serial),
        purchaseDate: _bought,
        purchasedFrom: _from ?? PurchaseSource.other,
        orderNumber: _optional(_order),
        source: widget.source,
      );
      if (saved != null) {
        outcome = _Outcome(
          name: saved.productName,
          alreadyOnFile: before.contains(saved.id),
        );
      } else if (repo.products.length >= CustomerRepository.maxProducts) {
        problem =
            'You have reached the limit of ${CustomerRepository.maxProducts} '
            'products. Remove one to add another.';
      } else {
        problem = 'Enter a product name to continue.';
      }
    } else {
      final ok = await repo.updateProduct(
        editing.copyWith(
          productName: name,
          productHandle: handle,
          serialNumber: _optional(_serial),
          purchaseDate: _bought,
          purchasedFrom: _from ?? PurchaseSource.other,
          orderNumber: _optional(_order),
        ),
      );
      if (ok) {
        outcome = _Outcome(name: name, saved: true);
      } else {
        problem = 'That could not be saved. Check the product name.';
      }
    }
    if (!mounted) return;
    if (outcome != null) Haptics.success();
    if (problem != null) Haptics.warn();
    setState(() {
      _busy = false;
      _outcome = outcome;
      _problem = problem;
    });
  }

  Future<void> _remove() async {
    final repo = context.read<CustomerRepository>();
    final navigator = Navigator.of(context);
    final id = widget.product!.id;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this product?'),
        content: const Text(
          'It is taken off your list on this phone, and off your account '
          'backup if that is on.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await repo.removeProduct(id);
    if (navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final outcome = _outcome;
    final reaches = productsReachUs(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _editing
              ? 'Edit product'
              : (reaches ? 'Register a product' : 'Add a product'),
        ),
      ),
      body: SafeArea(
        child: outcome != null
            ? _Confirmation(outcome: outcome, reaches: reaches)
            : _form(context, reaches: reaches),
      ),
    );
  }

  Widget _form(BuildContext context, {required bool reaches}) {
    final shop = watchOptional<ShopController>(context);
    final products = _catalogue(shop);
    final loading = shop != null && shop.loading && products.isEmpty;
    final repo = context.watch<CustomerRepository>();
    final consent = watchOptional<ConsentRepository>(context);
    final text = Theme.of(context).textTheme;
    _nameShown = _pick == _Pick.other || (products.isEmpty && !loading);

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(
        Space.screen,
        Space.s,
        Space.screen,
        Space.xxl,
      ),
      children: [
        Reveal(
          child: Text(
            _editing
                ? 'Change anything below. Only the product is needed.'
                : reaches
                ? 'Keep your purchase details on file. Only the product is '
                      'needed. Everything else is optional.'
                : 'Keep your purchase details on this phone. Only the '
                      'product is needed. Everything else is optional.',
            style: text.bodyMedium?.copyWith(color: AppColors.muted),
          ),
        ),
        const SectionHeader(title: 'Product'),
        SingleChildScrollView(
          key: _productKey,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Tile(
                title: scannerProductName,
                selected: _pick == _Pick.scanner,
                onTap: () => _choose(_Pick.scanner),
                child: const Center(child: ObdPort(width: 76)),
              ),
              if (loading)
                for (var i = 0; i < 2; i++)
                  const Padding(
                    padding: EdgeInsets.only(right: Space.m),
                    child: Shimmer(
                      width: _Tile.side,
                      height: _Tile.side,
                      radius: 16,
                    ),
                  ),
              for (final p in products)
                _Tile(
                  title: p.title,
                  selected:
                      _pick == _Pick.catalogue && _catalogueProduct?.id == p.id,
                  onTap: () => _choose(_Pick.catalogue, product: p),
                  child: ProductImage(
                    image: p.image,
                    radius: 16,
                    px: 240,
                    padding: const EdgeInsets.all(10),
                  ),
                ),
              _Tile(
                title: 'Other',
                selected: _pick == _Pick.other,
                onTap: () => _choose(_Pick.other),
                child: const Center(
                  child: Icon(
                    Icons.edit_outlined,
                    color: AppColors.muted,
                    size: 28,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_nameShown) ...[
          const SizedBox(height: Space.l),
          TextField(
            controller: _name,
            focusNode: _nameFocus,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            maxLength: CustomerValidation.maxProductName,
            onTapOutside: dismissKeyboard,
            onChanged: (_) => setState(() {
              if (_pick != _Pick.other) _pick = _Pick.other;
              _missing = null;
            }),
            decoration: const InputDecoration(
              labelText: 'Product name',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              hintText: 'What is it called?',
              counterText: '',
            ),
          ),
        ],
        if (_missing != null) ...[
          const SizedBox(height: Space.m),
          InfoNote(
            text: _missing!,
            icon: Icons.info_outline,
            color: AppColors.caution,
            live: true,
          ),
        ],
        const SectionHeader(title: 'Purchase details'),
        TextField(
          controller: _serial,
          onTapOutside: dismissKeyboard,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          maxLength: CustomerValidation.maxSerial,
          decoration: optionalField('Serial number').copyWith(counterText: ''),
        ),
        const SizedBox(height: Space.m),
        PickerField(
          label: 'Purchase date',
          value: _bought == null ? null : _dateFormat.format(_bought!),
          icon: Icons.calendar_today_outlined,
          onTap: _pickDate,
          onClear: () => setState(() => _bought = null),
        ),
        const SizedBox(height: Space.l),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: Space.s),
          child: Text('Where you bought it (optional)', style: text.bodySmall),
        ),
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          children: [
            for (final s in PurchaseSource.values)
              OptionChip(
                label: s.label,
                selected: _from == s,
                background: AppColors.surface,
                onTap: () => setState(() => _from = _from == s ? null : s),
              ),
          ],
        ),
        const SizedBox(height: Space.l),
        TextField(
          controller: _order,
          onTapOutside: dismissKeyboard,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          maxLength: CustomerValidation.maxOrderNumber,
          decoration: optionalField(
            'Order number',
            helper: 'On your order confirmation email.',
          ).copyWith(counterText: ''),
        ),
        const SizedBox(height: Space.xl),
        // Always available: tapped too early it says what is missing, instead
        // of sitting there greyed out with no reason.
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(
                  _editing
                      ? 'Save changes'
                      : (reaches ? 'Register product' : 'Save product'),
                ),
        ),
        if (_problem != null) ...[
          const SizedBox(height: Space.m),
          InfoNote(
            text: _problem!,
            icon: Icons.info_outline,
            color: AppColors.caution,
            live: true,
          ),
        ],
        const SizedBox(height: Space.m),
        Center(
          child: Text(
            storageNote(
              hasAccount: repo.hasAccount,
              backupOn: consent?.allows(ConsentKind.cloudBackup) ?? false,
            ),
            textAlign: TextAlign.center,
            style: text.bodySmall,
          ),
        ),
        if (_editing) ...[
          const SizedBox(height: Space.l),
          Center(
            child: TextButton(
              onPressed: _busy ? null : _remove,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.danger,
                minimumSize: const Size(44, 44),
              ),
              child: const Text('Remove this product'),
            ),
          ),
        ],
      ],
    );
  }
}

class _Outcome {
  const _Outcome({
    required this.name,
    this.alreadyOnFile = false,
    this.saved = false,
  });
  final String name;
  final bool alreadyOnFile;
  final bool saved;
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.title,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  static const side = 112.0;

  final String title;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: Space.m),
      child: Semantics(
        button: true,
        selected: selected,
        label: title,
        excludeSemantics: true,
        onTap: onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Haptics.select();
            onTap();
          },
          child: SizedBox(
            width: side,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: Motion.of(context, Motion.quick),
                  width: side,
                  height: side,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(19),
                    border: Border.all(
                      color: selected ? AppColors.accent : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: CustomPaint(
                    foregroundPainter: const HairlinePainter(
                      borderRadius: BorderRadius.all(Radius.circular(16)),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          color: AppColors.surfaceRaised,
                        ),
                        child: child,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Space.s),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    height: 1.3,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? AppColors.ink : AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Confirmation extends StatelessWidget {
  const _Confirmation({required this.outcome, required this.reaches});
  final _Outcome outcome;

  /// The product reached My Garage Hero, so it is registered; otherwise it
  /// is saved on this phone, and that is what this says.
  final bool reaches;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final String title;
    final String body;
    if (outcome.alreadyOnFile) {
      title = reaches ? 'Already on file' : 'Already saved';
      body =
          'That serial number is already on your list, so nothing was added.';
    } else if (outcome.saved) {
      title = 'Saved';
      body = '${outcome.name} is up to date.';
    } else if (reaches) {
      title = 'Registered';
      body =
          '${outcome.name} is on file. You can change or remove it any time '
          'in Settings, under Your details.';
    } else {
      title = 'Saved';
      body =
          '${outcome.name} is saved on this phone. You can change or remove it '
          'any time in Settings, under Your details.';
    }
    return CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.all(Space.screen),
            child: Column(
              children: [
                const Spacer(),
                const PopCheck(size: 72),
                const SizedBox(height: Space.xl),
                Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: text.headlineSmall,
                  ),
                ),
                const SizedBox(height: Space.s),
                Text(
                  body,
                  textAlign: TextAlign.center,
                  style: text.bodyMedium?.copyWith(color: AppColors.muted),
                ),
                const Spacer(),
                const SizedBox(height: Space.xl),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

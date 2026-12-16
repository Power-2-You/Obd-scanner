import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../widgets/design_system.dart';
import '../../customer/customer_models.dart';
import '../../customer/customer_repository.dart';
import '../../customer/profile_questions.dart';
import '../../shop/shop_controller.dart';
import '../shop/product_widgets.dart';
import 'customer_widgets.dart';
import 'register_product_screen.dart';

final _day = DateFormat('d MMM yyyy');

/// The products this person has added, each opening the edit screen, and a
/// way to add another. They are called registered only when they reach My
/// Garage Hero (see [productsReachUs]).
class ProductsSection extends StatelessWidget {
  const ProductsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<CustomerRepository>();
    final shop = watchOptional<ShopController>(context);
    final reaches = productsReachUs(context);
    final products = repo.products;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(
          title: 'Your products',
          icon: Icons.inventory_2_outlined,
        ),
        MghCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (products.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.screen,
                    Space.l,
                    Space.screen,
                    Space.s,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _Muted(
                      reaches
                          ? 'Nothing registered yet.'
                          : 'No products added yet.',
                    ),
                  ),
                ),
              for (final p in products) ...[
                _ProductRow(product: p, shop: shop, reaches: reaches),
                const Divider(height: 1, indent: 80),
              ],
              _TapRow(
                icon: Icons.add_rounded,
                label: reaches ? 'Register a product' : 'Add a product',
                onTap: () => RegisterProductScreen.open(context),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: BrandColors.muted),
  );
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({
    required this.product,
    required this.shop,
    required this.reaches,
  });
  final OwnedProduct product;
  final ShopController? shop;
  final bool reaches;

  String get _meta {
    final parts = <String>[
      if (product.purchaseDate != null)
        'Bought ${_day.format(product.purchaseDate!)}',
      if (product.purchasedFrom != PurchaseSource.other)
        product.purchasedFrom.label,
      if (product.serialNumber != null) 'Serial ${product.serialNumber}',
    ];
    return parts.isEmpty
        ? '${reaches ? 'Registered' : 'Added'} '
              '${_day.format(product.registeredAt)}'
        : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final handle = product.productHandle;
    final fromShop = handle == null ? null : shop?.byHandle(handle);
    final Widget thumb;
    if (fromShop != null) {
      thumb = ProductImage(
        image: fromShop.image,
        radius: 12,
        px: 120,
        padding: const EdgeInsets.all(5),
      );
    } else {
      thumb = ColoredBox(
        color: BrandColors.surfaceRaised,
        child: Center(
          child: product.productName == iqProductName
              ? const MghMark(size: 26)
              : const Icon(
                  Icons.inventory_2_outlined,
                  size: 22,
                  color: BrandColors.muted,
                ),
        ),
      );
    }
    return InkWell(
      onTap: () {
        Haptics.tap();
        RegisterProductScreen.open(context, product: product);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.screen,
          vertical: Space.m,
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox.square(dimension: 44, child: thumb),
            ),
            const SizedBox(width: Space.l),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.productName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(color: BrandColors.white),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _meta,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: BrandColors.faint),
          ],
        ),
      ),
    );
  }
}

class _TapRow extends StatelessWidget {
  const _TapRow({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.screen,
            vertical: Space.m,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                child: Icon(icon, size: 22, color: BrandColors.yellow),
              ),
              const SizedBox(width: Space.l),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(color: BrandColors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The seven questions: answered ones show the answer and can be changed,
/// unanswered ones are listed quietly with "Answer".
class AnswersSection extends StatelessWidget {
  const AnswersSection({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<CustomerRepository>();
    final answered = ProfileQuestions.all
        .where((q) => repo.answerFor(q.id) != null)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'About you',
          icon: Icons.chat_bubble_outline_rounded,
          // Shares the row with the title, so neither is squeezed out at
          // large text sizes.
          trailing: Flexible(
            child: Text(
              '$answered of ${ProfileQuestions.all.length} answered',
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
        MghCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, q) in ProfileQuestions.all.indexed) ...[
                if (i > 0) const Divider(height: 1, indent: Space.screen),
                _QuestionRow(question: q, repo: repo),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _QuestionRow extends StatelessWidget {
  const _QuestionRow({required this.question, required this.repo});
  final ProfileQuestion question;
  final CustomerRepository repo;

  @override
  Widget build(BuildContext context) {
    final answer = repo.answerFor(question.id);
    final labels = answer == null
        ? null
        : [
            for (final v in answer.values)
              if (question.labelFor(v) != null) question.labelFor(v)!,
          ].join(', ');
    return Semantics(
      button: true,
      label: labels == null
          ? '${question.title} Not answered'
          : '${question.title} $labels',
      excludeSemantics: true,
      onTap: () => showQuestionSheet(context, question, repo),
      child: InkWell(
        onTap: () {
          Haptics.tap();
          showQuestionSheet(context, question, repo);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.screen,
              vertical: Space.m,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        question.title,
                        style: TextStyle(
                          fontSize: labels == null ? 15 : 13,
                          height: 1.35,
                          color: labels == null
                              ? BrandColors.lightGrey
                              : BrandColors.muted,
                        ),
                      ),
                      if (labels != null && labels.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          labels,
                          style: const TextStyle(
                            fontSize: 16,
                            height: 1.35,
                            fontWeight: FontWeight.w500,
                            color: BrandColors.white,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: Space.m),
                if (labels == null)
                  const Text(
                    'Answer',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: BrandColors.muted,
                    ),
                  ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: BrandColors.faint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks one question in a sheet. A single-choice question saves on tap; a
/// multiple-choice question saves once, from the button.
Future<void> showQuestionSheet(
  BuildContext context,
  ProfileQuestion question,
  CustomerRepository repo,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _QuestionSheet(question: question, repo: repo),
);

class _QuestionSheet extends StatefulWidget {
  const _QuestionSheet({required this.question, required this.repo});
  final ProfileQuestion question;
  final CustomerRepository repo;

  @override
  State<_QuestionSheet> createState() => _QuestionSheetState();
}

class _QuestionSheetState extends State<_QuestionSheet> {
  late final Set<String> _selected = {
    ...?widget.repo.answerFor(widget.question.id)?.values,
  };

  Future<void> _save(List<String> ids) async {
    final saved = await widget.repo.saveAnswer(widget.question.id, ids);
    if (!mounted) return;
    if (saved) Haptics.success();
    Navigator.of(context).pop();
  }

  /// Takes the answer back: the question goes back to "Not answered".
  Future<void> _clear() async {
    final cleared = await widget.repo.clearAnswer(widget.question.id);
    if (!mounted) return;
    if (cleared) Haptics.success();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        Space.screen,
        Space.xs,
        Space.screen,
        Space.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(q.title, style: text.titleLarge)),
          if (q.hint != null) ...[
            const SizedBox(height: Space.xs),
            Text(q.hint!, style: text.bodySmall),
          ],
          const SizedBox(height: Space.m),
          for (final o in q.options)
            SheetOptionRow(
              label: o.label,
              selected: _selected.contains(o.id),
              onTap: () {
                if (!q.multi) {
                  _save([o.id]);
                } else {
                  setState(() {
                    if (!_selected.remove(o.id)) _selected.add(o.id);
                  });
                }
              },
            ),
          if (q.multi) ...[
            const SizedBox(height: Space.l),
            FilledButton(
              onPressed: _selected.isEmpty
                  ? null
                  : () => _save(_selected.toList()),
              child: const Text('Save'),
            ),
          ],
          // An answer can always be taken back. Nothing is stored in its
          // place: the question simply reads as not answered again.
          if (widget.repo.answerFor(q.id) != null)
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: _clear,
                style: TextButton.styleFrom(
                  foregroundColor: BrandColors.lightGrey,
                  minimumSize: const Size(44, 44),
                ),
                child: const Text('Clear answer'),
              ),
            ),
        ],
      ),
    );
  }
}

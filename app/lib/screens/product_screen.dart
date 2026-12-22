import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/lang.dart';
import '../models/models.dart';
import '../services/local_store.dart';
import '../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/pay_logos.dart';
import '../widgets/shop_ui.dart';
import '../state/wishlist.dart';
import '../widgets/favorite_button.dart';
import '../widgets/glyph_icon.dart';

class ProductScreen extends ConsumerWidget {
  const ProductScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final product = ref.watch(productProvider(id));
    return product.when(
      loading: () => const Scaffold(body: LoadingBox()),
      error: (e, _) => Scaffold(
        appBar: AppBar(
            leading: Padding(
                padding: const EdgeInsets.all(5),
                child: RoundIconButton(icon: Icons.arrow_back_rounded, label: context.tr('رجوع', 'Back')))),
        body: ErrorBox(e, onRetry: () => ref.invalidate(productProvider(id))),
      ),
      data: (p) => _ProductView(product: p),
    );
  }
}

class _ProductView extends ConsumerStatefulWidget {
  const _ProductView({required this.product});
  final Product product;

  @override
  ConsumerState<_ProductView> createState() => _ProductViewState();
}

class _ProductViewState extends ConsumerState<_ProductView> {
  int _qty = 1;
  int _image = 0;
  ProductVariation? _variation;
  Product? _variationProduct;
  final _design = TextEditingController();
  bool _adding = false;
  bool _added = false;

  Product get p => widget.product;
  Product get shown => _variationProduct ?? p;

  @override
  void initState() {
    super.initState();
    if (p.isVariable) _pick(p.variations.first);
    // Remember it for "Recently viewed" (after the first frame: providers can't change during build).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(recentlyViewedProvider.notifier).add(p.id);
    });
  }

  @override
  void dispose() {
    _design.dispose();
    super.dispose();
  }

  Future<void> _pick(ProductVariation v) async {
    setState(() {
      _variation = v;
      _added = false;
    });
    try {
      final vp = await ref.read(productProvider(v.id).future);
      if (mounted && _variation?.id == v.id) setState(() => _variationProduct = vp);
    } catch (_) {}
  }

  Future<void> _add() async {
    setState(() => _adding = true);
    try {
      final v = _variation;
      final cart = ref.read(cartProvider.notifier);
      try {
        await cart.add(v?.id ?? p.id, _qty, designText: _design.text);
      } catch (_) {
        // Variations with "any" attributes need the attribute values too.
        if (v == null) rethrow;
        await cart.add(v.id, _qty, variation: v.attributes, designText: _design.text);
      }
      if (!mounted) return;
      setState(() => _added = true);
      showMessage(context, context.tr('انضاف للسلة', 'Added to cart'));
    } catch (e) {
      if (mounted) showMessage(context, e, error: true);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pet = ref.watch(selectedPetProvider);
    final config = ref.watch(configProvider).valueOrNull;
    final images = shown.images.isNotEmpty ? shown.images : p.images;
    final top = MediaQuery.paddingOf(context).top;
    final pct = shown.discountPercent;
    const band = SizedBox(height: 8, child: ColoredBox(color: C.ground));

    return Scaffold(
      backgroundColor: C.surface,
      body: Stack(
        children: [
          ListView(
            padding: EdgeInsets.only(bottom: 96 + MediaQuery.paddingOf(context).bottom),
            children: [
              // Full-width photos with a page counter.
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: C.photo,
                        child: PageView.builder(
                          itemCount: images.isEmpty ? 1 : images.length,
                          onPageChanged: (i) => setState(() => _image = i),
                          itemBuilder: (_, i) => Padding(
                            padding: EdgeInsets.fromLTRB(16, top + 40, 16, 16),
                            child: Semantics(
                              image: true,
                              label: '${p.name} ${i + 1}',
                              child: NetImage(images.isEmpty ? null : images[i], tint: C.photo, radius: 0, padding: 0),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (images.length > 1)
                      PositionedDirectional(
                        bottom: 12,
                        end: 12,
                        child: ExcludeSemantics(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(color: C.ink.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(R.chip)),
                            child: Text('${_image + 1}/${images.length}',
                                textDirection: TextDirection.ltr,
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (pct > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  color: kSale,
                  child: Row(
                    children: [
                      const ExcludeSemantics(child: Icon(Icons.local_fire_department_outlined, color: Colors.white, size: 20)),
                      const SizedBox(width: 4),
                      Text(context.tr('عرض فلاش', 'Flash deal'),
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
                      const Spacer(),
                      Text(context.tr('ينتهي خلال', 'Ends in'),
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 6),
                      const MidnightCountdown(dark: false),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(child: SalePrice(shown, size: 24)),
                        if (pct > 0) ...[const SizedBox(width: 8), DiscountTag(pct, large: true)],
                      ],
                    ),
                    if (!shown.saving.isZero) ...[
                      const SizedBox(height: 4),
                      Text(context.tr('توفّر ${shown.saving.label}', 'You save ${shown.saving.label}'),
                          style: const TextStyle(color: C.success, fontSize: 13, fontWeight: FontWeight.w700)),
                    ],
                    const SizedBox(height: 10),
                    Text(p.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.45, color: C.ink)),
                    if (p.reviewCount > 0) ...[
                      const SizedBox(height: 6),
                      Semantics(
                        label: context.tr('التقييم ${p.rating.toStringAsFixed(1)} من 5', 'Rated ${p.rating.toStringAsFixed(1)} of 5'),
                        excludeSemantics: true,
                        child: Row(
                          children: [
                            for (var i = 1; i <= 5; i++)
                              GlyphIcon(
                                p.rating >= i ? Glyph.star : (p.rating >= i - 0.5 ? Glyph.starHalf : Glyph.starOutline),
                                size: 16,
                                color: const Color(0xFFE8A317),
                              ),
                            const SizedBox(width: 6),
                            Text('${p.rating.toStringAsFixed(1)} (${p.reviewCount})',
                                style: const TextStyle(fontSize: 12.5, color: C.muted)),
                          ],
                        ),
                      ),
                    ],
                    if (shown.lowStock > 0) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const ExcludeSemantics(child: Icon(Icons.local_fire_department_outlined, color: kSale, size: 18)),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              context.tr('باقي ${shown.lowStock} فقط — اطلبه قبل ينفد', 'Only ${shown.lowStock} left — order soon'),
                              style: const TextStyle(color: kSale, fontWeight: FontWeight.w700, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (pet != null) ...[const SizedBox(height: 10), _PetBadge(pet: pet, product: p)],
                  ],
                ),
              ),
              band,
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (p.isVariable) ...[
                      Text.rich(
                        TextSpan(children: [
                          TextSpan(text: context.tr('الخيار: ', 'Option: '), style: const TextStyle(color: C.muted)),
                          TextSpan(text: _variation?.label ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ]),
                        style: const TextStyle(fontSize: 14),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final v in p.variations)
                            Semantics(
                              selected: _variation?.id == v.id,
                              button: true,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () => _pick(v),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 150),
                                  constraints: const BoxConstraints(minHeight: 44, minWidth: 56),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: C.surface,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: _variation?.id == v.id ? C.ink : const Color(0xFFD9D9D9),
                                      width: _variation?.id == v.id ? 2 : 1,
                                    ),
                                  ),
                                  child: Text(
                                    v.label.isEmpty ? '#${v.id}' : v.label,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontWeight: _variation?.id == v.id ? FontWeight.w700 : FontWeight.w500, fontSize: 13.5),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (config != null &&
                        config.designCategoryIds.isNotEmpty &&
                        p.categoryIds.any(config.designCategoryIds.contains)) ...[
                      Text(config.designLabel, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _design,
                        maxLength: 60,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: config.designLabel,
                          hintText: config.designPlaceholder,
                          prefixIcon: const Icon(Icons.edit_outlined, color: C.primary),
                          filled: true,
                          fillColor: const Color(0xFFF4F4F2),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    Row(
                      children: [
                        Text(context.tr('الكمية', 'Quantity'), style: const TextStyle(fontSize: 14, color: C.muted)),
                        const Spacer(),
                        Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFD9D9D9)),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: context.tr('أنقص الكمية', 'Decrease quantity'),
                                onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                                icon: const Icon(Icons.remove_rounded, size: 20),
                              ),
                              Semantics(
                                label: context.tr('الكمية $_qty', 'Quantity $_qty'),
                                excludeSemantics: true,
                                child: SizedBox(
                                  width: 32,
                                  child: Text('$_qty', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                                ),
                              ),
                              IconButton(
                                tooltip: context.tr('زِد الكمية', 'Increase quantity'),
                                onPressed: () => setState(() => _qty++),
                                icon: const Icon(Icons.add_rounded, size: 20),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (!shown.inStock) ...[
                      const SizedBox(height: 10),
                      Text(context.tr('نفد من المخزون حالياً', 'Out of stock right now'),
                          style: const TextStyle(color: kSale, fontWeight: FontWeight.w700)),
                    ] else
                      _PriceAlert(productId: p.id, onTap: () => _toggleAlert(price: true)),
                  ],
                ),
              ),
              band,
              _InfoRow(
                icon: Icons.local_shipping_outlined,
                title: context.tr('التوصيل', 'Delivery'),
                text: config == null
                    ? context.tr('داخل الرياض: من ١ إلى ٣ أيام · خارج الرياض: من ٢ إلى ٧ أيام',
                        'Riyadh: 1–3 days · Outside Riyadh: 2–7 days')
                    : '${config.deliveryRiyadh}\n${config.deliveryKsa}',
              ),
              const Divider(height: 1, indent: 12, endIndent: 12, color: C.line),
              _InfoRow(
                icon: Icons.lock_outline_rounded,
                title: context.tr('دفع آمن', 'Secure payment'),
                text: context.tr('مدى، فيزا، ماستركارد، Apple Pay، تابي وتمارا', 'mada, Visa, Mastercard, Apple Pay, Tabby and Tamara'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final l in const ['mada', 'apple_pay', 'tabby', 'tamara'])
                      if (payLogoBytes[l] != null)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 4),
                          child: ExcludeSemantics(child: Image.memory(payLogoBytes[l]!, height: 20, filterQuality: FilterQuality.medium)),
                        ),
                  ],
                ),
              ),
              const Divider(height: 1, indent: 12, endIndent: 12, color: C.line),
              _InfoRow(
                icon: Icons.check_circle_rounded,
                title: context.tr('منتجات أصلية', 'Genuine products'),
                text: context.tr('كل منتجاتنا أصلية ومن موزعين معتمدين', 'All our products are genuine, from authorised distributors'),
              ),
              if (p.shortDescription.isNotEmpty || p.description.isNotEmpty) ...[
                band,
                _Description(text: p.description.isNotEmpty ? p.description : p.shortDescription),
              ],
              if (p.categoryIds.isNotEmpty) ...[band, _Similar(product: p)],
            ],
          ),
          PositionedDirectional(
            top: top + 6,
            start: 12,
            end: 12,
            child: Row(
              children: [
                RoundIconButton(icon: Icons.arrow_back_rounded, label: context.tr('رجوع', 'Back'), floating: true),
                const Spacer(),
                FavoriteButton(p.id, size: 46, floating: true),
                const SizedBox(width: 8),
                _CartButton(onTap: () => context.go('/cart')),
              ],
            ),
          ),
          Positioned(left: 0, right: 0, bottom: 0, child: _bottomBar()),
        ],
      ),
    );
  }

  /// «نبّهني»: back in stock (price: false) or price drop (price: true). Needs an account.
  Future<void> _toggleAlert({required bool price}) async {
    if (ref.read(sessionProvider) == null) {
      showMessage(context, context.tr('سجّل دخولك عشان نقدر ننبّهك', 'Sign in so we can notify you'));
      context.push('/login');
      return;
    }
    setState(() => _adding = true);
    try {
      final on = await ref.read(alertsProvider.notifier).toggle(p.id, price: price);
      if (!mounted) return;
      showMessage(
        context,
        on
            ? (price
                ? context.tr('تمام! بنرسل لك إشعار إذا نزل سعره', "Done! We'll notify you if the price drops")
                : context.tr('تمام! بنرسل لك إشعار أول ما يتوفر', "Done! We'll notify you as soon as it's back"))
            : context.tr('ألغينا التنبيه', 'Alert cancelled'),
      );
    } catch (e) {
      if (mounted) showMessage(context, e, error: true);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Widget _bottomBar() {
    return Container(
      padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
      decoration: const BoxDecoration(
        color: C.surface,
        border: Border(top: BorderSide(color: C.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SalePrice(shown, size: 18, inline: false),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: _added ? C.primarySoft : C.primary,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
              onPressed: _adding
                  ? null
                  : (!shown.inStock ? () => _toggleAlert(price: false) : (_added ? () => context.go('/cart') : _add)),
              child: _adding
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : Text(
                      !shown.inStock
                          ? (ref.watch(alertsProvider)[p.id]?.$1 == true
                              ? context.tr('بننبّهك لما يتوفر ✓', "We'll tell you ✓")
                              : context.tr('نبّهني لما يتوفر 🔔', 'Notify me when back 🔔'))
                          : (_added ? context.tr('روح للسلة', 'Go to cart') : context.tr('أضف للسلة', 'Add to cart')),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Round cart button with the number of items.
class _CartButton extends ConsumerWidget {
  const _CartButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(cartCountProvider);
    return Stack(
        clipBehavior: Clip.none,
        children: [
          RoundIconButton(
            icon: Icons.shopping_bag_outlined,
            label: n > 0 ? context.tr('السلة، فيها $n', 'Cart, $n items') : context.tr('السلة', 'Cart'),
            onTap: onTap,
            floating: true,
          ),
          if (n > 0)
            PositionedDirectional(
              top: -2,
              end: -2,
              child: ExcludeSemantics(
                child: Container(
                constraints: const BoxConstraints(minWidth: 18),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: kSale, borderRadius: BorderRadius.circular(R.chip), border: Border.all(color: Colors.white, width: 1.5)),
                child: Text(n > 99 ? '99+' : '$n',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800)),
              ),
              ),
            ),
        ],
      );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.title, required this.text, this.trailing});
  final IconData icon;
  final String title;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(icon, color: C.brand, size: 22)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(text, style: const TextStyle(fontSize: 13, color: C.muted, height: 1.5)),
                if (trailing != null) ...[const SizedBox(height: 6), trailing!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Product details, folded after a few lines with "show more".
class _Description extends StatefulWidget {
  const _Description({required this.text});
  final String text;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final long = widget.text.length > 260;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.tr('تفاصيل المنتج', 'Product details'), style: display(16, weight: FontWeight.w800)),
          const SizedBox(height: 8),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: Text(
              widget.text,
              maxLines: _open || !long ? null : 5,
              overflow: _open || !long ? TextOverflow.visible : TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, height: 1.75, color: Color(0xFF3D4846)),
            ),
          ),
          if (long)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() => _open = !_open),
                style: TextButton.styleFrom(foregroundColor: C.primary, minimumSize: const Size(48, 44), padding: EdgeInsets.zero),
                child: Text(_open ? context.tr('عرض أقل', 'Show less') : context.tr('عرض المزيد', 'Show more'),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
        ],
      ),
    );
  }
}

class _PetBadge extends StatelessWidget {
  const _PetBadge({required this.pet, required this.product});
  final Pet pet;
  final Product product;

  static const _kindWords = {
    'cat': ['قط', 'قطط', 'cat', 'kitten'],
    'dog': ['كلب', 'كلاب', 'جرو', 'dog', 'puppy'],
    'bird': ['طير', 'طيور', 'عصافير', 'ببغاء', 'bird'],
    'fish': ['سمك', 'أسماك', 'حوض', 'fish', 'aquarium'],
    'small': ['أرانب', 'أرنب', 'هامستر', 'سلاحف', 'صغيرة', 'rabbit', 'hamster', 'turtle', 'small'],
  };

  @override
  Widget build(BuildContext context) {
    final words = _kindWords[pet.kind] ?? const [];
    final hay = '${product.name} ${product.categories.join(' ')}'.toLowerCase();
    if (!words.any(hay.contains)) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: C.mint, borderRadius: BorderRadius.circular(R.chip)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_rounded, size: 15, color: C.primary),
          const SizedBox(width: 6),
          Text(context.tr('مناسب لـ${pet.name}', 'Good for ${pet.name}'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.primary)),
        ],
      ),
    );
  }
}


/// "You may also like": best sellers from the same category, as a grid.
class _Similar extends ConsumerWidget {
  const _Similar({required this.product});
  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(productsProvider(ProductQuery(category: product.categoryIds.last, orderBy: 'popularity')));
    final list = (res.valueOrNull ?? const <Product>[]).where((x) => x.id != product.id).take(10).toList();
    if (res.isLoading) return const LoadingBox(height: 200);
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopSectionTitle(context.tr('ممكن يعجبك كمان', 'You may also like'), icon: Icons.thumb_up_alt_outlined),
          const SizedBox(height: 6),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.all(4),
            gridDelegate: productGridDelegate(context),
            itemCount: list.length,
            itemBuilder: (_, i) => ProductCard(list[i], index: i, width: null, key: ValueKey('sim-${list[i].id}')),
          ),
        ],
      ),
    );
  }
}


/// «نبّهني إذا نزل السعر» under the price.
class _PriceAlert extends ConsumerWidget {
  const _PriceAlert({required this.productId, required this.onTap});
  final int productId;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(alertsProvider)[productId]?.$2 == true;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: TextButton.icon(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: on ? C.brand : C.muted,
          padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 6),
          minimumSize: const Size(44, 44),
          alignment: AlignmentDirectional.centerStart,
        ),
        icon: Icon(on ? Icons.notifications_active_rounded : Icons.notifications_none_rounded, size: 20),
        label: Text(
          on ? context.tr('بننبّهك إذا نزل السعر ✓', "We'll tell you if the price drops ✓") : context.tr('نبّهني إذا نزل السعر', 'Tell me if the price drops'),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

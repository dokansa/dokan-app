import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../brand.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/lang.dart';
import '../models/models.dart';
import '../state/providers.dart';
import '../theme.dart';
import 'shop_ui.dart';
import 'favorite_button.dart';

void showMessage(BuildContext context, Object message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message.toString()),
      backgroundColor: error ? const Color(0xFF8C2F0A) : C.ink,
    ));
}

/// Network image with a soft tinted placeholder.
class NetImage extends StatelessWidget {
  const NetImage(this.url, {super.key, this.tint = C.peach, this.radius = 14, this.fit = BoxFit.contain, this.padding = 8});
  final String? url;
  final Color tint;
  final double radius;
  final BoxFit fit;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final placeholder = Center(child: Icon(Icons.pets_rounded, color: C.ink.withValues(alpha: 0.25), size: 32));
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        // Product photos sit on plain white (no colored card behind them); the tint is only
        // for the empty placeholder.
        // On the soft-grey wall the photo is multiplied into the grey, so its white background
        // disappears instead of showing as a white square.
        color: url == null || url!.isEmpty || tint == C.photo ? tint : C.surface,
        child: url == null || url!.isEmpty
            ? placeholder
            : Padding(
                padding: EdgeInsets.all(padding),
                // Decoded at the size it is shown (not the file's full size): less memory, smoother scrolling.
                child: LayoutBuilder(builder: (context, box) {
                  final dpr = MediaQuery.devicePixelRatioOf(context);
                  final w = box.maxWidth.isFinite && box.maxWidth > 0 ? (box.maxWidth * dpr).round() : null;
                  return CachedNetworkImage(
                    imageUrl: url!,
                    fit: fit,
                    memCacheWidth: w,
                    fadeInDuration: const Duration(milliseconds: 120),
                    fadeOutDuration: Duration.zero,
                    placeholderFadeInDuration: Duration.zero,
                    color: tint == C.photo ? C.photo : null,
                    colorBlendMode: tint == C.photo ? BlendMode.multiply : null,
                    placeholder: (_, __) => placeholder,
                    errorWidget: (_, __, ___) => placeholder,
                  );
                }),
              ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          Expanded(child: Text(title, style: display(17))),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: C.primary, minimumSize: const Size(44, 44)),
              child: Text(action!, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

class PetAvatar extends StatelessWidget {
  const PetAvatar({super.key, required this.pet, this.size = 58, this.selected = false, this.tint});
  final Pet pet;
  final double size;
  final bool selected;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final color = tint ?? C.tints[pet.name.hashCode.abs() % C.tints.length];
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? C.accentStrong : Colors.transparent, width: 2.5),
      ),
      child: CircleAvatar(
        backgroundColor: color,
        backgroundImage: pet.photo != null && pet.photo!.isNotEmpty ? CachedNetworkImageProvider(pet.photo!) : null,
        child: pet.photo != null && pet.photo!.isNotEmpty
            ? null
            : Text(pet.name.isEmpty ? '?' : pet.name.characters.first, style: display(size * 0.34, weight: FontWeight.w700)),
      ),
    );
  }
}

class PriceText extends StatelessWidget {
  const PriceText(this.product, {super.key, this.size = 14});
  final Product product;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (product.onSale && product.regularPrice.minor > product.price.minor)
          Text(product.regularPrice.label,
              style: TextStyle(fontSize: size * 0.8, color: C.muted, decoration: TextDecoration.lineThrough)),
        Text(product.price.label, style: display(size, weight: FontWeight.w700)),
      ],
    );
  }
}

class ProductCard extends ConsumerStatefulWidget {
  const ProductCard(this.product, {super.key, this.index = 0, this.width = 160, this.imageHeight});
  final Product product;
  final int index;
  final double? width;

  /// Fixed photo height (for the staggered "for you" wall); null = square photo.
  final double? imageHeight;

  @override
  ConsumerState<ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends ConsumerState<ProductCard> {
  bool _busy = false;

  Future<void> _quickAdd() async {
    final p = widget.product;
    if (p.isVariable) {
      context.push('/product/${p.id}');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(cartProvider.notifier).add(p.id, 1);
      if (mounted) showMessage(context, context.tr('انضاف للسلة', 'Added to cart'));
    } catch (e) {
      if (mounted) showMessage(context, e, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final pct = p.discountPercent;
    final photo = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: C.photo, child: NetImage(p.image, tint: C.photo, radius: 0, padding: 10)),
        if (pct > 0) PositionedDirectional(top: 0, start: 0, child: DiscountTag(pct)),
        PositionedDirectional(top: 0, end: 0, child: FavoriteButton(p.id, size: 30)),
        if (p.lowStock > 0)
          PositionedDirectional(
            bottom: 0,
            start: 0,
            end: 0,
            child: Container(
              color: const Color(0xC7121212),
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 6),
              child: Text(
                context.tr('باقي ${p.lowStock} فقط', 'Only ${p.lowStock} left'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ),
      ],
    );
    final info = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 2, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(p.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400, height: 1.4, color: C.ink)),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: SalePrice(p, size: 15)),
              Semantics(
                button: true,
                label: context.tr('أضف ${p.name} للسلة', 'Add ${p.name} to cart'),
                excludeSemantics: true,
                child: InkResponse(
                  onTap: _busy ? null : _quickAdd,
                  radius: 22,
                  child: SizedBox(
                    width: 44,
                    height: 40,
                    child: Center(
                      child: Container(
                        width: kDokan ? 30 : 32,
                        height: kDokan ? 30 : 32,
                        decoration: kDokan
                            ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.ink, width: 1.4))
                            : kTanin
                                ? BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(10))
                                : const BoxDecoration(color: C.primary, shape: BoxShape.circle,
                                    boxShadow: [BoxShadow(color: Color(0x401134ED), blurRadius: 8, offset: Offset(0, 3))]),
                        child: _busy
                            ? Padding(padding: const EdgeInsets.all(7), child: CircularProgressIndicator(strokeWidth: 2, color: kDokan ? C.ink : Colors.white))
                            : Icon(kDokan ? Icons.add_shopping_cart_outlined : Icons.add_rounded,
                                color: kDokan ? C.ink : Colors.white, size: kDokan ? 16 : 20),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    // Each store has its own card: Dokan flat, Alttanin framed, Pets.sa floating.
    final shape = kDokan
        ? null
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(R.card),
            side: kTanin ? const BorderSide(color: C.line) : BorderSide.none,
          );
    final card = Material(
        color: C.surface,
        shape: shape,
        clipBehavior: kDokan ? Clip.none : Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/product/${p.id}'),
          child: widget.imageHeight != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [SizedBox(height: widget.imageHeight, child: photo), info],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [AspectRatio(aspectRatio: 1, child: photo), Expanded(child: info)],
                ),
        ),
      );
    return SizedBox(
      width: widget.width,
      child: kPets
          ? DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(R.card),
                boxShadow: const [BoxShadow(color: Color(0x14101A5C), blurRadius: 14, offset: Offset(0, 4))],
              ),
              child: card,
            )
          : card,
    );
  }
}

/// White rounded row with an icon tile, title, subtitle and a switch.
class ToggleRow extends StatelessWidget {
  const ToggleRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.tint = C.mint,
    this.iconColor = C.primary,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color tint;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    Text(subtitle, style: const TextStyle(fontSize: 12, color: C.muted)),
                  ],
                ),
              ),
              Switch(value: value, onChanged: onChanged, activeTrackColor: C.primary),
            ],
          ),
        ),
      ),
    );
  }
}

class RoundIconButton extends StatelessWidget {
  const RoundIconButton(
      {super.key, required this.icon, required this.label, this.onTap, this.color = C.surface, this.floating = false});
  final IconData icon;
  /// Over page content (e.g. the product photo): round with a soft shadow so it never blends into text.
  final bool floating;
  final String label;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Material(
        color: color,
        elevation: floating ? 3 : 0,
        shadowColor: const Color(0x40000000),
        borderRadius: BorderRadius.circular(floating ? 23 : 16),
        child: InkWell(
          borderRadius: BorderRadius.circular(floating ? 23 : 16),
          onTap: onTap ?? () => context.pop(),
          child: SizedBox(width: 46, height: 46, child: Icon(icon, color: C.ink, size: 22)),
        ),
      ),
    );
  }
}

class LoadingBox extends StatelessWidget {
  const LoadingBox({super.key, this.height = 160});
  final double height;
  @override
  Widget build(BuildContext context) =>
      SizedBox(height: height, child: const Center(child: CircularProgressIndicator(color: C.primary)));
}

class ErrorBox extends StatelessWidget {
  const ErrorBox(this.error, {super.key, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error.toString(), textAlign: TextAlign.center, style: const TextStyle(color: C.muted)),
            if (onRetry != null) TextButton(onPressed: onRetry, child: Text(context.tr('حاول مرة ثانية', 'Try again'))),
          ],
        ),
      );
}

/// Asks the customer to log in, then runs [then] if they did.
Future<bool> requireLogin(BuildContext context, WidgetRef ref) async {
  if (ref.read(sessionProvider) != null) return true;
  final ok = await context.push<bool>('/login');
  return ok == true;
}

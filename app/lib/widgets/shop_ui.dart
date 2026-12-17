import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';

import '../brand.dart';

import '../l10n/lang.dart';
import '../models/models.dart';
import '../theme.dart';

/// Shared pieces of the shopping look (dense grid, sale tags, countdowns).

/// Sale colour: dark orange that keeps 4.5:1 with white text.
const kSale = C.accentText;

/// Height of the text area under a product card photo, grown with the phone's text size.
double cardInfoHeight(BuildContext context) {
  final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 1.6);
  return 92 * scale;
}

/// Product grid that sizes itself from the space it really gets (works beside side rails too):
/// two columns on phones, more on wide screens; each cell is the square photo + the text area.
SliverGridDelegate productGridDelegate(BuildContext context, {double gap = 4}) =>
    ProductGridDelegate(infoHeight: cardInfoHeight(context), gap: gap);

class ProductGridDelegate extends SliverGridDelegate {
  const ProductGridDelegate({required this.infoHeight, this.gap = 10});
  final double infoHeight;
  final double gap;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final w = constraints.crossAxisExtent;
    final cols = w >= 840 ? 4 : (w >= 540 ? 3 : 2);
    final cell = (w - gap * (cols - 1)) / cols;
    return SliverGridRegularTileLayout(
      crossAxisCount: cols,
      mainAxisStride: cell + infoHeight + gap,
      crossAxisStride: cell + gap,
      childMainAxisExtent: cell + infoHeight,
      childCrossAxisExtent: cell,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(ProductGridDelegate oldDelegate) => oldDelegate.infoHeight != infoHeight || oldDelegate.gap != gap;
}

/// "-15%" tag.
class DiscountTag extends StatelessWidget {
  const DiscountTag(this.percent, {super.key, this.large = false});
  final int percent;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 7 : 6, vertical: large ? 2 : 2),
      decoration: large
          ? BoxDecoration(border: Border.all(color: kSale), color: C.surface)
          : const BoxDecoration(color: kSale),
      child: Text(
        '-$percent%',
        textDirection: TextDirection.ltr,
        style: TextStyle(color: large ? kSale : Colors.white, fontSize: large ? 13 : 12, fontWeight: FontWeight.w700, height: 1.2),
      ),
    );
  }
}

/// Price + crossed-out old price, sale price in the sale colour.
class SalePrice extends StatelessWidget {
  const SalePrice(this.product, {super.key, this.size = 15, this.inline = true});
  final Product product;
  final double size;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final sale = product.discountPercent > 0;
    final now = Text(
      product.price.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: sale ? kSale : C.ink, height: 1.2),
    );
    if (!sale) return now;
    final was = Text(
      product.regularPrice.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: (size * 0.72).clamp(12, 40).toDouble(), color: C.faint, decoration: TextDecoration.lineThrough),
    );
    if (!inline) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [now, was]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [now, const SizedBox(width: 5), Flexible(child: was)],
    );
  }
}

/// Counts down to midnight (the daily deals reset), ticking every second.
class MidnightCountdown extends StatefulWidget {
  const MidnightCountdown({super.key, this.dark = true});
  final bool dark;

  @override
  State<MidnightCountdown> createState() => _MidnightCountdownState();
}

class _MidnightCountdownState extends State<MidnightCountdown> {
  Timer? _t;
  Duration _left = Duration.zero;

  @override
  void initState() {
    super.initState();
    _tick();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, now.day + 1);
    if (mounted) setState(() => _left = end.difference(now));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String two(int n) => n.toString().padLeft(2, '0');
    final parts = [two(_left.inHours), two(_left.inMinutes % 60), two(_left.inSeconds % 60)];
    final bg = widget.dark ? C.ink : Colors.white;
    final fg = widget.dark ? Colors.white : C.ink;
    return Semantics(
      label: context.tr('ينتهي العرض بعد ${parts[0]} ساعة و${parts[1]} دقيقة', 'Ends in ${parts[0]}h ${parts[1]}m'),
      excludeSemantics: true,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(':', style: TextStyle(fontWeight: FontWeight.w800, color: widget.dark ? C.ink : Colors.white)),
                ),
              Container(
                constraints: const BoxConstraints(minWidth: 24),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
                child: Text(
                  parts[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Section heading in the shop style: bold title, optional extra (countdown), "more ›" link.
class ShopSectionTitle extends StatelessWidget {
  const ShopSectionTitle(this.title,
      {super.key, this.icon, this.trailing, this.onMore, this.moreLabel, this.iconColor = kSale});
  final String title;
  final String? moreLabel;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onMore;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
      child: Row(
        children: [
          // Alttanin: orange bar before the title. Pets.sa: icon in a soft blue bubble. Dokan: plain icon.
          if (kTanin) ...[
            Container(width: 4, height: 20, decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 8),
          ] else if (kPets && icon != null) ...[
            Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(color: C.brandWash, shape: BoxShape.circle),
              child: ExcludeSemantics(child: Icon(icon, size: 17, color: C.primary)),
            ),
            const SizedBox(width: 8),
          ] else if (icon != null) ...[ExcludeSemantics(child: Icon(icon, size: 20, color: iconColor)), const SizedBox(width: 6)],
          Flexible(
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: display(kPets ? 18 : 17, weight: kTanin ? FontWeight.w700 : FontWeight.w800)),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          const Spacer(),
          if (onMore != null)
            TextButton(
              onPressed: onMore,
              style: TextButton.styleFrom(
                foregroundColor: kDokan ? C.muted : C.primary,
                backgroundColor: kPets ? C.brandWash : null,
                shape: kPets ? const StadiumBorder() : null,
                minimumSize: const Size(48, kPets ? 34 : 44),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(moreLabel ?? context.tr('المزيد', 'More'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const Icon(Icons.chevron_right_rounded, size: 18),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Thin strip of store promises shown under the banners.
class TrustStrip extends StatelessWidget {
  const TrustStrip({super.key});

  @override
  Widget build(BuildContext context) {
    Widget item(IconData i, String t) => Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ExcludeSemantics(child: Icon(i, size: 16, color: C.primary)),
              const SizedBox(width: 4),
              Flexible(
                child: Text(t,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.primaryDeep)),
              ),
            ],
          ),
        );
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(color: C.mint, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          item(Icons.local_shipping_outlined, context.tr('توصيل سريع', 'Fast delivery')),
          item(Icons.verified_outlined, context.tr('منتجات أصلية', 'Genuine products')),
          item(Icons.lock_outline_rounded, context.tr('دفع آمن', 'Secure payment')),
        ],
      ),
    );
  }
}

/// Opens a product.
void openProduct(BuildContext context, Product p) => context.push('/product/${p.id}');

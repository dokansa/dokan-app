import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../brand.dart';
import '../l10n/lang.dart';
import '../models/models.dart';
import '../theme.dart';
import 'common.dart';
import 'shop_ui.dart';

/// A titled, horizontally scrolling row of product cards.
class ProductRail extends StatelessWidget {
  const ProductRail({
    super.key,
    required this.title,
    required this.products,
    this.action,
    this.onAction,
    this.icon,
    this.hideWhenEmpty = true,
    this.onRetry,
  });

  final String title;
  final AsyncValue<List<Product>> products;
  final String? action;
  final VoidCallback? onAction;
  final IconData? icon;
  final bool hideWhenEmpty;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final list = products.valueOrNull;
    if (hideWhenEmpty && products.hasValue && (list == null || list.isEmpty)) return const SizedBox.shrink();
    if (hideWhenEmpty && products.hasError) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopSectionTitle(
            title,
            icon: icon,
            onMore: action == null ? null : onAction,
            moreLabel: action,
          ),
          const SizedBox(height: 4),
          products.when(
            loading: () => const LoadingBox(height: 250),
            error: (e, _) => ErrorBox(e, onRetry: onRetry),
            data: (items) => items.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(context.tr('ما فيه منتجات هنا للحين', 'Nothing here yet'),
                        style: const TextStyle(color: C.muted)),
                  )
                : SizedBox(
                    height: 150 + cardInfoHeight(context) + (kPets ? 16 : 0),
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: kPets ? 8 : 0),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => SizedBox(width: kDokan ? 8 : 10),
                      itemBuilder: (_, i) => ProductCard(items[i], index: i, width: 150),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

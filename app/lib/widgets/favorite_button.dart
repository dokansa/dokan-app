import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/lang.dart';
import '../state/wishlist.dart';
import '../theme.dart';
import 'common.dart';
import 'glyph_icon.dart';

/// Heart on product cards and the product page: adds to / removes from favourites.
class FavoriteButton extends ConsumerWidget {
  const FavoriteButton(this.productId, {super.key, this.size = 34, this.floating = false});
  final int productId;
  final double size;
  final bool floating;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(favoritesProvider).contains(productId);
    return Semantics(
      button: true,
      selected: on,
      label: on ? context.tr('إزالة من المفضلة', 'Remove from favourites') : context.tr('أضف للمفضلة', 'Add to favourites'),
      child: Material(
        color: floating ? C.surface : const Color(0xE6FFFFFF),
        shape: const CircleBorder(),
        elevation: floating ? 3 : 0,
        shadowColor: const Color(0x40000000),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () async {
            final now = await ref.read(favoritesProvider.notifier).toggle(productId);
            if (context.mounted) {
              showMessage(context, now ? context.tr('انحفظ في المفضلة ❤️', 'Saved to favourites ❤️') : context.tr('انشال من المفضلة', 'Removed from favourites'));
            }
          },
          // 44px touch target even when the circle is smaller.
          child: SizedBox(
            width: size < 44 ? 44 : size,
            height: size < 44 ? 44 : size,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: GlyphIcon(
                  on ? Glyph.heart : Glyph.heartOutline,
                  key: ValueKey(on),
                  size: size * 0.56,
                  color: on ? C.accentText : C.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

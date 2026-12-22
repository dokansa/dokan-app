import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/lang.dart';
import '../state/providers.dart';
import '../state/wishlist.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/shop_ui.dart';
import '../widgets/glyph_icon.dart';

/// «المفضلة»: the customer's saved products (on their account when signed in).
class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = ref.watch(favoritesProvider);
    final signedIn = ref.watch(sessionProvider) != null;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('المفضلة', 'Favourites'))),
      body: ids.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const GlyphIcon(Glyph.heartOutline, size: 56, color: C.muted),
                    const SizedBox(height: 12),
                    Text(context.tr('ما عندك منتجات مفضلة للحين', 'No favourites yet'),
                        style: display(18, weight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(
                      context.tr('اضغط ♡ على أي منتج عشان تحفظه هنا وترجع له بسرعة.',
                          'Tap ♡ on any product to keep it here.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: C.muted, height: 1.5),
                    ),
                    const SizedBox(height: 18),
                    FilledButton(onPressed: () => context.go('/'), child: Text(context.tr('تسوّق الحين', 'Start shopping'))),
                  ],
                ),
              ),
            )
          : _Grid(ids: ids, signedIn: signedIn),
    );
  }
}

class _Grid extends ConsumerWidget {
  const _Grid({required this.ids, required this.signedIn});
  final List<int> ids;
  final bool signedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(productsByIdsProvider(idsKey(ids.take(100))));
    return res.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorBox(e, onRetry: () => ref.invalidate(productsByIdsProvider(idsKey(ids.take(100))))),
      data: (list) {
        final byId = {for (final p in list) p.id: p};
        final ordered = [for (final i in ids) if (byId[i] != null) byId[i]!];
        return ListView(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 24),
          children: [
            if (!signedIn)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                child: Material(
                  color: C.brandWash,
                  borderRadius: BorderRadius.circular(R.card),
                  child: ListTile(
                    leading: const Icon(Icons.check_circle_rounded, color: C.brand),
                    title: Text(context.tr('سجّل دخولك عشان تنحفظ مفضلتك في حسابك', 'Sign in to keep your favourites on your account'),
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                    onTap: () => context.push('/login'),
                  ),
                ),
              ),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: productGridDelegate(context),
              itemCount: ordered.length,
              itemBuilder: (_, i) => ProductCard(ordered[i], index: i, width: null, key: ValueKey('fav-${ordered[i].id}')),
            ),
          ],
        );
      },
    );
  }
}

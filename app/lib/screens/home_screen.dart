import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/lang.dart';
import '../models/models.dart';
import '../router.dart';
import '../services/local_store.dart';
import '../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/permission_prompts.dart';
import '../widgets/product_rail.dart';
import '../widgets/shop_ui.dart';
import '../brand.dart';

/// One place the "for you" wall takes products from: a past search, a category they like, or best sellers.
class _Source {
  _Source.search(this.ids) : category = null;
  _Source.category(this.category) : ids = null;
  _Source.popular()
      : category = null,
        ids = null;
  final List<int>? ids; // ranked ids from the smart search
  final int? category;
  int page = 1;
  bool done = false;
}

/// Home (direction 1 · "the wall"): sticky search with pet tabs, a thin info strip, round
/// categories, flash deals with a countdown, then an endless staggered "for you" wall that
/// follows what this customer searched for, opened and bought.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int? _tab;
  final _forYou = <Product>[];
  final _seen = <int>{};
  List<_Source> _sources = [];
  int _next = 0;
  bool _loading = false;
  bool _finished = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reset());
  }

  /// Builds the list of sources from the customer's interests, then loads the first screens.
  Future<void> _reset() async {
    setState(() {
      _forYou.clear();
      _seen.clear();
      _sources = [];
      _next = 0;
      _finished = false;
      _error = null;
    });
    final sources = <_Source>[];
    if (_tab != null) {
      sources.add(_Source.category(_tab));
    } else {
      Interests interests = const Interests();
      try {
        interests = await ref.read(interestsProvider.future);
      } catch (_) {}
      for (final c in interests.categories.take(3)) {
        sources.add(_Source.category(c));
      }
      sources.add(_Source.popular());
      if (!mounted) return;
      // Products start showing right away; the customer's searches are looked up at the same
      // time and join the wall as soon as they are ready.
      _sources = sources;
      final first = _loadMore();
      final api = ref.read(appApiProvider);
      final found = await Future.wait([
        for (final q in interests.searches.take(2))
          api.search(q).then((r) => r.productIds).catchError((_) => const <int>[]),
      ]);
      for (final ids in found.reversed) {
        if (ids.isNotEmpty && identical(_sources, sources)) _sources.insert(0, _Source.search(ids));
      }
      await first;
      await _loadMore();
      return;
    }
    if (!mounted) return;
    _sources = sources;
    await _loadMore();
    await _loadMore();
  }

  /// One request at a time, taking turns between the sources (light on the store).
  Future<void> _loadMore() async {
    if (_loading || _finished || _sources.isEmpty) return;
    final open = _sources.where((s) => !s.done).toList();
    if (open.isEmpty) {
      setState(() => _finished = true);
      return;
    }
    final src = open[_next % open.length];
    _next++;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final store = ref.read(storeApiProvider);
      List<Product> list;
      if (src.ids != null) {
        final from = (src.page - 1) * 10;
        final ids = src.ids!.skip(from).take(10).toList();
        list = ids.isEmpty ? const [] : (await store.products(include: ids, perPage: 10)).$1;
        if (from + 10 >= src.ids!.length) src.done = true;
      } else {
        final (l, pages) = await store.products(category: src.category, orderBy: 'popularity', page: src.page, perPage: 10);
        list = l;
        if (src.page >= pages) src.done = true;
      }
      src.page++;
      if (!mounted) return;
      setState(() => _forYou.addAll(list.where((p) => _seen.add(p.id))));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _pickTab(int? id) {
    if (_tab == id) return;
    setState(() => _tab = id);
    _reset();
  }

  Future<void> _refresh() async {
    ref.invalidate(configProvider);
    ref.invalidate(petsProvider);
    ref.invalidate(forPetProvider);
    ref.invalidate(bestSellersProvider);
    ref.invalidate(newArrivalsProvider);
    ref.invalidate(offersProvider);
    ref.invalidate(purchasedProductsProvider);
    ref.invalidate(recentlyViewedProductsProvider);
    ref.invalidate(interestsProvider);
    ref.invalidate(becauseSearchedProvider);
    await ref.read(cartProvider.notifier).refresh();
    await _reset();
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(configProvider);
    final pets = ref.watch(petsProvider).valueOrNull ?? const <Pet>[];
    final pet = ref.watch(selectedPetProvider);
    final user = ref.watch(sessionProvider);
    if (user != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => autoAskNotifications(context));
    }
    final petCat = pet == null ? null : config.valueOrNull?.petCategories[pet.kind];
    final forKind = pet == null || petCat == null ? '' : ' ${petKindPlural(pet.kind, context.isAr)}';
    final popular = config.valueOrNull?.popularSearches ?? const <String>[];
    final tabs = config.valueOrNull?.petCategories ?? const <String, int>{};
    final banners = config.valueOrNull?.banners ?? const <PromoBanner>[];
    final because = ref.watch(becauseSearchedProvider).valueOrNull;
    const band = SizedBox(height: 8, child: ColoredBox(color: C.ground));

    return Scaffold(
      backgroundColor: C.surface,
      body: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.axis == Axis.vertical && n.metrics.pixels > n.metrics.maxScrollExtent - 1000) _loadMore();
          return false;
        },
        child: RefreshIndicator(
          color: C.ink,
          edgeOffset: MediaQuery.paddingOf(context).top + 150,
          onRefresh: _refresh,
          child: CustomScrollView(
            slivers: [
              _HomeHeader(tabs: tabs, selected: _tab, onTab: _pickTab, whatsapp: config.valueOrNull?.whatsapp ?? ''),
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _InfoStrip(),
                    if (banners.isNotEmpty) _Banners(banners: banners),
                    config.when(
                      data: (c) => _CategoryRow(categories: c.categories),
                      loading: () => const LoadingBox(height: 100),
                      error: (e, _) => ErrorBox(e, onRetry: () => ref.invalidate(configProvider)),
                    ),
                    if (pets.isNotEmpty) ...[const SizedBox(height: 4), _PetSwitcher(pets: pets, selected: pet)],
                    if (pet != null) _ReorderCard(pet: pet),
                    if (pet == null) const _AddPetCard(),
                    const SizedBox(height: 10),
                    band,
                    const _FlashDeals(),
                    band,
                    if (because != null)
                      ProductRail(
                        title: context.tr('لأنك بحثت عن «${because.$1}»', 'Because you searched “${because.$1}”'),
                        icon: Icons.search_rounded,
                        products: AsyncData(because.$2),
                        action: context.tr('المزيد', 'More'),
                        onAction: () => context.push('/search?q=${Uri.encodeComponent(because.$1)}'),
                      ),
                    const _RecentlyViewed(),
                    ProductRail(
                      title: context.tr('اشتريته قبل', 'Buy again'),
                      icon: Icons.autorenew_rounded,
                      products: ref.watch(purchasedProductsProvider),
                      action: context.tr('طلباتي', 'My orders'),
                      onAction: () => context.go('/orders'),
                    ),
                    ProductRail(
                      title: context.tr('الأكثر مبيعاً$forKind', 'Best sellers$forKind'),
                      icon: Icons.local_fire_department_rounded,
                      products: ref.watch(bestSellersProvider),
                      action: context.tr('المزيد', 'More'),
                      onAction: () => context.push('/best-sellers${petCat == null ? '' : '?cat=$petCat'}'),
                      onRetry: () => ref.invalidate(bestSellersProvider),
                    ),
                    if (popular.isNotEmpty) _PopularSearches(items: popular),
                    const SizedBox(height: 14),
                    band,
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        children: [
                          Text(context.tr('مختار لك', 'For you'), textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          if (_tab == null && (ref.watch(interestsProvider).valueOrNull?.isEmpty == false))
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(context.tr('حسب اللي تبحث عنه وتشوفه', 'Based on what you search and view'),
                                  style: const TextStyle(fontSize: 12, color: C.muted)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(child: _Wall(products: _forYou)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: kTabBarClearance),
                  child: _loading
                      ? const LoadingBox(height: 60)
                      : _error != null
                          ? ErrorBox(_error!, onRetry: _loadMore)
                          : _finished && _forYou.isNotEmpty
                              ? Center(
                                  child: Text(context.tr('شفت كل المنتجات', "You've seen everything"),
                                      style: const TextStyle(color: C.muted, fontSize: 13)),
                                )
                              : const SizedBox(height: 60),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Staggered two-column wall: photos of different heights, 4px gaps on soft grey.
class _Wall extends StatelessWidget {
  const _Wall({required this.products});
  final List<Product> products;

  @override
  Widget build(BuildContext context) {
    if (products.isEmpty) return const SizedBox.shrink();
    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 600 ? 3 : 2;
    // Dokan: tight staggered wall. Alttanin / Pets.sa: an even grid with room between the cards.
    const gap = kDokan ? 4.0 : 10.0;
    final cell = (w - gap * (cols + 1)) / cols;
    final columns = List.generate(cols, (_) => <Widget>[]);
    for (var i = 0; i < products.length; i++) {
      final c = i % cols;
      final row = i ~/ cols;
      // Every third photo in a column is taller, so the two columns drift like a real wall.
      final tall = kDokan && (row + c) % 3 == 0;
      columns[c].add(Padding(
        padding: const EdgeInsets.only(bottom: gap),
        child: ProductCard(products[i],
            index: i, width: null, imageHeight: tall ? cell * 1.22 : cell, key: ValueKey('fy-${products[i].id}')),
      ));
    }
    return ColoredBox(
      color: C.ground,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(gap, gap, gap, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < cols; c++) ...[
              if (c > 0) const SizedBox(width: gap),
              Expanded(child: Column(children: columns[c])),
            ],
          ],
        ),
      ),
    );
  }
}

/// Sticky top: logo + quick actions, the search bar (with photo search), the pet tabs.
class _HomeHeader extends StatelessWidget {
  const _HomeHeader({required this.tabs, required this.selected, required this.onTab, required this.whatsapp});
  final Map<String, int> tabs;
  final int? selected;
  final ValueChanged<int?> onTab;
  final String whatsapp;

  static String _label(BuildContext context, String kind) => switch (kind) {
        'cat' => context.tr('قطط', 'Cats'),
        'dog' => context.tr('كلاب', 'Dogs'),
        'bird' => context.tr('طيور', 'Birds'),
        'fish' => context.tr('أسماك', 'Fish'),
        'small' => context.tr('حيوانات صغيرة', 'Small pets'),
        _ => kind,
      };

  @override
  Widget build(BuildContext context) {
    final entries = tabs.entries.where((e) => e.value > 0).toList();
    final hasTabs = entries.isNotEmpty;
    return SliverAppBar(
      pinned: true,
      floating: true,
      automaticallyImplyLeading: false,
      backgroundColor: kPets ? C.primary : C.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 50,
      titleSpacing: 14,
      centerTitle: kTanin,
      systemOverlayStyle: kPets ? SystemUiOverlayStyle.light : null,
      shape: kPets ? const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(bottom: Radius.circular(26))) : null,
      title: Semantics(
        label: context.tr(Brand.nameAr, Brand.nameEn),
        child: kPets
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                ClipOval(child: Image.asset('assets/brand/logo_circle.png', height: 34, filterQuality: FilterQuality.high)),
                const SizedBox(width: 8),
                Text(context.tr('أهلاً بك في بيتس', 'Welcome to Pets'),
                    style: display(17, weight: FontWeight.w700, color: Colors.white)),
              ])
            : Image.asset('assets/brand/wordmark-2026.png', height: kTanin ? 38 : 34, filterQuality: FilterQuality.high),
      ),
      actions: [
        IconButton(
          tooltip: context.tr('مساعد ${Brand.shortAr}', '${Brand.shortEn} assistant'),
          onPressed: () => context.push('/assistant'),
          icon: Icon(Icons.auto_awesome_outlined, color: kPets ? Colors.white : C.ink),
        ),
        IconButton(
          tooltip: context.tr('كلمنا واتساب', 'WhatsApp us'),
          onPressed: () async {
            final n = whatsapp.replaceAll(RegExp(r'[^0-9]'), '');
            if (n.isEmpty) {
              context.push('/support');
              return;
            }
            final ok = await launchUrl(
              Uri.parse('https://wa.me/$n?text=${Uri.encodeComponent(context.tr('السلام عليكم، عندي استفسار', 'Hello, I have a question'))}'),
              mode: LaunchMode.externalApplication,
            );
            if (!ok && context.mounted) context.push('/support');
          },
          icon: Icon(Icons.support_agent_outlined, color: kPets ? Colors.white : C.ink),
        ),
        const SizedBox(width: 4),
      ],
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(hasTabs ? 100 : 56),
        child: Column(
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(14, 2, 14, 6), child: _SearchBar()),
            if (hasTabs)
              Container(
                height: 44,
                decoration: kDokan ? const BoxDecoration(border: Border(bottom: BorderSide(color: C.line))) : null,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: kDokan ? 6 : 12, vertical: kDokan ? 0 : 5),
                  children: [
                    _Tab(label: context.tr('الكل', 'All'), on: selected == null, onTap: () => onTab(null)),
                    for (final e in entries)
                      _Tab(label: _label(context, e.key), on: selected == e.value, onTap: () => onTab(e.value)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (!kDokan) {
      // Alttanin: green pills on cream. Pets.sa: white pills on the blue header.
      final bg = kPets ? (on ? Colors.white : const Color(0x26FFFFFF)) : (on ? C.primary : C.ground);
      final fg = kPets ? (on ? C.primary : Colors.white) : (on ? Colors.white : C.ink);
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: Semantics(
          selected: on,
          button: true,
          child: Material(
            color: bg,
            shape: StadiumBorder(side: kTanin && !on ? const BorderSide(color: C.line) : BorderSide.none),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: Text(label, style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: fg)),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      selected: on,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? C.ink : Colors.transparent, width: 2.5))),
          child: Text(label,
              style: TextStyle(fontSize: 15, fontWeight: on ? FontWeight.w700 : FontWeight.w400, color: on ? C.ink : C.muted)),
        ),
      ),
    );
  }
}

/// Outlined search pill: hint, photo search, black "بحث" button.
class _SearchBar extends StatelessWidget {
  const _SearchBar();

  @override
  Widget build(BuildContext context) {
    final radius = kDokan ? 21.0 : (kTanin ? 14.0 : 16.0);
    return Container(
      height: kDokan ? 42 : 46,
      decoration: kDokan
          ? BoxDecoration(border: Border.all(color: C.ink, width: 1.6), borderRadius: BorderRadius.circular(21))
          : BoxDecoration(
              color: kTanin ? C.ground : Colors.white,
              borderRadius: BorderRadius.circular(radius),
              border: kTanin ? Border.all(color: C.line) : null,
            ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: context.tr('ابحث في المتجر', 'Search the store'),
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(radius),
                onTap: () => context.push('/search'),
                child: Row(
                  children: [
                    const SizedBox(width: 12),
                    const Icon(Icons.search_rounded, color: C.muted, size: 20),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(context.tr('رمل قطط، أكل جاف، ألعاب…', 'Cat litter, dry food, toys…'),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.faint, fontSize: 14)),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: context.tr('البحث بالصورة', 'Search by photo'),
            icon: Icon(Icons.photo_camera_outlined, color: kDokan ? C.ink : C.primary, size: 22),
            onPressed: () => context.push('/search-photo'),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: kDokan
                ? Material(
                    color: C.ink,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => context.push('/search'),
                      child: SizedBox(
                        height: 32,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Center(
                            child: Text(context.tr('بحث', 'Search'),
                                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ),
                    ),
                  )
                : Material(
                    color: kTanin ? C.primary : C.accent,
                    shape: kTanin ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)) : const CircleBorder(),
                    child: InkWell(
                      customBorder: kTanin ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)) : const CircleBorder(),
                      onTap: () => context.push('/search'),
                      child: SizedBox(
                        width: 38,
                        height: 38,
                        child: Icon(Icons.search_rounded, color: Colors.white, size: 22, semanticLabel: context.tr('بحث', 'Search')),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Thin green strip: delivery and genuine products (Dokan green = information).
class _InfoStrip extends StatelessWidget {
  const _InfoStrip();

  @override
  Widget build(BuildContext context) {
    Widget item(IconData i, String t) => Flexible(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(child: Icon(i, size: 16, color: C.brand)),
              const SizedBox(width: 4),
              Flexible(
                child: Text(t,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: C.brand, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        );
    if (kPets) return const SizedBox(height: 6);
    return Container(
      decoration: BoxDecoration(color: C.brandWash, borderRadius: kTanin ? BorderRadius.circular(12) : null),
      margin: kTanin ? const EdgeInsets.fromLTRB(14, 10, 14, 0) : null,
      padding: const EdgeInsets.symmetric(vertical: kTanin ? 9 : 7, horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          item(Icons.local_shipping_outlined, context.tr('توصيل الرياض 24–48 ساعة', 'Riyadh delivery in 24–48h')),
          const SizedBox(width: 14),
          item(Icons.verified_outlined, context.tr('منتجات أصلية', 'Genuine products')),
        ],
      ),
    );
  }
}

/// Round category shortcuts in one sideways row, on soft-grey circles.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.categories});
  final List<Category> categories;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    final scale = (MediaQuery.textScalerOf(context).scale(12) / 12).clamp(1.0, 1.6);
    return SizedBox(
      height: 62 + 8 + 34 * scale + 20,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final c = categories[i];
          return Semantics(
            button: true,
            label: c.name,
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => context.push('/category/${c.id}?name=${Uri.encodeComponent(c.name)}'),
              child: SizedBox(
                width: 66,
                child: Column(
                  children: [
                    Container(
                      width: 62,
                      height: 62,
                      clipBehavior: Clip.antiAlias,
                      decoration: kDokan
                          ? const BoxDecoration(color: C.photo, shape: BoxShape.circle)
                          : kTanin
                              ? BoxDecoration(color: C.photo, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.line))
                              : BoxDecoration(
                                  color: C.brandWash,
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: const [BoxShadow(color: Color(0x12101A5C), blurRadius: 10, offset: Offset(0, 3))],
                                ),
                      child: NetImage(c.image, tint: kPets ? C.brandWash : C.photo, radius: 0, padding: 6),
                    ),
                    const SizedBox(height: 6),
                    Text(c.name,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, height: 1.25)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Banners from the store settings (only shown when the store has some).
class _Banners extends StatefulWidget {
  const _Banners({required this.banners});
  final List<PromoBanner> banners;

  @override
  State<_Banners> createState() => _BannersState();
}

class _BannersState extends State<_Banners> {
  final _controller = PageController();
  Timer? _auto;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    if (widget.banners.length > 1) {
      _auto = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!mounted || !_controller.hasClients || MediaQuery.disableAnimationsOf(context)) return;
        _controller.animateToPage((_page + 1) % widget.banners.length,
            duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
      });
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 2.4,
      child: Stack(
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: widget.banners.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) {
              final b = widget.banners[i];
              return Semantics(
                button: b.link.isNotEmpty,
                label: b.title,
                child: GestureDetector(
                  onTap: () {
                    if (b.link.startsWith('/')) context.push(b.link);
                  },
                  child: NetImage(b.image, tint: C.photo, radius: 0, padding: 0, fit: BoxFit.cover),
                ),
              );
            },
          ),
          if (widget.banners.length > 1)
            PositionedDirectional(
              bottom: 8,
              start: 0,
              end: 0,
              child: ExcludeSemantics(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < widget.banners.length; i++)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == _page ? 14 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: i == _page ? Colors.white : Colors.white.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Flash deals: bolt + title + live countdown + "more", then compact square deals.
class _FlashDeals extends ConsumerWidget {
  const _FlashDeals();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(offersProvider);
    final list = offers.valueOrNull;
    if (offers.hasError || (offers.hasValue && (list == null || list.isEmpty))) return const SizedBox.shrink();
    final deals = [...?list]..sort((a, b) => b.discountPercent.compareTo(a.discountPercent));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 4, 2),
          child: Row(
            children: [
              const ExcludeSemantics(child: Icon(Icons.bolt_rounded, color: kSale, size: 22)),
              const SizedBox(width: 4),
              Text(context.tr('عروض فلاش', 'Flash deals'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              const MidnightCountdown(),
              const Spacer(),
              TextButton(
                onPressed: () => context.push('/offers'),
                style: TextButton.styleFrom(foregroundColor: C.muted, minimumSize: const Size(48, 44)),
                child: Text(context.tr('المزيد ›', 'More ›'), style: const TextStyle(fontSize: 13)),
              ),
            ],
          ),
        ),
        offers.isLoading
            ? const LoadingBox(height: 150)
            : SizedBox(
                height: 104 + 30 * (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 1.6) + 14,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  itemCount: deals.length > 10 ? 10 : deals.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final p = deals[i];
                    return Semantics(
                      button: true,
                      label: '${p.name} ${p.price.label}',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: () => context.push('/product/${p.id}'),
                        child: SizedBox(
                          width: 104,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                height: 104,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ColoredBox(color: C.photo, child: NetImage(p.image, tint: C.photo, radius: 0, padding: 8)),
                                    if (p.discountPercent > 0)
                                      PositionedDirectional(top: 0, start: 0, child: DiscountTag(p.discountPercent)),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 5),
                              SalePrice(p, size: 14),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
      ],
    );
  }
}

class _PetSwitcher extends ConsumerWidget {
  const _PetSwitcher({required this.pets, required this.selected});
  final List<Pet> pets;
  final Pet? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (pets.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 90,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        children: [
          for (final p in pets)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 14),
              child: Semantics(
                button: true,
                selected: p.id == selected?.id,
                label: p.name,
                child: GestureDetector(
                  onTap: () {
                    if (p.id == selected?.id) {
                      context.push('/pet/${p.id}');
                    } else {
                      ref.read(selectedPetIdProvider.notifier).state = p.id;
                    }
                  },
                  child: Column(
                    children: [
                      PetAvatar(pet: p, selected: p.id == selected?.id),
                      const SizedBox(height: 6),
                      Text(p.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          Semantics(
            button: true,
            label: context.tr('أضف حيوان', 'Add a pet'),
            child: GestureDetector(
              onTap: () async {
                if (await requireLogin(context, ref) && context.mounted) context.push('/pet-edit');
              },
              child: Column(
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.faint, width: 1.5)),
                    child: const Icon(Icons.add_rounded, color: C.muted),
                  ),
                  const SizedBox(height: 6),
                  Text(context.tr('أضف', 'Add'),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.muted)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReorderCard extends ConsumerWidget {
  const _ReorderCard({required this.pet});
  final Pet pet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(petStockProvider(pet.id)).valueOrNull ?? const <StockItem>[];
    if (stock.isEmpty) return const SizedBox.shrink();
    final item = (stock.toList()..sort((a, b) => a.daysLeft.compareTo(b.daysLeft))).first;
    final title = item.low
        ? context.tr('أكل ${pet.name} قرب يخلص', "${pet.name}'s food is running low")
        : context.tr('${item.name} يكفي ${pet.name} للحين', '${pet.name} still has ${item.name}');
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: C.brand, borderRadius: BorderRadius.circular(10)),
        child: Stack(
          children: [
            const PositionedDirectional(
              end: -30,
              bottom: -40,
              child: CircleAvatar(radius: 70, backgroundColor: Color(0xFF165B52)),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          const Icon(Icons.autorenew_rounded, size: 14, color: Color(0xFFFFC8A1)),
                          const SizedBox(width: 6),
                          Text(context.tr('تذكير إعادة الطلب', 'Reorder reminder'),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFFFC8A1))),
                        ]),
                        const SizedBox(height: 6),
                        Text(title, style: display(18, color: Colors.white)),
                        const SizedBox(height: 4),
                        Text(
                          item.daysLeft <= 0
                              ? context.tr('المفروض خلص، اطلبه الحين', 'Probably finished — order now')
                              : context.tr('باقي تقريباً ${item.daysLeft} أيام', 'About ${item.daysLeft} days left'),
                          style: const TextStyle(fontSize: 13, color: Color(0xFFCFE3DD)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: C.accent,
                      foregroundColor: C.ink,
                      minimumSize: const Size(0, 46),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: () => context.push('/product/${item.productId}'),
                    child: Text(context.tr('اطلبه', 'Order')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddPetCard extends ConsumerWidget {
  const _AddPetCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
      child: Material(
        color: C.brandWash,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () async {
            if (await requireLogin(context, ref) && context.mounted) context.push('/pet-edit');
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                const ExcludeSemantics(child: Icon(Icons.pets_rounded, color: C.brand, size: 22)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr('عرّفنا على حيوانك', 'Tell us about your pet'),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.brand)),
                      Text(context.tr('نختار لك اللي يناسبه ونذكرك قبل ما يخلص أكله', "We'll pick what suits them and remind you before food runs out"),
                          style: const TextStyle(fontSize: 12, color: C.brand)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: C.brand),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentlyViewed extends ConsumerWidget {
  const _RecentlyViewed();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(recentlyViewedProvider).isEmpty) return const SizedBox.shrink();
    return ProductRail(
      title: context.tr('شاهدتها مؤخراً', 'Recently viewed'),
      icon: Icons.history_rounded,
      products: ref.watch(recentlyViewedProductsProvider),
      action: context.tr('مسح', 'Clear'),
      onAction: () => ref.read(recentlyViewedProvider.notifier).clear(),
    );
  }
}

class _PopularSearches extends StatelessWidget {
  const _PopularSearches({required this.items});
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.tr('الناس تدوّر على', 'People are searching for'), style: display(17)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final q in items.take(10))
                ActionChip(
                  label: Text(q),
                  avatar: const Icon(Icons.trending_up_rounded, size: 16, color: C.primary),
                  onPressed: () => context.push('/search?q=${Uri.encodeComponent(q)}'),
                  backgroundColor: C.surface,
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.chip)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

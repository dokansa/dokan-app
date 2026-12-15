import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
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

/// Home in the big-marketplace style: sticky search with pet tabs, full-width banners,
/// round categories, daily flash deals with a countdown, rails, and an endless "for you" grid.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Selected pet tab (a store category), null = everything.
  int? _tab;

  // Endless "for you" grid, one page at a time (light on the store).
  final _forYou = <Product>[];
  int _page = 1;
  int _pages = 1;
  bool _loading = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore(reset: true));
  }

  Future<void> _loadMore({bool reset = false}) async {
    if (_loading) return;
    if (!reset && _page > _pages) return;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _forYou.clear();
        _page = 1;
        _pages = 1;
      }
    });
    try {
      final (list, pages) = await ref.read(storeApiProvider).products(
            category: _tab,
            orderBy: 'popularity',
            page: _page,
          );
      if (!mounted) return;
      final seen = _forYou.map((p) => p.id).toSet();
      setState(() {
        _forYou.addAll(list.where((p) => seen.add(p.id)));
        _pages = pages;
        _page++;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _pickTab(int? id) {
    if (_tab == id) return;
    setState(() => _tab = id);
    _loadMore(reset: true);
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
    await Future.wait([
      ref.read(cartProvider.notifier).refresh(),
      _loadMore(reset: true),
    ]);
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

    return Scaffold(
      backgroundColor: const Color(0xFFF6F6F4),
      body: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.axis == Axis.vertical && n.metrics.pixels > n.metrics.maxScrollExtent - 900) _loadMore();
          return false;
        },
        child: RefreshIndicator(
          color: C.primary,
          edgeOffset: MediaQuery.paddingOf(context).top + 150,
          onRefresh: _refresh,
          child: CustomScrollView(
            slivers: [
              _HomeHeader(
                tabs: tabs,
                selected: _tab,
                onTab: _pickTab,
                whatsapp: config.valueOrNull?.whatsapp ?? '',
              ),
              if (banners.isNotEmpty) SliverToBoxAdapter(child: _Banners(banners: banners)),
              const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.only(top: 10), child: TrustStrip())),
              SliverToBoxAdapter(
                child: config.when(
                  data: (c) => _CategoryGrid(categories: c.categories),
                  loading: () => const LoadingBox(height: 180),
                  error: (e, _) => ErrorBox(e, onRetry: () => ref.invalidate(configProvider)),
                ),
              ),
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (pets.isNotEmpty) ...[const SizedBox(height: 8), _PetSwitcher(pets: pets, selected: pet)],
                    if (pet != null) _ReorderCard(pet: pet),
                    if (pet == null) ...[const SizedBox(height: 12), const _AddPetCard()],
                    const _FlashDeals(),
                    if (pet != null)
                      ProductRail(
                        title: context.tr('مختار لـ${pet.name}', 'Picked for ${pet.name}'),
                        icon: Icons.pets_rounded,
                        products: ref.watch(forPetProvider),
                        onRetry: () => ref.invalidate(forPetProvider),
                      ),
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
                      hideWhenEmpty: false,
                      onRetry: () => ref.invalidate(bestSellersProvider),
                    ),
                    const _RecentlyViewed(),
                    ProductRail(
                      title: context.tr('وصل حديثاً$forKind', 'New arrivals$forKind'),
                      icon: Icons.fiber_new_rounded,
                      products: ref.watch(newArrivalsProvider),
                      action: context.tr('المزيد', 'More'),
                      onAction: () => context.push('/new${petCat == null ? '' : '?cat=$petCat'}'),
                    ),
                    if (popular.isNotEmpty) _PopularSearches(items: popular),
                    const SizedBox(height: 18),
                    ShopSectionTitle(context.tr('مختار لك', 'For you'), icon: Icons.favorite_rounded),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverGrid(
                  gridDelegate: productGridDelegate(context),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => ProductCard(_forYou[i], index: i, width: null, key: ValueKey('fy-${_forYou[i].id}')),
                    childCount: _forYou.length,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(top: 12, bottom: kTabBarClearance),
                  child: _loading
                      ? const LoadingBox(height: 60)
                      : _error != null
                          ? ErrorBox(_error!, onRetry: _loadMore)
                          : _page > _pages && _forYou.isNotEmpty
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

/// Sticky top: logo + quick actions, the search bar, and the pet tabs.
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
      backgroundColor: C.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      toolbarHeight: 54,
      titleSpacing: 12,
      title: Semantics(
        label: context.tr('دكان السعودية', 'Dokan Saudi'),
        child: Image.asset('assets/brand/wordmark-2026.png', height: 34, filterQuality: FilterQuality.high),
      ),
      actions: [
        IconButton(
          tooltip: context.tr('مساعد دكان', 'Dokan assistant'),
          onPressed: () => context.push('/assistant'),
          icon: const Icon(Icons.auto_awesome_outlined, color: C.ink),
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
          icon: const Icon(Icons.support_agent_rounded, color: C.ink),
        ),
        const SizedBox(width: 4),
      ],
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(hasTabs ? 104 : 60),
        child: Column(
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(12, 2, 12, 8), child: _SearchBar()),
            if (hasTabs)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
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
    return Semantics(
      selected: on,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: on ? C.ink : Colors.transparent, width: 2.5)),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: on ? FontWeight.w800 : FontWeight.w500,
              color: on ? C.ink : C.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.tr('ابحث في المتجر', 'Search the store'),
      child: Material(
        color: const Color(0xFFF2F2F0),
        borderRadius: BorderRadius.circular(R.chip),
        child: InkWell(
          borderRadius: BorderRadius.circular(R.chip),
          onTap: () => context.push('/search'),
          child: SizedBox(
            height: 46,
            child: Row(
              children: [
                const SizedBox(width: 14),
                const ExcludeSemantics(child: Icon(Icons.search_rounded, color: C.muted)),
                const SizedBox(width: 8),
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(context.tr('وش تدور؟ أكل، رمل، ألعاب…', 'What are you looking for?'),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.muted, fontSize: 14.5)),
                  ),
                ),
                IconButton(
                  tooltip: context.tr('البحث بالصورة', 'Search by photo'),
                  icon: const Icon(Icons.photo_camera_outlined, color: C.ink),
                  onPressed: () => context.push('/search-photo'),
                ),
                const SizedBox(width: 2),
              ],
            ),
          ),
        ),
      ),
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
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: C.primary, borderRadius: BorderRadius.circular(24)),
        child: Stack(
          children: [
            const PositionedDirectional(
              end: -30,
              bottom: -40,
              child: CircleAvatar(radius: 70, backgroundColor: C.primarySoft),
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
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
      child: Material(
        color: C.primary,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () async {
            if (await requireLogin(context, ref) && context.mounted) context.push('/pet-edit');
          },
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.tr('عرّفنا على حيوانك', 'Tell us about your pet'), style: display(18, color: Colors.white)),
                      const SizedBox(height: 4),
                      Text(
                        context.tr('نقترح لك اللي يناسبه ونذكرك قبل ما يخلص أكله',
                            "We'll suggest what suits them and remind you before their food runs out"),
                        style: const TextStyle(fontSize: 13, color: Color(0xFFCFE3DD)),
                      ),
                    ],
                  ),
                ),
                const CircleAvatar(radius: 24, backgroundColor: C.accent, child: Icon(Icons.pets_rounded, color: C.ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Round category shortcuts, two rows that scroll sideways.
class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({required this.categories});
  final List<Category> categories;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    final scale = (MediaQuery.textScalerOf(context).scale(12) / 12).clamp(1.0, 1.6);
    final cell = 62 + 6 + 34 * scale;
    final rows = categories.length > 10 ? 2 : 1;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        height: cell * rows + (rows - 1) * 8,
        child: GridView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: rows,
            mainAxisSpacing: 4,
            crossAxisSpacing: 8,
            mainAxisExtent: 76,
          ),
          itemCount: categories.length,
          itemBuilder: (context, i) {
            final c = categories[i];
            return Semantics(
              button: true,
              label: c.name,
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => context.push('/category/${c.id}?name=${Uri.encodeComponent(c.name)}'),
                child: Column(
                  children: [
                    Container(
                      width: 62,
                      height: 62,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(color: C.tints[i % C.tints.length], shape: BoxShape.circle),
                      child: NetImage(c.image, tint: C.tints[i % C.tints.length], radius: 0, padding: 8),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      c.name,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.25),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Full-width banners that turn by themselves, with page dots.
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
        if (!mounted || !_controller.hasClients) return;
        // Respect "reduce motion": no automatic turning.
        if (MediaQuery.disableAnimationsOf(context)) return;
        final next = (_page + 1) % widget.banners.length;
        _controller.animateToPage(next, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 2.2,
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
                      child: CachedNetworkImage(
                        imageUrl: b.image,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => const ColoredBox(color: C.mint),
                        errorWidget: (_, __, ___) => const ColoredBox(color: C.mint),
                      ),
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
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == _page ? 16 : 6,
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
        ),
      ),
    );
  }
}

/// Daily flash deals: lightning title, countdown to midnight, sideways cards.
class _FlashDeals extends ConsumerWidget {
  const _FlashDeals();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(offersProvider);
    final list = offers.valueOrNull;
    if (offers.hasError || (offers.hasValue && (list == null || list.isEmpty))) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 14, 12, 0),
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment(0, -0.2),
          colors: [C.peach, C.surface],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopSectionTitle(
            context.tr('عروض فلاش', 'Flash deals'),
            icon: Icons.bolt_rounded,
            trailing: const MidnightCountdown(),
            onMore: () => context.push('/offers'),
          ),
          offers.when(
            loading: () => const LoadingBox(height: 200),
            error: (_, __) => const SizedBox.shrink(),
            data: (items) => SizedBox(
              height: 128 + cardInfoHeight(context),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ProductCard(items[i], index: i, width: 128, key: ValueKey('fl-${items[i].id}')),
              ),
            ),
          ),
        ],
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
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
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

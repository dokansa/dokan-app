import 'package:flutter/material.dart';
import 'brand.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'l10n/lang.dart';
import 'models/models.dart';
import 'screens/account_screen.dart';
import 'screens/assistant_screen.dart';
import 'screens/cart_screen.dart';
import 'screens/catalog_screens.dart';
import 'screens/order_success_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/order_screens.dart';
import 'screens/payment_screen.dart';
import 'screens/pet_screens.dart';
import 'screens/policies_screen.dart';
import 'screens/product_screen.dart';
import 'screens/search_screen.dart';
import 'screens/support_screen.dart';
import 'screens/complaints_screens.dart';
import 'screens/favorites_screen.dart';
import 'screens/visual_search_screen.dart';
import 'screens/welcome_screen.dart';
import 'state/providers.dart';
import 'theme.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Onboarding.done ? '/' : '/welcome',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _Shell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, __) => const HomeScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/categories', builder: (_, __) => const CategoriesScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/cart', builder: (_, __) => const CartScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/orders', builder: (_, __) => const OrdersScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/account', builder: (_, __) => const AccountScreen())]),
        ],
      ),
      GoRoute(
        path: '/product/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => ProductScreen(id: int.parse(s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/category/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => ProductListScreen(
          title: s.uri.queryParameters['name'] ?? '',
          query: ProductQuery(category: int.parse(s.pathParameters['id']!)),
        ),
      ),
      GoRoute(
        path: '/search',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => SearchScreen(initial: s.uri.queryParameters['q'] ?? ''),
      ),
      GoRoute(
        path: '/welcome',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, __) => const WelcomeScreen(),
      ),
      GoRoute(
        path: '/search-photo',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => VisualSearchScreen(camera: s.uri.queryParameters['src'] != 'gallery'),
      ),
      GoRoute(
        path: '/assistant',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => AssistantScreen(initial: s.uri.queryParameters['q'] ?? ''),
      ),
      GoRoute(
        path: '/policies',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, __) => const PoliciesScreen(),
      ),
      GoRoute(
        path: '/policy/:key',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => PolicyScreen(policyKey: s.pathParameters['key']!),
      ),
      GoRoute(
        path: '/offers',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, __) => ProductListScreen(
          title: context.tr('العروض', 'Offers'),
          query: const ProductQuery(onSale: true, orderBy: 'discount'),
          header: const OffersHeader(),
        ),
      ),
      GoRoute(
        path: '/favorites',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, s) => const FavoritesScreen(),
      ),
      GoRoute(
        path: '/best-sellers',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, s) => ProductListScreen(
          title: context.tr('الأكثر مبيعاً', 'Best sellers'),
          query: ProductQuery(category: int.tryParse(s.uri.queryParameters['cat'] ?? ''), orderBy: 'popularity'),
        ),
      ),
      GoRoute(
        path: '/new',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, s) => ProductListScreen(
          title: context.tr('وصل حديثاً', 'New arrivals'),
          query: ProductQuery(category: int.tryParse(s.uri.queryParameters['cat'] ?? ''), orderBy: 'date'),
        ),
      ),
      GoRoute(
        path: '/pay',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => PaymentScreen(args: s.extra! as PaymentArgs),
      ),
      GoRoute(
        path: '/checkout',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, __) => const CartScreen(checkout: true),
      ),
      GoRoute(
        path: '/order-success/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => OrderSuccessScreen(id: int.parse(s.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/order/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => OrderScreen(
          id: int.parse(s.pathParameters['id']!),
          justPlaced: s.uri.queryParameters['new'] == '1',
        ),
      ),
      GoRoute(
        path: '/pet/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => PetScreen(id: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/pet-edit',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => PetEditScreen(pet: s.extra as Pet?),
      ),
      GoRoute(
        path: '/support',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => SupportScreen(orderId: int.tryParse(s.uri.queryParameters['order'] ?? '')),
      ),
      GoRoute(
        path: '/complaints',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, __) => const ComplaintsScreen(),
      ),
      GoRoute(
        path: '/complaint-new',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => ComplaintFormScreen(
          orderId: int.tryParse(s.uri.queryParameters['order'] ?? ''),
          category: s.uri.queryParameters['cat'],
        ),
      ),
      GoRoute(
        path: '/complaint/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => ComplaintScreen(id: int.tryParse(s.pathParameters['id']!) ?? 0),
      ),
      GoRoute(
        path: '/login',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, __) => const LoginScreen(),
      ),
    ],
  );
});

class _Shell extends ConsumerWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(cartCountProvider);
    final tabs = [
      (Icons.home_outlined, context.tr('الرئيسية', 'Home')),
      (Icons.grid_view_rounded, context.tr('الأقسام', 'Shop')),
      (Icons.shopping_bag_outlined, context.tr('السلة', 'Cart')),
      (Icons.inventory_2_outlined, context.tr('طلباتي', 'Orders')),
      (Icons.person_outline_rounded, context.tr('حسابي', 'Account')),
    ];
    if (kTanin) return _TaninShell(shell: shell, tabs: tabs, count: count);
    if (kPets) return _PetsShell(shell: shell, tabs: tabs, count: count);
    return Scaffold(
      extendBody: true,
      body: shell,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(color: C.surface, border: Border(top: BorderSide(color: C.line))),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                for (var i = 0; i < tabs.length; i++)
                  Expanded(
                    child: Semantics(
                      selected: shell.currentIndex == i,
                      button: true,
                      label: i == 2 && count > 0 ? '${tabs[i].$2} $count' : tabs[i].$2,
                      excludeSemantics: true,
                      child: InkResponse(
                        onTap: () => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Badge(
                              isLabelVisible: i == 2 && count > 0,
                              label: Text('$count', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                              backgroundColor: C.accentText,
                              child: Icon(tabs[i].$1, size: 24, color: shell.currentIndex == i ? C.ink : C.faint),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              tabs[i].$2,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: shell.currentIndex == i ? FontWeight.w700 : FontWeight.w500,
                                color: shell.currentIndex == i ? C.ink : C.faint,
                              ),
                            ),
                          ],
                        ),
                      ),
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

/// Alttanin: a floating dark-green pill; the selected tab is a cream capsule with its label.
class _TaninShell extends StatelessWidget {
  const _TaninShell({required this.shell, required this.tabs, required this.count});
  final StatefulNavigationShell shell;
  final List<(IconData, String)> tabs;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: shell,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Container(
            height: 62,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: C.primary,
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [BoxShadow(color: Color(0x330B3D30), blurRadius: 18, offset: Offset(0, 6))],
            ),
            child: Row(
              children: [
                for (var i = 0; i < tabs.length; i++)
                  Expanded(
                    flex: shell.currentIndex == i ? 2 : 1,
                    child: Semantics(
                      selected: shell.currentIndex == i,
                      button: true,
                      label: i == 2 && count > 0 ? '${tabs[i].$2} $count' : tabs[i].$2,
                      excludeSemantics: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                        child: Center(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                            height: 42,
                            padding: EdgeInsets.symmetric(horizontal: shell.currentIndex == i ? 12 : 0),
                            decoration: BoxDecoration(
                              color: shell.currentIndex == i ? C.ground : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Badge(
                                  isLabelVisible: i == 2 && count > 0,
                                  label: Text('$count', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                  backgroundColor: C.accentStrong,
                                  child: Icon(tabs[i].$1, size: 23, color: shell.currentIndex == i ? C.primary : const Color(0xCCF7F5EF)),
                                ),
                                if (shell.currentIndex == i) ...[
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(tabs[i].$2,
                                        maxLines: 1,
                                        overflow: TextOverflow.clip,
                                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.primary)),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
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

/// Pets.sa: a white bar with rounded top corners and a raised round cart button in the middle.
class _PetsShell extends StatelessWidget {
  const _PetsShell({required this.shell, required this.tabs, required this.count});
  final StatefulNavigationShell shell;
  final List<(IconData, String)> tabs;
  final int count;

  @override
  Widget build(BuildContext context) {
    Widget item(int i) {
      final on = shell.currentIndex == i;
      return Expanded(
        child: Semantics(
          selected: on,
          button: true,
          label: tabs[i].$2,
          excludeSemantics: true,
          child: InkResponse(
            onTap: () => shell.goBranch(i, initialLocation: i == shell.currentIndex),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(tabs[i].$1, size: 24, color: on ? C.primary : C.faint),
                const SizedBox(height: 3),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: on ? 18 : 0,
                  height: 4,
                  decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(2)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final cartOn = shell.currentIndex == 2;
    return Scaffold(
      extendBody: true,
      body: shell,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [BoxShadow(color: Color(0x1A101A5C), blurRadius: 20, offset: Offset(0, -4))],
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(
              children: [
                item(0),
                item(1),
                Expanded(
                  child: Semantics(
                    selected: cartOn,
                    button: true,
                    label: count > 0 ? '${tabs[2].$2} $count' : tabs[2].$2,
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: () => shell.goBranch(2, initialLocation: cartOn),
                      child: Center(
                        child: Transform.translate(
                          offset: const Offset(0, -14),
                          child: Badge(
                            isLabelVisible: count > 0,
                            label: Text('$count', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                            backgroundColor: C.accentStrong,
                            offset: const Offset(-2, 2),
                            child: Container(
                              width: 58,
                              height: 58,
                              decoration: BoxDecoration(
                                color: C.primary,
                                shape: BoxShape.circle,
                                border: Border.all(color: C.surface, width: 4),
                                boxShadow: const [BoxShadow(color: Color(0x551134ED), blurRadius: 14, offset: Offset(0, 5))],
                              ),
                              child: Icon(cartOn ? Icons.shopping_bag_rounded : Icons.shopping_bag_outlined, color: Colors.white, size: 26),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                item(3),
                item(4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom padding so scrolling content clears the floating tab bar.
const double kTabBarClearance = 96;

/// Exact height the floating tab bar covers at the bottom (bar + its margin + phone's gesture area).
double tabBarSpace(BuildContext context) {
  // Phones with on-screen buttons report the inset differently; take the larger of the two
  // (inside the shell, padding.bottom is the real height the tab bar covers).
  final view = MediaQuery.viewPaddingOf(context).bottom;
  final sys = View.of(context).viewPadding.bottom / View.of(context).devicePixelRatio;
  final inset = [view, sys, 0.0].reduce((a, b) => a > b ? a : b);
  final fromBar = MediaQuery.paddingOf(context).bottom;
  final calc = (kTanin ? 72 : (kPets ? 61 : 57)) + inset;
  return fromBar > calc ? fromBar : calc;
}

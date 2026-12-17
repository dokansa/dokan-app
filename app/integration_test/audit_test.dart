// Full-app check on a small phone: every screen is opened, scrolled and captured, and every
// layout/render error is printed as "AUDIT_ERR <screen>: <message>" so it can be fixed.
// Guest session only: nothing is ordered or changed on the store.
import 'package:dokan_app/api/client.dart';
import 'package:dokan_app/l10n/lang.dart';
import 'package:dokan_app/main.dart';
import 'package:dokan_app/router.dart';
import 'package:dokan_app/screens/welcome_screen.dart';
import 'package:dokan_app/state/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

const lang = String.fromEnvironment('SHOT_LANG', defaultValue: 'ar');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app audit $lang', (tester) async {
    var screen = 'start';
    final seen = <String>{};
    final original = FlutterError.onError;
    FlutterError.onError = (d) {
      final msg = d.exceptionAsString().split('\n').first;
      final where = d.informationCollector?.call().map((e) => e.toString()).firstWhere(
                (s) => s.contains('.dart:'),
                orElse: () => '',
              ) ??
          '';
      final key = '$screen|$msg|$where';
      if (seen.add(key)) debugPrint('AUDIT_ERR $screen: $msg ${where.replaceAll('\n', ' ')}');
    };
    SharedPreferences.setMockInitialValues({'onboarded_v1': true, 'app_lang': lang});
    final prefs = await SharedPreferences.getInstance();
    await AppLang.load(prefs);
    await Onboarding.load(prefs);
    await initializeDateFormatting('ar');
    await initializeDateFormatting('en');
    final client = await ApiClient.create();
    final container = ProviderContainer(overrides: [apiClientProvider.overrideWithValue(client)]);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const DokanApp()));
    await binding.convertFlutterSurfaceToImage();

    Future<void> settle([int seconds = 6]) async {
      for (var i = 0; i < seconds * 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    var n = 0;
    Future<void> shot(String name) async {
      await settle(1);
      debugPrint('AUDIT_SHOT $name');
      n++;
      await binding.takeScreenshot('${lang}_${n.toString().padLeft(2, '0')}_$name');
    }

    Future<void> scrollShots(String name, {int pages = 3}) async {
      for (var p = 1; p <= pages; p++) {
        final s = find.byType(Scrollable);
        if (s.evaluate().isEmpty) return;
        try {
          await tester.drag(s.first, const Offset(0, -1400), warnIfMissed: false);
        } catch (_) {}
        await settle(2);
        await shot('${name}_s$p');
      }
    }

    Future<void> visit(String name, void Function() go, {int wait = 5, int pages = 1}) async {
      screen = name;
      try {
        go();
        await settle(wait);
        await shot(name);
        await scrollShots(name, pages: pages);
      } catch (e) {
        debugPrint('AUDIT_ERR $name: visit failed $e');
      }
    }

    final router = container.read(routerProvider);
    final store = container.read(storeApiProvider);

    screen = 'home';
    await settle(14);
    await shot('home');
    await scrollShots('home', pages: 3);

    await visit('categories', () => router.go('/categories'));
    var (found, _) = await store.products(search: lang == 'ar' ? 'رويال كانين' : 'Royal Canin', perPage: 10);
    if (found.isEmpty) (found, _) = await store.products(perPage: 10);
    final product = found.firstWhere((p) => p.images.isNotEmpty, orElse: () => found.first);
    if (product.categoryIds.isNotEmpty) {
      await visit('category', () => router.push('/category/${product.categoryIds.last}'));
      router.pop();
    }
    await visit('product', () => router.push('/product/${product.id}'), wait: 7, pages: 2);
    router.pop();
    // A variable product (options) if there is one.
    final variable = found.where((p) => p.type == 'variable').toList();
    if (variable.isNotEmpty) {
      await visit('product_options', () => router.push('/product/${variable.first.id}'), pages: 1);
      router.pop();
    }
    await visit('offers', () => router.push('/offers'), wait: 7);
    router.pop();
    await visit('best_sellers', () => router.push('/best-sellers'));
    router.pop();
    await visit('new', () => router.push('/new'));
    router.pop();
    await visit('search', () => router.push('/search?q=${Uri.encodeComponent(lang == 'ar' ? 'رمل قطط' : 'cat litter')}'), wait: 7);
    router.pop();
    await visit('search_empty', () => router.push('/search'), pages: 0);
    router.pop();
    // Photo search opens the camera at once (by design) — skipped on the emulator.
    await visit('assistant', () => router.push('/assistant'), pages: 1);
    router.pop();

    // Empty cart first, then a guest cart with items (nothing is ordered).
    await visit('cart_empty', () => router.go('/cart'), pages: 0);
    for (final p in found.take(3)) {
      try {
        await store.addItem(p.id, 1);
      } catch (_) {}
    }
    await container.read(cartProvider.notifier).refresh();
    await visit('cart', () => router.go('/cart'), wait: 8, pages: 2);
    // Dismiss a low-stock sheet if it opened.
    if (find.byType(BottomSheet).evaluate().isNotEmpty) {
      await shot('cart_lowstock_sheet');
      await tester.tapAt(const Offset(20, 60));
      await settle(2);
    }
    await visit('checkout', () => router.push('/checkout'), wait: 7, pages: 2);
    router.pop();

    await visit('favorites_empty', () => router.push('/favorites'), pages: 0);
    router.pop();
    await visit('orders', () => router.go('/orders'), pages: 0);
    await visit('account', () => router.go('/account'), pages: 2);
    await visit('login', () => router.push('/login'), pages: 0);
    router.pop();
    await visit('policies', () => router.push('/policies'), pages: 1);
    router.pop();
    await visit('support', () => router.push('/support'), pages: 1);
    router.pop();
    await visit('complaints', () => router.push('/complaints'), pages: 0);
    router.pop();
    await visit('pet_edit', () => router.push('/pet-edit'), pages: 1);
    router.pop();
    await visit('welcome', () => router.go('/welcome'), pages: 0);

    // Clear the guest cart again.
    try {
      final c = container.read(cartProvider).valueOrNull;
      if (c != null) await container.read(cartProvider.notifier).removeAll(c.items.map((i) => i.key).toList());
    } catch (_) {}
    debugPrint('AUDIT_DONE $lang');
    FlutterError.onError = original;
  }, timeout: const Timeout(Duration(minutes: 50)));
}

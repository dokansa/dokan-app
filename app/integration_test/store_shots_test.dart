// Real screens of the app for the App Store listing. Run on an emulator with:
//   flutter drive --driver=test_driver/shots.dart --target=integration_test/store_shots_test.dart --dart-define=SHOT_LANG=ar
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

  testWidgets('store screenshots $lang', (tester) async {
    // Small layout warnings on this screen size must not stop the run.
    final original = FlutterError.onError;
    FlutterError.onError = (d) => debugPrint('ignored: ${d.exceptionAsString().split('\n').first}');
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

    Future<void> settle([int seconds = 8]) async {
      for (var i = 0; i < seconds * 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> shot(String name) async {
      await settle(2);
      await binding.takeScreenshot('${lang}_$name');
    }

    final router = container.read(routerProvider);
    final store = container.read(storeApiProvider);

    await settle(12);
    await shot('1_home');

    router.go('/categories');
    await settle(8);
    await shot('2_categories');

    // A well-known product with a clean photo.
    var (found, _) = await store.products(search: lang == 'ar' ? 'رويال كانين' : 'Royal Canin', perPage: 10);
    if (found.isEmpty) (found, _) = await store.products(perPage: 10);
    final product = found.firstWhere((p) => p.images.isNotEmpty, orElse: () => found.first);
    router.push('/product/${product.id}');
    await settle(10);
    await shot('3_product');
    router.pop();
    await settle(2);

    router.go('/offers');
    await settle(10);
    await shot('4_offers');

    // Cart with a few items (guest cart, nothing is ordered).
    for (final p in found.take(3)) {
      try {
        await store.addItem(p.id, 1);
      } catch (_) {}
    }
    await container.read(cartProvider.notifier).refresh();
    router.go('/cart');
    await settle(16);
    await shot('5_cart');

    router.push('/search?q=${Uri.encodeComponent(lang == 'ar' ? 'رمل قطط' : 'cat litter')}');
    await settle(12);
    await shot('6_search');
    FlutterError.onError = original;
  }, timeout: const Timeout(Duration(minutes: 20)));
}

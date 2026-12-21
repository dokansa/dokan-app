import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/client.dart';
import 'l10n/lang.dart';
import 'router.dart';
import 'screens/welcome_screen.dart';
import 'services/error_reporter.dart';
import 'services/push_service.dart';
import 'state/providers.dart';
import 'theme.dart';
import 'widgets/update_gate.dart';
import 'widgets/moved_app.dart';
import 'app_version.dart';
import 'brand.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Dokan's old Android app is retired: it only points customers to the new app.
  if (kPlayPackage == 'com.dokansa.myDokansa') {
    runApp(const MovedAppScreen());
    return;
  }
  ErrorReporter.install();
  final prefs = await SharedPreferences.getInstance();
  await AppLang.load(prefs);
  await Onboarding.load(prefs);
  await initializeDateFormatting('ar');
  await initializeDateFormatting('en');
  final client = await ApiClient.create();
  final container = ProviderContainer(overrides: [apiClientProvider.overrideWithValue(client)]);
  // Show the app first. Push is optional and set up in the background, so nothing it waits for
  // (Firebase, the notification service) can ever keep the app on a blank screen.
  runApp(UncontrolledProviderScope(container: container, child: const DokanApp()));
  unawaited(PushService.init(container).timeout(const Duration(seconds: 20)).catchError((_) {}));
}

class DokanApp extends ConsumerWidget {
  const DokanApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(langProvider);
    return MaterialApp.router(
      title: lang == 'ar' ? Brand.shortAr : Brand.shortEn,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      locale: lang == 'ar' ? const Locale('ar', 'SA') : const Locale('en'),
      supportedLocales: const [Locale('ar', 'SA'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: UpdateGate(child: child ?? const SizedBox.shrink()),
          ),
    );
  }
}

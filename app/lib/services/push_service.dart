import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase_options.dart';
import '../l10n/lang.dart';
import '../router.dart';
import '../state/providers.dart';
import '../brand.dart';

/// Firebase push: registers the device with the store and opens the right screen on tap.
class PushService {
  static bool _ready = false;
  static String? _token;

  static Future<void> init(ProviderContainer container) async {
    try {
      if (Platform.isIOS) {
        await Firebase.initializeApp(options: FirebaseConfig.ios);
      } else if (!Platform.isAndroid) {
        await Firebase.initializeApp();
      } else {
        await Firebase.initializeApp(options: FirebaseConfig.android);
      }
    } catch (e) {
      debugPrint('Push disabled (Firebase not configured): $e');
      return;
    }
    _ready = true;
    final fm = FirebaseMessaging.instance;

    // Every phone with the app listens on the store's announcement channel for its language,
    // signed in or not, so announcements reach guests too.
    unawaited(_listenTopics(container.read(langProvider)));
    container.listen(langProvider, (prev, lang) {
      if (prev != lang) unawaited(_listenTopics(lang));
    });

    // Register whenever the customer is logged in AND has already allowed notifications.
    // Asking for permission happens through our own explanation first (askNotifications).
    container.listen(sessionProvider, (prev, user) {
      if (user != null) unawaited(_register(container, ask: false));
    }, fireImmediately: true);
    fm.onTokenRefresh.listen((t) {
      _token = t;
      if (container.read(sessionProvider) != null) unawaited(_register(container, ask: false));
    });

    FirebaseMessaging.onMessageOpenedApp.listen((m) => _open(container, m.data));
    final initial = await fm.getInitialMessage();
    if (initial != null) {
      // Wait for the first frame so the router exists.
      Future.delayed(const Duration(milliseconds: 600), () => _open(container, initial.data));
    }
    FirebaseMessaging.onMessage.listen((m) {
      if (m.data['type'] == 'order') container.invalidate(ordersProvider);
      // Android shows nothing for a notification that arrives while the app is open: show it here.
      _showInApp(container, m);
    });
  }

  static bool get available => _ready;

  static Future<void> _listenTopics(String lang) async {
    if (!_ready) return;
    try {
      final fm = FirebaseMessaging.instance;
      // Each store's app has its own broadcast channel (they share one Firebase project):
      // Dokan keeps all_ar / all_en, the others use <brand>_ar / <brand>_en.
      final prefix = kDokan ? 'all_' : '${kBrand}_';
      final on = lang == 'en' ? '${prefix}en' : '${prefix}ar';
      final off = lang == 'en' ? '${prefix}ar' : '${prefix}en';
      await fm.subscribeToTopic(on);
      await fm.unsubscribeFromTopic(off);
    } catch (e) {
      debugPrint('Topic subscribe failed: $e');
    }
  }

  /// Whether the customer has allowed notifications (null = can't tell / push not set up).
  static Future<bool?> isAllowed() async {
    if (!_ready) return null;
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      return s.authorizationStatus == AuthorizationStatus.authorized ||
          s.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return null;
    }
  }

  /// True when the system dialog can still be shown (not decided yet).
  static const _kAsked = 'push_asked_v1';

  static Future<bool> canAsk() async {
    if (!_ready) return false;
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      if (s.authorizationStatus == AuthorizationStatus.notDetermined) return true;
      // Android never reports "not determined" — it says "denied" until the customer allows.
      // Ask once with our explanation; after that only from the account screen.
      if (Platform.isAndroid && s.authorizationStatus != AuthorizationStatus.authorized) {
        final prefs = await SharedPreferences.getInstance();
        return !(prefs.getBool(_kAsked) ?? false);
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markAsked() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kAsked, true);
    } catch (_) {}
  }

  /// Already allowed (e.g. on the welcome screen before signing in): just send the token.
  static Future<void> registerIfAllowed(ProviderContainer container) => _register(container, ask: false);

  /// Shows the system permission dialog, then registers the device. Returns true if allowed.
  static Future<bool> requestAndRegister(ProviderContainer container) async {
    if (!_ready) return false;
    await markAsked();
    await _register(container, ask: true);
    return await isAllowed() ?? false;
  }

  /// Sends the token to the store. With [ask] the system permission dialog is shown first.
  static Future<void> _register(ProviderContainer container, {required bool ask}) async {
    if (!_ready) return;
    try {
      final fm = FirebaseMessaging.instance;
      final settings = ask
          ? await fm.requestPermission(alert: true, badge: true, sound: true)
          : await fm.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        return;
      }
      if (Platform.isIOS) await fm.getAPNSToken();
      unawaited(_listenTopics(container.read(langProvider)));
      _token ??= await fm.getToken();
      if (_token == null) return;
      await container.read(appApiProvider).registerDevice(_token!, Platform.isIOS ? 'ios' : 'android');
    } catch (e) {
      debugPrint('Push register failed: $e');
    }
  }

  static Future<void> unregister(ProviderContainer container) async {
    if (!_ready || _token == null) return;
    try {
      await container.read(appApiProvider).unregisterDevice(_token!);
    } catch (_) {}
  }

  static void _showInApp(ProviderContainer container, RemoteMessage m) {
    try {
      final n = m.notification;
      if (n == null) return;
      final ctx = rootNavigatorKey.currentContext;
      if (ctx == null) return;
      final messenger = ScaffoldMessenger.maybeOf(ctx);
      if (messenger == null) return;
      final title = n.title ?? '';
      final body = n.body ?? '';
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          duration: const Duration(seconds: 6),
          behavior: SnackBarBehavior.floating,
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (title.isNotEmpty) Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (body.isNotEmpty) Text(body),
          ]),
          action: SnackBarAction(
            label: AppLang.t('افتح', 'Open'),
            onPressed: () => _open(container, m.data),
          ),
        ));
    } catch (_) {}
  }

  static void _open(ProviderContainer container, Map<String, dynamic> data) {
    final router = container.read(routerProvider);
    switch (data['type']) {
      case 'order':
        final id = data['order_id'];
        if (id != null) router.push('/order/$id');
        break;
      case 'reminder':
        final pid = data['product_id'];
        if (pid != null) router.push('/product/$pid');
        break;
      case 'promo':
      case 'link':
        final link = data['link']?.toString() ?? '';
        final pid = data['product_id']?.toString() ?? '';
        if (link.startsWith('/')) {
          router.push(link);
        } else if (pid.isNotEmpty && pid != '0') {
          router.push('/product/$pid');
        }
        break;
    }
  }
}

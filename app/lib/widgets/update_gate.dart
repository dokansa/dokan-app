import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_version.dart';
import '../l10n/lang.dart';
import '../state/providers.dart';
import '../theme.dart';
import '../brand.dart';

/// Blocks the app when its code is older than the minimum the store asks for, and gets the
/// customer onto the new version: first by downloading the over-the-air update right here,
/// otherwise by sending them to Google Play / the App Store.
class UpdateGate extends ConsumerWidget {
  const UpdateGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(configProvider).valueOrNull;
    if (cfg == null) return child;
    final move = cfg.androidMoveTo;
    if (Platform.isAndroid && move.isNotEmpty && move != kPlayPackage) {
      return _MoveToNewApp(package: move, child: child);
    }
    final min = Platform.isIOS ? cfg.minIos : cfg.minAndroid;
    if (min <= 0 || kAppCode >= min) return child;
    return const _UpdateRequired();
  }
}

/// Shown in the old Android app (com.dokansa.myDokansa): the store moved to a new Play app.
/// The customer can still continue in this app for now with "لاحقاً".
class _MoveToNewApp extends StatefulWidget {
  const _MoveToNewApp({required this.package, required this.child});
  final String package;
  final Widget child;

  @override
  State<_MoveToNewApp> createState() => _MoveToNewAppState();
}

class _MoveToNewAppState extends State<_MoveToNewApp> {
  static bool _later = false; // once per app launch

  Future<void> _open() async {
    for (final u in [
      Uri.parse('market://details?id=${widget.package}'),
      Uri.parse('https://play.google.com/store/apps/details?id=${widget.package}'),
    ]) {
      try {
        if (await launchUrl(u, mode: LaunchMode.externalApplication)) return;
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_later) return widget.child;
    return Scaffold(
      backgroundColor: C.ground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
          child: Column(
            children: [
              const Spacer(),
              Image.asset('assets/brand/logo_circle.png', width: 150, height: 150),
              const SizedBox(height: 28),
              Text(context.tr('تطبيق ${Brand.shortAr} الجديد صار جاهز 🎉', 'The new ${Brand.shortEn} app is here 🎉'),
                  textAlign: TextAlign.center, style: display(24, weight: FontWeight.w700)),
              const SizedBox(height: 12),
              Text(
                context.tr(
                  'نقلنا التطبيق لنسخة جديدة على Google Play. نزّله الآن وسجّل دخولك برقم جوالك، وتلقى طلباتك وعناوينك فيه زي ما هي. هذا التطبيق بيتوقف قريباً.',
                  'We moved to a new app on Google Play. Install it now and sign in with your mobile number; your orders and addresses are all there. This app will stop working soon.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15.5, height: 1.7, color: C.muted),
              ),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                onPressed: _open,
                child: Text(context.tr('نزّل التطبيق الجديد', 'Get the new app'), style: const TextStyle(fontSize: 16)),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => setState(() => _later = true),
                child: Text(context.tr('لاحقاً', 'Later')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UpdateRequired extends StatefulWidget {
  const _UpdateRequired();

  @override
  State<_UpdateRequired> createState() => _UpdateRequiredState();
}

enum _Stage { checking, downloading, restart, store }

class _UpdateRequiredState extends State<_UpdateRequired> {
  final _updater = ShorebirdUpdater();
  _Stage _stage = _Stage.checking;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      if (_updater.isAvailable) {
        var status = await _updater.checkForUpdate();
        if (status == UpdateStatus.outdated) {
          if (mounted) setState(() => _stage = _Stage.downloading);
          await _updater.update();
          status = await _updater.checkForUpdate();
        }
        if (status == UpdateStatus.restartRequired) {
          if (mounted) setState(() => _stage = _Stage.restart);
          return;
        }
      }
    } catch (_) {
      // Fall back to the store.
    }
    if (mounted) setState(() => _stage = _Stage.store);
  }

  Future<void> _openStore() async {
    final uris = Platform.isIOS
        ? [if (kAppStoreUrl.isNotEmpty) Uri.parse(kAppStoreUrl)]
        : [
            Uri.parse('market://details?id=$kPlayStoreId'),
            Uri.parse('https://play.google.com/store/apps/details?id=$kPlayStoreId'),
          ];
    for (final u in uris) {
      try {
        if (await launchUrl(u, mode: LaunchMode.externalApplication)) return;
      } catch (_) {}
    }
  }

  void _close() {
    if (Platform.isAndroid) {
      SystemNavigator.pop();
    } else {
      exit(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _stage == _Stage.checking || _stage == _Stage.downloading;
    final title = switch (_stage) {
      _Stage.restart => context.tr('التحديث جاهز ✅', 'Update ready ✅'),
      _ => context.tr('نسخة جديدة من ${Brand.shortAr}', 'A new version of ${Brand.shortEn}'),
    };
    final body = switch (_stage) {
      _Stage.checking => context.tr('نجهّز لك آخر تحديث…', 'Getting the latest update…'),
      _Stage.downloading => context.tr('ننزّل التحديث، ثواني بس…', 'Downloading the update, just a few seconds…'),
      _Stage.restart => context.tr(
          'سكّر التطبيق وافتحه من جديد عشان يشتغل التحديث.',
          'Close the app and open it again to finish updating.',
        ),
      _Stage.store => context.tr(
          'حدّث التطبيق من المتجر عشان تكمل طلباتك بأحدث الأسعار والعروض وطرق الدفع.',
          'Update the app from the store to keep ordering with the latest prices, offers and payment options.',
        ),
    };
    return Scaffold(
      backgroundColor: C.ground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
          child: Column(
            children: [
              const Spacer(),
              Image.asset('assets/brand/logo_circle.png', width: 150, height: 150),
              const SizedBox(height: 28),
              Text(title, textAlign: TextAlign.center, style: display(24, weight: FontWeight.w700)),
              const SizedBox(height: 12),
              Text(body, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15.5, height: 1.7, color: C.muted)),
              if (busy) ...[
                const SizedBox(height: 22),
                const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.6)),
              ],
              const Spacer(),
              if (_stage == _Stage.restart)
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                  onPressed: _close,
                  child: Text(context.tr('سكّر التطبيق', 'Close the app'), style: const TextStyle(fontSize: 16)),
                ),
              if (_stage == _Stage.store)
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                  onPressed: _openStore,
                  child: Text(context.tr('حدّث الآن', 'Update now'), style: const TextStyle(fontSize: 16)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

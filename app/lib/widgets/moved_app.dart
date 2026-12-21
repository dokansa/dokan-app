import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand.dart';
import '../theme.dart';

/// Shown instead of the store in Dokan's old Android app (com.dokansa.myDokansa), which is retired:
/// customers are sent to the new app on Google Play. Nothing else runs in the old app.
class MovedAppScreen extends StatelessWidget {
  const MovedAppScreen({super.key});

  static const _newId = 'sa.dokansa.shop';

  Future<void> _open() async {
    final market = Uri.parse('market://details?id=$_newId');
    final web = Uri.parse('https://play.google.com/store/apps/details?id=$_newId');
    try {
      if (await launchUrl(market, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    await launchUrl(web, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Image.asset('assets/icon.png', width: 96, height: 96),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'انتقلنا لتطبيق جديد',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: C.ink),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'النسخة دي من التطبيق اتوقفت. نزّل تطبيق ${Brand.nameAr} الجديد من جوجل بلاي، أسرع وفيه كل طلباتك وعروضك. سجّل دخول برقم جوالك وهتلاقي حسابك زي ما هو.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, height: 1.6, color: C.faint),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    height: 54,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: C.primary,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _open,
                      child: const Text('نزّل التطبيق الجديد', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

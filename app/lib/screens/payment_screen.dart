import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../config.dart';

import '../l10n/lang.dart';
import '../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';

class PaymentArgs {
  PaymentArgs({required this.url, required this.orderId, this.retry = false});
  final String url;
  final int orderId;

  /// Paying again for an order whose first attempt failed: "failed" is where it starts, not the end.
  final bool retry;
}

/// Shows the gateway's own page (MyFatoorah / Tabby / Tamara) inside the app.
/// What used to stop customers in an in-app page is handled here: bank and wallet apps
/// (intent:// and app links) open outside, the bank's 3-D Secure check gets the cookies it
/// needs on Android, and the store's own pages are never shown — reaching them means the
/// gateway is done, so the app checks the order instead. If the page still gives trouble,
/// the customer can switch to the phone's secure browser with one tap.
/// The app follows the order on the store and closes this screen by itself once it is paid.
class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({super.key, required this.args});
  final PaymentArgs args;

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> with WidgetsBindingObserver {
  static const _paid = {'processing', 'completed', 'on-hold', 'shipped', 'delivered', 'out-for-delivery', 'ready'};
  static const _dead = {'cancelled', 'failed', 'refunded', 'trash'};

  Timer? _timer;
  bool _done = false;
  bool _checking = false;
  bool _opened = false;
  String _status = 'pending';

  /// Paying inside the app (false once the customer moved to the phone's browser).
  bool _inApp = true;
  int _progress = 0;

  /// The gateway sent the customer back to the store: we're confirming the order.
  bool _returned = false;
  bool _leftStore = false;
  late final WebViewController _web;
  late final String _storeHost = Uri.parse(AppConfig.storeUrl).host.replaceFirst('www.', '');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onNavigationRequest: (req) => _route(req.url),
        onUrlChange: (c) {
          if (c.url != null) _watch(c.url!);
        },
      ));
    final platform = _web.platform;
    if (platform is AndroidWebViewController) {
      // The bank's 3-D Secure check runs in a frame from another site and needs its cookies.
      try {
        final cookies = WebViewCookieManager().platform;
        if (cookies is AndroidWebViewCookieManager) cookies.setAcceptThirdPartyCookies(platform, true);
      } catch (_) {}
      try {
        platform.setMediaPlaybackRequiresUserGesture(false);
      } catch (_) {}
    }
    _web.loadRequest(Uri.parse(widget.args.url));
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the payment browser: check straight away.
    if (state == AppLifecycleState.resumed) _check();
  }

  bool _isStore(Uri u) => u.host.replaceFirst('www.', '') == _storeHost;

  /// Decides where each page of the payment opens.
  NavigationDecision _route(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return NavigationDecision.navigate;
    if (uri.scheme == 'about' || uri.scheme == 'data' || uri.scheme == 'blob' || uri.scheme == 'javascript') {
      return NavigationDecision.navigate;
    }
    // Bank and wallet apps (stc pay, bank apps, intent:// links) open outside the app.
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      _openApp(url);
      return NavigationDecision.prevent;
    }
    if (_isStore(uri) && uri.path.contains('/order-received/')) {
      _backToStore();
      return NavigationDecision.prevent;
    }
    // The store's own in-app pay page and its return step must load (the return step confirms
    // the payment with MyFatoorah and marks the order paid).
    if (_isStore(uri) && (uri.queryParameters.containsKey('dokan_epay') || uri.queryParameters.containsKey('dokan_epay_done'))) {
      return NavigationDecision.navigate;
    }
    if (_isStore(uri)) {
      // The first page can be the store's own pay page that forwards to the gateway.
      if (!_leftStore && !_returned) return NavigationDecision.navigate;
      _backToStore();
      return NavigationDecision.prevent;
    }
    _leftStore = true;
    return NavigationDecision.navigate;
  }

  void _watch(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (!_isStore(uri)) {
      _leftStore = true;
    } else if (uri.queryParameters.containsKey('dokan_epay') || uri.queryParameters.containsKey('dokan_epay_done')) {
      return;
    } else if (_leftStore || uri.path.contains('/order-received/')) {
      _backToStore();
    }
  }

  /// The gateway finished and sent the customer back: confirm the order (paid or not).
  void _backToStore() {
    if (_returned || !mounted) return;
    setState(() => _returned = true);
    _check();
    // Give the store a moment to record the payment, then look again a few times.
    for (final s in const [2, 4, 7, 11]) {
      Future.delayed(Duration(seconds: s), () {
        if (mounted && !_done) _check();
      });
    }
  }

  Future<void> _openApp(String url) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalNonBrowserApplication);
    } catch (_) {}
    if (!ok) {
      try {
        ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    // Android intent:// link to an app that isn't installed: use its web page instead.
    if (!ok && url.startsWith('intent:')) {
      final m = RegExp(r'S\.browser_fallback_url=([^;]+)').firstMatch(url);
      if (m != null) {
        try {
          await _web.loadRequest(Uri.parse(Uri.decodeComponent(m.group(1)!)));
          ok = true;
        } catch (_) {}
      }
    }
    if (!ok && mounted) {
      showMessage(context, context.tr('تعذّر فتح التطبيق المطلوب للدفع', 'Could not open the payment app'), error: true);
    }
  }

  /// Plan B: the same payment page in the phone's secure browser.
  Future<void> _useBrowser() async {
    setState(() {
      _inApp = false;
      _returned = false;
    });
    await _open();
  }

  Future<void> _open() async {
    final uri = Uri.parse(widget.args.url);
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    } catch (_) {}
    if (!ok) {
      try {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (mounted) setState(() => _opened = ok);
    if (!ok && mounted) {
      showMessage(context, context.tr('تعذّر فتح صفحة الدفع', 'Could not open the payment page'), error: true);
    }
  }

  Future<void> _check({bool manual = false}) async {
    if (_done) return;
    if (_checking) return;
    _checking = true;
    if (manual && mounted) setState(() {});
    try {
      final o = await ref.read(appApiProvider).order(widget.args.orderId);
      final st = o.summary.status.replaceFirst('wc-', '');
      if (!mounted) return;
      setState(() => _status = st);
      if (_paid.contains(st)) {
        _finish(true);
      } else if (_dead.contains(st) && !(widget.args.retry && st == 'failed')) {
        _finish(false);
      } else if (manual) {
        showMessage(
          context,
          context.tr('لسا ما وصلنا الدفع. إذا دفعت، انتظر ثواني وحاول مرة ثانية.',
              "We haven't received the payment yet. If you paid, wait a few seconds and try again."),
        );
      }
    } catch (_) {
      // Network hiccup: the next tick tries again.
    } finally {
      _checking = false;
      if (manual && mounted) setState(() {});
    }
  }

  void _finish(bool ok) {
    if (_done || !mounted) return;
    _done = true;
    _timer?.cancel();
    if (!_inApp) {
      try {
        closeInAppWebView();
      } catch (_) {}
    }
    Navigator.of(context).pop(ok);
  }

  Future<void> _confirmClose() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('تلغي الدفع؟', 'Cancel payment?')),
        content: Text(ctx.tr(
          'طلبك محفوظ، وتقدر تكمل الدفع بعدين من طلباتي.',
          'Your order is saved. You can finish paying later from My orders.',
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('أكمل الدفع', 'Continue paying'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('اطلع', 'Leave'))),
        ],
      ),
    );
    if (leave == true) {
      await _check();
      _finish(false);
    }
  }

  Widget _inAppBody(BuildContext context) {
    return Column(
      children: [
        if (_progress < 100 && !_returned)
          LinearProgressIndicator(value: _progress / 100, color: C.primary, backgroundColor: C.line, minHeight: 3),
        Container(
          width: double.infinity,
          color: C.mint,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.lock_outline_rounded, size: 16, color: C.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.tr('دفع آمن ومشفّر', 'Secure, encrypted payment'),
                  style: const TextStyle(fontSize: 12, color: C.primaryDeep, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _returned
              ? _Confirming(
                  checking: _checking,
                  status: _status,
                  onCheck: () => _check(manual: true),
                  onRetry: () {
                    setState(() {
                      _returned = false;
                      _leftStore = false;
                      _progress = 0;
                    });
                    _web.loadRequest(Uri.parse(widget.args.url));
                  },
                )
              : WebViewWidget(controller: _web),
        ),
        if (!_returned)
          SafeArea(
            top: false,
            child: TextButton.icon(
              onPressed: _useBrowser,
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: Text(
                context.tr('مشكلة في الدفع؟ افتح الصفحة في المتصفح', 'Trouble paying? Open in the browser'),
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmClose();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.tr('الدفع · طلب #${widget.args.orderId}', 'Payment · Order #${widget.args.orderId}')),
          leading: Padding(
            padding: const EdgeInsets.all(5),
            child: RoundIconButton(icon: Icons.close_rounded, label: context.tr('إغلاق', 'Close'), onTap: _confirmClose),
          ),
        ),
        body: _inApp ? _inAppBody(context) : SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
            child: Column(
              children: [
                const Spacer(),
                Container(
                  width: 120,
                  height: 120,
                  decoration: const BoxDecoration(color: C.mint, shape: BoxShape.circle),
                  child: const Icon(Icons.lock_outline_rounded, size: 56, color: C.primary),
                ),
                const SizedBox(height: 26),
                Text(
                  context.tr('أكمل الدفع في صفحة الدفع الآمنة', 'Finish paying on the secure payment page'),
                  textAlign: TextAlign.center,
                  style: display(21, weight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Text(
                  context.tr(
                    'فتحنا لك صفحة الدفع من مزوّد الدفع. بعد ما تدفع ارجع للتطبيق، ونأكد طلبك تلقائياً.',
                    'We opened the payment provider\'s page. After you pay, come back to the app and we\'ll confirm your order automatically.',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14.5, height: 1.7, color: C.muted),
                ),
                const SizedBox(height: 18),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 10),
                  Text(
                    context.tr('ننتظر تأكيد الدفع…', 'Waiting for payment confirmation…'),
                    style: const TextStyle(color: C.primary, fontWeight: FontWeight.w600),
                  ),
                ]),
                const Spacer(),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                  onPressed: _checking ? null : () => _check(manual: true),
                  icon: const Icon(Icons.check_circle_rounded),
                  label: Text(context.tr('دفعت — تأكد من طلبي', "I've paid — check my order")),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: _open,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(_opened
                      ? context.tr('افتح صفحة الدفع مرة ثانية', 'Open the payment page again')
                      : context.tr('افتح صفحة الدفع', 'Open the payment page')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown inside the app after the gateway sends the customer back, while the order is confirmed.
class _Confirming extends StatelessWidget {
  const _Confirming({required this.checking, required this.status, required this.onCheck, required this.onRetry});
  final bool checking;
  final String status;
  final VoidCallback onCheck;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(
        children: [
          const Spacer(),
          Container(
            width: 110,
            height: 110,
            decoration: const BoxDecoration(color: C.mint, shape: BoxShape.circle),
            child: const Icon(Icons.verified_user_outlined, size: 52, color: C.primary),
          ),
          const SizedBox(height: 24),
          Text(
            context.tr('نأكد دفعتك…', 'Confirming your payment…'),
            textAlign: TextAlign.center,
            style: display(21, weight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Text(
            context.tr('ثواني ونجهّز طلبك. لا تقفل الصفحة.', 'Just a few seconds. Please keep this page open.'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14.5, height: 1.7, color: C.muted),
          ),
          const SizedBox(height: 18),
          const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
          const Spacer(),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
            onPressed: checking ? null : onCheck,
            icon: const Icon(Icons.check_circle_rounded),
            label: Text(context.tr('تأكد من طلبي', 'Check my order')),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(context.tr('ما تم الدفع؟ حاول مرة ثانية', "Didn't go through? Try again")),
          ),
        ],
      ),
    );
  }
}

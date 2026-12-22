import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../api/client.dart';
import '../l10n/lang.dart';
import '../models/models.dart';
import '../router.dart';
import '../services/location_service.dart';
import '../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/shop_ui.dart';
import '../widgets/permission_prompts.dart';
import '../widgets/pay_logos.dart';
import 'payment_screen.dart';
import 'policies_screen.dart';

/// The map pin chosen in the address sheet; sent with the order so the driver finds the door.
final pickedLocationProvider = StateProvider<PickedLocation?>((ref) => null);

/// Saudi cities: the Arabic name is what the store's shipping rules use, so it's always the value sent.
const _cities = <(String, String)>[
  ('الرياض', 'Riyadh'),
  ('جدة', 'Jeddah'),
  ('مكة المكرمة', 'Makkah'),
  ('المدينة المنورة', 'Madinah'),
  ('الدمام', 'Dammam'),
  ('الخبر', 'Khobar'),
  ('الظهران', 'Dhahran'),
  ('الأحساء', 'Al Ahsa'),
  ('الجبيل', 'Jubail'),
  ('القطيف', 'Qatif'),
  ('الطائف', 'Taif'),
  ('بريدة', 'Buraidah'),
  ('عنيزة', 'Unaizah'),
  ('حائل', 'Hail'),
  ('تبوك', 'Tabuk'),
  ('أبها', 'Abha'),
  ('خميس مشيط', 'Khamis Mushait'),
  ('جازان', 'Jazan'),
  ('نجران', 'Najran'),
  ('ينبع', 'Yanbu'),
  ('الخرج', 'Al Kharj'),
  ('الباحة', 'Al Baha'),
  ('عرعر', 'Arar'),
  ('سكاكا', 'Sakaka'),
];

String _normCity(String s) => s
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp(r'^ال'), '')
    .replaceAll(RegExp(r'\s+'), '')
    .toLowerCase();

/// Arabic-Indic and Persian digits (٠٥٥…) to 0-9, so the store's phone check accepts them.
/// Any way a Saudi mobile is written (+966 5…, 00966 5…, 05…, Arabic digits) → 5XXXXXXXX.
String _localPhone(String s) {
  var d = _latinDigits(s).replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00966')) {
    d = d.substring(5);
  } else if (d.startsWith('966')) {
    d = d.substring(3);
  }
  if (d.startsWith('0')) d = d.substring(1);
  return d;
}

String _latinDigits(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩', fa = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = ar.indexOf(ch), j = fa.indexOf(ch);
    b.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : ch));
  }
  return b.toString();
}

/// «العنوان الوطني: RHNA8007» at the start of address line 2.
final _nationalRe = RegExp(r'(?:العنوان الوطني|National address)\s*[:：]?\s*([A-Za-z]{4}\s?[0-9]{4})');

/// Match a free-text city (from GPS or old addresses) to our list; returns the Arabic value.
String? _matchCity(String raw) {
  final n = _normCity(raw);
  if (n.isEmpty) return null;
  for (final (ar, en) in _cities) {
    final a = _normCity(ar), e = _normCity(en);
    if (n == a || n == e || n.contains(a) || a.contains(n) || n.contains(e)) return ar;
  }
  return null;
}

/// Cart and checkout on one screen, like the approved design.
class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key, this.checkout = false});

  /// false = the cart (products only); true = the payment page (address, shipping, payment, summary).
  final bool checkout;

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  String? _method;
  final _note = TextEditingController();
  bool _placing = false;
  bool _busy = false;

  /// Cart lines we already warned about (once per app run).
  static final _lowWarned = <String>{};

  void _maybeWarnLowStock(Cart cart) {
    if (widget.checkout) return;
    final low = cart.items.where((i) => !i.unavailable && i.lowStock > 0 && !_lowWarned.contains(i.key)).toList();
    if (low.isEmpty) return;
    for (final i in low) {
      _lowWarned.add(i.key);
    }
    final it = low.first;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: C.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  ctx.tr('الكمية قليلة! باقي ${it.lowStock} فقط', 'Almost gone! Only ${it.lowStock} left'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.accentText),
                ),
                const SizedBox(height: 12),
                SizedBox(width: 110, height: 110, child: NetImage(it.image, tint: C.photo, radius: 6, padding: 6)),
                const SizedBox(height: 8),
                Text(it.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, height: 1.4)),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    context.push('/checkout');
                  },
                  child: Text(ctx.tr('أكمل الطلب قبل ما ينفد', 'Check out before it runs out')),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: TextButton.styleFrom(foregroundColor: C.muted, minimumSize: const Size.fromHeight(44)),
                  child: Text(ctx.tr('لاحقاً', 'Later')),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() op) async {
    setState(() => _busy = true);
    try {
      await op();
    } catch (e) {
      if (mounted) showMessage(context, e, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<PaymentMethod> _methods(Cart cart, StoreConfig? config) {
    final known = config?.paymentMethods ?? const <PaymentMethod>[];
    final list = [
      for (final id in cart.paymentMethods) known.firstWhere((m) => m.id == id, orElse: () => PaymentMethod(id, id, '')),
    ];
    // Cash on delivery always last (and so never the pre-selected method).
    return [...list.where((m) => m.id != 'cod'), ...list.where((m) => m.id == 'cod')];
  }

  bool _addressReady(Cart c) {
    final a = c.shippingAddress;
    return (a['address_1'] ?? '').toString().isNotEmpty && (a['city'] ?? '').toString().isNotEmpty;
  }

  Future<void> _editAddress(Cart cart) async {
    final user = ref.read(sessionProvider);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: C.ground,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => _AddressSheet(cart: cart, user: user),
    );
    if (saved == true && mounted) showMessage(context, context.tr('تم حفظ العنوان', 'Address saved'));
  }

  /// What the customer saves on sale prices across the cart (minor units).
  int _saving(Cart cart) => cart.items.where((i) => !i.unavailable).fold(0, (n, i) => n + i.savingMinor);

  Future<void> _place(Cart cart) async {
    if (cart.items.any((i) => i.unavailable)) {
      return showMessage(
        context,
        context.tr('احذف المنتجات غير المتوفرة من السلة أولاً', 'Remove the unavailable items from your cart first'),
        error: true,
      );
    }
    final method = _method;
    if (method == null) return showMessage(context, context.tr('اختر طريقة الدفع', 'Choose a payment method'), error: true);
    if (!_addressReady(cart)) {
      await _editAddress(cart);
      return;
    }
    setState(() => _placing = true);
    try {
      final billing = Map<String, dynamic>.from(cart.billingAddress);
      final shipping = Map<String, dynamic>.from(cart.shippingAddress)..remove('email');
      final pet = ref.read(selectedPetProvider);
      final loc = ref.read(pickedLocationProvider);
      final result = await ref.read(storeApiProvider).checkout(
            billing: billing,
            shipping: shipping,
            paymentMethod: method,
            note: _note.text.trim(),
            petId: pet?.id,
            lat: loc?.lat,
            lng: loc?.lng,
            accuracy: loc?.accuracy,
          );
      if (!mounted) return;
      var paid = true;
      if (result.needsPaymentPage) {
        var payUrl = result.redirectUrl;
        // MyFatoorah orders: use the Dokan-styled in-app page (Apple Pay, STC Pay, cards) when it's on.
        if (method == 'myfatoorah_v2' && (ref.read(configProvider).valueOrNull?.embeddedPay ?? false)) {
          try {
            final o = await ref.read(appApiProvider).order(result.orderId);
            if (o.epayUrl != null) payUrl = o.epayUrl!;
          } catch (_) {}
        }
        if (!mounted) return;
        paid = await context.push<bool>('/pay', extra: PaymentArgs(url: payUrl, orderId: result.orderId)) ?? false;
        // Paid in the payment browser: its thank-you page can't empty the app's cart, so do it
        // here — otherwise a second "Place order" could create and charge a second order.
        if (paid) {
          try {
            await ref.read(storeApiProvider).clearCart();
          } catch (_) {}
        }
      }
      await ref.read(cartProvider.notifier).refresh();
      ref.invalidate(ordersProvider);
      ref.invalidate(purchasedProductsProvider);
      if (!mounted) return;
      if (paid) {
        _note.clear();
        context.push('/order-success/${result.orderId}');
      } else {
        showMessage(
          context,
          context.tr('ما اكتمل الدفع. منتجاتك باقية في السلة — اضغط «تأكيد الطلب» مرة ثانية لما تكون جاهز.',
              "Payment wasn't completed. Your items are still in the cart — tap Place order again when you're ready."),
          error: true,
        );
      }
    } on ApiError catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
      await ref.read(cartProvider.notifier).refresh();
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cartAsync = ref.watch(cartProvider);
    final user = ref.watch(sessionProvider);
    final config = ref.watch(configProvider).valueOrNull;
    final barBottom = widget.checkout ? MediaQuery.paddingOf(context).bottom + 10 : tabBarSpace(context) + 10;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.checkout ? context.tr('الدفع', 'Checkout') : context.tr('السلة', 'Cart')),
        actions: [
          if ((cartAsync.valueOrNull?.itemsCount ?? 0) > 0)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 16),
              child: Center(
                child: Text(
                  context.tr('${cartAsync.value!.itemsCount} منتج', '${cartAsync.value!.itemsCount} items'),
                  style: const TextStyle(color: C.muted, fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      ),
      body: cartAsync.when(
        loading: () => const LoadingBox(),
        error: (e, _) => ErrorBox(e, onRetry: () => ref.invalidate(cartProvider)),
        data: (cart) {
          if (cart.isEmpty) return const _EmptyCart();
          _maybeWarnLowStock(cart);
          final methods = _methods(cart, config);
          if (_method == null || !methods.any((m) => m.id == _method)) {
            _method = methods.isEmpty ? null : methods.first.id;
            if (_method != null) {
              final m = _method!;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                ref.read(cartProvider.notifier).selectPayment(m).catchError((_) {});
              });
            }
          }
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: Stack(
            children: [
              ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(12, 4, 12, barBottom + 96),
                children: [
                  if (widget.checkout) ...[
                    _CheckoutItems(cart: cart),
                    const SizedBox(height: 12),
                  ],
                  if (!widget.checkout) ...[
                  // Available items first; sold-out ones go to the bottom under their own heading.
                  for (final item in cart.items.where((i) => !i.unavailable))
                    _CartLine(
                      item: item,
                      busy: _busy,
                      onQty: (q) => _guard(() => ref.read(cartProvider.notifier).setQuantity(item.key, q)),
                      onRemove: () => _guard(() => ref.read(cartProvider.notifier).remove(item.key)),
                    ),
                  if (cart.items.any((i) => i.unavailable)) ...[
                    const SizedBox(height: 6),
                    _SoldOutNotice(
                      onClear: _busy
                          ? null
                          : () => _guard(() => ref.read(cartProvider.notifier).removeAll(
                                [for (final i in cart.items.where((i) => i.unavailable)) i.key],
                              )),
                    ),
                    for (final item in cart.items.where((i) => i.unavailable))
                      _CartLine(
                        item: item,
                        busy: _busy,
                        onQty: (q) => _guard(() => ref.read(cartProvider.notifier).setQuantity(item.key, q)),
                        onRemove: () => _guard(() => ref.read(cartProvider.notifier).remove(item.key)),
                      ),
                  ],
                  for (final err in cart.errors)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 8),
                      child: Text(err, style: const TextStyle(color: C.accentText, fontWeight: FontWeight.w600)),
                    ),
                  _DeliveryStrip(cart: cart),
                  const SizedBox(height: 14),
                  _CartSuggestions(cart: cart),
                  ],
                  if (widget.checkout) ...[
                  if (user == null)
                    _LoginPrompt(onTap: () => context.push('/login'))
                  else ...[
                    _StepTitle(icon: Icons.location_on_outlined, text: context.tr('التوصيل', 'Delivery')),
                    _AddressCard(cart: cart, ready: _addressReady(cart), onTap: () => _editAddress(cart)),
                    if (cart.rates.length > 1) ...[
                      const SizedBox(height: 8),
                      for (final r in cart.rates)
                        _OptionTile(
                          title: r.name,
                          subtitle: r.price.isZero ? context.tr('مجاني', 'Free') : r.price.label,
                          selected: r.selected,
                          onTap: () => _guard(() => ref.read(cartProvider.notifier).selectRate(r.packageId, r.rateId)),
                        ),
                    ],
                    const SizedBox(height: 10),
                    _DeliveryStrip(cart: cart),
                    const SizedBox(height: 14),
                    _StepTitle(icon: Icons.credit_card_rounded, text: context.tr('طريقة الدفع', 'Payment')),
                    if (methods.isEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: C.peach, borderRadius: BorderRadius.circular(R.card)),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Icon(Icons.info_outline_rounded, size: 20, color: C.accentText),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              context.tr(
                                'ما فيه طريقة دفع متاحة لهذا الطلب. الدفع عند الاستلام متاح للطلبات فوق حد معيّن — زِد سلتك أو تواصل معنا.',
                                'No payment method is available for this order. Cash on delivery is available above a minimum order — add more items or contact us.',
                              ),
                              style: const TextStyle(fontSize: 12.5, height: 1.6),
                            ),
                          ),
                        ]),
                      ),
                    for (final m in methods) ...[
                      _OptionTile(
                        title: m.title,
                        subtitle: m.description,
                        logos: payLogos(m.id, m.title),
                        selected: _method == m.id,
                        onTap: () {
                          setState(() => _method = m.id);
                          _guard(() => ref.read(cartProvider.notifier).selectPayment(m.id));
                        },
                      ),
                      if (m.id.contains('tabby') || m.id.contains('tamara'))
                        _Installments(total: cart.total, provider: m.id.contains('tabby') ? 'تابي' : 'تمارا'),
                    ],
                    const SizedBox(height: 6),
                    TextField(
                      controller: _note,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: context.tr('ملاحظة للطلب (اختياري)', 'Order note (optional)'),
                        prefixIcon: const Icon(Icons.edit_note_rounded),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _CouponBox(cart: cart),
                  const SizedBox(height: 14),
                  _StepTitle(icon: Icons.receipt_long_outlined, text: context.tr('ملخص الطلب', 'Order summary')),
                  _SummaryCard(cart: cart),
                  const SizedBox(height: 14),
                  const _ShopSafely(),
                  if (user != null) const PolicyConsentLine(),
                  ],
                ],
              ),
              if (MediaQuery.viewInsetsOf(context).bottom == 0)
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: barBottom - 10,
                child: _CheckoutBar(
                  total: cart.total.label,
                  before: _saving(cart) > 0 ? Money(cart.total.minor + _saving(cart), cart.total.unit).label : null,
                  percent: _saving(cart) > 0 ? ((_saving(cart) * 100) / (cart.total.minor + _saving(cart))).round() : 0,
                  busy: _busy || _placing,
                  label: user == null
                      ? context.tr('سجّل دخولك وكمّل', 'Sign in to continue')
                      : widget.checkout
                          ? context.tr('تأكيد الطلب', 'Place order')
                          : context.tr('الدفع (${cart.itemsCount})', 'Checkout (${cart.itemsCount})'),
                  onPressed: user == null
                      ? () => context.push('/login')
                      : widget.checkout
                          ? () => _place(cart)
                          : () {
                              if (cart.items.any((i) => i.unavailable)) {
                                showMessage(
                                  context,
                                  context.tr('احذف المنتجات غير المتوفرة من السلة أولاً', 'Remove the unavailable items first'),
                                  error: true,
                                );
                                return;
                              }
                              context.push('/checkout');
                            },
                ),
              ),
            ],
          ),
          );
        },
      ),
    );
  }
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart();
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircleAvatar(
                  radius: 44, backgroundColor: C.peach, child: Icon(Icons.shopping_bag_outlined, size: 40, color: C.accentText)),
              const SizedBox(height: 16),
              Text(context.tr('سلتك فاضية', 'Your cart is empty'), style: display(20)),
              const SizedBox(height: 6),
              Text(context.tr('حيوانك ينتظر شي حلو', 'Your pet is waiting for something nice'), style: const TextStyle(color: C.muted)),
              const SizedBox(height: 20),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(200, 52)),
                onPressed: () => context.go('/'),
                child: Text(context.tr('تسوّق الحين', 'Start shopping')),
              ),
            ],
          ),
        ),
      );
}

class _SoldOutNotice extends StatelessWidget {
  const _SoldOutNotice({required this.onClear});
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: C.accentText.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(R.card),
        ),
        child: Row(
          children: [
            const Icon(Icons.remove_shopping_cart_outlined, size: 18, color: C.accentText),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('غير متوفر حالياً', 'Currently unavailable'),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: C.accentText),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.tr(
                      'هذي المنتجات نفدت بعد ما أضفتها. احذفها عشان تكمل الطلب.',
                      'These items sold out after you added them. Remove them to continue.',
                    ),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.accentText, height: 1.4),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: onClear,
              style: TextButton.styleFrom(
                foregroundColor: C.accentText,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(context.tr('حذف الكل', 'Clear all'), style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
}

/// Greys out a sold-out product photo.
const _greyscale = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0,
]);

class _CartLine extends StatelessWidget {
  const _CartLine({required this.item, required this.onQty, required this.onRemove, required this.busy});
  final CartItem item;
  final ValueChanged<int> onQty;
  final VoidCallback onRemove;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final out = item.unavailable;
    return Container(
      margin: const EdgeInsets.only(bottom: 1),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
      decoration: BoxDecoration(
        color: out ? C.surface.withValues(alpha: 0.6) : C.surface,
        border: const Border(bottom: BorderSide(color: C.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => context.push('/product/${item.productId}'),
            child: SizedBox(
              width: 96,
              height: 96,
              child: out
                  ? Opacity(
                      opacity: 0.45,
                      child: ColorFiltered(
                        colorFilter: _greyscale,
                        child: NetImage(item.image, tint: C.photo, radius: 4, padding: 6),
                      ),
                    )
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        NetImage(item.image, tint: C.photo, radius: 4, padding: 6),
                        if (item.lowStock > 0)
                          PositionedDirectional(
                            start: 0,
                            end: 0,
                            bottom: 0,
                            child: Container(
                              color: const Color(0xC7121212),
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                context.tr('باقي ${item.lowStock} فقط', 'Only ${item.lowStock} left'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            // At least as tall as the photo, and taller when the name + bundle line need it.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 96),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w500,
                              fontSize: 13.5,
                              height: 1.4,
                              color: out ? C.muted : C.ink,
                            )),
                      ),
                      if (!out)
                        SizedBox(
                          width: 36,
                          height: 32,
                          child: IconButton(
                            onPressed: busy ? null : onRemove,
                            tooltip: context.tr('حذف', 'Remove'),
                            padding: EdgeInsets.zero,
                            iconSize: 20,
                            color: C.muted,
                            icon: const Icon(Icons.delete_outline_rounded),
                          ),
                        ),
                    ],
                  ),
                  if (out)
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: C.accentText.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        item.soldOut
                            ? context.tr('غير متوفر', 'Unavailable')
                            : context.tr('بعض محتويات الباقة نفدت', 'Part of this bundle is sold out'),
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: C.accentText),
                      ),
                    )
                  else if (item.parts.isNotEmpty)
                    Text(
                      context.tr(
                        'الباقة فيها ${item.parts.fold<int>(0, (n, p) => n + p.quantity) ~/ (item.quantity == 0 ? 1 : item.quantity)} قطعة',
                        'Bundle of ${item.parts.fold<int>(0, (n, p) => n + p.quantity) ~/ (item.quantity == 0 ? 1 : item.quantity)} pieces',
                      ),
                      maxLines: 1,
                      style: const TextStyle(fontSize: 12, color: C.primary, fontWeight: FontWeight.w600),
                    )
                  else if (item.variation.isNotEmpty)
                    Text(item.variation, maxLines: 1, style: const TextStyle(fontSize: 12, color: C.muted)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: out
                            ? Text(
                                item.lineTotal.label,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.muted, decoration: TextDecoration.lineThrough),
                              )
                            : _LinePrice(item: item),
                      ),
                      if (out) ...[
                        OutlinedButton(
                          onPressed: () => context.push(
                            '/search?q=${Uri.encodeComponent(item.name.split(RegExp(r'\s+')).take(3).join(' '))}',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: C.primary,
                            side: const BorderSide(color: C.primary),
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(context.tr('منتجات مشابهة', 'Similar'),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        ),
                        IconButton(
                          onPressed: busy ? null : onRemove,
                          tooltip: context.tr('حذف', 'Remove'),
                          color: C.accentText,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.delete_outline_rounded, size: 20),
                        ),
                      ] else
                      _Stepper(
                        qty: item.quantity,
                        busy: busy,
                        atMax: item.maxQty > 0 && item.quantity >= item.maxQty,
                        onMinus: () => onQty(item.quantity - 1),
                        onPlus: () => item.maxQty > 0 && item.quantity >= item.maxQty
                            ? showMessage(
                                context,
                                context.tr('المتوفر من هذا المنتج ${item.maxQty} فقط', 'Only ${item.maxQty} available'),
                              )
                            : onQty(item.quantity + 1),
                      ),
                    ],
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

class _Stepper extends StatelessWidget {
  const _Stepper({required this.qty, required this.busy, required this.onMinus, required this.onPlus, this.atMax = false});
  final int qty;
  final bool busy;
  final bool atMax;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, String label, VoidCallback onTap, {Color color = C.ink}) => Semantics(
          button: true,
          label: label,
          child: InkResponse(
            onTap: busy ? null : onTap,
            radius: 22,
            child: SizedBox(width: 36, height: 36, child: Icon(icon, size: 18, color: busy ? C.faint : color)),
          ),
        );
    return Container(
      decoration: BoxDecoration(color: C.ground, borderRadius: BorderRadius.circular(R.chip)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          qty == 1
              ? btn(Icons.delete_outline_rounded, context.tr('احذف', 'Remove'), onMinus, color: C.accentText)
              : btn(Icons.remove_rounded, context.tr('أنقص الكمية', 'Decrease quantity'), onMinus),
          SizedBox(
            width: 22,
            child: Text('$qty', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          ),
          btn(Icons.add_rounded, context.tr('زِد الكمية', 'Increase quantity'), onPlus, color: atMax ? C.faint : C.primary),
        ],
      ),
    );
  }
}

/// Discount code: type it, apply it, remove it.
class _CouponBox extends ConsumerStatefulWidget {
  const _CouponBox({required this.cart});
  final Cart cart;

  @override
  ConsumerState<_CouponBox> createState() => _CouponBoxState();
}

class _CouponBoxState extends ConsumerState<_CouponBox> {
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final code = _code.text.trim();
    if (code.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await ref.read(cartProvider.notifier).applyCoupon(code);
      _code.clear();
      if (mounted) showMessage(context, context.tr('تم تطبيق كود الخصم ✅', 'Discount code applied ✅'));
    } catch (e) {
      if (mounted) showMessage(context, e, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(String code) async {
    setState(() => _busy = true);
    try {
      await ref.read(cartProvider.notifier).removeCoupon(code);
    } catch (e) {
      if (mounted) showMessage(context, e, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _code,
            enabled: !_busy,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.none,
            autocorrect: false,
            onSubmitted: (_) => _apply(),
            decoration: InputDecoration(
              hintText: context.tr('عندك كود خصم؟', 'Have a discount code?'),
              prefixIcon: const Icon(Icons.local_offer_outlined),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 48,
          child: FilledButton(
            // The theme makes buttons full width; next to the field it needs its own size.
            style: FilledButton.styleFrom(minimumSize: const Size(84, 48), padding: const EdgeInsets.symmetric(horizontal: 18)),
            onPressed: _busy ? null : _apply,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(context.tr('طبّق', 'Apply')),
          ),
        ),
      ]),
      if (widget.cart.coupons.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final c in widget.cart.coupons)
            InputChip(
              avatar: const Icon(Icons.check_circle_rounded, size: 16, color: C.success),
              label: Text(c.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w700)),
              deleteIcon: const Icon(Icons.close_rounded, size: 16),
              onDeleted: _busy ? null : () => _remove(c),
            ),
        ]),
      ],
    ]);
  }
}

class _StepTitle extends StatelessWidget {
  const _StepTitle({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Icon(icon, size: 18, color: C.primary),
          const SizedBox(width: 6),
          Text(text, style: display(15)),
        ]),
      );
}

class _DeliveryStrip extends ConsumerWidget {
  const _DeliveryStrip({required this.cart});
  final Cart cart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(configProvider).valueOrNull;
    final lines = <(IconData, String)>[
      (Icons.local_shipping_outlined,
          cfg?.deliveryRiyadh ?? context.tr('داخل الرياض: من ١ إلى ٣ أيام', 'Riyadh: 1–3 days')),
      (Icons.inventory_2_outlined,
          cfg?.deliveryKsa ?? context.tr('خارج الرياض: من ٢ إلى ٧ أيام', 'Outside Riyadh: 2–7 days')),
      if ((cfg?.deliveryExtra ?? '').isNotEmpty) (Icons.location_on_outlined, cfg!.deliveryExtra),
    ];
    final min = cfg?.freeShippingMin ?? 0;
    final have = cart.subtotal.value;
    final left = min - have;
    final unit = cart.subtotal.unit;
    String money(double v) => '${v.toStringAsFixed(unit > 0 ? 2 : 0).replaceAll(RegExp(r'\.00$'), '')} ${context.tr('ريال', 'SAR')}';
    const text = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: C.primaryDeep, height: 1.35);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.mint, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (min > 0) ...[
          Row(children: [
            Icon(left <= 0 ? Icons.check_circle_rounded : Icons.local_offer_outlined, size: 18, color: C.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                left <= 0
                    ? context.tr('طلبك مؤهل للشحن المجاني', 'Your order qualifies for free shipping')
                    : context.tr('أضف ${money(left)} واحصل على شحن مجاني', 'Add ${money(left)} for free shipping'),
                style: text.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (have / min).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: Colors.white,
              color: C.primary,
            ),
          ),
          const SizedBox(height: 10),
        ],
        for (final (icon, t) in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 17, color: C.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(t, style: text)),
            ]),
          ),
      ]),
    );
  }
}

class _LoginPrompt extends StatelessWidget {
  const _LoginPrompt({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(R.card)),
        child: Row(
          children: [
            const CircleAvatar(radius: 22, backgroundColor: C.mint, child: Icon(Icons.phone_iphone_rounded, color: C.primary)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('باقي خطوة وحدة', 'One step left'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    context.tr('سجّل برقم جوالك عشان نكمل الطلب ونوصل لك التحديثات', 'Sign in with your mobile to place the order and get updates'),
                    style: const TextStyle(fontSize: 12, color: C.muted),
                  ),
                ],
              ),
            ),
            TextButton(onPressed: onTap, child: Text(context.tr('دخول', 'Sign in'))),
          ],
        ),
      );
}

class _AddressCard extends ConsumerWidget {
  const _AddressCard({required this.cart, required this.ready, required this.onTap});
  final Cart cart;
  final bool ready;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = cart.shippingAddress;
    final line = [a['address_1'], a['city']].where((s) => s != null && s.toString().isNotEmpty).join('، ');
    final pinned = ref.watch(pickedLocationProvider) != null;
    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(R.card),
      child: InkWell(
        borderRadius: BorderRadius.circular(R.card),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: ready ? C.mint : C.peach, borderRadius: BorderRadius.circular(14)),
                child: Icon(pinned ? Icons.where_to_vote_rounded : Icons.location_on_outlined,
                    color: ready ? C.primary : C.accentText),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pinned ? context.tr('التوصيل إلى · الموقع محدد ✓', 'Deliver to · location pinned ✓') : context.tr('التوصيل إلى', 'Deliver to'),
                      style: const TextStyle(fontSize: 12, color: C.muted),
                    ),
                    Text(ready ? line : context.tr('أضف عنوان التوصيل', 'Add a delivery address'),
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              Text(ready ? context.tr('تغيير', 'Change') : context.tr('إضافة', 'Add'),
                  style: const TextStyle(fontWeight: FontWeight.w700, color: C.primary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Brand badges for a payment method, matched from the gateway id/title.
List<String> payLogos(String id, String title) {
  final s = '$id $title'.toLowerCase();
  if (s.contains('tabby') || s.contains('تابي')) return const ['tabby'];
  if (s.contains('tamara') || s.contains('تمارا')) return const ['tamara'];
  if (s.contains('cod') || s.contains('الاستلام')) return const [];
  if (s.contains('myfatoorah') || s.contains('card') || s.contains('mada') || s.contains('الالكتروني') ||
      s.contains('الإلكتروني') || s.contains('بطاق')) {
    return [
      'mada',
      'visa',
      'master',
      if (defaultTargetPlatform == TargetPlatform.iOS) 'apple_pay',
    ];
  }
  if (s.contains('apple')) return const ['apple_pay'];
  return const [];
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.logos = const [],
  });
  final String title;
  final String subtitle;
  final List<String> logos;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        selected: selected,
        child: Material(
          color: C.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: selected ? C.primary : Colors.transparent, width: 2),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              FocusManager.instance.primaryFocus?.unfocus();
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      color: selected ? C.primary : const Color(0xFFB9BEB9)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                        if (logos.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6, bottom: 2),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                for (final l in logos)
                                  Image.memory(payLogoBytes[l]!, height: 22, filterQuality: FilterQuality.medium),
                              ],
                            ),
                          ),
                        if (subtitle.isNotEmpty)
                          Text(subtitle,
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: C.muted)),
                      ],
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

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.cart});
  final Cart cart;

  Widget _row(String a, String b, {Color? color}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Expanded(child: Text(a, style: TextStyle(fontSize: 13, color: color ?? C.muted))),
            Text(b, style: TextStyle(fontSize: 13, color: color ?? C.ink, fontWeight: FontWeight.w600)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(R.card)),
      child: Column(
        children: [
          _row(context.tr('المنتجات (${cart.itemsCount})', 'Items (${cart.itemsCount})'), cart.subtotal.label),
          _row(
            context.tr('الشحن', 'Shipping'),
            cart.needsShipping && cart.rates.isEmpty
                ? context.tr('بعد إضافة العنوان', 'After adding the address')
                : (cart.shipping.isZero ? context.tr('مجاني', 'Free') : cart.shipping.label),
          ),
          for (final f in cart.fees) _row(f.name, f.total.label),
          if (!cart.discount.isZero) _row(context.tr('الخصم', 'Discount'), '- ${cart.discount.label}', color: C.success),
          const Divider(color: C.line, height: 14),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(child: Text(context.tr('الإجمالي', 'Total'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                Text(cart.total.label, style: display(18, weight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact bar that floats just above the tab bar: total + main button.
/// One piece's price: sale price in red, the old price crossed out, and the "-12%" tag.
class _LinePrice extends StatelessWidget {
  const _LinePrice({required this.item});
  final CartItem item;

  @override
  Widget build(BuildContext context) {
    final u = item.unitPrice ?? item.lineTotal;
    final pct = item.discountPercent;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 2,
      children: [
        Text(u.label, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: pct > 0 ? C.accentText : C.ink)),
        if (pct > 0 && item.regularPrice != null)
          Text(item.regularPrice!.label,
              style: const TextStyle(fontSize: 12, color: C.faint, decoration: TextDecoration.lineThrough)),
        if (pct > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(color: C.accentText.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(3)),
            child: Text('-$pct%',
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.accentText)),
          ),
      ],
    );
  }
}

/// Bottom bar: total in red, what it was before discounts crossed out, the discount tag,
/// and the black checkout button with the number of pieces.
class _CheckoutBar extends StatelessWidget {
  const _CheckoutBar({
    required this.total,
    required this.busy,
    required this.label,
    required this.onPressed,
    this.before,
    this.percent = 0,
  });
  final String total;
  final bool busy;
  final String label;
  final VoidCallback onPressed;
  final String? before;
  final int percent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: const BoxDecoration(
        color: C.surface,
        border: Border(top: BorderSide(color: C.line)),
      ),
      child: Row(
        children: [
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(total,
                    maxLines: 1,
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: percent > 0 ? C.accentText : C.ink)),
                if (before != null && percent > 0)
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(before!, style: const TextStyle(fontSize: 12, color: C.faint, decoration: TextDecoration.lineThrough)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        color: C.accentText,
                        child: Text(context.tr('خصم $percent%', '$percent% off'),
                            style: const TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 190,
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: busy ? null : onPressed,
              child: busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : FittedBox(child: Text(label)),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddressSheet extends ConsumerStatefulWidget {
  const _AddressSheet({required this.cart, required this.user});
  final Cart cart;
  final AppUser? user;

  @override
  ConsumerState<_AddressSheet> createState() => _AddressSheetState();
}

class _AddressSheetState extends ConsumerState<_AddressSheet> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _c;
  final _cityC = TextEditingController();
  final _nationalC = TextEditingController();
  bool _saving = false;
  bool _locating = false;
  PickedLocation? _loc;

  @override
  void initState() {
    super.initState();
    final s = widget.cart.shippingAddress;
    final b = widget.cart.billingAddress;
    final u = widget.user;
    String pick(String k, [String? fallback]) {
      final v = (s[k] ?? b[k] ?? '').toString();
      return v.isNotEmpty ? v : (fallback ?? '');
    }

    _c = {
      // One name field: whatever was saved as first + last shows together.
      'first_name': TextEditingController(
          text: '${pick('first_name', u?.firstName)} ${pick('last_name', u?.lastName)}'.trim()),
      // The +966 is fixed beside the field; only the local number is typed (5XXXXXXXX).
      'phone': TextEditingController(
          text: _localPhone((b['phone'] ?? '').toString().isNotEmpty ? b['phone'].toString() : (u?.phone ?? ''))),
      'address_1': TextEditingController(text: pick('address_1')),
      'address_2': TextEditingController(),
    };
    // The national short address is kept at the start of address line 2.
    final a2 = pick('address_2');
    final na = _nationalRe.firstMatch(a2);
    if (na != null) {
      _nationalC.text = na.group(1)!.toUpperCase();
      _c['address_2']!.text = a2.replaceFirst(na.group(0)!, '').replaceFirst(RegExp(r'^\s*[—\-،,]\s*'), '').trim();
    } else {
      _c['address_2']!.text = a2;
    }
    final savedCity = pick('city');
    _cityC.text = savedCity.isEmpty ? 'الرياض' : savedCity;
    _loc = ref.read(pickedLocationProvider);
    // Pull the location automatically when the sheet opens.
    if (_loc == null) WidgetsBinding.instance.addPostFrameCallback((_) => _autoLocate());
  }

  Future<void> _autoLocate() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (!mounted) return;
      final granted = perm == LocationPermission.always || perm == LocationPermission.whileInUse;
      if (granted) {
        await _useMyLocation(silent: true, keepTypedAddress: _c['address_1']!.text.trim().isNotEmpty);
      } else if (perm == LocationPermission.denied) {
        await _useMyLocation(keepTypedAddress: _c['address_1']!.text.trim().isNotEmpty);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    _cityC.dispose();
    _nationalC.dispose();
    super.dispose();
  }

  Future<void> _useMyLocation({bool silent = false, bool keepTypedAddress = false}) async {
    if (!silent && !await explainLocation(context)) return;
    setState(() => _locating = true);
    try {
      final loc = await LocationService.current();
      if (!mounted) return;
      setState(() {
        _loc = loc;
        if (!keepTypedAddress && loc.city.isNotEmpty) _cityC.text = _matchCity(loc.city) ?? loc.city;
        if (loc.line.isNotEmpty && !keepTypedAddress) _c['address_1']!.text = loc.line;
      });
      showMessage(context, context.tr('حددنا موقعك ✓ تأكد من رقم البيت', 'Location pinned ✓ — please add your house number'));
    } on LocationError catch (e) {
      if (!mounted || silent) return;
      showMessage(context, e.message, error: true);
      if (e.openSettings) await LocationService.openSettings();
    } catch (_) {
      if (mounted && !silent) {
        showMessage(context, context.tr('ما قدرنا نحدد موقعك، اكتب العنوان يدوياً', "Couldn't get your location — please type the address"),
            error: true);
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final v = {for (final e in _c.entries) e.key: e.value.text.trim()};
    // Typed freely; known cities are sent with the Arabic name the shipping rules use.
    final typedCity = _cityC.text.trim();
    final city = _matchCity(typedCity) ?? typedCity;
    final national = _nationalC.text.replaceAll(RegExp(r'\s'), '').toUpperCase();
    final details = v['address_2'] ?? '';
    final address2 = national.isEmpty ? details : 'العنوان الوطني: $national${details.isEmpty ? '' : ' — $details'}';
    final name = (v['first_name'] ?? '').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final shipping = {
      'first_name': name.isEmpty ? '' : name.first,
      'last_name': name.length > 1 ? name.sublist(1).join(' ') : '',
      'address_1': v['address_1'],
      'address_2': address2,
      'city': city,
      // The store's checkout requires a region and a postal code.
      'state': (_loc?.region ?? '').isNotEmpty
          ? _loc!.region
          : ((widget.cart.shippingAddress['state'] ?? '').toString().isNotEmpty
              ? widget.cart.shippingAddress['state'].toString()
              : city),
      'postcode': (_loc?.postcode ?? '').isNotEmpty
          ? _loc!.postcode
          : (widget.cart.shippingAddress['postcode'] ?? '').toString(),
      'country': 'SA',
      'phone': '+966${_localPhone(v['phone'] ?? '')}',
    };
    final billing = {
      ...shipping,
      'email': (widget.cart.billingAddress['email'] ?? '').toString().isNotEmpty
          ? widget.cart.billingAddress['email']
          : (widget.user?.email ?? ''),
    };
    try {
      await ref.read(cartProvider.notifier).updateAddress(billing, shipping);
      ref.read(pickedLocationProvider.notifier).state = _loc;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showMessage(context, e, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String? requiredField(String? v) => v == null || v.trim().isEmpty ? context.tr('مطلوب', 'Required') : null;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.viewPaddingOf(context).bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(context.tr('عنوان التوصيل', 'Delivery address'), style: display(18)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  foregroundColor: C.primary,
                  side: const BorderSide(color: C.primary, width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.button)),
                ),
                onPressed: _locating ? null : _useMyLocation,
                icon: _locating
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.primary))
                    : Icon(_loc != null ? Icons.where_to_vote_rounded : Icons.my_location_rounded),
                label: Text(
                  _loc != null ? context.tr('الموقع محدد ✓ — حدّث', 'Location pinned ✓ — update') : context.tr('استخدم موقعي الحالي', 'Use my current location'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _c['first_name'],
                validator: requiredField,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: context.tr('الاسم', 'Name')),
              ),
              const SizedBox(height: 10),
              Directionality(
                textDirection: TextDirection.ltr,
                child: TextFormField(
                  controller: _c['phone'],
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  maxLength: 10,
                  validator: (v) => RegExp(r'^5[0-9]{8}$').hasMatch(_localPhone(v ?? ''))
                      ? null
                      : context.tr('اكتب رقم جوال سعودي صحيح يبدأ بـ 5', 'Enter a valid Saudi mobile starting with 5'),
                  decoration: InputDecoration(
                    labelText: context.tr('رقم الجوال', 'Mobile number'),
                    hintText: '5XXXXXXXX',
                    counterText: '',
                    prefixIcon: Container(
                      width: 78,
                      alignment: Alignment.center,
                      margin: const EdgeInsetsDirectional.only(end: 8),
                      decoration: const BoxDecoration(border: BorderDirectional(end: BorderSide(color: C.line))),
                      child: const Text('+966', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _cityC,
                validator: requiredField,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: context.tr('المدينة', 'City'),
                  hintText: context.tr('مثلاً: الرياض', 'e.g. Riyadh'),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _c['address_1'],
                validator: requiredField,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: context.tr('الحي والشارع', 'District and street')),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _nationalC,
                textCapitalization: TextCapitalization.characters,
                textDirection: TextDirection.ltr,
                textInputAction: TextInputAction.next,
                maxLength: 9,
                validator: (v) {
                  final t = (v ?? '').replaceAll(RegExp(r'\s'), '');
                  if (t.isEmpty) return null;
                  return RegExp(r'^[A-Za-z]{4}[0-9]{4}$').hasMatch(t)
                      ? null
                      : context.tr('4 حروف إنجليزي و4 أرقام، مثل RHNA8007', '4 letters and 4 digits, like RHNA8007');
                },
                decoration: InputDecoration(
                  labelText: context.tr('العنوان الوطني المختصر (اختياري)', 'National short address (optional)'),
                  hintText: 'RHNA8007',
                  counterText: '',
                  helperText: context.tr('تلقاه في تطبيق سُبل أو توكلنا', 'Find it in the SPL or Tawakkalna app'),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _c['address_2'],
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                decoration: InputDecoration(
                    labelText: context.tr('تفاصيل إضافية (رقم المبنى، أقرب معلم)', 'More details (building no., landmark)')),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                    : Text(context.tr('احفظ العنوان', 'Save address')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// Top of the payment page: the products as a strip of small photos (tap to go back to the cart).
class _CheckoutItems extends StatelessWidget {
  const _CheckoutItems({required this.cart});
  final Cart cart;

  @override
  Widget build(BuildContext context) {
    final items = cart.items.where((i) => !i.unavailable).toList();
    return Material(
      color: C.surface,
      child: InkWell(
        onTap: () => Navigator.of(context).maybePop(),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(context.tr('المنتجات (${cart.itemsCount})', 'Items (${cart.itemsCount})'),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Text(context.tr('تعديل السلة', 'Edit cart'), style: const TextStyle(fontSize: 13, color: C.muted)),
                  const Icon(Icons.chevron_right_rounded, size: 18, color: C.muted),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 70,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => Stack(
                    children: [
                      SizedBox(width: 70, height: 70, child: NetImage(items[i].image, tint: C.photo, radius: 4, padding: 4)),
                      if (items[i].quantity > 1)
                        PositionedDirectional(
                          bottom: 0,
                          end: 0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            color: const Color(0xB3121212),
                            child: Text('×${items[i].quantity}',
                                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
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


/// Tabby / Tamara: how the total splits into 4 monthly payments (the provider has the final say).
class _Installments extends StatelessWidget {
  const _Installments({required this.total, required this.provider});
  final Money total;
  final String provider;

  @override
  Widget build(BuildContext context) {
    final part = Money((total.minor / 4).ceil(), total.unit);
    final labels = [
      context.tr('اليوم', 'Today'),
      context.tr('بعد شهر', 'In 1 month'),
      context.tr('بعد شهرين', 'In 2 months'),
      context.tr('بعد 3 أشهر', 'In 3 months'),
    ];
    return Container(
      margin: const EdgeInsets.fromLTRB(0, 0, 0, 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(color: C.ground, borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.tr('قسّمها على 4 دفعات بدون فوائد مع $provider', 'Split into 4 interest-free payments with $provider'),
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < 4; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: C.surface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: i == 0 ? C.ink : C.line),
                    ),
                    child: Column(
                      children: [
                        FittedBox(child: Text(part.label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
                        const SizedBox(height: 2),
                        Text(labels[i], style: const TextStyle(fontSize: 11.5, color: C.muted)),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(context.tr('تقريبي — $provider يحدد المبالغ النهائية عند الدفع.', 'Approximate — $provider sets the final amounts.'),
              style: const TextStyle(fontSize: 11.5, color: C.muted)),
        ],
      ),
    );
  }
}

/// "Shop safely" badges at the end of the payment page.
class _ShopSafely extends StatelessWidget {
  const _ShopSafely();

  @override
  Widget build(BuildContext context) {
    Widget item(IconData i, String t) => Expanded(
          child: Column(
            children: [
              ExcludeSemantics(child: Icon(i, color: C.brand, size: 24)),
              const SizedBox(height: 4),
              Text(t, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, height: 1.3)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      decoration: BoxDecoration(color: C.brandWash, borderRadius: BorderRadius.circular(10)),
      child: Column(
        children: [
          Text(context.tr('تسوّق بأمان', 'Shop safely'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.brand)),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              item(Icons.lock_outline_rounded, context.tr('دفع آمن ومشفّر', 'Secure payment')),
              item(Icons.check_circle_rounded, context.tr('منتجات أصلية', 'Genuine products')),
              item(Icons.local_shipping_outlined, context.tr('توصيل سريع', 'Fast delivery')),
              item(Icons.support_agent_rounded, context.tr('دعم العملاء', 'Customer support')),
            ],
          ),
        ],
      ),
    );
  }
}

/// "You may also like" under the cart: popular products from the cart's own shelves.
class _CartSuggestions extends ConsumerWidget {
  const _CartSuggestions({required this.cart});
  final Cart cart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final res = ref.watch(cartSuggestionsProvider(idsKey(cart.items.map((i) => i.productId))));
    final list = res.valueOrNull ?? const <Product>[];
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        Text(context.tr('ممكن يعجبك', 'You may also like'),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: productGridDelegate(context),
          itemCount: list.length,
          itemBuilder: (_, i) => ProductCard(list[i], index: i, width: null, key: ValueKey('cs-${list[i].id}')),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/lang.dart';
import '../state/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// "Order received" page shown right after a successful order, like a store's thank-you page:
/// order number, what was ordered, total, payment, delivery estimate, and what to do next.
class OrderSuccessScreen extends ConsumerWidget {
  const OrderSuccessScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(orderProvider(id));
    final config = ref.watch(configProvider).valueOrNull;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/');
      },
      child: Scaffold(
        backgroundColor: C.surface,
        appBar: AppBar(
          backgroundColor: C.surface,
          automaticallyImplyLeading: false,
          actions: [
            IconButton(
              tooltip: context.tr('إغلاق', 'Close'),
              icon: const Icon(Icons.close_rounded),
              onPressed: () => context.go('/'),
            ),
          ],
        ),
        body: order.when(
          loading: () => const LoadingBox(),
          error: (e, _) => ErrorBox(e, onRetry: () => ref.invalidate(orderProvider(id))),
          data: (o) {
            final s = o.summary;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: [
                const SizedBox(height: 8),
                Center(
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: const BoxDecoration(color: C.brandWash, shape: BoxShape.circle),
                    child: const Icon(Icons.check_rounded, size: 50, color: C.brand),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  context.tr('تم استلام طلبك', 'Order received'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  context.tr('شكراً لك! بنجهّز طلبك ونبلغك بكل خطوة.', "Thank you! We're preparing it and will keep you posted."),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14.5, color: C.muted, height: 1.6),
                ),
                const SizedBox(height: 20),
                // Order number, easy to read out or copy.
                Material(
                  color: C.ground,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: s.number));
                      showMessage(context, context.tr('نسخنا رقم الطلب', 'Order number copied'));
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                      child: Row(
                        children: [
                          Text(context.tr('رقم الطلب', 'Order number'), style: const TextStyle(color: C.muted)),
                          const Spacer(),
                          Text('#${s.number}',
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                          const SizedBox(width: 8),
                          const Icon(Icons.description_outlined, size: 18, color: C.muted),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _Row(label: context.tr('الإجمالي', 'Total'), value: s.total, bold: true),
                if (o.paymentTitle.isNotEmpty) _Row(label: context.tr('طريقة الدفع', 'Payment'), value: o.paymentTitle),
                _Row(label: context.tr('الحالة', 'Status'), value: s.statusLabel),
                if (config != null) _Row(label: context.tr('التوصيل', 'Delivery'), value: config.deliveryRiyadh),
                const SizedBox(height: 14),
                const Divider(color: C.line),
                const SizedBox(height: 6),
                Text(context.tr('المنتجات (${s.itemCount})', 'Items (${s.itemCount})'),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final it in o.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        SizedBox(width: 56, height: 56, child: NetImage(it.image, tint: C.photo, radius: 6, padding: 4)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('${it.name} × ${it.quantity}',
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.4)),
                        ),
                        const SizedBox(width: 8),
                        Text(it.total, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.pushReplacement('/order/$id'),
                  child: Text(context.tr('تتبّع طلبي', 'Track my order')),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    foregroundColor: C.ink,
                    side: const BorderSide(color: C.ink),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.button)),
                  ),
                  onPressed: () => context.go('/'),
                  child: Text(context.tr('كمّل التسوق', 'Keep shopping'), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, this.bold = false});
  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 96, child: Text(label, style: const TextStyle(color: C.muted, fontSize: 14))),
          Expanded(
            child: Text(value,
                textAlign: TextAlign.end,
                style: TextStyle(fontSize: bold ? 17 : 14, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, height: 1.5)),
          ),
        ],
      ),
    );
  }
}

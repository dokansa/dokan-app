import 'package:html_unescape/html_unescape.dart';

import '../l10n/lang.dart';

final _unescape = HtmlUnescape();

String cleanText(dynamic v) {
  if (v == null) return '';
  final s = v.toString().replaceAll(RegExp(r'<[^>]*>'), ' ');
  return _unescape.convert(s).replaceAll(RegExp(r'\s+'), ' ').trim();
}

int _int(dynamic v) => v is int ? v : int.tryParse('${v ?? ''}') ?? 0;
double? _dbl(dynamic v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));

/// Store API money: integer string in minor units + minor unit count.
class Money {
  const Money(this.minor, this.unit);
  final int minor;
  final int unit;

  factory Money.store(dynamic value, dynamic unit) => Money(_int(value), _int(unit ?? 2));

  double get value => minor / _pow10(unit);
  bool get isZero => minor == 0;

  String get label {
    final v = value;
    final s = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    return '$s ${currencyLabel(AppLang.isAr)}';
  }

  static num _pow10(int n) {
    num r = 1;
    for (var i = 0; i < n; i++) {
      r *= 10;
    }
    return r;
  }
}

class Category {
  Category({required this.id, required this.name, this.image, this.count = 0, this.parent = 0});
  final int id;
  final String name;
  final String? image;
  final int count;
  final int parent;

  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: _int(j['id']),
        name: cleanText(j['name']),
        image: j['image'] is Map ? (j['image']['thumbnail'] ?? j['image']['src']) : j['image'] as String?,
        count: _int(j['count']),
        parent: _int(j['parent']),
      );
}

class ProductVariation {
  ProductVariation({required this.id, required this.label, required this.attributes});
  final int id;
  final String label;
  final List<Map<String, String>> attributes;
}

class Product {
  Product({
    required this.id,
    required this.name,
    required this.images,
    required this.price,
    required this.regularPrice,
    required this.onSale,
    required this.inStock,
    required this.shortDescription,
    required this.description,
    required this.type,
    required this.variations,
    required this.categories,
    required this.permalink,
    this.categoryIds = const [],
    this.lowStock = 0,
    this.rating = 0,
    this.reviewCount = 0,
    this.thumbs = const [],
  });

  final List<int> categoryIds;

  /// Small versions of [images] (~430px webp, ~15KB) for cards and lists.
  final List<String> thumbs;

  /// Pieces left when the store says stock is low (0 = not low / not tracked).
  final int lowStock;
  final double rating;
  final int reviewCount;

  /// Whole-number discount, e.g. 15 for 15% off (0 when not on sale).
  int get discountPercent {
    if (!onSale || regularPrice.minor <= 0 || price.minor >= regularPrice.minor) return 0;
    return (((regularPrice.minor - price.minor) * 100) / regularPrice.minor).round();
  }

  /// Money saved per piece (zero when not on sale).
  Money get saving => Money(onSale && regularPrice.minor > price.minor ? regularPrice.minor - price.minor : 0, price.unit);

  final int id;
  final String name;
  final List<String> images;
  final Money price;
  final Money regularPrice;
  final bool onSale;
  final bool inStock;
  final String shortDescription;
  final String description;
  final String type;
  final List<ProductVariation> variations;
  final List<String> categories;
  final String permalink;

  /// Card / list photo: the small version when the store has one.
  String? get image => thumbs.isNotEmpty ? thumbs.first : (images.isEmpty ? null : images.first);
  bool get isVariable => type == 'variable' && variations.isNotEmpty;

  factory Product.fromJson(Map<String, dynamic> j) {
    final prices = (j['prices'] as Map?) ?? const {};
    final unit = prices['currency_minor_unit'];
    final imgs = <String>[];
    final thumbs = <String>[];
    for (final i in (j['images'] as List? ?? const [])) {
      final m = i as Map;
      final src = _galleryImage(m);
      if (src.isNotEmpty) imgs.add(src);
      final t = (m['thumbnail'] ?? '').toString();
      thumbs.add(t.isNotEmpty ? t : src);
    }
    final vars = <ProductVariation>[];
    for (final v in (j['variations'] as List? ?? const [])) {
      final attrs = <Map<String, String>>[];
      for (final a in ((v as Map)['attributes'] as List? ?? const [])) {
        attrs.add({
          'attribute': cleanText((a as Map)['name']),
          'value': cleanText(a['value']),
        });
      }
      vars.add(ProductVariation(
        id: _int(v['id']),
        label: attrs.map((a) => a['value']).where((s) => s != null && s.isNotEmpty).join(' · '),
        attributes: attrs,
      ));
    }
    return Product(
      id: _int(j['id']),
      name: cleanText(j['name']),
      images: imgs,
      price: Money.store(prices['price'], unit),
      regularPrice: Money.store(prices['regular_price'], unit),
      onSale: j['on_sale'] == true,
      inStock: j['is_in_stock'] != false,
      shortDescription: cleanText(j['short_description']),
      description: cleanText(j['description']),
      type: j['type']?.toString() ?? 'simple',
      variations: vars,
      categories: [for (final c in (j['categories'] as List? ?? const [])) cleanText((c as Map)['name'])],
      categoryIds: [for (final c in (j['categories'] as List? ?? const [])) _int((c as Map)['id'])].where((i) => i > 0).toList(),
      permalink: j['permalink']?.toString() ?? '',
      lowStock: _int(j['low_stock_remaining']),
      rating: _dbl(j['average_rating']) ?? 0,
      reviewCount: _int(j['review_count']),
      thumbs: thumbs.where((t) => t.isNotEmpty).toList(),
    );
  }
}

/// Product-page photo: a ~600–900px size from the store's srcset (sharp on phones, a fraction
/// of the original's weight); the original only when there is nothing smaller.
String _galleryImage(Map m) {
  final src = (m['src'] ?? m['thumbnail'] ?? '').toString();
  final set = (m['srcset'] ?? '').toString();
  String best = '';
  var bestW = 0;
  for (final part in set.split(',')) {
    final bits = part.trim().split(RegExp(r'\s+'));
    if (bits.length != 2 || !bits[1].endsWith('w')) continue;
    final w = int.tryParse(bits[1].substring(0, bits[1].length - 1)) ?? 0;
    if (w >= 600 && w <= 900 && (bestW == 0 || w < bestW)) {
      best = bits[0];
      bestW = w;
    }
  }
  return best.isNotEmpty ? best : src;
}

class CartItem {
  CartItem({
    required this.key,
    required this.productId,
    required this.name,
    required this.quantity,
    required this.image,
    required this.lineTotal,
    required this.variation,
    this.bundledBy = '',
    this.isBundle = false,
    this.maxQty = 0,
    this.soldOut = false,
    this.unitPrice,
    this.regularPrice,
    this.lowStock = 0,
    List<CartItem>? parts,
  }) : parts = parts ?? <CartItem>[];

  /// Most the store can supply right now (0 = no limit sent).
  final int maxQty;

  /// Sold out (or no longer for sale) since it was added to the cart.
  final bool soldOut;

  /// Price of one piece now, and before any sale (null when the store didn't send them).
  final Money? unitPrice;
  final Money? regularPrice;

  /// Pieces left when stock is low (0 = not low).
  final int lowStock;

  /// Whole-number discount on one piece (0 = none).
  int get discountPercent {
    final u = unitPrice, r = regularPrice;
    if (u == null || r == null || r.minor <= 0 || u.minor >= r.minor) return 0;
    return (((r.minor - u.minor) * 100) / r.minor).round();
  }

  /// Money saved on this line (all pieces).
  int get savingMinor {
    final u = unitPrice, r = regularPrice;
    if (u == null || r == null || u.minor >= r.minor) return 0;
    return (r.minor - u.minor) * quantity;
  }

  /// This line, or something inside its bundle, can't be bought now.
  bool get unavailable => soldOut || parts.any((p) => p.soldOut);
  final String key;
  final int productId;
  final String name;
  final int quantity;
  final String? image;
  final Money lineTotal;
  final String variation;

  /// Key of the bundle this line belongs to ('' for normal lines).
  final String bundledBy;
  final bool isBundle;

  /// The bundle's contents (shown inside the bundle line, not as separate products).
  final List<CartItem> parts;
}

class ShippingRate {
  ShippingRate({required this.packageId, required this.rateId, required this.name, required this.price, required this.selected});
  final int packageId;
  final String rateId;
  final String name;
  final Money price;
  final bool selected;
}

class CartFee {
  CartFee(this.name, this.total);
  final String name;
  final Money total;
}

class Cart {
  Cart({
    required this.items,
    required this.itemsCount,
    required this.subtotal,
    required this.shipping,
    required this.discount,
    required this.total,
    required this.fees,
    required this.rates,
    required this.paymentMethods,
    required this.needsShipping,
    required this.shippingAddress,
    required this.billingAddress,
    required this.errors,
    this.coupons = const [],
  });

  /// Discount codes applied to the cart.
  final List<String> coupons;
  final List<CartItem> items;
  final int itemsCount;
  final Money subtotal;
  final Money shipping;
  final Money discount;
  final Money total;
  final List<CartFee> fees;
  final List<ShippingRate> rates;
  final List<String> paymentMethods;
  final bool needsShipping;
  final Map<String, dynamic> shippingAddress;
  final Map<String, dynamic> billingAddress;
  final List<String> errors;

  bool get isEmpty => items.isEmpty;

  static final empty = Cart(
    items: const [],
    itemsCount: 0,
    subtotal: const Money(0, 2),
    shipping: const Money(0, 2),
    discount: const Money(0, 2),
    total: const Money(0, 2),
    fees: const [],
    rates: const [],
    paymentMethods: const [],
    needsShipping: true,
    shippingAddress: const {},
    billingAddress: const {},
    errors: const [],
  );

  factory Cart.fromJson(Map<String, dynamic> j) {
    final totals = (j['totals'] as Map?) ?? const {};
    final unit = totals['currency_minor_unit'];
    final items = <CartItem>[];
    for (final i in (j['items'] as List? ?? const [])) {
      final m = i as Map;
      final imgs = m['images'] as List? ?? const [];
      final t = (m['totals'] as Map?) ?? const {};
      final ext = ((m['extensions'] as Map?)?['dokan-app'] as Map?) ?? const {};
      items.add(CartItem(
        bundledBy: '${ext['bundled_by'] ?? ''}',
        isBundle: ext['is_bundle'] == true,
        soldOut: ext['out_of_stock'] == true,
        unitPrice: (m['prices'] is Map && (m['prices'] as Map)['price'] != null)
            ? Money.store((m['prices'] as Map)['price'], (m['prices'] as Map)['currency_minor_unit'] ?? unit)
            : null,
        regularPrice: (m['prices'] is Map && (m['prices'] as Map)['regular_price'] != null)
            ? Money.store((m['prices'] as Map)['regular_price'], (m['prices'] as Map)['currency_minor_unit'] ?? unit)
            : null,
        lowStock: _int(m['low_stock_remaining']),
        key: m['key'].toString(),
        productId: _int(m['id']),
        name: cleanText(m['name']),
        quantity: _int(m['quantity']),
        maxQty: _int(((m['quantity_limits'] as Map?) ?? const {})['maximum']),
        image: imgs.isEmpty ? null : ((imgs.first as Map)['thumbnail'] ?? imgs.first['src']) as String?,
        lineTotal: Money.store(t['line_total'], t['currency_minor_unit'] ?? unit),
        variation: [
          for (final v in (m['variation'] as List? ?? const [])) cleanText((v as Map)['value']),
          // Extra details such as the engraving text.
          for (final d in (m['item_data'] as List? ?? const []))
            if (cleanText((d as Map)['value'] ?? d['display']).isNotEmpty)
              '${cleanText(d['name'] ?? d['key'])}: ${cleanText(d['value'] ?? d['display'])}',
        ].where((s) => s.isNotEmpty).join(' · '),
      ));
    }
    // Bundles: move the contents under their bundle. Older servers don't send bundled_by, so a
    // zero-priced line right after a priced line is treated as part of it.
    final top = <CartItem>[];
    final byKey = <String, CartItem>{};
    CartItem? lastPriced;
    for (final it in items) {
      final parent = it.bundledBy.isNotEmpty
          ? byKey[it.bundledBy]
          : (it.lineTotal.isZero ? lastPriced : null);
      if (parent != null && it.lineTotal.isZero) {
        parent.parts.add(it);
        continue;
      }
      top.add(it);
      byKey[it.key] = it;
      if (!it.lineTotal.isZero) lastPriced = it;
    }
    items
      ..clear()
      ..addAll(top);
    final rates = <ShippingRate>[];
    for (final p in (j['shipping_rates'] as List? ?? const [])) {
      final pm = p as Map;
      for (final r in (pm['shipping_rates'] as List? ?? const [])) {
        final rm = r as Map;
        rates.add(ShippingRate(
          packageId: _int(pm['package_id']),
          rateId: rm['rate_id'].toString(),
          name: cleanText(rm['name']),
          price: Money.store(rm['price'], rm['currency_minor_unit'] ?? unit),
          selected: rm['selected'] == true,
        ));
      }
    }
    final fees = <CartFee>[];
    for (final f in (j['fees'] as List? ?? const [])) {
      final fm = f as Map;
      final ft = (fm['totals'] as Map?) ?? const {};
      fees.add(CartFee(cleanText(fm['name']), Money.store(ft['total'], ft['currency_minor_unit'] ?? unit)));
    }
    return Cart(
      items: items,
      itemsCount: items.fold<int>(0, (n, i) => n + i.quantity),
      subtotal: Money.store(totals['total_items'], unit),
      shipping: Money.store(totals['total_shipping'], unit),
      discount: Money.store(totals['total_discount'], unit),
      total: Money.store(totals['total_price'], unit),
      fees: fees,
      rates: rates,
      paymentMethods: [for (final p in (j['payment_methods'] as List? ?? const [])) p.toString()],
      needsShipping: j['needs_shipping'] != false,
      shippingAddress: Map<String, dynamic>.from((j['shipping_address'] as Map?) ?? const {}),
      billingAddress: Map<String, dynamic>.from((j['billing_address'] as Map?) ?? const {}),
      errors: [for (final e in (j['errors'] as List? ?? const [])) cleanText((e as Map)['message'])],
      coupons: [for (final c in (j['coupons'] as List? ?? const [])) '${(c as Map)['code'] ?? ''}'].where((c) => c.isNotEmpty).toList(),
    );
  }
}

class AppUser {
  AppUser({required this.id, required this.firstName, required this.lastName, required this.email, required this.phone});
  final int id;
  final String firstName;
  final String lastName;
  final String email;
  final String phone;

  String get name => '$firstName $lastName'.trim();

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: _int(j['id']),
        firstName: j['first_name']?.toString() ?? '',
        lastName: j['last_name']?.toString() ?? '',
        email: j['email']?.toString() ?? '',
        phone: j['phone']?.toString() ?? '',
      );
}

const petKindKeys = ['cat', 'dog', 'bird', 'fish', 'small'];
const foodTypeKeys = ['dry', 'wet', 'mixed'];

class Pet {
  Pet({
    required this.id,
    required this.name,
    required this.kind,
    this.breed = '',
    this.birthDate,
    this.weightKg,
    this.foodType,
    this.photo,
    this.remind = true,
  });

  final String id;
  final String name;
  final String kind;
  final String breed;
  final String? birthDate;
  final double? weightKg;
  final String? foodType;
  final String? photo;
  final bool remind;

  String get kindLabel => petKindLabel(kind, AppLang.isAr);

  int? get ageMonths {
    final d = birthDate == null ? null : DateTime.tryParse(birthDate!);
    if (d == null) return null;
    return (DateTime.now().difference(d).inDays / 30.4).floor();
  }

  bool get isYoung => (ageMonths ?? 99) < 12;

  String? get ageLabel {
    final months = ageMonths;
    if (months == null) return null;
    final ar = AppLang.isAr;
    if (months < 12) return ar ? '$months شهر' : '$months mo';
    final y = (months / 12).floor();
    if (!ar) return y == 1 ? '1 year' : '$y years';
    return y == 1 ? 'سنة' : (y == 2 ? 'سنتين' : '$y سنوات');
  }

  factory Pet.fromJson(Map<String, dynamic> j) => Pet(
        id: j['id'].toString(),
        name: j['name']?.toString() ?? '',
        kind: j['kind']?.toString() ?? 'cat',
        breed: j['breed']?.toString() ?? '',
        birthDate: j['birth_date']?.toString(),
        weightKg: _dbl(j['weight_kg']),
        foodType: j['food_type']?.toString(),
        photo: j['photo']?.toString(),
        remind: j['remind'] != false,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'kind': kind,
        'breed': breed,
        'birth_date': birthDate,
        'weight_kg': weightKg,
        'food_type': foodType,
        'remind': remind,
      };
}

class StockItem {
  StockItem({
    required this.productId,
    required this.name,
    this.image,
    required this.daysLeft,
    required this.percentLeft,
  });
  final int productId;
  final String name;
  final String? image;
  final int daysLeft;
  final int percentLeft;

  bool get low => daysLeft <= 5;

  factory StockItem.fromJson(Map<String, dynamic> j) => StockItem(
        productId: _int(j['product_id']),
        name: cleanText(j['name']),
        image: j['image']?.toString(),
        daysLeft: _int(j['days_left']),
        percentLeft: _int(j['percent_left']).clamp(0, 100),
      );
}

class OrderSummary {
  OrderSummary({
    required this.id,
    required this.number,
    required this.status,
    required this.statusLabel,
    required this.date,
    required this.total,
    required this.itemCount,
    this.image,
  });
  final int id;
  final String number;
  final String status;
  final String statusLabel;
  final DateTime? date;
  final String total;
  final int itemCount;
  final String? image;

  factory OrderSummary.fromJson(Map<String, dynamic> j) => OrderSummary(
        id: _int(j['id']),
        number: j['number']?.toString() ?? '${j['id']}',
        status: j['status']?.toString() ?? '',
        statusLabel: cleanText(j['status_label']),
        date: DateTime.tryParse(j['date_created']?.toString() ?? ''),
        total: j['total']?.toString() ?? '',
        itemCount: _int(j['item_count']),
        image: j['first_image']?.toString(),
      );
}

class OrderLine {
  OrderLine(this.productId, this.name, this.quantity, this.total, this.image);
  final int productId;
  final String name;
  final int quantity;
  final String total;
  final String? image;
}

class Tracking {
  Tracking({this.carrier, this.number, this.url});
  final String? carrier;
  final String? number;
  final String? url;
}

class TimelineStep {
  TimelineStep(this.stage, this.label, this.date);
  final int stage;
  final String label;
  final DateTime? date;
}

class OrderDetail {
  OrderDetail({
    required this.summary,
    required this.items,
    required this.shippingTotal,
    required this.fees,
    required this.paymentTitle,
    required this.stage,
    required this.tracking,
    required this.canCancel,
    required this.timeline,
    this.payUrl,
    this.epayUrl,
  });

  /// Signed link to the store's pay page while the order is still unpaid online (else null).
  final String? payUrl;

  /// Dokan-styled in-app pay page (MyFatoorah embedded: Apple Pay, STC Pay, cards), when switched on.
  final String? epayUrl;
  final OrderSummary summary;
  final List<OrderLine> items;
  final String shippingTotal;
  final List<(String, String)> fees;
  final String paymentTitle;
  final int stage;
  final Tracking? tracking;
  final bool canCancel;
  final List<TimelineStep> timeline;

  factory OrderDetail.fromJson(Map<String, dynamic> j) {
    final t = j['tracking'];
    return OrderDetail(
      summary: OrderSummary.fromJson(j),
      items: [
        for (final i in (j['items'] as List? ?? const []))
          OrderLine(_int((i as Map)['product_id']), cleanText(i['name']), _int(i['quantity']), i['total']?.toString() ?? '',
              i['image']?.toString())
      ],
      shippingTotal: j['shipping_total']?.toString() ?? '0',
      fees: [
        for (final f in (j['fees'] as List? ?? const [])) (cleanText((f as Map)['name']), f['total']?.toString() ?? '')
      ],
      paymentTitle: cleanText(j['payment_method_title']),
      stage: _int(j['stage']),
      tracking: t is Map
          ? Tracking(carrier: t['carrier']?.toString(), number: t['number']?.toString(), url: t['url']?.toString())
          : null,
      canCancel: j['can_cancel'] == true,
      payUrl: (j['pay_url'] is String && (j['pay_url'] as String).startsWith('http')) ? j['pay_url'] as String : null,
      epayUrl: (j['epay_url'] is String && (j['epay_url'] as String).startsWith('http')) ? j['epay_url'] as String : null,
      timeline: [
        for (final s in (j['timeline'] as List? ?? const []))
          TimelineStep(_int((s as Map)['stage']), cleanText(s['label']), DateTime.tryParse(s['date']?.toString() ?? ''))
      ],
    );
  }
}

class PaymentMethod {
  PaymentMethod(this.id, this.title, this.description);
  final String id;
  final String title;
  final String description;
}

class PromoBanner {
  PromoBanner(this.image, this.title, this.link);
  final String image;
  final String title;
  final String link;
}

class StoreConfig {
  StoreConfig({
    required this.paymentMethods,
    required this.categories,
    required this.banners,
    required this.deliveryRiyadh,
    required this.deliveryKsa,
    this.deliveryExtra = '',
    this.freeShippingMin = 0,
    required this.whatsapp,
    required this.chatwootBase,
    required this.chatwootToken,
    this.otpChannels = const [],
    this.policies = const [],
    this.popularSearches = const [],
    this.petCategories = const {},
    this.assistantEnabled = false,
    this.designCategoryIds = const [],
    this.designLabel = '',
    this.designPlaceholder = '',
    this.minAndroid = 0,
    this.minIos = 0,
    this.androidMoveTo = '',
    this.embeddedPay = false,
  });

  /// Lowest app code (see app_version.dart) allowed on each platform; 0 = no minimum.
  final int minAndroid;
  final int minIos;

  /// When set, the old Android app asks its users to install this package instead.
  final String androidMoveTo;

  /// MyFatoorah embedded payment page is switched on in the store settings.
  final bool embeddedPay;

  /// Products in these categories take an engraving/design text.
  final List<int> designCategoryIds;
  final String designLabel;
  final String designPlaceholder;

  final List<String> otpChannels;
  final List<Policy> policies;
  final List<String> popularSearches;
  final Map<String, int> petCategories;
  final bool assistantEnabled;

  final List<PaymentMethod> paymentMethods;
  final List<Category> categories;
  final List<PromoBanner> banners;
  final String deliveryRiyadh;
  final String deliveryKsa;
  /// Third shipping line (e.g. free pickup from the shop); empty = none.
  final String deliveryExtra;
  /// Order amount that unlocks free shipping (0 = the store has none).
  final double freeShippingMin;
  final String whatsapp;
  final String chatwootBase;
  final String chatwootToken;

  factory StoreConfig.fromJson(Map<String, dynamic> j) {
    final cw = (j['chatwoot'] as Map?) ?? const {};
    final minV = (j['min_app_version'] as Map?) ?? const {};
    int minCode(Object? v) {
      final t = (v ?? '').toString().trim();
      return RegExp(r'^\d+$').hasMatch(t) ? int.parse(t) : 0;
    }

    return StoreConfig(
      minAndroid: minCode(minV['android']),
      minIos: minCode(minV['ios']),
      androidMoveTo: (j['android_move_to'] ?? '').toString(),
      embeddedPay: j['embedded_pay'] == true,
      paymentMethods: [
        for (final p in (j['payment_methods'] as List? ?? const []))
          PaymentMethod((p as Map)['id'].toString(), cleanText(p['title']), cleanText(p['description']))
      ],
      categories: [for (final c in (j['categories'] as List? ?? const [])) Category.fromJson(Map<String, dynamic>.from(c as Map))],
      banners: [
        for (final b in (j['banners'] as List? ?? const []))
          PromoBanner((b as Map)['image']?.toString() ?? '', cleanText(b['title']), b['link']?.toString() ?? '')
      ],
      deliveryRiyadh: cleanText(j['delivery_note_riyadh']).isEmpty
          ? AppLang.t('داخل الرياض: من ١ إلى ٣ أيام', 'Riyadh: 1–3 days')
          : cleanText(j['delivery_note_riyadh']),
      deliveryKsa: cleanText(j['delivery_note_ksa']).isEmpty
          ? AppLang.t('خارج الرياض: من ٢ إلى ٧ أيام، والشحن حسب الوزن', 'Outside Riyadh: 2–7 days, shipping by weight')
          : cleanText(j['delivery_note_ksa']),
      deliveryExtra: cleanText(j['delivery_note_extra']),
      freeShippingMin: double.tryParse('${j['free_shipping_min'] ?? 0}') ?? 0,
      otpChannels: [for (final c in (j['otp_channels'] as List? ?? const [])) c.toString()],
      policies: [
        for (final p in (j['policies'] as List? ?? const []))
          Policy(
            (p as Map)['key']?.toString() ?? '',
            cleanText(p['title']),
            p['page_id'] == null ? null : int.tryParse('${p['page_id']}'),
            p['content_html']?.toString(),
          )
      ],
      popularSearches: [for (final q in (j['popular_searches'] as List? ?? const [])) cleanText(q)],
      petCategories: {
        for (final e in ((j['pet_categories'] as Map?) ?? const {}).entries)
          if (e.value != null) e.key.toString(): int.tryParse('${e.value}') ?? 0
      },
      assistantEnabled: j['assistant_enabled'] == true,
      designCategoryIds: [
        for (final i in ((j['design_text'] as Map?)?['category_ids'] as List? ?? const [])) int.tryParse('$i') ?? 0
      ].where((i) => i > 0).toList(),
      designLabel: cleanText((j['design_text'] as Map?)?['label']),
      designPlaceholder: cleanText((j['design_text'] as Map?)?['placeholder']),
      whatsapp: j['whatsapp']?.toString() ?? '',
      chatwootBase: cw['base_url']?.toString() ?? '',
      chatwootToken: cw['website_token']?.toString() ?? '',
    );
  }
}


class Policy {
  Policy(this.key, this.title, this.pageId, this.contentHtml);
  final String key;
  final String title;
  final int? pageId;
  final String? contentHtml;
}

class PageContent {
  PageContent(this.title, this.html);
  final String title;
  final String html;
}

/// One thing the search understood, shown as a chip ("قطط", "أكل رطب", "أقل من ١٠٠ ر.س").
class Understood {
  Understood(this.type, this.label, this.value);
  final String type;
  final String label;
  final String value;
}

class SearchResult {
  SearchResult({
    required this.query,
    required this.understood,
    required this.reply,
    required this.productIds,
    required this.total,
    required this.suggestions,
    required this.categories,
    required this.ai,
  });

  final String query;
  final List<Understood> understood;
  final String reply;
  final List<int> productIds;
  final int total;
  final List<String> suggestions;
  final List<Category> categories;
  final bool ai;

  factory SearchResult.fromJson(Map<String, dynamic> j) => SearchResult(
        query: j['query']?.toString() ?? '',
        understood: [
          for (final u in (j['understood'] as List? ?? const []))
            Understood((u as Map)['type']?.toString() ?? '', cleanText(u['label']), u['value']?.toString() ?? '')
        ],
        reply: cleanText(j['reply']),
        productIds: [for (final i in (j['product_ids'] as List? ?? const [])) _int(i)].where((i) => i > 0).toList(),
        total: _int(j['total']),
        suggestions: [for (final s in (j['suggestions'] as List? ?? const [])) cleanText(s)].where((s) => s.isNotEmpty).toList(),
        categories: [
          for (final c in (j['categories'] as List? ?? const [])) Category.fromJson(Map<String, dynamic>.from(c as Map))
        ],
        ai: j['ai'] == true,
      );
}

class ChatMessage {
  ChatMessage({required this.fromUser, required this.text, this.productIds = const [], this.chips = const []});
  final bool fromUser;
  final String text;
  final List<int> productIds;
  final List<String> chips;

  Map<String, dynamic> toJson() => {'role': fromUser ? 'user' : 'assistant', 'content': text};
}

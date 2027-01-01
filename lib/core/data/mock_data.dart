import 'dart:convert';

/// Domain models and mock data for LiveRestro Admin & POS.
enum OrderType {
  dineIn('Dine-In'),
  pickup('Pickup'),
  delivery('Delivery');

  const OrderType(this.label);
  final String label;
}

enum BillBucket {
  recent('Recent'),
  settled('Settled'),
  hold('Hold');

  const BillBucket(this.label);
  final String label;
}

enum KitchenStatus {
  newOrder('New Orders'),
  cooking('Cooking'),
  ready('Ready'),
  completed('Completed');

  const KitchenStatus(this.label);
  final String label;

  String get apiValue {
    switch (this) {
      case KitchenStatus.newOrder:
        return 'pending';
      case KitchenStatus.cooking:
        return 'preparing';
      case KitchenStatus.ready:
        return 'ready';
      case KitchenStatus.completed:
        return 'completed';
    }
  }
}

enum PaymentMethodType {
  cash('Cash'),
  upi('UPI / QR'),
  card('Card'),
  online('Online / Aggregator'),
  due('Due');

  const PaymentMethodType(this.label);
  final String label;
}

double _asDouble(dynamic v) =>
    v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0.0);

int _asInt(dynamic v, [int fallback = 0]) =>
    v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? fallback);

int? _asIntOrNull(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toInt();
  return int.tryParse('$v');
}

/// Number of an API answer; the server sends money and counts as numbers or as text.
double? doubleOrNull(dynamic v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

int? intOrNull(dynamic v) => doubleOrNull(v)?.toInt();

/// A list sent as a list or as JSON text (the server stores some columns as text).
List<dynamic> _asList(dynamic v) {
  if (v is List) return v;
  if (v is String && v.trim().startsWith('[')) {
    try {
      return jsonDecode(v) as List;
    } catch (_) {}
  }
  return const [];
}

DateTime? _asDate(dynamic v) =>
    DateTime.tryParse((v ?? '').toString().replaceFirst(' ', 'T'));

class OrderLineItem {
  const OrderLineItem({
    required this.name,
    required this.quantity,
    required this.unitPrice,
    this.itemId,
    this.modifications = const [],
    this.specialInstructions = '',
    this.variantId,
    this.addons = const [],
    this.orderItemId,
    this.status = '',
  });

  final String name;
  final int quantity;

  /// Price of one unit, add-ons included.
  final double unitPrice;

  /// Menu item id; a combo is its combo id with a minus in front, a temporary item has none.
  final int? itemId;
  final List<String> modifications;
  final String specialInstructions;
  final int? variantId;

  /// Chosen add-ons as the server stores them: addon_id, addon_name, addon_price.
  final List<Map<String, dynamic>> addons;

  /// Row of this line on the server; null while the server does not have it yet.
  final int? orderItemId;
  final String status;

  double get lineTotal => unitPrice * quantity;

  double get addonsPrice =>
      addons.fold<double>(0, (s, a) => s + _asDouble(a['addon_price']));

  bool get hasNotes =>
      modifications.isNotEmpty || specialInstructions.trim().isNotEmpty;

  String get notesSummary {
    final parts = <String>[
      if (modifications.isNotEmpty) modifications.join(', '),
      if (specialInstructions.trim().isNotEmpty)
        'Note: ${specialInstructions.trim()}',
    ];
    return parts.join(' • ');
  }

  /// Key distinguishing identical dish names that carry different modifiers or notes.
  String get variantKey {
    final sortedMods = List<String>.from(modifications)..sort();
    return '${name.toLowerCase()}||${sortedMods.join(",")}||${specialInstructions.trim().toLowerCase()}';
  }

  static String plainKey(String name) => '${name.toLowerCase()}||||';

  Map<String, dynamic> toJson() => {
        if (itemId != null) 'item_id': itemId,
        'name': name,
        'quantity': quantity,
        'unit_price': unitPrice,
        'modifications': modifications,
        'special_instructions': specialInstructions,
        if (variantId != null) 'variant_id': variantId,
        if (addons.isNotEmpty) 'selected_addons': addons,
        if (orderItemId != null) 'order_item_id': orderItemId,
        if (status.isNotEmpty) 'status': status,
      };

  static OrderLineItem fromJson(Map<String, dynamic> i) {
    final mods = _asList(i['modifications'] ??
            i['modifiers'] ??
            i['addons'] ??
            i['modifications_json'])
        .map((m) => m is Map ? (m['name'] ?? m).toString() : m.toString())
        .where((m) => m.trim().isNotEmpty)
        .toList();
    final addons = _asList(i['selected_addons'] ?? i['selected_addons_json'])
        .whereType<Map>()
        .map((a) => <String, dynamic>{
              'addon_id': _asIntOrNull(a['addon_id'] ?? a['id']),
              'addon_name': (a['addon_name'] ?? a['name'] ?? '').toString(),
              'addon_price': _asDouble(a['addon_price'] ?? a['price']),
            })
        .toList();
    final comboId = _asInt(i['is_combo']) == 1 || i['is_combo'] == true
        ? _asIntOrNull(i['combo_id'])
        : null;
    var unitPrice = _asDouble(i['unit_price'] ?? i['price'] ?? i['Price']);
    // A cart the website put on hold keeps the price of its add-ons apart
    if (i['unit_price'] == null && i['selected_addons'] is List) {
      unitPrice += addons.fold<double>(0, (s, a) => s + (a['addon_price'] as double));
    }
    return OrderLineItem(
      itemId: comboId != null
          ? -comboId
          : _asIntOrNull(i['item_id'] ??
              (i['order_item_id'] == null && _asInt(i['is_custom']) != 1
                  ? i['id']
                  : null)),
      name: (i['name'] ?? i['ItemName'] ?? i['item_name'] ?? 'Item')
          .toString()
          .trim(),
      quantity: _asInt(i['quantity'] ?? i['qty'], 1),
      unitPrice: unitPrice,
      modifications: mods,
      specialInstructions:
          (i['special_instructions'] ?? i['item_notes'] ?? i['notes'] ?? '')
              .toString(),
      variantId: _asIntOrNull(i['variant_id']),
      addons: addons,
      orderItemId: _asIntOrNull(i['order_item_id']),
      status: (i['status'] ?? i['item_status'] ?? '').toString(),
    );
  }

  OrderLineItem copyWith({
    int? itemId,
    int? quantity,
    List<String>? modifications,
    String? specialInstructions,
  }) {
    return OrderLineItem(
      itemId: itemId ?? this.itemId,
      name: name,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice,
      modifications: modifications ?? this.modifications,
      specialInstructions: specialInstructions ?? this.specialInstructions,
      variantId: variantId,
      addons: addons,
      orderItemId: orderItemId,
      status: status,
    );
  }

  /// The same dish as a line the server does not have yet.
  OrderLineItem asNewLine({int? quantity}) => OrderLineItem(
        itemId: itemId,
        name: name,
        quantity: quantity ?? this.quantity,
        unitPrice: unitPrice,
        modifications: modifications,
        specialInstructions: specialInstructions,
        variantId: variantId,
        addons: addons,
      );
}

class KotBatch {
  const KotBatch({
    required this.kotNumber,
    required this.createdAt,
    required this.items,
    this.status = 'pending',
  });

  final String kotNumber;
  final DateTime createdAt;
  final List<OrderLineItem> items;
  final String status;

  double get subtotal => items.fold<double>(0, (s, i) => s + i.lineTotal);

  Map<String, dynamic> toJson() => {
        'kot_number': kotNumber,
        'created_at': createdAt.toIso8601String(),
        'status': status,
        'items': items.map((i) => i.toJson()).toList(),
      };

  static KotBatch fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    return KotBatch(
      kotNumber: (json['kot_number'] ?? 'KOT').toString(),
      createdAt: _asDate(json['created_at']) ?? DateTime.now(),
      status: (json['status'] ?? json['kot_status'] ?? 'pending').toString(),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(OrderLineItem.fromJson)
          .toList(),
    );
  }
}

class OrderRecord {
  const OrderRecord({
    required this.id,
    this.billId,
    this.orderId,
    this.tableId,
    required this.billNumber,
    required this.tableName,
    required this.customerName,
    this.customerPhone,
    required this.orderType,
    required this.bucket,
    required this.statusLabel,
    required this.paymentMethod,
    required this.itemsCount,
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.createdAt,
    this.kotNumber = '',
    this.kitchenStatus = KitchenStatus.newOrder,
    this.items = const [],
    this.kotItems = const [],
    this.kotBatches = const [],
    this.isComplimentary = false,
    this.isLoyalty = false,
    this.isKotSent = false,
    this.isCancelled = false,
    this.splitPayments = const [],
    this.dailyTokenNumber,
    this.serverTotal,
    this.promotionIds = const [],
    this.promotionDiscount = 0,
  });

  final String id;
  final int? billId;
  final int? orderId;
  final int? tableId;
  final String billNumber;
  final String tableName;
  final String customerName;
  final String? customerPhone;
  final OrderType orderType;
  final BillBucket bucket;
  final String statusLabel;
  final PaymentMethodType paymentMethod;
  final int itemsCount;
  final double subtotal;
  final double discount;
  final double tax;
  final DateTime createdAt;
  final String kotNumber;
  final KitchenStatus kitchenStatus;
  final List<OrderLineItem> items;
  final List<OrderLineItem> kotItems;
  final List<KotBatch> kotBatches;
  final bool isComplimentary;
  final bool isLoyalty;
  final bool isKotSent;
  final bool isCancelled;
  final List<Map<String, dynamic>> splitPayments;
  final int? dailyTokenNumber;

  /// Total on the server: it also has the service charge, loyalty points and rounding.
  final double? serverTotal;

  /// BOGO offers saved on the order, and their part of [discount].
  final List<int> promotionIds;
  final double promotionDiscount;

  /// The discount somebody typed, without the BOGO offers.
  double get typedDiscount =>
      (discount - promotionDiscount).clamp(0.0, double.infinity);

  String get displayKot => kotNumber.isNotEmpty ? kotNumber : 'KOT-$billNumber';

  String get displayToken {
    if ((dailyTokenNumber ?? 0) > 0) return '$dailyTokenNumber';
    if ((orderId ?? 0) > 0) return '$orderId';
    final m = RegExp(r'\d+').firstMatch(billNumber);
    return m != null ? m.group(0)! : billNumber;
  }

  String get splitSummary {
    if (splitPayments.isEmpty) return '';
    final parts = splitPayments.map((s) {
      final amt = _asDouble(s['amount']);
      final method = (s['method'] ?? 'Cash').toString();
      return '₹${amt.toStringAsFixed(0)} ($method)';
    }).join(' • ');
    return 'Split into ${splitPayments.length} bills: $parts';
  }

  /// Items shown on the Kitchen Display card (only the latest incremental KOT if present).
  List<OrderLineItem> get kitchenDisplayItems {
    if (kotItems.isNotEmpty) return kotItems;
    if (kotBatches.isNotEmpty) return kotBatches.last.items;
    return items;
  }

  /// What the printed lines need to come to the whole rupee; service charge or loyalty points are not rounding.
  double get roundOff {
    if (isCancelled || isComplimentary) return 0;
    final diff = total.roundToDouble() - (subtotal - discount + tax);
    return diff.abs() <= 0.505 ? double.parse(diff.toStringAsFixed(2)) : 0;
  }

  double get total {
    if (isCancelled || isComplimentary) return 0;
    if (serverTotal != null) return serverTotal!;
    return (subtotal - discount + tax).clamp(0, double.infinity);
  }

  /// Amount per payment method; a bill that was not split has one.
  Map<PaymentMethodType, double> get paidBy {
    if (splitPayments.isEmpty) return {paymentMethod: total};
    final out = <PaymentMethodType, double>{};
    for (final p in splitPayments) {
      final method = parsePaymentMethod(p['method']);
      out[method] = (out[method] ?? 0) + _asDouble(p['amount']);
    }
    return out;
  }

  static KitchenStatus parseKitchenStatus(
    dynamic raw, {
    BillBucket fallbackBucket = BillBucket.recent,
  }) {
    final s = (raw ?? '').toString().trim().toLowerCase();
    switch (s) {
      case 'neworder':
      case 'new_order':
      case 'pending':
      case 'open':
        return KitchenStatus.newOrder;
      case 'cooking':
      case 'preparing':
      case 'in_progress':
        return KitchenStatus.cooking;
      case 'ready':
        return KitchenStatus.ready;
      case 'completed':
      case 'served':
      case 'settled':
        return KitchenStatus.completed;
      default:
        return fallbackBucket == BillBucket.settled
            ? KitchenStatus.completed
            : KitchenStatus.newOrder;
    }
  }

  static PaymentMethodType parsePaymentMethod(dynamic raw) {
    switch ((raw ?? '').toString().trim().toLowerCase()) {
      case 'cash':
      case 'part':
      case 'complimentary':
        return PaymentMethodType.cash;
      case 'upi':
      case 'qr':
      case 'gpay':
      case 'phonepe':
      case 'paytm':
        return PaymentMethodType.upi;
      case 'card':
      case 'credit':
      case 'debit':
        return PaymentMethodType.card;
      case 'online':
      case 'wallet':
      case 'zomato':
      case 'swiggy':
      case 'cheque':
      case 'other':
        return PaymentMethodType.online;
      default:
        return PaymentMethodType.due;
    }
  }

  static OrderRecord fromJson(Map<String, dynamic> json) {
    final typeRaw = (json['order_type'] ?? 'dineIn').toString().trim().toLowerCase();
    final OrderType orderType;
    if (typeRaw == 'pickup' || typeRaw == 'takeaway') {
      orderType = OrderType.pickup;
    } else if (typeRaw == 'delivery') {
      orderType = OrderType.delivery;
    } else {
      orderType = OrderType.dineIn;
    }

    final rawBillStatus = (json['bill_status'] ?? json['status'] ?? '').toString().trim().toLowerCase();
    final pmRaw = (json['payment_method'] ??
            json['settlement_payment_method'] ??
            'due')
        .toString()
        .trim()
        .toLowerCase();
    final isComp = json['is_complimentary'] == true ||
        _asInt(json['is_complimentary']) == 1 ||
        pmRaw == 'complimentary';
    final isRefunded = rawBillStatus == 'refunded';
    final isCanc = json['is_cancelled'] == true ||
        _asInt(json['is_cancelled']) == 1 ||
        isRefunded ||
        const {'cancelled', 'void', 'voided', 'declined'}.contains(rawBillStatus);
    final bucketStr = (json['bucket'] ?? '').toString().trim().toLowerCase();
    final BillBucket bucket;
    if (bucketStr == 'settled' || isComp || isRefunded || rawBillStatus == 'settled' || rawBillStatus == 'completed') {
      bucket = BillBucket.settled;
    } else if (bucketStr == 'hold' || rawBillStatus == 'due' || rawBillStatus == 'hold') {
      bucket = BillBucket.hold;
    } else {
      bucket = BillBucket.recent;
    }

    final splitPayments = _asList(json['split_payments'])
        .whereType<Map>()
        .map((e) => {
              ...Map<String, dynamic>.from(e),
              'amount': _asDouble(e['amount']),
            })
        .toList();
    final paymentMethod = parsePaymentMethod(
        pmRaw == 'part' && splitPayments.isNotEmpty
            ? splitPayments.first['method']
            : pmRaw);

    final rawItems = (json['items'] as List<dynamic>?) ??
        (json['order_items'] as List<dynamic>?) ??
        (json['bill_items'] as List<dynamic>?) ??
        const [];
    final items = rawItems
        .whereType<Map<String, dynamic>>()
        .map(OrderLineItem.fromJson)
        .toList();

    final parsedBillId = _asIntOrNull(json['bill_id'] ?? json['billId']);
    final parsedOrderId = _asIntOrNull(json['order_id'] ?? json['orderId']);
    final parsedTableId = _asIntOrNull(json['table_id'] ?? json['tableId']);
    final rawId = (json['id'] ?? '').toString();
    final resolvedId = rawId.isNotEmpty
        ? rawId
        : (parsedOrderId != null
            ? 'ORD-$parsedOrderId'
            : (parsedBillId != null ? 'BILL-$parsedBillId' : ''));

    final cgst = _asDouble(json['cgst']);
    final sgst = _asDouble(json['sgst']);
    final tax = json['tax'] != null
        ? _asDouble(json['tax'])
        : (json['tax_amount'] != null
            ? _asDouble(json['tax_amount'])
            : (cgst + sgst));

    final rawSubtotal = _asDouble(json['subtotal']);
    final computedItemsSubtotal =
        items.fold<double>(0.0, (s, i) => s + i.lineTotal);
    // `total` is final only once there is a bill; `total_amount` is what the server lists for an order
    final serverTotal = json['total_amount'] != null
        ? _asDouble(json['total_amount'])
        : (parsedBillId != null && json['total'] != null
            ? _asDouble(json['total'])
            : null);
    final rawTotal = serverTotal ?? _asDouble(json['total']);
    final rawDiscount = _asDouble(json['discount_amount'] ?? json['discount']);
    // More than 100 percent can only be rupees saved with the wrong type (the server reads it the same way)
    final isPercent = json['discount_type'] == 'percentage' && rawDiscount <= 100;
    final knownSubtotal =
        rawSubtotal > 0 ? rawSubtotal : computedItemsSubtotal;
    final double discount;
    if (!isPercent) {
      discount = rawDiscount;
    } else if (knownSubtotal > 0) {
      discount = knownSubtotal * rawDiscount / 100;
    } else {
      discount = rawDiscount < 100 ? rawTotal * rawDiscount / (100 - rawDiscount) : 0;
    }
    final promotion = _asDouble(json['promotion_discount']);
    final resolvedSubtotal = knownSubtotal > 0
        ? knownSubtotal
        : rawTotal + discount + promotion - tax;

    return OrderRecord(
      id: resolvedId,
      billId: parsedBillId,
      orderId: parsedOrderId,
      tableId: parsedTableId,
      billNumber: (json['bill_number'] ??
              json['billNumber'] ??
              json['order_number'] ??
              json['orderNumber'] ??
              (resolvedId.isNotEmpty ? resolvedId : ''))
          .toString(),
      tableName: (json['table_name'] ??
              json['table_number'] ??
              (orderType == OrderType.pickup
                  ? 'Pickup'
                  : (orderType == OrderType.delivery ? 'Delivery' : 'Counter')))
          .toString(),
      customerName: switch ('${json['customer_name'] ?? ''}'.trim()) {
        '' || 'Walk-in' || 'Walk-in Customer' => 'Walk-in Guest',
        final name => name,
      },
      customerPhone:
          (json['customer_phone'] ?? json['customer_mobile'])?.toString(),
      orderType: orderType,
      bucket: bucket,
      statusLabel: (json['status_label'] ??
              (isCanc
                  ? (isRefunded ? 'Refunded' : 'Cancelled')
                  : (isComp
                      ? 'Complimentary'
                      : (bucket == BillBucket.settled
                          ? 'Settled'
                          : (bucket == BillBucket.hold ? 'Hold' : 'Open')))))
          .toString(),
      paymentMethod: paymentMethod,
      itemsCount: _asIntOrNull(json['items_count'] ?? json['total_items']) ??
          items.fold<int>(0, (s, i) => s + i.quantity),
      subtotal: resolvedSubtotal,
      discount: discount + promotion,
      promotionDiscount: promotion,
      promotionIds: _asList(json['promotion_ids'])
          .map(_asIntOrNull)
          .whereType<int>()
          .toList(),
      tax: tax,
      createdAt: _asDate(json['created_at'] ??
              json['settled_at'] ??
              json['order_created_at']) ??
          DateTime.now(),
      kotNumber: (json['kot_number'] ?? '').toString(),
      kitchenStatus: parseKitchenStatus(
        json['kitchen_status'] ?? json['order_status'] ?? json['status'],
        fallbackBucket: bucket,
      ),
      items: items,
      kotItems: ((json['kot_items'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(OrderLineItem.fromJson)
          .toList(),
      kotBatches: ((json['kots'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(KotBatch.fromJson)
          .toList(),
      isComplimentary: isComp,
      isLoyalty: json['is_loyalty'] == true || json['is_loyalty'] == 1,
      isKotSent: json['kot_sent'] == true ||
          json['kot_sent'] == 1 ||
          rawBillStatus == 'in_progress' ||
          rawBillStatus == 'kot_sent' ||
          rawBillStatus == 'preparing' ||
          rawBillStatus == 'ready' ||
          rawItems.any((it) {
            if (it is! Map) return false;
            final ist = (it['status'] ?? '').toString().trim().toLowerCase();
            return ist == 'sent_to_kitchen' ||
                ist == 'preparing' ||
                ist == 'ready' ||
                ist == 'served';
          }),
      isCancelled: isCanc,
      splitPayments: splitPayments,
      dailyTokenNumber: _asIntOrNull(json['token_number']),
      serverTotal: serverTotal,
    );
  }

  OrderRecord copyWith({
    String? tableName,
    int? billId,
    String? billNumber,
    String? customerName,
    String? customerPhone,
    BillBucket? bucket,
    String? statusLabel,
    PaymentMethodType? paymentMethod,
    int? itemsCount,
    double? subtotal,
    double? discount,
    double? tax,
    String? kotNumber,
    KitchenStatus? kitchenStatus,
    List<OrderLineItem>? items,
    List<OrderLineItem>? kotItems,
    List<KotBatch>? kotBatches,
    bool? isComplimentary,
    bool? isLoyalty,
    bool? isKotSent,
    bool? isCancelled,
    List<Map<String, dynamic>>? splitPayments,
    int? dailyTokenNumber,
    double? serverTotal,
    List<int>? promotionIds,
    double? promotionDiscount,
  }) {
    final sameMoney = subtotal == null &&
        discount == null &&
        tax == null &&
        isComplimentary == null;
    return OrderRecord(
      id: id,
      billId: billId ?? this.billId,
      orderId: orderId,
      tableId: tableId,
      billNumber: billNumber ?? this.billNumber,
      tableName: tableName ?? this.tableName,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      orderType: orderType,
      bucket: bucket ?? this.bucket,
      statusLabel: statusLabel ?? this.statusLabel,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      itemsCount: itemsCount ?? this.itemsCount,
      subtotal: subtotal ?? this.subtotal,
      discount: discount ?? this.discount,
      tax: tax ?? this.tax,
      createdAt: createdAt,
      kotNumber: kotNumber ?? this.kotNumber,
      kitchenStatus: kitchenStatus ?? this.kitchenStatus,
      items: items ?? this.items,
      kotItems: kotItems ?? this.kotItems,
      kotBatches: kotBatches ?? this.kotBatches,
      isComplimentary: isComplimentary ?? this.isComplimentary,
      isLoyalty: isLoyalty ?? this.isLoyalty,
      isKotSent: isKotSent ?? this.isKotSent,
      isCancelled: isCancelled ?? this.isCancelled,
      splitPayments: splitPayments ?? this.splitPayments,
      dailyTokenNumber: dailyTokenNumber ?? this.dailyTokenNumber,
      serverTotal: serverTotal ?? (sameMoney ? this.serverTotal : null),
      promotionIds: promotionIds ?? this.promotionIds,
      promotionDiscount: promotionDiscount ?? this.promotionDiscount,
    );
  }
}

/// How the outlet charges GST and service charge. Same maths as the server's bill (pos-api billRecalcService.js) and
/// the website (billAmounts.ts); change them together.
class BillTaxRules {
  const BillTaxRules({
    this.cgstPercent = 0,
    this.sgstPercent = 0,
    this.isSplit = true,
    this.gstInclusive = false,
    this.servicePercent = 0,
  });

  final double cgstPercent;
  final double sgstPercent;

  /// CGST and SGST, each rounded to the paisa; otherwise one tax of both together.
  final bool isSplit;

  /// Menu prices already have the GST in them.
  final bool gstInclusive;
  final double servicePercent;

  double get _priceFactor =>
      gstInclusive ? 1 + (cgstPercent + sgstPercent) / 100 : 1;

  /// An amount at menu prices without its GST: what a bill has as subtotal.
  double baseOf(double atMenuPrices) => atMenuPrices / _priceFactor;
  double atMenuPrices(double base) => base * _priceFactor;

  /// A bill of [base]. [discount] is everything taken off it before the tax, in rupees.
  ({double subtotal, double discount, double tax, double service, double total})
      amounts(double base, {double discount = 0}) {
    double round2(double v) => (v * 100).round() / 100;
    final off = discount.clamp(0.0, base < 0 ? 0.0 : base).toDouble();
    final taxable = base - off;
    final tax = isSplit
        ? round2(taxable * cgstPercent / 100) +
            round2(taxable * sgstPercent / 100)
        : round2(taxable * (cgstPercent + sgstPercent) / 100);
    // On the amount before discounts, and not taxed
    final service = round2(base * servicePercent / 100);
    return (
      subtotal: base,
      discount: off,
      tax: tax,
      service: service,
      total: round2(taxable + tax + service).roundToDouble(),
    );
  }
}

/// Shared paise-only bill roundoff and NPCI UPI QR payload helpers.
class BillMath {
  BillMath._();

  /// Rounds fractional paise ONLY to the nearest whole rupee (|roundOff| <= 0.50).
  static ({double roundOff, double grandTotal}) roundOffPaise(double rawTotal) {
    final safe = rawTotal < 0 ? 0.0 : rawTotal;
    final rounded = safe.roundToDouble();
    final diff = double.parse((rounded - safe).toStringAsFixed(2));
    return (roundOff: diff, grandTotal: rounded);
  }

  /// Builds a dynamic UPI Intent URI pre-filled with exact bill amount.
  static String buildUpiUri({
    required String upiId,
    required String merchantName,
    required double amount,
    required String billNumber,
  }) {
    final pa = Uri.encodeComponent(upiId.trim());
    final pn = Uri.encodeComponent(
      merchantName.trim().isEmpty ? 'LiveRestro POS' : merchantName.trim(),
    );
    final am = amount.toStringAsFixed(2);
    final tn = Uri.encodeComponent('Bill $billNumber');
    return 'upi://pay?pa=$pa&pn=$pn&am=$am&cu=INR&tn=$tn';
  }
}

/// Logged item cancellation / bill modification event displayed on Dashboard.
class OrderAuditEvent {
  const OrderAuditEvent({
    required this.orderRef,
    required this.billNumber,
    required this.tableName,
    required this.eventType,
    required this.itemName,
    required this.oldQty,
    required this.newQty,
    required this.unitPrice,
    required this.removedAmount,
    required this.reason,
    required this.createdAt,
    this.changedBy = '',
  });

  final String orderRef;
  final String billNumber;
  final String tableName;
  final String eventType; // 'kot_cancelled' | 'modified_order'
  final String itemName;
  final int oldQty;
  final int newQty;
  final double unitPrice;
  final double removedAmount;
  final String reason;
  final DateTime createdAt;
  final String changedBy;

  Map<String, dynamic> toJson() => {
        'order_ref': orderRef,
        'bill_number': billNumber,
        'table_name': tableName,
        'event_type': eventType,
        'item_name': itemName,
        'old_qty': oldQty,
        'new_qty': newQty,
        'unit_price': unitPrice,
        'removed_amount': removedAmount,
        'reason': reason,
        'created_at': createdAt.toIso8601String(),
      };

  factory OrderAuditEvent.fromJson(Map<String, dynamic> json) {
    final oldQty = _asInt(json['old_qty']);
    final newQty = _asInt(json['new_qty']);
    final unitPrice = _asDouble(json['unit_price']);
    final removed = json['removed_amount'] != null
        ? _asDouble(json['removed_amount'])
        : ((oldQty - newQty).clamp(0, 9999) * unitPrice);
    return OrderAuditEvent(
      orderRef: (json['order_ref'] ?? '').toString(),
      billNumber: (json['bill_number'] ?? '').toString(),
      tableName: (json['table_name'] ?? '').toString(),
      eventType: (json['event_type'] ?? 'kot_cancelled').toString(),
      itemName: (json['item_name'] ?? 'Item').toString(),
      oldQty: oldQty,
      newQty: newQty,
      unitPrice: unitPrice,
      removedAmount: removed,
      reason: (json['reason'] ?? '').toString(),
      createdAt: _asDate(json['created_at']) ?? DateTime.now(),
      changedBy: (json['changed_by'] ?? '').toString(),
    );
  }
}

class HeldCartOrder {
  const HeldCartOrder({
    required this.id,
    required this.outletId,
    required this.tableId,
    required this.tableName,
    required this.guestCount,
    required this.heldBy,
    required this.heldAt,
    required this.items,
    this.itemCount = 0,
  });

  final String id;
  final int outletId;
  final int tableId;
  final String tableName;
  final int guestCount;
  final String heldBy;
  final DateTime heldAt;
  final List<OrderLineItem> items;

  /// The server's list has only the number of items; the items come when the cart is opened.
  final int itemCount;

  int get totalQty => items.isEmpty
      ? itemCount
      : items.fold<int>(0, (s, i) => s + i.quantity);

  int get heldMinutes {
    final diff = DateTime.now().difference(heldAt).inMinutes;
    return diff < 0 ? 0 : diff;
  }

  HeldCartOrder copyWith({
    int? tableId,
    String? tableName,
    List<OrderLineItem>? items,
  }) {
    return HeldCartOrder(
      id: id,
      outletId: outletId,
      tableId: tableId ?? this.tableId,
      tableName: tableName ?? this.tableName,
      guestCount: guestCount,
      heldBy: heldBy,
      heldAt: heldAt,
      items: items ?? this.items,
      itemCount: itemCount,
    );
  }

  factory HeldCartOrder.fromJson(Map<String, dynamic> json) {
    final rawItems = _asList(json['items']);
    return HeldCartOrder(
      id: (json['id'] ?? '').toString(),
      outletId: _asInt(json['outlet_id']),
      tableId: _asInt(json['table_id'], 0),
      tableName: (json['table_name'] ?? 'Table').toString(),
      guestCount: _asInt(json['guest_count'], 1),
      heldBy: (json['held_by_name'] ??
              json['held_by'] ??
              json['staff_name'] ??
              'Staff')
          .toString(),
      heldAt: _asDate(json['held_at']) ?? DateTime.now(),
      itemCount: _asInt(json['item_count']),
      items: rawItems
          .whereType<Map>()
          .map((e) => OrderLineItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class QrOrder {
  const QrOrder({
    required this.id,
    required this.tableName,
    required this.customerName,
    required this.itemsSummary,
    required this.amount,
    required this.receivedAt,
  });

  final String id;
  final String tableName;
  final String customerName;
  final String itemsSummary;
  final double amount;
  final String receivedAt;

  static QrOrder fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>?;
    var summary = (json['items_summary'] ?? '').toString();
    if (summary.isEmpty && rawItems != null) {
      summary = rawItems
          .whereType<Map<String, dynamic>>()
          .map((it) =>
              '${it['quantity'] ?? 1}x ${it['name'] ?? it['ItemName'] ?? it['item_name'] ?? 'Item'}')
          .join(', ');
    }
    final created = (json['created_at'] ?? '').toString();
    final fallbackTime =
        created.length >= 16 ? created.substring(11, 16) : created;
    return QrOrder(
      id: (json['id'] ?? json['order_id'] ?? '').toString(),
      tableName:
          (json['table_name'] ?? json['table_number'] ?? 'QR Table').toString(),
      customerName: (json['customer_name'] ?? 'QR Guest').toString(),
      itemsSummary: summary,
      amount: json['amount'] != null || json['total'] != null
          ? _asDouble(json['amount'] ?? json['total'])
          : (rawItems ?? const []).whereType<Map>().fold<double>(
              0,
              (s, it) =>
                  s +
                  _asDouble(it['price'] ?? it['Price']) *
                      _asInt(it['quantity'], 1)),
      receivedAt: (json['received_at'] ?? fallbackTime).toString(),
    );
  }
}

class TrendPoint {
  const TrendPoint({
    required this.label,
    required this.revenue,
    required this.orders,
  });

  final String label;
  final double revenue;
  final int orders;
}

class FloorStats {
  const FloorStats({
    required this.totalTables,
    required this.availableTables,
    required this.billRequested,
    required this.expectingVacant,
    required this.occupiedTables,
    required this.holdTables,
    required this.reservedTables,
  });

  final int totalTables;
  final int availableTables;
  final int billRequested;
  final int expectingVacant;
  final int occupiedTables;
  final int holdTables;
  final int reservedTables;

  int get occupancyRate =>
      totalTables == 0 ? 0 : ((occupiedTables / totalTables) * 100).round();
}

class MockData {
  static const FloorStats floorStats = FloorStats(
    totalTables: 16,
    availableTables: 7,
    billRequested: 2,
    expectingVacant: 2,
    occupiedTables: 6,
    holdTables: 1,
    reservedTables: 2,
  );

  static List<QrOrder> initialQrOrders() {
    return const [
      QrOrder(
        id: 'QR-204',
        tableName: 'Table 4',
        customerName: 'Aarav Patel',
        itemsSummary: '2x Paneer Tikka, 3x Butter Naan, 2x Masala Chaas',
        amount: 940.00,
        receivedAt: '1:42 PM',
      ),
      QrOrder(
        id: 'QR-205',
        tableName: 'Table 9',
        customerName: 'Neha Shah',
        itemsSummary: '1x Veg Hakka Noodles, 1x Manchurian Dry, 2x Lime Soda',
        amount: 685.00,
        receivedAt: '1:46 PM',
      ),
    ];
  }

  static List<OrderRecord> initialOrders() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    return [
      OrderRecord(
        id: 'ORD-1041',
        billNumber: 'LR-1041',
        kotNumber: 'KOT-1041',
        kitchenStatus: KitchenStatus.completed,
        tableName: 'Table 2',
        customerName: 'Rohan Mehta',
        orderType: OrderType.dineIn,
        bucket: BillBucket.settled,
        statusLabel: 'Settled',
        paymentMethod: PaymentMethodType.upi,
        itemsCount: 5,
        subtotal: 1420,
        discount: 100,
        tax: 66,
        createdAt: now.subtract(const Duration(minutes: 90)),
        items: const [
          OrderLineItem(name: 'Paneer Tikka', quantity: 2, unitPrice: 320),
          OrderLineItem(name: 'Butter Chicken', quantity: 1, unitPrice: 410),
          OrderLineItem(name: 'Garlic Naan', quantity: 2, unitPrice: 185),
        ],
      ),
      OrderRecord(
        id: 'ORD-1042',
        billNumber: 'LR-1042',
        kotNumber: 'KOT-1042',
        kitchenStatus: KitchenStatus.completed,
        tableName: 'Pickup',
        customerName: 'Kavya Joshi',
        customerPhone: '+91 98765 43210',
        orderType: OrderType.pickup,
        bucket: BillBucket.settled,
        statusLabel: 'Settled',
        paymentMethod: PaymentMethodType.cash,
        itemsCount: 3,
        subtotal: 640,
        discount: 0,
        tax: 32,
        createdAt: now.subtract(const Duration(minutes: 60)),
        items: const [
          OrderLineItem(name: 'Dal Makhani', quantity: 1, unitPrice: 280),
          OrderLineItem(name: 'Masala Chaas', quantity: 2, unitPrice: 180),
        ],
      ),
      OrderRecord(
        id: 'ORD-1043',
        billNumber: 'LR-1043',
        kotNumber: 'KOT-1043',
        kitchenStatus: KitchenStatus.completed,
        tableName: 'Delivery',
        customerName: 'Siddharth Rao',
        customerPhone: '+91 98250 11223',
        orderType: OrderType.delivery,
        bucket: BillBucket.settled,
        statusLabel: 'Settled',
        paymentMethod: PaymentMethodType.online,
        itemsCount: 4,
        subtotal: 1180,
        discount: 80,
        tax: 55,
        createdAt: now.subtract(const Duration(minutes: 45)),
        items: const [
          OrderLineItem(name: 'Veg Biryani', quantity: 2, unitPrice: 310),
          OrderLineItem(name: 'Dal Makhani', quantity: 2, unitPrice: 280),
        ],
      ),
      OrderRecord(
        id: 'ORD-1044',
        billNumber: 'LR-1044',
        kotNumber: 'KOT-1044',
        kitchenStatus: KitchenStatus.newOrder,
        tableName: 'Table 5',
        customerName: 'Priya Desai',
        orderType: OrderType.dineIn,
        bucket: BillBucket.recent,
        statusLabel: 'Open',
        paymentMethod: PaymentMethodType.due,
        itemsCount: 6,
        subtotal: 1850,
        discount: 150,
        tax: 85,
        createdAt: now.subtract(const Duration(minutes: 30)),
        items: const [
          OrderLineItem(name: 'Butter Chicken', quantity: 2, unitPrice: 410),
          OrderLineItem(name: 'Paneer Tikka', quantity: 2, unitPrice: 320),
          OrderLineItem(name: 'Garlic Naan', quantity: 2, unitPrice: 195),
        ],
      ),
      OrderRecord(
        id: 'ORD-1045',
        billNumber: 'LR-1045',
        kotNumber: 'KOT-1045',
        kitchenStatus: KitchenStatus.cooking,
        tableName: 'Table 7',
        customerName: 'Vikram Kulkarni',
        orderType: OrderType.dineIn,
        bucket: BillBucket.hold,
        statusLabel: 'Hold',
        paymentMethod: PaymentMethodType.due,
        itemsCount: 4,
        subtotal: 980,
        discount: 0,
        tax: 49,
        createdAt: now.subtract(const Duration(minutes: 25)),
        items: const [
          OrderLineItem(name: 'Veg Biryani', quantity: 2, unitPrice: 310),
          OrderLineItem(name: 'Masala Chaas', quantity: 2, unitPrice: 180),
        ],
      ),
      OrderRecord(
        id: 'ORD-1046',
        billNumber: 'LR-1046',
        kotNumber: 'KOT-1046',
        kitchenStatus: KitchenStatus.completed,
        tableName: 'Table 1',
        customerName: 'Ananya Verma',
        orderType: OrderType.dineIn,
        bucket: BillBucket.settled,
        statusLabel: 'Complimentary',
        paymentMethod: PaymentMethodType.cash,
        itemsCount: 2,
        subtotal: 420,
        discount: 0,
        tax: 0,
        createdAt: now.subtract(const Duration(minutes: 15)),
        isComplimentary: true,
      ),
      OrderRecord(
        id: 'ORD-1047',
        billNumber: 'LR-1047',
        tableName: 'Pickup',
        customerName: 'Devansh Shah',
        orderType: OrderType.pickup,
        bucket: BillBucket.recent,
        statusLabel: 'Cancelled',
        paymentMethod: PaymentMethodType.upi,
        itemsCount: 2,
        subtotal: 510,
        discount: 0,
        tax: 0,
        createdAt: now.subtract(const Duration(minutes: 10)),
        isCancelled: true,
      ),
      OrderRecord(
        id: 'ORD-1039',
        billNumber: 'LR-1039',
        kotNumber: 'KOT-1039',
        kitchenStatus: KitchenStatus.completed,
        tableName: 'Table 3',
        customerName: 'Meera Nair',
        orderType: OrderType.dineIn,
        bucket: BillBucket.settled,
        statusLabel: 'Settled',
        paymentMethod: PaymentMethodType.card,
        itemsCount: 7,
        subtotal: 2340,
        discount: 200,
        tax: 107,
        createdAt: today.subtract(const Duration(days: 1, hours: -19)),
      ),
      OrderRecord(
        id: 'ORD-1035',
        billNumber: 'LR-1035',
        kotNumber: 'KOT-1035',
        kitchenStatus: KitchenStatus.completed,
        tableName: 'Delivery',
        customerName: 'Arjun Kapoor',
        orderType: OrderType.delivery,
        bucket: BillBucket.settled,
        statusLabel: 'Settled',
        paymentMethod: PaymentMethodType.online,
        itemsCount: 5,
        subtotal: 1590,
        discount: 90,
        tax: 75,
        createdAt: today.subtract(const Duration(days: 4, hours: -14)),
      ),
    ];
  }

  static List<TrendPoint> trendForFilter(String filter) {
    switch (filter) {
      case 'Yesterday':
        return const [
          TrendPoint(label: '10 AM', revenue: 1200, orders: 4),
          TrendPoint(label: '12 PM', revenue: 3850, orders: 11),
          TrendPoint(label: '2 PM', revenue: 4600, orders: 13),
          TrendPoint(label: '5 PM', revenue: 2100, orders: 6),
          TrendPoint(label: '8 PM', revenue: 6400, orders: 17),
          TrendPoint(label: '10 PM', revenue: 4100, orders: 10),
        ];
      case 'Last 7 Days':
        return const [
          TrendPoint(label: 'Mon', revenue: 14200, orders: 38),
          TrendPoint(label: 'Tue', revenue: 15800, orders: 42),
          TrendPoint(label: 'Wed', revenue: 17100, orders: 46),
          TrendPoint(label: 'Thu', revenue: 16400, orders: 44),
          TrendPoint(label: 'Fri', revenue: 22900, orders: 61),
          TrendPoint(label: 'Sat', revenue: 28400, orders: 74),
          TrendPoint(label: 'Sun', revenue: 25600, orders: 68),
        ];
      case 'This Month':
        return const [
          TrendPoint(label: 'Wk 1', revenue: 112000, orders: 295),
          TrendPoint(label: 'Wk 2', revenue: 128500, orders: 334),
          TrendPoint(label: 'Wk 3', revenue: 119400, orders: 312),
          TrendPoint(label: 'Wk 4', revenue: 141200, orders: 368),
        ];
      default:
        return const [
          TrendPoint(label: '10 AM', revenue: 950, orders: 3),
          TrendPoint(label: '11 AM', revenue: 1820, orders: 5),
          TrendPoint(label: '12 PM', revenue: 4120, orders: 11),
          TrendPoint(label: '1 PM', revenue: 5480, orders: 14),
          TrendPoint(label: '2 PM', revenue: 3890, orders: 10),
          TrendPoint(label: '3 PM', revenue: 2240, orders: 6),
        ];
    }
  }
}

class BogoEvaluation {
  const BogoEvaluation({
    required this.isEligible,
    required this.discount,
    required this.missingQty,
    required this.itemsSummary,
    required this.missingMessage,
  });

  final bool isEligible;
  final double discount;
  final int missingQty;
  final String itemsSummary;
  final String missingMessage;
}

class BogoOfferRule {
  const BogoOfferRule({
    required this.id,
    required this.name,
    required this.buyQty,
    required this.getQty,
    required this.itemIds,
    this.enabled = true,
    this.discountPercent = 100,
    this.runningNow = true,
    this.serverFields = const {},
  });

  /// How much is taken off the "get" items; 100 = free.
  final double discountPercent;

  /// False while the days or hours of the offer do not include this moment.
  final bool runningNow;

  /// Dates, days and hours set on the website; a change from the app sends them back unchanged.
  final Map<String, dynamic> serverFields;

  final String id;
  final String name;
  final int buyQty;
  final int getQty;
  final List<int> itemIds;
  final bool enabled;

  int get cycleSize => (buyQty < 1 ? 1 : buyQty) + (getQty < 1 ? 1 : getQty);

  String get subtitlePrefix => 'Buy $buyQty get $getQty free';

  BogoOfferRule copyWith({
    String? name,
    int? buyQty,
    int? getQty,
    List<int>? itemIds,
    bool? enabled,
  }) {
    return BogoOfferRule(
      id: id,
      name: name ?? this.name,
      buyQty: buyQty ?? this.buyQty,
      getQty: getQty ?? this.getQty,
      itemIds: itemIds ?? this.itemIds,
      enabled: enabled ?? this.enabled,
      discountPercent: discountPercent,
      runningNow: runningNow,
      serverFields: serverFields,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'buyQty': buyQty,
        'getQty': getQty,
        'itemIds': itemIds,
        'enabled': enabled,
        'discountPercent': discountPercent,
        'runningNow': runningNow,
        if (serverFields.isNotEmpty) 'serverFields': serverFields,
      };

  factory BogoOfferRule.fromJson(Map<String, dynamic> json) {
    final rawIds = _asList(json['itemIds'] ?? json['items']);
    return BogoOfferRule(
      id: (json['id'] ?? json['promotion_id'] ?? '').toString(),
      name: (json['name'] ?? 'Buy 1 Get 1').toString(),
      buyQty: _asInt(json['buyQty'] ?? json['buy_qty'], 1).clamp(1, 99),
      getQty: _asInt(json['getQty'] ?? json['get_qty'], 1).clamp(1, 99),
      itemIds: rawIds
          .map((e) => _asInt(e is Map ? e['id'] : e))
          .where((id) => id != 0)
          .toList(),
      enabled: json['enabled'] != false &&
          json['is_active'] != false &&
          json['is_active'] != 0,
      discountPercent: _asDouble(
          json['discountPercent'] ?? json['get_discount_percent'] ?? 100),
      runningNow: json['runningNow'] != false,
      serverFields: json['serverFields'] is Map
          ? Map<String, dynamic>.from(json['serverFields'] as Map)
          : {
              for (final key in const [
                'description',
                'scope',
                'items',
                'categories',
                'variant_names',
                'start_date',
                'end_date',
                'days_of_week',
                'start_time',
                'end_time',
              ])
                if (json[key] != null) key: json[key],
            },
    );
  }

  /// Same rules as the server (pos-api bogoService.js): the offer counts for dishes, or for categories or the whole
  /// menu, if set only for some sizes, and the add-ons of a dish are never free.
  BogoEvaluation evaluateForCart(
    List<OrderLineItem> cart,
    Map<int, String> menuNamesById, {
    Map<int, String> categoryById = const {},
    Map<int, String> sizeById = const {},
  }) {
    final scope = '${serverFields['scope'] ?? 'items'}';
    final byMenu = itemIds.isEmpty && (scope == 'categories' || scope == 'all');
    String clean(dynamic s) => '$s'.trim().toLowerCase();
    final categories = {
      for (final c in _asList(serverFields['categories']))
        if (c is Map) clean(c['name']),
    };
    final sizes = {
      for (final s in '${serverFields['variant_names'] ?? ''}'.split(','))
        if (s.trim().isNotEmpty) clean(s),
    };
    final sizesOfItem = {
      for (final i in _asList(serverFields['items']))
        if (i is Map && i['variants'] is List)
          _asInt(i['id']): {
            for (final v in i['variants'] as List)
              _asInt(v is Map ? v['id'] : v),
          },
    };
    final idSet = itemIds.toSet();
    bool counts(int itemId, OrderLineItem line) {
      if (!byMenu) {
        if (!idSet.contains(itemId)) return false;
        return sizesOfItem[itemId]?.contains(line.variantId) ?? true;
      }
      if (itemId <= 0) return false;
      if (scope == 'categories' &&
          !categories.contains(clean(categoryById[itemId]))) {
        return false;
      }
      return sizes.isEmpty || sizes.contains(clean(sizeById[line.variantId]));
    }

    final matchedNames = <String>[];
    for (final id in itemIds) {
      final name = menuNamesById[id];
      if (name != null) matchedNames.add(name);
    }
    final itemsSummary = byMenu
        ? (scope == 'all'
            ? 'all items'
            : [
                for (final c in _asList(serverFields['categories']))
                  if (c is Map) '${c['name']}',
              ].join(', '))
        : matchedNames.length == 1
            ? matchedNames.first
            : '${itemIds.length} item${itemIds.length == 1 ? '' : 's'}';

    if (itemIds.isEmpty && !byMenu) {
      return BogoEvaluation(
        isEligible: false,
        discount: 0,
        missingQty: cycleSize,
        itemsSummary: '0 items',
        missingMessage: 'No items configured for this offer',
      );
    }

    final nameToId = <String, int>{
      for (final e in menuNamesById.entries) e.value.toLowerCase(): e.key,
    };

    final unitPrices = <double>[];
    for (final line in cart) {
      var lineItemId = line.itemId ?? 0;
      if (lineItemId <= 0) {
        lineItemId = nameToId[line.name.toLowerCase()] ?? 0;
      }
      final price = line.unitPrice - line.addonsPrice;
      if (price > 0 && counts(lineItemId, line)) {
        for (var q = 0; q < line.quantity; q++) {
          unitPrices.add(price);
        }
      }
    }

    final totalQty = unitPrices.length;
    final freeUnits = (totalQty ~/ cycleSize) * (getQty < 1 ? 1 : getQty);
    if (freeUnits > 0) {
      unitPrices.sort();
      var disc = 0.0;
      for (var i = 0; i < freeUnits && i < unitPrices.length; i++) {
        disc += unitPrices[i] * discountPercent / 100;
      }
      return BogoEvaluation(
        isEligible: true,
        discount: disc,
        missingQty: 0,
        itemsSummary: itemsSummary,
        missingMessage: '',
      );
    }

    final missing = (cycleSize - totalQty).clamp(1, cycleSize);
    final targetLabel = matchedNames.length == 1
        ? (missing > 1 && !matchedNames.first.endsWith('s')
            ? '${matchedNames.first}s'
            : matchedNames.first)
        : 'eligible item${missing > 1 ? 's' : ''}';
    return BogoEvaluation(
      isEligible: false,
      discount: 0,
      missingQty: missing,
      itemsSummary: itemsSummary,
      missingMessage: 'Add $missing more $targetLabel',
    );
  }
}

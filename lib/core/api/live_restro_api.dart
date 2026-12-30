import 'dart:convert';
import 'package:http/http.dart' as http;
import '../data/mock_data.dart';

/// Thrown when the connected backend does not expose an SSE stream endpoint
/// (e.g., standard REST-only `pos-api`), allowing the app to switch to fast polling.
class SseUnsupportedException implements Exception {
  const SseUnsupportedException([this.message = 'SSE endpoint not available']);
  final String message;
  @override
  String toString() => message;
}

/// Configurable API route manifest defaulting to the website `pos-api` (`/api/v1/*`)
/// contract, and automatically updated if the server returns an `endpoints` manifest.
class ApiEndpointConfig {
  const ApiEndpointConfig({
    this.health = '/health',
    this.appConfig = '/api/v1/app-config',
    this.authLogin = '/api/v1/auth/login',
    this.authStaffLogin = '/api/v1/auth/staff/login',
    this.authRefresh = '/api/v1/auth/refresh',
    this.authLogout = '/api/v1/auth/logout',
    this.authMe = '/api/v1/auth/me',
    this.outlets = '/api/v1/auth/outlets',
    this.outletsFallback = '/api/v1/outlets/linked-with-details',
    this.dashboardSummary = '/api/v1/admin/dashboard/today-summary',
    this.dashboardKpis = '/api/v1/admin/dashboard/kpis',
    this.dashboardRevenue = '/api/v1/admin/dashboard/revenue',
    this.dashboardTableAnalytics = '/api/v1/dashboard/table-analytics',
    this.masterDashboardMetrics = '/api/v1/master-dashboard/metrics',
    this.paymentBreakdown = '/api/v1/reports/payment-breakdown',
    this.modifiedOrdersReport = '/api/v1/reports/modified-orders',
    this.cancelledKotsReport = '/api/v1/reports/cancelled-kots',
    this.orders = '/api/v1/orders',
    this.settledBillsToday = '/api/v1/bills/list/settled-today',
    this.heldOrders = '/api/v1/orders/held',
    this.billGenerate = '/api/v1/bills/generate/{orderId}',
    this.billPayment = '/api/v1/bills/{billId}/payment',
    this.billMarkAsDue = '/api/v1/bills/{billId}/mark-as-due',
    this.billUpdate = '/api/v1/bills/{billId}',
    this.billSilentPrint = '/api/v1/bills/{billId}/silent-print',
    this.menuItems = '/api/v1/menu/items',
    this.menuCategories = '/api/v1/menu/categories',
    this.tables = '/api/v1/tables',
    this.zones = '/api/v1/zones',
    this.kitchenDisplay = '/api/v1/kitchen/display',
    this.kitchenStatus = '/api/v1/kitchen/{kotId}/status',
    this.kitchenSilentPrint = '/api/v1/kitchen/silent-print',
    this.qrOrdersPending = '/api/v1/orders/qr/pending',
    this.qrOrderAccept = '/api/v1/orders/{orderId}/qr/accept',
    this.qrOrderDecline = '/api/v1/orders/{orderId}/qr/decline',
    this.orderLogAction = '/api/v1/orders/{orderId}/log-action',
    this.companySettings = '/api/v1/company/{restaurantId}/settings',
    this.events = '/api/v1/events',
  });

  final String health;
  final String appConfig;
  final String authLogin;
  final String authStaffLogin;
  final String authRefresh;
  final String authLogout;
  final String authMe;
  final String outlets;
  final String outletsFallback;
  final String dashboardSummary;
  final String dashboardKpis;
  final String dashboardRevenue;
  final String dashboardTableAnalytics;
  final String masterDashboardMetrics;
  final String paymentBreakdown;
  final String modifiedOrdersReport;
  final String cancelledKotsReport;
  final String orders;
  final String settledBillsToday;
  final String heldOrders;
  final String billGenerate;
  final String billPayment;
  final String billMarkAsDue;
  final String billUpdate;
  final String billSilentPrint;
  final String menuItems;
  final String menuCategories;
  final String tables;
  final String zones;
  final String kitchenDisplay;
  final String kitchenStatus;
  final String kitchenSilentPrint;
  final String qrOrdersPending;
  final String qrOrderAccept;
  final String qrOrderDecline;
  final String orderLogAction;
  final String companySettings;
  final String events;

  String resolve(String template, [Map<String, String> params = const {}]) {
    var out = template;
    params.forEach((key, value) {
      out = out.replaceAll('{$key}', Uri.encodeComponent(value));
    });
    return out;
  }

  Map<String, dynamic> toJson() => {
        'health': health,
        'app_config': appConfig,
        'auth_login': authLogin,
        'auth_staff_login': authStaffLogin,
        'auth_refresh': authRefresh,
        'auth_logout': authLogout,
        'auth_me': authMe,
        'outlets': outlets,
        'outlets_fallback': outletsFallback,
        'dashboard_summary': dashboardSummary,
        'dashboard_kpis': dashboardKpis,
        'dashboard_revenue': dashboardRevenue,
        'dashboard_table_analytics': dashboardTableAnalytics,
        'master_dashboard_metrics': masterDashboardMetrics,
        'payment_breakdown': paymentBreakdown,
        'modified_orders_report': modifiedOrdersReport,
        'cancelled_kots_report': cancelledKotsReport,
        'orders': orders,
        'settled_bills_today': settledBillsToday,
        'held_orders': heldOrders,
        'bill_generate': billGenerate,
        'bill_payment': billPayment,
        'bill_mark_as_due': billMarkAsDue,
        'bill_update': billUpdate,
        'bill_silent_print': billSilentPrint,
        'menu_items': menuItems,
        'menu_categories': menuCategories,
        'tables': tables,
        'zones': zones,
        'kitchen_display': kitchenDisplay,
        'kitchen_status': kitchenStatus,
        'kitchen_silent_print': kitchenSilentPrint,
        'qr_orders_pending': qrOrdersPending,
        'qr_order_accept': qrOrderAccept,
        'qr_order_decline': qrOrderDecline,
        'order_log_action': orderLogAction,
        'company_settings': companySettings,
        'events': events,
      };

  factory ApiEndpointConfig.fromJson(Map<String, dynamic> json) {
    String pick(String key, String fallback) {
      final v = json[key]?.toString().trim() ?? '';
      return v.isEmpty ? fallback : (v.startsWith('/') ? v : '/$v');
    }

    const d = ApiEndpointConfig();
    return ApiEndpointConfig(
      health: pick('health', d.health),
      appConfig: pick('app_config', d.appConfig),
      authLogin: pick('auth_login', d.authLogin),
      authStaffLogin: pick('auth_staff_login', d.authStaffLogin),
      authRefresh: pick('auth_refresh', d.authRefresh),
      authLogout: pick('auth_logout', d.authLogout),
      authMe: pick('auth_me', d.authMe),
      outlets: pick('outlets', d.outlets),
      outletsFallback: pick('outlets_fallback', d.outletsFallback),
      dashboardSummary: pick('dashboard_summary', d.dashboardSummary),
      dashboardKpis: pick('dashboard_kpis', d.dashboardKpis),
      dashboardRevenue: pick('dashboard_revenue', d.dashboardRevenue),
      dashboardTableAnalytics:
          pick('dashboard_table_analytics', d.dashboardTableAnalytics),
      masterDashboardMetrics:
          pick('master_dashboard_metrics', d.masterDashboardMetrics),
      paymentBreakdown: pick('payment_breakdown', d.paymentBreakdown),
      modifiedOrdersReport:
          pick('modified_orders_report', d.modifiedOrdersReport),
      cancelledKotsReport:
          pick('cancelled_kots_report', d.cancelledKotsReport),
      orders: pick('orders', d.orders),
      settledBillsToday: pick('settled_bills_today', d.settledBillsToday),
      heldOrders: pick('held_orders', d.heldOrders),
      billGenerate: pick('bill_generate', d.billGenerate),
      billPayment: pick('bill_payment', d.billPayment),
      billMarkAsDue: pick('bill_mark_as_due', d.billMarkAsDue),
      billUpdate: pick('bill_update', d.billUpdate),
      billSilentPrint: pick('bill_silent_print', d.billSilentPrint),
      menuItems: pick('menu_items', d.menuItems),
      menuCategories: pick('menu_categories', d.menuCategories),
      tables: pick('tables', d.tables),
      zones: pick('zones', d.zones),
      kitchenDisplay: pick('kitchen_display', d.kitchenDisplay),
      kitchenStatus: pick('kitchen_status', d.kitchenStatus),
      kitchenSilentPrint: pick('kitchen_silent_print', d.kitchenSilentPrint),
      qrOrdersPending: pick('qr_orders_pending', d.qrOrdersPending),
      qrOrderAccept: pick('qr_order_accept', d.qrOrderAccept),
      qrOrderDecline: pick('qr_order_decline', d.qrOrderDecline),
      orderLogAction: pick('order_log_action', d.orderLogAction),
      companySettings: pick('company_settings', d.companySettings),
      events: pick('events', d.events),
    );
  }
}

class SalesMetricsSnapshot {
  const SalesMetricsSnapshot({
    required this.totalRevenue,
    required this.totalOrders,
    required this.dineInRevenue,
    required this.dineInOrders,
    required this.pickupRevenue,
    required this.pickupOrders,
    required this.deliveryRevenue,
    required this.deliveryOrders,
    required this.totalDiscount,
    required this.complimentaryOrders,
    required this.complimentaryWaived,
    required this.cancelledOrders,
    required this.cancelledAmount,
    required this.dueRevenue,
    required this.dueOrders,
    required this.totalTax,
  });

  final double totalRevenue;
  final int totalOrders;
  final double dineInRevenue;
  final int dineInOrders;
  final double pickupRevenue;
  final int pickupOrders;
  final double deliveryRevenue;
  final int deliveryOrders;
  final double totalDiscount;
  final int complimentaryOrders;
  final double complimentaryWaived;
  final int cancelledOrders;
  final double cancelledAmount;
  final double dueRevenue;
  final int dueOrders;
  final double totalTax;

  factory SalesMetricsSnapshot.fromJson(Map<String, dynamic> json) {
    double asD(dynamic v) =>
        v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0.0);
    int asI(dynamic v) =>
        v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
    return SalesMetricsSnapshot(
      totalRevenue: asD(json['total_revenue'] ?? json['totalRevenue']),
      totalOrders: asI(json['total_orders'] ?? json['totalOrders']),
      dineInRevenue: (json['dine_in_revenue'] as num?)?.toDouble() ??
          (json['dineInRevenue'] as num?)?.toDouble() ??
          0.0,
      dineInOrders: (json['dine_in_orders'] as num?)?.toInt() ??
          (json['dineInOrders'] as num?)?.toInt() ??
          0,
      pickupRevenue: (json['pickup_revenue'] as num?)?.toDouble() ??
          (json['pickupRevenue'] as num?)?.toDouble() ??
          (json['takeaway_revenue'] as num?)?.toDouble() ??
          0.0,
      pickupOrders: (json['pickup_orders'] as num?)?.toInt() ??
          (json['pickupOrders'] as num?)?.toInt() ??
          (json['takeaway_orders'] as num?)?.toInt() ??
          0,
      deliveryRevenue: (json['delivery_revenue'] as num?)?.toDouble() ??
          (json['deliveryRevenue'] as num?)?.toDouble() ??
          0.0,
      deliveryOrders: (json['delivery_orders'] as num?)?.toInt() ??
          (json['deliveryOrders'] as num?)?.toInt() ??
          0,
      totalDiscount: (json['total_discount'] as num?)?.toDouble() ??
          (json['totalDiscount'] as num?)?.toDouble() ??
          0.0,
      complimentaryOrders: (json['complimentary_orders'] as num?)?.toInt() ??
          (json['complimentaryOrders'] as num?)?.toInt() ??
          0,
      complimentaryWaived: (json['complimentary_waived'] as num?)?.toDouble() ??
          (json['complimentaryWaived'] as num?)?.toDouble() ??
          0.0,
      cancelledOrders: (json['cancelled_orders'] as num?)?.toInt() ??
          (json['cancelledOrders'] as num?)?.toInt() ??
          0,
      cancelledAmount: (json['cancelled_amount'] as num?)?.toDouble() ??
          (json['cancelledAmount'] as num?)?.toDouble() ??
          0.0,
      dueRevenue: (json['due_revenue'] as num?)?.toDouble() ??
          (json['dueRevenue'] as num?)?.toDouble() ??
          0.0,
      dueOrders: (json['due_orders'] as num?)?.toInt() ??
          (json['dueOrders'] as num?)?.toInt() ??
          0,
      totalTax: (json['total_tax'] as num?)?.toDouble() ??
          (json['totalTax'] as num?)?.toDouble() ??
          0.0,
    );
  }
}

class PaymentBucket {
  const PaymentBucket({required this.amount, required this.count});
  final double amount;
  final int count;

  factory PaymentBucket.fromJson(Map<String, dynamic> json) {
    return PaymentBucket(
      amount: (json['amount'] as num?)?.toDouble() ??
          (json['total'] as num?)?.toDouble() ??
          0.0,
      count: (json['count'] as num?)?.toInt() ??
          (json['orders'] as num?)?.toInt() ??
          0,
    );
  }
}

class AuditSummary {
  const AuditSummary({
    required this.ordersCount,
    required this.changesCount,
    required this.amount,
    required this.events,
  });

  const AuditSummary.empty()
      : ordersCount = 0,
        changesCount = 0,
        amount = 0.0,
        events = const [];

  final int ordersCount;
  final int changesCount;
  final double amount;
  final List<OrderAuditEvent> events;

  factory AuditSummary.fromJson(
    Map<String, dynamic> json, {
    String amountKey = 'amount',
  }) {
    final rawEvents = (json['events'] as List<dynamic>?) ??
        (json['data'] as List<dynamic>?) ??
        const [];
    final events = rawEvents
        .whereType<Map<String, dynamic>>()
        .map(OrderAuditEvent.fromJson)
        .toList();
    return AuditSummary(
      ordersCount: (json['orders_count'] as num?)?.toInt() ??
          (json['ordersCount'] as num?)?.toInt() ??
          events.map((e) => e.orderRef).toSet().length,
      changesCount: (json['changes_count'] as num?)?.toInt() ??
          (json['changesCount'] as num?)?.toInt() ??
          events.length,
      amount: (json[amountKey] as num?)?.toDouble() ??
          (json['amount'] as num?)?.toDouble() ??
          events.fold<double>(0.0, (s, e) => s + e.removedAmount),
      events: events,
    );
  }
}

class DashboardSnapshot {
  const DashboardSnapshot({
    required this.outletId,
    required this.restaurantName,
    required this.isOnline,
    required this.floorStats,
    required this.salesMetrics,
    required this.paymentMethods,
    required this.dailyTrend,
    this.modifiedOrders = const AuditSummary.empty(),
    this.cancelledKot = const AuditSummary.empty(),
    this.openingTime = '',
    this.closingTime = '',
  });

  final int outletId;
  final String restaurantName;
  final bool isOnline;
  final FloorStats floorStats;
  final SalesMetricsSnapshot salesMetrics;
  final Map<PaymentMethodType, PaymentBucket> paymentMethods;
  final List<TrendPoint> dailyTrend;
  final AuditSummary modifiedOrders;
  final AuditSummary cancelledKot;
  final String openingTime;
  final String closingTime;

  factory DashboardSnapshot.fromJson(Map<String, dynamic> rawJson) {
    final json = (rawJson['data'] is Map<String, dynamic>)
        ? (rawJson['data'] as Map<String, dynamic>)
        : rawJson;
    final floor = (json['floor_status'] as Map<String, dynamic>?) ??
        (json['floorStatus'] as Map<String, dynamic>?) ??
        const {};
    final sales = (json['sales_metrics'] as Map<String, dynamic>?) ??
        (json['salesMetrics'] as Map<String, dynamic>?) ??
        json;
    final pays = (json['payment_methods'] as Map<String, dynamic>?) ??
        (json['paymentMethods'] as Map<String, dynamic>?) ??
        const {};
    final trendRaw = (json['daily_trend'] as List<dynamic>?) ??
        (json['dailyTrend'] as List<dynamic>?) ??
        const [];
    final modRaw = (json['modified_orders'] as Map<String, dynamic>?) ??
        (json['modifiedOrders'] as Map<String, dynamic>?) ??
        const {};
    final kotRaw = (json['cancelled_kot'] as Map<String, dynamic>?) ??
        (json['cancelledKot'] as Map<String, dynamic>?) ??
        const {};

    int asInt(dynamic v) =>
        v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
    final totalTbl = asInt(
      floor['total_tables'] ?? floor['totalTables'] ?? json['totalTableCount'],
    );
    final occTbl = asInt(
      floor['occupied_tables'] ?? floor['occupiedTables'] ?? json['activeTableCount'],
    );
    final availRaw = floor['available_tables'] ?? floor['availableTables'];
    final availTbl =
        availRaw != null ? asInt(availRaw) : (totalTbl - occTbl).clamp(0, totalTbl);
    return DashboardSnapshot(
      outletId: (json['outlet_id'] as num?)?.toInt() ??
          (json['RestroID'] as num?)?.toInt() ??
          79,
      restaurantName: (json['restaurant_name'] ??
              json['RestroName'] ??
              'LiveRestro')
          .toString(),
      isOnline: json['is_online'] != false && json['is_online'] != 0,
      floorStats: FloorStats(
        totalTables: totalTbl,
        availableTables: availTbl,
        billRequested: asInt(floor['bill_requested'] ?? floor['billRequested']),
        expectingVacant: asInt(floor['expecting_vacant'] ?? floor['expectingVacant']),
        occupiedTables: occTbl,
        holdTables: asInt(floor['hold_tables'] ?? floor['holdTables']),
        reservedTables: asInt(floor['reserved_tables'] ?? floor['reservedTables']),
      ),
      salesMetrics: SalesMetricsSnapshot.fromJson(sales),
      paymentMethods: {
        PaymentMethodType.cash: PaymentBucket.fromJson(
          (pays['cash'] as Map<String, dynamic>?) ?? const {},
        ),
        PaymentMethodType.upi: PaymentBucket.fromJson(
          (pays['upi'] as Map<String, dynamic>?) ?? const {},
        ),
        PaymentMethodType.card: PaymentBucket.fromJson(
          (pays['card'] as Map<String, dynamic>?) ?? const {},
        ),
        PaymentMethodType.online: PaymentBucket.fromJson(
          (pays['online'] as Map<String, dynamic>?) ?? const {},
        ),
        PaymentMethodType.due: PaymentBucket.fromJson(
          (pays['due'] as Map<String, dynamic>?) ?? const {},
        ),
      },
      dailyTrend: trendRaw
          .whereType<Map<String, dynamic>>()
          .map(
            (t) => TrendPoint(
              label: (t['label'] ?? t['date'] ?? t['hour'] ?? '').toString(),
              revenue: (t['revenue'] as num?)?.toDouble() ??
                  (t['total'] as num?)?.toDouble() ??
                  0.0,
              orders: (t['orders'] as num?)?.toInt() ??
                  (t['count'] as num?)?.toInt() ??
                  0,
            ),
          )
          .toList(),
      modifiedOrders: AuditSummary.fromJson(modRaw, amountKey: 'amount'),
      cancelledKot: AuditSummary.fromJson(kotRaw, amountKey: 'removed_amount'),
      openingTime: (json['opening_time'] ?? '').toString(),
      closingTime: (json['closing_time'] ?? '').toString(),
    );
  }
}

class OutletOption {
  const OutletOption({
    required this.id,
    required this.name,
    required this.billCount,
    required this.tableCount,
  });

  final int id;
  final String name;
  final int billCount;
  final int tableCount;

  factory OutletOption.fromJson(Map<String, dynamic> json) {
    return OutletOption(
      id: (json['id'] as num?)?.toInt() ??
          (json['RestroID'] as num?)?.toInt() ??
          (json['outlet_id'] as num?)?.toInt() ??
          0,
      name: (json['name'] ??
              json['RestroName'] ??
              json['outlet_name'] ??
              'Outlet')
          .toString(),
      billCount: (json['bill_count'] as num?)?.toInt() ??
          (json['billCount'] as num?)?.toInt() ??
          0,
      tableCount: (json['table_count'] as num?)?.toInt() ??
          (json['tableCount'] as num?)?.toInt() ??
          0,
    );
  }
}

class MenuVariantOption {
  const MenuVariantOption({
    required this.id,
    required this.name,
    required this.price,
    this.cost = 0.0,
  });

  final String id;
  final String name;
  final double price;
  final double cost;

  factory MenuVariantOption.fromJson(Map<String, dynamic> json) {
    double asD(dynamic v) =>
        v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0.0);
    return MenuVariantOption(
      id: (json['id'] ?? json['variant_id'] ?? json['name'] ?? '').toString(),
      name: (json['name'] ?? json['variant_name'] ?? '').toString(),
      price: asD(json['price'] ?? json['variant_price']),
      cost: asD(json['cost'] ?? json['variant_cost']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price': price,
        'cost': cost,
      };
}

class MenuAddonOption {
  const MenuAddonOption({
    required this.id,
    required this.name,
    required this.price,
    this.cost = 0.0,
  });

  final String id;
  final String name;
  final double price;
  final double cost;

  factory MenuAddonOption.fromJson(Map<String, dynamic> json) {
    return MenuAddonOption(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      price: (json['price'] as num?)?.toDouble() ?? 0.0,
      cost: (json['cost'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class MenuItemOption {
  const MenuItemOption({
    required this.id,
    required this.name,
    required this.price,
    required this.isVeg,
    required this.category,
    this.isAvailable = true,
    this.costPrice = 0.0,
    this.prepTime = 15,
    this.itemCode = '',
    this.foodType = 'veg',
    this.pricingMode = 'fixed',
    this.description = '',
    this.isFavorite = false,
    this.displayOrder = 0,
    this.variants = const [],
    this.addonIds = const [],
  });

  final int id;
  final String name;
  final double price;
  final bool isVeg;
  final String category;
  final bool isAvailable;
  final double costPrice;
  final int prepTime;
  final String itemCode;
  final String foodType;
  final String pricingMode;
  final String description;
  final bool isFavorite;
  final int displayOrder;
  final List<MenuVariantOption> variants;
  final List<String> addonIds;

  double get marginPercent =>
      price > 0 ? ((price - costPrice) / price) * 100.0 : 0.0;

  MenuItemOption copyWith({
    String? name,
    double? price,
    bool? isVeg,
    String? category,
    bool? isAvailable,
    double? costPrice,
    int? prepTime,
    String? itemCode,
    String? foodType,
    String? pricingMode,
    String? description,
    bool? isFavorite,
    int? displayOrder,
    List<MenuVariantOption>? variants,
    List<String>? addonIds,
  }) {
    return MenuItemOption(
      id: id,
      name: name ?? this.name,
      price: price ?? this.price,
      isVeg: isVeg ?? this.isVeg,
      category: category ?? this.category,
      isAvailable: isAvailable ?? this.isAvailable,
      costPrice: costPrice ?? this.costPrice,
      prepTime: prepTime ?? this.prepTime,
      itemCode: itemCode ?? this.itemCode,
      foodType: foodType ?? this.foodType,
      pricingMode: pricingMode ?? this.pricingMode,
      description: description ?? this.description,
      isFavorite: isFavorite ?? this.isFavorite,
      displayOrder: displayOrder ?? this.displayOrder,
      variants: variants ?? this.variants,
      addonIds: addonIds ?? this.addonIds,
    );
  }

  factory MenuItemOption.fromJson(
    Map<String, dynamic> json, {
    Map<int, String> categoryLookup = const {},
  }) {
    double asD(dynamic v) =>
        v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0.0);
    int asI(dynamic v) =>
        v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
    final catId = json['category_id'] == null ? null : asI(json['category_id']);
    final rawPrice = asD(
      json['price'] ?? json['item_price'] ?? json['base_price_per_unit'],
    );
    final rawCat = json['category'] ??
        json['category_name'] ??
        (catId != null ? categoryLookup[catId] : null) ??
        'Menu';
    final isVegVal = json['is_veg'] != false &&
        json['is_veg'] != 0 &&
        json['is_veg'] != '0';
    final rawVariants = (json['variants'] as List?) ?? const [];
    final rawAddons = (json['addon_ids'] as List?) ?? const [];
    return MenuItemOption(
      id: asI(json['id'] ?? json['item_id']),
      name: (json['name'] ?? json['item_name'] ?? 'Item').toString(),
      price: rawPrice,
      isVeg: isVegVal,
      category: rawCat.toString(),
      isAvailable: json['is_available'] != false &&
          json['is_available'] != 0 &&
          json['is_available'] != '0',
      costPrice: asD(json['cost_price'] ?? json['item_cost']),
      prepTime: asI(json['prep_time'] ?? json['preparation_time'] ?? 15),
      itemCode: (json['item_code'] ?? '').toString(),
      foodType:
          (json['food_type'] ?? (isVegVal ? 'veg' : 'non_veg')).toString(),
      pricingMode: (json['pricing_mode'] ?? 'fixed').toString(),
      description:
          (json['description'] ?? json['item_description'] ?? '').toString(),
      isFavorite: json['is_favorite'] == true ||
          json['is_favorite'] == 1 ||
          json['is_favorite'] == '1',
      displayOrder: asI(json['display_order']),
      variants: rawVariants
          .whereType<Map>()
          .map((e) => MenuVariantOption.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      addonIds: rawAddons.map((e) => e.toString()).toList(),
    );
  }
}

class TableOption {
  const TableOption({
    required this.id,
    required this.name,
    required this.capacity,
    required this.status,
    this.shortName = '',
    this.zone = 'DINING HALL',
    this.runningBill = 0.0,
    this.activeOrderId,
    this.elapsedMinutes = 0,
  });

  final int id;
  final String name;
  final String shortName;
  final String zone;
  final int capacity;
  final String status;
  final double runningBill;
  final String? activeOrderId;
  final int elapsedMinutes;

  String get displayShortName => shortName.isNotEmpty ? shortName : name;

  bool get isOccupied =>
      status == 'running_kot' ||
      status == 'occupied' ||
      status == 'bill_requested' ||
      status == 'hold' ||
      runningBill > 0;

  factory TableOption.fromJson(
    Map<String, dynamic> json, {
    Map<int, String> zoneLookup = const {},
  }) {
    double asD(dynamic v) =>
        v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0.0);
    int asI(dynamic v) =>
        v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
    final fullName =
        (json['name'] ?? json['table_number'] ?? 'Table').toString();
    final rawShort = (json['short_name'] ?? '').toString();
    final fallbackShort = fullName.contains(' - ')
        ? fullName.split(' - ').last.trim()
        : fullName;
    final zid = json['zone_id'] == null ? null : asI(json['zone_id']);
    final rawZone = json['zone'] ??
        json['zone_name'] ??
        (zid != null ? zoneLookup[zid] : null) ??
        (fullName.contains(' - ') ? fullName.split(' - ').first.trim() : null) ??
        'DINING HALL';
    return TableOption(
      id: asI(json['id'] ?? json['table_id']),
      name: fullName,
      shortName: rawShort.isNotEmpty ? rawShort : fallbackShort,
      zone: rawZone.toString().toUpperCase(),
      capacity: asI(json['capacity'] ?? json['table_capacity'] ?? 4),
      status: (json['status'] ?? json['table_status'] ?? 'available').toString(),
      runningBill: asD(json['running_bill']),
      activeOrderId: json['active_order_id']?.toString(),
      elapsedMinutes: asI(json['elapsed_minutes']),
    );
  }
}

/// REST + SSE API client matching the LiveRestro website (`pos-api` `/api/v1/*`)
/// and supporting automatic server-driven endpoint manifest synchronization.
class LiveRestroApi {
  LiveRestroApi({
    String? baseUrl,
    http.Client? client,
    ApiEndpointConfig? endpoints,
    this.authToken = '',
    this.refreshToken = '',
    this.onTokensUpdated,
    this.onEndpointsUpdated,
  })  : baseUrl = baseUrl ??
            const String.fromEnvironment(
              'API_URL',
              defaultValue: 'https://pos.liverestro.com',
            ),
        _client = client ?? http.Client(),
        endpoints = endpoints ?? const ApiEndpointConfig();

  String baseUrl;
  final http.Client _client;
  ApiEndpointConfig endpoints;
  String authToken;
  String refreshToken;
  bool supportsSse = true;
  int serverPollIntervalSeconds = 15;

  void Function(String token, String refreshToken)? onTokensUpdated;
  void Function(ApiEndpointConfig endpoints)? onEndpointsUpdated;

  static const Duration _timeout = Duration(seconds: 10);

  Uri _uri(String path, [Map<String, String>? query]) {
    final cleanBase =
        baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$cleanBase$cleanPath').replace(
      queryParameters: (query == null || query.isEmpty) ? null : query,
    );
  }

  Map<String, String> _headers({bool jsonBody = false}) {
    final map = <String, String>{
      'Accept': 'application/json',
      if (jsonBody) 'Content-Type': 'application/json',
      if (authToken.isNotEmpty) 'Authorization': 'Bearer $authToken',
    };
    return map;
  }

  dynamic _decodeBody(String body) {
    if (body.trim().isEmpty) return <String, dynamic>{};
    return jsonDecode(body);
  }

  Map<String, dynamic> _asMap(dynamic decoded) {
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is List) return <String, dynamic>{'data': decoded};
    return <String, dynamic>{};
  }

  List<Map<String, dynamic>> _extractList(
    Map<String, dynamic> json,
    List<String> keys,
  ) {
    for (final k in keys) {
      final v = json[k];
      if (v is List) {
        return v.whereType<Map<String, dynamic>>().toList();
      }
    }
    final data = json['data'];
    if (data is List) {
      return data.whereType<Map<String, dynamic>>().toList();
    }
    if (data is Map<String, dynamic>) {
      for (final k in keys) {
        final v = data[k];
        if (v is List) {
          return v.whereType<Map<String, dynamic>>().toList();
        }
      }
    }
    return const [];
  }

  Future<bool>? _refreshInFlight;

  Future<bool> _tryRefreshAuth() async {
    if (refreshToken.isEmpty) return false;
    if (_refreshInFlight != null) return _refreshInFlight!;
    final fut = _performRefreshAuth();
    _refreshInFlight = fut;
    try {
      return await fut;
    } finally {
      _refreshInFlight = null;
    }
  }

  Future<bool> _performRefreshAuth() async {
    try {
      final resp = await _client
          .post(
            _uri(endpoints.authRefresh),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'refreshToken': refreshToken,
              'refresh_token': refreshToken,
            }),
          )
          .timeout(_timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) return false;
      final decoded = _asMap(_decodeBody(resp.body));
      final container = (decoded['data'] is Map<String, dynamic>)
          ? (decoded['data'] as Map<String, dynamic>)
          : decoded;
      final tokensMap = (container['tokens'] is Map<String, dynamic>)
          ? (container['tokens'] as Map<String, dynamic>)
          : (decoded['tokens'] is Map<String, dynamic>
              ? (decoded['tokens'] as Map<String, dynamic>)
              : const <String, dynamic>{});
      final newToken = (tokensMap['accessToken'] ??
              tokensMap['access_token'] ??
              container['token'] ??
              container['accessToken'] ??
              container['access_token'] ??
              decoded['token'] ??
              decoded['accessToken'] ??
              '')
          .toString();
      if (newToken.isEmpty) return false;
      authToken = newToken;
      final nextRefresh = (tokensMap['refreshToken'] ??
              tokensMap['refresh_token'] ??
              container['refreshToken'] ??
              container['refresh_token'] ??
              decoded['refreshToken'] ??
              refreshToken)
          .toString();
      refreshToken = nextRefresh;
      onTokensUpdated?.call(authToken, refreshToken);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    bool retryAuth = true,
  }) async {
    final uri = _uri(path, query);
    final hasBody = body != null;
    final encodedBody = hasBody ? jsonEncode(body) : null;
    final headers = _headers(jsonBody: hasBody);

    late final http.Response resp;
    switch (method) {
      case 'GET':
        resp = await _client.get(uri, headers: headers).timeout(_timeout);
      case 'POST':
        resp = await _client
            .post(uri, headers: headers, body: encodedBody)
            .timeout(_timeout);
      case 'PUT':
        resp = await _client
            .put(uri, headers: headers, body: encodedBody)
            .timeout(_timeout);
      case 'PATCH':
        resp = await _client
            .patch(uri, headers: headers, body: encodedBody)
            .timeout(_timeout);
      case 'DELETE':
        resp = await _client
            .delete(uri, headers: headers, body: encodedBody)
            .timeout(_timeout);
      default:
        throw UnsupportedError('HTTP method $method not supported');
    }

    if (resp.statusCode == 401 && retryAuth && await _tryRefreshAuth()) {
      return _requestJson(
        method,
        path,
        query: query,
        body: body,
        retryAuth: false,
      );
    }

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('HTTP ${resp.statusCode}: ${resp.body}');
    }
    return _asMap(_decodeBody(resp.body));
  }

  Future<Map<String, dynamic>> _getJson(
    String path, [
    Map<String, String>? query,
  ]) =>
      _requestJson('GET', path, query: query);

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body,
  ) =>
      _requestJson('POST', path, body: body);

  Future<Map<String, dynamic>> _putJson(
    String path,
    Map<String, dynamic> body,
  ) =>
      _requestJson('PUT', path, body: body);

  /// Queries the server's endpoint manifest (`/api/v1/app-config` or `/health`)
  /// so route/API changes on the server propagate to the app automatically.
  Future<bool> syncServerManifest() async {
    if (baseUrl.toLowerCase().contains('liverestro.com')) {
      supportsSse = false;
      serverPollIntervalSeconds = 5;
      return false;
    }
    for (final path in [endpoints.appConfig, endpoints.health]) {
      try {
        final json = await _getJson(path);
        final payload = (json['data'] is Map<String, dynamic>)
            ? (json['data'] as Map<String, dynamic>)
            : json;
        final rawEndpoints = payload['endpoints'] ?? payload['routes'];
        var updated = false;
        if (rawEndpoints is Map<String, dynamic> && rawEndpoints.isNotEmpty) {
          endpoints = ApiEndpointConfig.fromJson(rawEndpoints);
          onEndpointsUpdated?.call(endpoints);
          updated = true;
        }
        final realtime = payload['realtime'];
        if (realtime is Map<String, dynamic>) {
          if (realtime['sse_enabled'] is bool) {
            supportsSse = realtime['sse_enabled'] as bool;
          }
          final pollSec = (realtime['poll_interval_seconds'] as num?)?.toInt();
          if (pollSec != null && pollSec >= 2) {
            serverPollIntervalSeconds = pollSec;
          }
          updated = true;
        }
        if (updated) return true;
      } catch (_) {
        // Optional manifest endpoint — ignore 404/network errors on standard servers
      }
    }
    return false;
  }

  (String?, String?) _dateBoundsForFilter(String filter) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    String fmt(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final f = filter.toLowerCase().trim();
    if (f == 'yesterday') {
      final y = fmt(today.subtract(const Duration(days: 1)));
      return (y, y);
    }
    if (f == '7days' || f == 'last 7 days') {
      return (fmt(today.subtract(const Duration(days: 6))), fmt(today));
    }
    if (f == 'month' || f == 'this month') {
      return (fmt(DateTime(today.year, today.month, 1)), fmt(today));
    }
    if (f == 'all' || f == 'all time') {
      return (null, null);
    }
    final t = fmt(today);
    return (t, t);
  }

  String _billIdParam(String rawId) {
    if (rawId.startsWith('BILL-')) return rawId.substring(5);
    return rawId;
  }

  String _orderIdParam(String rawId) {
    if (rawId.startsWith('ORD-')) return rawId.substring(4);
    if (rawId.startsWith('BILL-')) return rawId.substring(5);
    return rawId;
  }

  Future<DashboardSnapshot> fetchDashboard({
    required int outletId,
    required String filter,
    String? startDate,
    String? endDate,
    String? fromTime,
    String? toTime,
    String? orderType,
    String? paymentMethod,
  }) async {
    final (defStart, defEnd) = _dateBoundsForFilter(filter);
    final now = DateTime.now();
    String iso(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final effStart = startDate ?? defStart ?? (outletId == 0 ? iso(now.subtract(const Duration(days: 29))) : null);
    final effEnd = endDate ?? defEnd ?? (outletId == 0 ? iso(now) : null);
    final query = <String, String>{
      'outlet_id': '$outletId',
      if (outletId > 0) 'RestroID': '$outletId',
      'filter': filter,
      if (effStart != null) 'startDate': effStart,
      if (effEnd != null) 'endDate': effEnd,
      if (fromTime != null && fromTime.isNotEmpty) 'fromTime': fromTime,
      if (toTime != null && toTime.isNotEmpty) 'toTime': toTime,
      if (orderType != null && orderType.isNotEmpty) 'orderType': orderType,
      if (paymentMethod != null && paymentMethod.isNotEmpty)
        'paymentMethod': paymentMethod,
    };

    final path = outletId == 0
        ? endpoints.masterDashboardMetrics
        : endpoints.dashboardSummary;
    final json = await _getJson(path, query);
    return DashboardSnapshot.fromJson(json);
  }

  Future<List<OrderRecord>> fetchOrders({required int outletId}) async {
    final query = <String, String>{
      'outlet_id': '$outletId',
      if (outletId > 0) 'RestroID': '$outletId',
    };
    final json = await _getJson(endpoints.orders, query);
    final primary = _extractList(json, const ['orders', 'bills', 'items']);
    final records = primary.map(OrderRecord.fromJson).toList();

    // If connected to a `pos-api` server where GET /api/v1/orders returns active
    // orders only (no settled/held buckets), also pull today's settled & held orders.
    final hasAllBucketsFlag = json['all_buckets'] == true;
    final hasSettled = records.any((r) => r.bucket == BillBucket.settled);
    final hasHeld = records.any((r) => r.bucket == BillBucket.hold);
    if (!hasAllBucketsFlag && primary.isNotEmpty && (!hasSettled || !hasHeld)) {
      final byId = <String, OrderRecord>{
        for (final r in records) r.id: r,
      };
      Future<void> mergeFrom(String path, List<String> keys) async {
        try {
          final extra = await _getJson(path, query);
          for (final item in _extractList(extra, keys)) {
            final rec = OrderRecord.fromJson(item);
            if (rec.id.isNotEmpty) {
              byId.putIfAbsent(rec.id, () => rec);
            }
          }
        } catch (_) {
          // Optional supplement
        }
      }

      if (!hasSettled) {
        await mergeFrom(endpoints.settledBillsToday, const ['bills', 'orders']);
      }
      if (!hasHeld) {
        await mergeFrom(endpoints.heldOrders, const ['held_orders', 'orders']);
      }
      return byId.values.toList();
    }

    return records;
  }

  Future<List<OutletOption>> fetchOutlets() async {
    var json = await _getJson(endpoints.outlets);
    var list = _extractList(json, const ['outlets', 'restaurants']);
    if (list.isEmpty && endpoints.outletsFallback.isNotEmpty) {
      try {
        json = await _getJson(endpoints.outletsFallback);
        list = _extractList(json, const ['outlets', 'restaurants']);
      } catch (_) {}
    }
    return list.map(OutletOption.fromJson).toList();
  }

  Future<List<MenuItemOption>> fetchMenu({required int outletId}) async {
    final query = <String, String>{
      'outlet_id': '$outletId',
      if (outletId > 0) 'RestroID': '$outletId',
    };
    final itemsFuture = _getJson(endpoints.menuItems, query);
    final catsFuture = _getJson(endpoints.menuCategories, query)
        .catchError((_) => <String, dynamic>{});

    final results = await Future.wait([itemsFuture, catsFuture]);
    final itemsJson = results[0];
    final catsJson = results[1];

    final categoryLookup = <int, String>{};
    for (final cat in _extractList(catsJson, const ['categories'])) {
      final cid = (cat['id'] as num?)?.toInt() ??
          (cat['category_id'] as num?)?.toInt();
      final cname = (cat['category_name'] ?? cat['name'] ?? '').toString();
      if (cid != null && cname.isNotEmpty) {
        categoryLookup[cid] = cname;
      }
    }

    final list = _extractList(itemsJson, const ['items', 'menu_items']);
    return list
        .where((raw) => raw['is_available'] != 0 && raw['is_available'] != false)
        .map((raw) => MenuItemOption.fromJson(raw, categoryLookup: categoryLookup))
        .where((m) => m.price > 0)
        .toList();
  }

  Future<List<TableOption>> fetchTables({required int outletId}) async {
    final query = <String, String>{
      'outlet_id': '$outletId',
      if (outletId > 0) 'RestroID': '$outletId',
    };
    final tablesFuture = _getJson(endpoints.tables, query);
    final zonesFuture = _getJson(endpoints.zones, query)
        .catchError((_) => <String, dynamic>{});

    final results = await Future.wait([tablesFuture, zonesFuture]);
    final tablesJson = results[0];
    final zonesJson = results[1];

    final zoneLookup = <int, String>{};
    for (final z in _extractList(zonesJson, const ['zones'])) {
      final zid = (z['id'] as num?)?.toInt() ?? (z['zone_id'] as num?)?.toInt();
      final zname = (z['zone_name'] ?? z['name'] ?? '').toString();
      if (zid != null && zname.isNotEmpty) {
        zoneLookup[zid] = zname;
      }
    }

    final list = _extractList(tablesJson, const ['tables']);
    if (list.isNotEmpty) {
      return list
          .map((raw) => TableOption.fromJson(raw, zoneLookup: zoneLookup))
          .toList();
    }

    // Fallback for live pos.liverestro.com where GET /tables may return []
    // while GET /qr-codes/all returns every active zone & table and
    // GET /dashboard/table-analytics returns live pending bills.
    try {
      final qrFuture = _getJson('/api/v1/qr-codes/all', query);
      final analyticsFuture = _getJson('/api/v1/dashboard/table-analytics', query)
          .catchError((_) => <String, dynamic>{});
      final fbRes = await Future.wait([qrFuture, analyticsFuture]);
      final qrJson = fbRes[0];
      final anJson = fbRes[1];

      final pendingByTableId = <int, Map<String, dynamic>>{};
      final anData = (anJson['data'] is Map<String, dynamic>)
          ? (anJson['data'] as Map<String, dynamic>)
          : anJson;
      final pendingBills = anData['tables_with_pending_bills'];
      if (pendingBills is List) {
        for (final pb in pendingBills) {
          if (pb is Map) {
            final tid = (pb['table_id'] as num?)?.toInt() ?? 0;
            if (tid > 0) {
              pendingByTableId[tid] = Map<String, dynamic>.from(pb);
            }
          }
        }
      }

      final qrData = (qrJson['data'] is Map<String, dynamic>)
          ? (qrJson['data'] as Map<String, dynamic>)
          : qrJson;
      final out = <TableOption>[];
      qrData.forEach((zoneName, zVal) {
        if (zVal is Map<String, dynamic> && zVal['tables'] is List) {
          for (final t in zVal['tables'] as List) {
            if (t is Map) {
              final tid = (t['table_id'] as num?)?.toInt() ?? 0;
              final tNum = '${t['table_number'] ?? 'Table'}';
              final cap = (t['capacity'] as num?)?.toInt() ?? 4;
              if (tid > 0) {
                final pb = pendingByTableId[tid];
                final billAmt = pb == null
                    ? 0.0
                    : (double.tryParse('${pb['amount_due'] ?? pb['order_total'] ?? 0}') ?? 0.0);
                final mins = pb == null
                    ? 0
                    : ((pb['time_pending_minutes'] as num?)?.toInt() ?? 0);
                out.add(TableOption(
                  id: tid,
                  name: '$zoneName/$tNum',
                  shortName: tNum,
                  zone: zoneName.toUpperCase(),
                  capacity: cap,
                  status: pb != null ? 'bill_requested' : 'available',
                  runningBill: billAmt,
                  activeOrderId: pb != null ? pb['bill_id']?.toString() : null,
                  elapsedMinutes: mins > 1440 ? 0 : mins,
                ));
              }
            }
          }
        }
      });
      if (out.isNotEmpty) return out;
    } catch (_) {}
    return const [];
  }

  Future<List<QrOrder>> fetchQrOrders({required int outletId}) async {
    final json = await _getJson(endpoints.qrOrdersPending, {
      'outlet_id': '$outletId',
      if (outletId > 0) 'RestroID': '$outletId',
    });
    final list = _extractList(json, const ['qr_orders', 'orders']);
    return list.map(QrOrder.fromJson).toList();
  }

  Future<OrderRecord> createOrder({
    required int outletId,
    required String tableName,
    int? tableId,
    required String customerName,
    String? customerPhone,
    required OrderType orderType,
    required List<OrderLineItem> items,
    double discountAmount = 0,
    bool isComplimentary = false,
    bool isLoyalty = false,
    double taxRate = 0.05,
    int guestCount = 1,
    String action = 'kot',
    List<OrderAuditEvent> auditEvents = const [],
    List<Map<String, dynamic>> splitPayments = const [],
  }) async {
    final json = await _postJson(endpoints.orders, {
      'outlet_id': outletId,
      if (outletId > 0) 'RestroID': outletId,
      'table_id': tableId,
      'table_name': tableName,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'order_type': orderType.name,
      'discount_amount': discountAmount,
      'is_complimentary': isComplimentary,
      'is_loyalty': isLoyalty,
      'tax_rate': taxRate,
      'guest_count': guestCount,
      'action': action,
      'items': items.map((i) => i.toJson()).toList(),
      if (auditEvents.isNotEmpty)
        'audit_events': auditEvents.map((e) => e.toJson()).toList(),
      if (splitPayments.isNotEmpty) 'split_payments': splitPayments,
    });
    final orderJson = (json['order'] as Map<String, dynamic>?) ??
        (json['data'] as Map<String, dynamic>?) ??
        json;
    return OrderRecord.fromJson(orderJson);
  }

  Future<TableOption> createTable({
    required int outletId,
    required String zone,
    required String tableName,
    int capacity = 4,
  }) async {
    final json = await _postJson(endpoints.tables, {
      'outlet_id': outletId,
      if (outletId > 0) 'RestroID': outletId,
      'zone': zone,
      'zone_name': zone,
      'table_name': tableName,
      'table_number': tableName,
      'capacity': capacity,
      'table_capacity': capacity,
    });
    final tblJson = (json['table'] as Map<String, dynamic>?) ??
        (json['data'] as Map<String, dynamic>?) ??
        json;
    return TableOption.fromJson(tblJson);
  }

  Future<void> settleBill({
    required String id,
    required PaymentMethodType paymentMethod,
  }) async {
    final billParam = _billIdParam(id);
    final payload = {
      'payment_method': paymentMethod.name,
      'paymentMethod': paymentMethod.name,
    };
    try {
      await _postJson(
        endpoints.resolve(endpoints.billPayment, {'billId': billParam}),
        payload,
      );
    } catch (e) {
      // If `pos-api` requires generating a bill before settling an unbilled ORD-*
      if (id.startsWith('ORD-') && e.toString().contains('HTTP 404')) {
        final orderParam = _orderIdParam(id);
        final genResp = await _postJson(
          endpoints.resolve(endpoints.billGenerate, {'orderId': orderParam}),
          const {},
        );
        final generatedBillId = (genResp['bill_id'] ??
                genResp['data']?['bill_id'] ??
                genResp['id'])
            ?.toString();
        if (generatedBillId != null && generatedBillId.isNotEmpty) {
          await _postJson(
            endpoints.resolve(endpoints.billPayment, {'billId': generatedBillId}),
            payload,
          );
          return;
        }
      }
      rethrow;
    }
  }

  Future<void> holdBill({required String id}) async {
    final billParam = _billIdParam(id);
    await _postJson(
      endpoints.resolve(endpoints.billMarkAsDue, {'billId': billParam}),
      const {},
    );
  }

  Future<void> updateBillItems({
    required String id,
    required List<OrderLineItem> items,
    List<OrderLineItem> kotItems = const [],
    double? discountAmount,
    bool? isComplimentary,
    bool? isLoyalty,
    double? taxRate,
    String? action,
    List<OrderAuditEvent> auditEvents = const [],
    List<Map<String, dynamic>> splitPayments = const [],
  }) async {
    final billParam = _billIdParam(id);
    await _putJson(
      endpoints.resolve(endpoints.billUpdate, {'billId': billParam}),
      {
        if (discountAmount != null) 'discount_amount': discountAmount,
        if (isComplimentary != null) 'is_complimentary': isComplimentary,
        if (isLoyalty != null) 'is_loyalty': isLoyalty,
        if (taxRate != null) 'tax_rate': taxRate,
        if (action != null) 'action': action,
        'items': items.map((i) => i.toJson()).toList(),
        if (kotItems.isNotEmpty)
          'kot_items': kotItems.map((i) => i.toJson()).toList(),
        if (auditEvents.isNotEmpty)
          'audit_events': auditEvents.map((e) => e.toJson()).toList(),
        if (splitPayments.isNotEmpty) 'split_payments': splitPayments,
      },
    );
  }

  Future<void> postAuditEvents({
    required int outletId,
    required String orderRef,
    required String billNumber,
    required String tableName,
    required List<OrderAuditEvent> events,
  }) async {
    final orderParam = _orderIdParam(orderRef.isNotEmpty ? orderRef : '0');
    await _postJson(
      endpoints.resolve(endpoints.orderLogAction, {'orderId': orderParam}),
      {
        'outlet_id': outletId,
        'order_ref': orderRef,
        'bill_number': billNumber,
        'table_name': tableName,
        'events': events.map((e) => e.toJson()).toList(),
      },
    );
  }

  Future<Map<String, dynamic>> printReceipt({
    required String mode,
    required String jobType,
    required String restaurantName,
    required int paperWidth,
    String host = '',
    int port = 9100,
    String printerName = '',
    required Map<String, dynamic> order,
    List<OrderLineItem> items = const [],
  }) async {
    final rawBillId =
        (order['bill_id'] ?? order['id'] ?? order['bill_number'] ?? '0')
            .toString();
    final billParam = _billIdParam(rawBillId);
    final path = jobType.toLowerCase() == 'kot'
        ? endpoints.kitchenSilentPrint
        : endpoints.resolve(endpoints.billSilentPrint, {'billId': billParam});

    return _postJson(path, {
      'mode': mode,
      'job_type': jobType,
      'restaurant_name': restaurantName,
      'paper_width': paperWidth,
      'host': host,
      'port': port,
      'printer_name': printerName,
      'order': order,
      if (items.isNotEmpty) 'items': items.map((i) => i.toJson()).toList(),
    });
  }

  /// Fetches live KOT records from `GET /api/v1/kitchen/display` and returns
  /// a mapping of `order_id` -> latest `kot_id` for accurate status updates.
  Future<Map<int, int>> fetchKitchenKotIds({required int outletId}) async {
    final query = <String, String>{
      'outlet_id': '$outletId',
      if (outletId > 0) 'RestroID': '$outletId',
    };
    final json = await _getJson(endpoints.kitchenDisplay, query);
    final kots = _extractList(json, const ['kots', 'orders']);
    final map = <int, int>{};
    for (final k in kots) {
      final rawOid = k['order_id'];
      final rawKid = k['kot_id'] ?? k['id'];
      final oid = rawOid is num ? rawOid.toInt() : int.tryParse('${rawOid ?? ''}');
      final kid = rawKid is num ? rawKid.toInt() : int.tryParse('${rawKid ?? ''}');
      if (oid != null && oid > 0 && kid != null && kid > 0) {
        map[oid] = kid;
      }
    }
    return map;
  }

  Future<void> updateKitchenStatus({
    required String id,
    required KitchenStatus status,
  }) async {
    final kotParam = _billIdParam(id);
    await _putJson(
      endpoints.resolve(endpoints.kitchenStatus, {'kotId': kotParam}),
      {'status': status.apiValue},
    );
  }

  Future<Map<String, dynamic>> login({
    required String identifier,
    required String pin,
  }) async {
    final body = {
      'identifier': identifier,
      'email': identifier,
      'phone_number': identifier,
      'pin': pin,
      'password': pin,
    };

    late http.Response resp;
    resp = await _client
        .post(
          _uri(endpoints.authLogin),
          headers: const {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(_timeout);

    // Live pos.liverestro.com uses POST /api/v1/auth/staff/login/pin for phone+PIN login.
    if (baseUrl.toLowerCase().contains('liverestro.com')) {
      final pinResp = await _client
          .post(
            _uri('/api/v1/auth/staff/login/pin'),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'phone_number': identifier.replaceAll(RegExp(r'\D'), ''),
              'pin': pin,
            }),
          )
          .timeout(_timeout);
      if (pinResp.statusCode >= 200 && pinResp.statusCode < 300) {
        resp = pinResp;
      }
    }

    // Fallback to staff login route if primary login returns 401/404
    if ((resp.statusCode == 401 || resp.statusCode == 404) &&
        endpoints.authStaffLogin.isNotEmpty &&
        endpoints.authStaffLogin != endpoints.authLogin) {
      final staffResp = await _client
          .post(
            _uri(endpoints.authStaffLogin),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(_timeout);
      if (staffResp.statusCode >= 200 && staffResp.statusCode < 300) {
        resp = staffResp;
      }
    }

    final decoded = _asMap(_decodeBody(resp.body));
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      final container = (decoded['data'] is Map<String, dynamic>)
          ? (decoded['data'] as Map<String, dynamic>)
          : decoded;
      final tokensMap = (container['tokens'] is Map<String, dynamic>)
          ? (container['tokens'] as Map<String, dynamic>)
          : (decoded['tokens'] is Map<String, dynamic>
              ? (decoded['tokens'] as Map<String, dynamic>)
              : const <String, dynamic>{});
      final token = (tokensMap['accessToken'] ??
              tokensMap['access_token'] ??
              container['token'] ??
              container['accessToken'] ??
              container['access_token'] ??
              decoded['token'] ??
              decoded['accessToken'] ??
              '')
          .toString();
      final nextRefresh = (tokensMap['refreshToken'] ??
              tokensMap['refresh_token'] ??
              container['refreshToken'] ??
              container['refresh_token'] ??
              decoded['refreshToken'] ??
              '')
          .toString();
      if (token.isNotEmpty) {
        authToken = token;
        refreshToken = nextRefresh;
        onTokensUpdated?.call(authToken, refreshToken);
      }
      final rawUser = (container['user'] as Map<String, dynamic>?) ??
          (decoded['user'] as Map<String, dynamic>?) ??
          container;
      return {
        'ok': true,
        'token': token,
        'refresh_token': nextRefresh,
        'user': {
          'id': rawUser['id'] ?? rawUser['UserID'],
          'name': rawUser['name'] ??
              rawUser['UserName'] ??
              '${rawUser['FirstName'] ?? ''} ${rawUser['LastName'] ?? ''}'.trim(),
          'role': rawUser['role'] ?? rawUser['staffRole'] ?? 'Staff',
          'outlet_id':
              rawUser['outlet_id'] ?? rawUser['RestroID'] ?? 79,
        },
      };
    }
    throw Exception(
      decoded['error'] ??
          decoded['message'] ??
          'Login failed (HTTP ${resp.statusCode})',
    );
  }

  Future<void> logout() async {
    try {
      if (authToken.isNotEmpty) {
        await _postJson(endpoints.authLogout, const {});
      }
    } catch (_) {
      // Clear local session regardless of network outcome
    } finally {
      authToken = '';
      refreshToken = '';
      onTokensUpdated?.call('', '');
    }
  }

  Future<void> acceptQrOrder(String id) async {
    final orderParam = _orderIdParam(id);
    await _postJson(
      endpoints.resolve(endpoints.qrOrderAccept, {'orderId': orderParam}),
      const {},
    );
  }

  Future<void> declineQrOrder(String id) async {
    final orderParam = _orderIdParam(id);
    await _postJson(
      endpoints.resolve(endpoints.qrOrderDecline, {'orderId': orderParam}),
      const {},
    );
  }

  Future<List<HeldCartOrder>> fetchHeldOrders({required int outletId}) async {
    final json = await _requestJson(
      'GET',
      endpoints.heldOrders,
      query: {
        'outlet_id': '$outletId',
        if (outletId > 0) 'RestroID': '$outletId',
      },
    );
    final rawList = (json['held_orders'] as List?) ??
        (json['heldOrders'] as List?) ??
        (json['orders'] as List?) ??
        (json['data'] as List?) ??
        const [];
    return rawList
        .whereType<Map>()
        .map((e) => HeldCartOrder.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<HeldCartOrder?> createHeldOrder({
    required int outletId,
    required int? tableId,
    required String tableName,
    required int guestCount,
    required String heldBy,
    required List<OrderLineItem> items,
  }) async {
    final resp = await _postJson('/api/v1/orders/hold', {
      'outlet_id': outletId,
      if (outletId > 0) 'RestroID': outletId,
      if (tableId != null && tableId > 0) 'table_id': tableId,
      'table_name': tableName,
      'guest_count': guestCount,
      'held_by': heldBy,
      'items': items.map((i) => i.toJson()).toList(),
    });
    final raw = resp['held_order'] ?? resp['data'];
    if (raw is Map) {
      return HeldCartOrder.fromJson(Map<String, dynamic>.from(raw));
    }
    return null;
  }

  Future<void> resumeHeldOrder(String id) async {
    await _postJson('${endpoints.heldOrders}/$id/resume', const {});
  }

  Future<void> discardHeldOrder(String id) async {
    await _requestJson('DELETE', '${endpoints.heldOrders}/$id');
  }

  Future<void> moveHeldOrder(
    String id, {
    required int targetTableId,
    required String targetTableName,
  }) async {
    await _postJson('${endpoints.heldOrders}/$id/move', {
      'table_id': targetTableId,
      'target_table_id': targetTableId,
      'table_name': targetTableName,
    });
  }

  Future<List<({String name, String phone, int visits})>>
      searchCustomersByPhone(
    String prefix, {
    required int outletId,
  }) async {
    final digits = prefix.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 3) return const [];
    final json = await _requestJson(
      'GET',
      '/api/v1/customers/search/phone/$digits',
      query: {
        'outlet_id': '$outletId',
        if (outletId > 0) 'RestroID': '$outletId',
      },
    );
    final raw = (json['customers'] as List?) ??
        (json['data'] as List?) ??
        const [];
    return raw
        .whereType<Map>()
        .map(
          (m) => (
            name: (m['name'] ?? m['customer_name'] ?? 'Customer').toString(),
            phone: (m['phone'] ?? m['mobile'] ?? m['customer_mobile'] ?? '')
                .toString(),
            visits: (m['visits'] as num?)?.toInt() ?? 1,
          ),
        )
        .where((c) => c.phone.isNotEmpty)
        .toList();
  }

  Future<Map<String, dynamic>> sendBillWhatsApp({
    required String billId,
    required String phone,
    required String customerName,
    required String message,
    String googleReviewUrl = '',
  }) async {
    return _postJson('/api/v1/bills/$billId/send-whatsapp', {
      'phone': phone,
      'customer_name': customerName,
      'message': message,
      if (googleReviewUrl.isNotEmpty) 'google_review_url': googleReviewUrl,
    });
  }

  Future<List<BogoOfferRule>> fetchBogoOffers({required int outletId}) async {
    final json = await _requestJson(
      'GET',
      '/api/v1/bogo-offers',
      query: {
        'outlet_id': '$outletId',
        if (outletId > 0) 'RestroID': '$outletId',
      },
    );
    final raw = (json['offers'] as List?) ?? const [];
    return raw
        .whereType<Map>()
        .map((e) => BogoOfferRule.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> upsertBogoOffer(int outletId, BogoOfferRule rule) async {
    await _postJson('/api/v1/bogo-offers', {
      ...rule.toJson(),
      'outlet_id': outletId,
    });
  }

  Future<void> deleteBogoOffer(String id) async {
    await _requestJson('DELETE', '/api/v1/bogo-offers/$id');
  }

  Future<List<MenuItemOption>> fetchAllMenuItems({
    required int outletId,
  }) async {
    final json = await _requestJson(
      'GET',
      endpoints.menuItems,
      query: {
        'outlet_id': '$outletId',
        if (outletId > 0) 'RestroID': '$outletId',
        'include_unavailable': '1',
      },
    );
    final raw = (json['items'] as List?) ?? const [];
    return raw
        .whereType<Map>()
        .map((e) => MenuItemOption.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<MenuItemOption> createMenuItem({
    required int outletId,
    required String name,
    required double price,
    required String category,
    bool isVeg = true,
    bool isAvailable = true,
    double costPrice = 0.0,
    int prepTime = 15,
    String itemCode = '',
    String foodType = 'veg',
    String pricingMode = 'fixed',
    String description = '',
    bool isFavorite = false,
    int displayOrder = 0,
    List<MenuVariantOption> variants = const [],
    List<String> addonIds = const [],
  }) async {
    final json = await _postJson(endpoints.menuItems, {
      'outlet_id': outletId,
      'name': name,
      'price': price,
      'category': category,
      'is_veg': isVeg,
      'is_available': isAvailable,
      'cost_price': costPrice,
      'prep_time': prepTime,
      'item_code': itemCode,
      'food_type': foodType,
      'pricing_mode': pricingMode,
      'description': description,
      'is_favorite': isFavorite,
      'display_order': displayOrder,
      'variants': variants.map((v) => v.toJson()).toList(),
      'addon_ids': addonIds,
    });
    final item = json['item'];
    if (item is Map) {
      return MenuItemOption.fromJson(Map<String, dynamic>.from(item));
    }
    return MenuItemOption(
      id: DateTime.now().millisecondsSinceEpoch,
      name: name,
      price: price,
      isVeg: isVeg,
      category: category,
      isAvailable: isAvailable,
      costPrice: costPrice,
      prepTime: prepTime,
      itemCode: itemCode,
      foodType: foodType,
      pricingMode: pricingMode,
      description: description,
      isFavorite: isFavorite,
      displayOrder: displayOrder,
      variants: variants,
      addonIds: addonIds,
    );
  }

  Future<void> updateMenuItem({
    required int id,
    String? name,
    double? price,
    String? category,
    bool? isVeg,
    bool? isAvailable,
    double? costPrice,
    int? prepTime,
    String? itemCode,
    String? foodType,
    String? pricingMode,
    String? description,
    bool? isFavorite,
    int? displayOrder,
    List<MenuVariantOption>? variants,
    List<String>? addonIds,
  }) async {
    await _requestJson(
      'PATCH',
      '${endpoints.menuItems}/$id',
      body: {
        if (name != null) 'name': name,
        if (price != null) 'price': price,
        if (category != null) 'category': category,
        if (isVeg != null) 'is_veg': isVeg,
        if (isAvailable != null) 'is_available': isAvailable,
        if (costPrice != null) 'cost_price': costPrice,
        if (prepTime != null) 'prep_time': prepTime,
        if (itemCode != null) 'item_code': itemCode,
        if (foodType != null) 'food_type': foodType,
        if (pricingMode != null) 'pricing_mode': pricingMode,
        if (description != null) 'description': description,
        if (isFavorite != null) 'is_favorite': isFavorite,
        if (displayOrder != null) 'display_order': displayOrder,
        if (variants != null)
          'variants': variants.map((v) => v.toJson()).toList(),
        if (addonIds != null) 'addon_ids': addonIds,
      },
    );
  }

  Future<void> deleteMenuItem(int id) async {
    await _requestJson('DELETE', '${endpoints.menuItems}/$id');
  }

  Future<List<MenuAddonOption>> fetchMenuAddons({required int outletId}) async {
    final json = await _requestJson(
      'GET',
      '/api/v1/menu/addons',
      query: {'outlet_id': '$outletId'},
    );
    final raw = (json['addons'] as List?) ?? const [];
    return raw
        .whereType<Map>()
        .map((e) => MenuAddonOption.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<MenuAddonOption> upsertMenuAddon({
    required int outletId,
    String? id,
    required String name,
    required double price,
    double cost = 0.0,
  }) async {
    final json = await _postJson('/api/v1/menu/addons', {
      'outlet_id': outletId,
      if (id != null) 'id': id,
      'name': name,
      'price': price,
      'cost': cost,
    });
    final raw = json['addon'];
    if (raw is Map) {
      return MenuAddonOption.fromJson(Map<String, dynamic>.from(raw));
    }
    return MenuAddonOption(
      id: id ?? 'addon_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      price: price,
      cost: cost,
    );
  }

  Future<void> deleteMenuAddon(String id) async {
    await _requestJson('DELETE', '/api/v1/menu/addons/$id');
  }

  Future<void> createMenuCategory({
    required int outletId,
    required String name,
  }) async {
    await _postJson('/api/v1/menu/categories', {
      'outlet_id': outletId,
      'name': name,
    });
  }

  /// Assigns variants/sizes using the official API_LIST.md endpoint
  /// `PUT /api/v1/menu/items/:itemId` (no custom `/menu/bulk-sizes` route).
  Future<void> bulkAssignSizes({
    required List<int> itemIds,
    required List<MenuVariantOption> variants,
  }) async {
    final vList = variants.map((v) => v.toJson()).toList();
    for (final itemId in itemIds) {
      await _putJson('${endpoints.menuItems}/$itemId', {
        'variants': vList,
      });
    }
  }

  Future<void> mergeTables({
    required List<int> sourceTableIds,
    required int targetTableId,
  }) async {
    await _postJson('/api/v1/tables/$targetTableId/merge', {
      'source_table_ids': sourceTableIds,
      'target_table_id': targetTableId,
    });
  }

  /// Splits specific items on a table into a new order using the official
  /// `API_LIST.md` endpoint `POST /api/v1/tables/:tableId/split`.
  Future<Map<String, dynamic>> splitTable({
    required int tableId,
    required List<Map<String, dynamic>> items,
  }) async {
    return _postJson('/api/v1/tables/$tableId/split', {
      'table_id': tableId,
      'items': items,
    });
  }

  Future<void> updateTableApi({
    required int tableId,
    required String tableName,
    required int capacity,
    String? zone,
    String? status,
  }) async {
    await _putJson('${endpoints.tables}/$tableId', {
      'table_number': tableName,
      'table_name': tableName,
      'table_capacity': capacity,
      'capacity': capacity,
      if (zone != null && zone.isNotEmpty) 'zone_name': zone,
      if (status != null && status.isNotEmpty) 'table_status': status,
    });
  }

  Future<void> deleteTableApi(int tableId) async {
    await _requestJson('DELETE', '${endpoints.tables}/$tableId');
  }

  Future<Map<String, dynamic>> createZoneApi({
    required int outletId,
    required String name,
    String description = '',
  }) async {
    return _postJson(endpoints.zones, {
      'outlet_id': outletId,
      if (outletId > 0) 'RestroID': outletId,
      'zone_name': name,
      'name': name,
      if (description.isNotEmpty) 'description': description,
    });
  }

  Future<void> updateZoneApi({
    required String zoneId,
    required String name,
  }) async {
    await _putJson('${endpoints.zones}/$zoneId', {
      'zone_name': name,
      'name': name,
    });
  }

  Future<void> deleteZoneApi(String zoneId) async {
    await _requestJson('DELETE', '${endpoints.zones}/$zoneId');
  }

  /// Transfers/shifts a table order using the official API_LIST.md endpoint
  /// `POST /api/v1/tables/:tableId/transfer`.
  Future<void> shiftTable({
    required int sourceTableId,
    required int targetTableId,
  }) async {
    await _postJson('/api/v1/tables/$sourceTableId/transfer', {
      'source_table_id': sourceTableId,
      'target_table_id': targetTableId,
      'targetTableId': targetTableId,
    });
  }

  /// Imports menu items using the official API_LIST.md endpoint
  /// `POST /api/v1/menu/items` (no custom `/menu/import` route).
  Future<int> importMenuItems({
    required int outletId,
    required List<Map<String, dynamic>> items,
  }) async {
    var imported = 0;
    for (final raw in items) {
      await _postJson(endpoints.menuItems, {
        ...raw,
        'outlet_id': outletId,
        if (outletId > 0) 'RestroID': outletId,
      });
      imported++;
    }
    return imported;
  }

  Future<List<Map<String, dynamic>>> fetchStaff({required int outletId}) async {
    final json = await _requestJson(
      'GET',
      '/api/v1/staff',
      query: {
        'outlet_id': '$outletId',
        if (outletId > 0) 'RestroID': '$outletId',
      },
    );
    final raw = (json['staff'] as List?) ?? const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> createStaff({
    required int outletId,
    required String name,
    required String role,
    String phone = '',
  }) async {
    await _postJson('/api/v1/staff', {
      'outlet_id': outletId,
      'name': name,
      'role': role,
      'phone': phone,
    });
  }

  Future<void> updateStaff(int id, {required String status, String? role}) async {
    await _requestJson(
      'PATCH',
      '/api/v1/staff/$id',
      body: {
        'status': status,
        if (role != null) 'role': role,
      },
    );
  }

  Future<List<Map<String, dynamic>>> fetchBanquets({
    required int outletId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/api/v1/banquets',
      query: {
        'outlet_id': '$outletId',
        if (outletId > 0) 'RestroID': '$outletId',
      },
    );
    final raw = (json['bookings'] as List?) ?? const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> createBanquet({
    required int outletId,
    required String customerName,
    String phone = '',
    required String eventDate,
    required String hallName,
    int guestCount = 50,
    double packageAmount = 0,
    double advancePaid = 0,
  }) async {
    await _postJson('/api/v1/banquets', {
      'outlet_id': outletId,
      'customer_name': customerName,
      'customer_phone': phone,
      'event_date': eventDate,
      'hall_name': hallName,
      'guest_count': guestCount,
      'package_amount': packageAmount,
      'advance_paid': advancePaid,
    });
  }

  Future<void> updateBanquetStatus(String id, String status) async {
    await _requestJson(
      'PATCH',
      '/api/v1/banquets/$id',
      body: {'status': status},
    );
  }

  Future<void> setStoreOnline({
    required int outletId,
    required bool isOnline,
  }) async {
    await _putJson(
      endpoints.resolve(endpoints.companySettings, {'restaurantId': '$outletId'}),
      {
        'outlet_id': outletId,
        'is_online': isOnline,
        'settings': {'is_online': isOnline},
      },
    );
  }

  /// Subscribes to Server-Sent Events (`/api/v1/events`) for real-time DB updates.
  /// Throws [SseUnsupportedException] when the server does not expose SSE so
  /// [AppState] can automatically fall back to fast REST polling.
  Stream<Map<String, dynamic>> subscribeToEvents({
    required int outletId,
    http.Client? streamClient,
  }) async* {
    if (!supportsSse) {
      throw const SseUnsupportedException();
    }
    final client = streamClient ?? http.Client();
    try {
      http.StreamedResponse? response;
      for (final path in <String>{endpoints.events, '/api/v1/events', '/api/events'}) {
        final request = http.Request(
          'GET',
          _uri(path, {
            'outlet_id': '$outletId',
            if (outletId > 0) 'RestroID': '$outletId',
          }),
        );
        request.headers['Accept'] = 'text/event-stream';
        request.headers['Cache-Control'] = 'no-cache';
        if (authToken.isNotEmpty) {
          request.headers['Authorization'] = 'Bearer $authToken';
        }
        final candidate = await client.send(request).timeout(
              const Duration(seconds: 8),
            );
        if (candidate.statusCode >= 200 && candidate.statusCode < 300) {
          response = candidate;
          break;
        }
        if (candidate.statusCode != 404) {
          throw Exception('SSE HTTP ${candidate.statusCode}');
        }
      }

      if (response == null) {
        supportsSse = false;
        throw const SseUnsupportedException(
          'Server does not expose SSE; using fast REST polling',
        );
      }

      final lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (line.startsWith('data:')) {
          final raw = line.substring(5).trim();
          if (raw.isNotEmpty) {
            final decoded = jsonDecode(raw);
            if (decoded is Map<String, dynamic>) {
              yield decoded;
            }
          }
        }
      }
    } finally {
      if (streamClient == null) {
        client.close();
      }
    }
  }

  // ── Management Roles, Staff, Auth PIN & Company Tax (pos-api routes) ──

  Future<bool> verifyManagementPin(String pin) async {
    try {
      final res = await _postJson('/api/v1/auth/verify-pin', {'pin': pin});
      return res['ok'] == true || res['valid'] == true || res['verified'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> identifyPhone(String phoneNumber) async {
    final res = await _postJson('/api/v1/auth/login/identify', {
      'phone_number': phoneNumber,
    });
    // Normalize live pos.liverestro.com shape into { ok: true, user: {...} }
    if (res['ok'] != true && res['user_found'] == true) {
      return {
        'ok': true,
        'exists': true,
        'identify_token': res['identify_token'],
        'user': {
          'name': res['user_name'] ?? phoneNumber,
          'role': res['userType'] ?? 'staff',
          'phone_number': phoneNumber,
        },
      };
    }
    return res;
  }

  Future<Map<String, dynamic>> registerAccount({
    required String businessName,
    required String name,
    required String phone,
    required String pin,
  }) async {
    return _postJson('/api/v1/auth/register', {
      'business_name': businessName,
      'name': name,
      'phone': phone,
      'pin': pin,
    });
  }

  Future<List<Map<String, dynamic>>> fetchRoles({required int outletId}) async {
    final json = await _requestJson(
      'GET',
      '/api/v1/roles',
      query: {
        'outlet_id': '$outletId',
        if (outletId > 0) 'RestroID': '$outletId',
      },
    );
    final raw = (json['roles'] as List?) ?? (json['data'] as List?) ?? const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> createRole({
    required int outletId,
    required String name,
    required String description,
    required List<String> permissions,
  }) {
    return _postJson('/api/v1/roles', {
      'outlet_id': outletId,
      if (outletId > 0) 'RestroID': outletId,
      'name': name,
      'description': description,
      'permissions': permissions,
    });
  }

  Future<Map<String, dynamic>> updateRole(
    String roleId, {
    required String name,
    required String description,
    required List<String> permissions,
  }) {
    return _requestJson('PUT', '/api/v1/roles/$roleId', body: {
      'name': name,
      'description': description,
      'permissions': permissions,
    });
  }

  Future<void> deleteRoleApi(String roleId) async {
    await _requestJson('DELETE', '/api/v1/roles/$roleId');
  }

  Future<void> disableStaff(String staffId) async {
    await _postJson('/api/v1/staff/$staffId/disable', const {});
  }

  Future<void> enableStaff(String staffId) async {
    await _postJson('/api/v1/staff/$staffId/enable', const {});
  }

  Future<void> resetStaffPin(String staffId) async {
    await _postJson('/api/v1/staff/$staffId/reset-pin', const {});
  }

  Future<void> updateTaxSettings({
    required int restaurantId,
    required double cgstPercent,
    required double sgstPercent,
  }) async {
    await _requestJson(
      'PUT',
      '/api/v1/company/$restaurantId/tax-settings',
      body: {
        'cgst_percent': cgstPercent,
        'sgst_percent': sgstPercent,
        'tax_percent': cgstPercent + sgstPercent,
      },
    );
  }

  Future<void> updateOperatingHours({
    required int outletId,
    required String openingTime,
    required String closingTime,
  }) async {
    await _requestJson(
      'PUT',
      endpoints.companySettings.replaceAll('{restaurantId}', '$outletId'),
      body: {
        'outlet_id': outletId,
        'opening_time': openingTime,
        'closing_time': closingTime,
        'settings': {
          'opening_time': openingTime,
          'closing_time': closingTime,
        },
      },
    );
  }

  Future<List<Map<String, dynamic>>> fetchLoyaltyCustomers({
    required int outletId,
  }) async {
    final json = await _requestJson(
      'GET',
      '/api/v1/loyalty/customers',
      query: {
        'outlet_id': '$outletId',
        if (outletId > 0) 'RestroID': '$outletId',
      },
    );
    final raw = (json['customers'] as List?) ?? (json['data'] as List?) ?? const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  // ==================== PRIORITY 2: LIVE API_LIST.md INTEGRATIONS ====================

  Map<String, String> _outletQuery(int outletId) => {
        'outlet_id': '$outletId',
        if (outletId > 0) 'RestroID': '$outletId',
      };

  // --- Combos (/api/v1/menu/combos) ---
  Future<List<Map<String, dynamic>>> fetchCombos({required int outletId}) async {
    final json = await _getJson('/api/v1/menu/combos', _outletQuery(outletId));
    return _extractList(json, const ['combos']);
  }

  Future<Map<String, dynamic>> createCombo({
    required int outletId,
    required Map<String, dynamic> body,
  }) async {
    return _postJson('/api/v1/menu/combos', {
      ...body,
      'outlet_id': outletId,
      if (outletId > 0) 'RestroID': outletId,
    });
  }

  Future<Map<String, dynamic>> updateCombo(
    String comboId,
    Map<String, dynamic> body,
  ) async {
    return _putJson('/api/v1/menu/combos/$comboId', body);
  }

  Future<void> deleteCombo(String comboId) async {
    await _requestJson('DELETE', '/api/v1/menu/combos/$comboId');
  }

  // --- Expenses (/api/v1/expenses) ---
  Future<List<Map<String, dynamic>>> fetchExpenses({
    required int outletId,
  }) async {
    final json = await _getJson('/api/v1/expenses', _outletQuery(outletId));
    return _extractList(json, const ['expenses']);
  }

  Future<Map<String, dynamic>> createExpense({
    required int outletId,
    required Map<String, dynamic> body,
  }) async {
    return _postJson('/api/v1/expenses', {
      ...body,
      'outlet_id': outletId,
      if (outletId > 0) 'RestroID': outletId,
    });
  }

  Future<Map<String, dynamic>> updateExpense(
    String expenseId,
    Map<String, dynamic> body,
  ) async {
    return _putJson('/api/v1/expenses/$expenseId', body);
  }

  Future<void> deleteExpense(String expenseId) async {
    await _requestJson('DELETE', '/api/v1/expenses/$expenseId');
  }

  Future<List<Map<String, dynamic>>> fetchExpenseCategories({
    required int outletId,
  }) async {
    final json =
        await _getJson('/api/v1/expenses/categories', _outletQuery(outletId));
    return _extractList(json, const ['categories']);
  }

  Future<Map<String, dynamic>> fetchExpenseReportSummary({
    required int outletId,
  }) async {
    return _getJson('/api/v1/expenses/reports/summary', _outletQuery(outletId));
  }

  // --- Audit Logs (/api/v1/audit-logs) ---
  Future<List<Map<String, dynamic>>> fetchAuditLogs({
    required int outletId,
  }) async {
    final json = await _getJson('/api/v1/audit-logs', _outletQuery(outletId));
    return _extractList(json, const ['logs', 'audit_logs']);
  }

  Future<Map<String, dynamic>> fetchAuditLogStats({
    required int outletId,
  }) async {
    return _getJson(
        '/api/v1/audit-logs/summary/stats', _outletQuery(outletId));
  }

  // --- Loyalty Program (/api/v1/loyalty/*) ---
  Future<Map<String, dynamic>> fetchLoyaltyProgram({
    required int outletId,
  }) async {
    return _getJson('/api/v1/loyalty/program', _outletQuery(outletId));
  }

  Future<Map<String, dynamic>> updateLoyaltyProgram({
    required int outletId,
    required Map<String, dynamic> body,
  }) async {
    return _putJson('/api/v1/loyalty/program', {
      ...body,
      'outlet_id': outletId,
      if (outletId > 0) 'RestroID': outletId,
    });
  }

  Future<Map<String, dynamic>> fetchLoyaltyStats({
    required int outletId,
  }) async {
    return _getJson('/api/v1/loyalty/stats', _outletQuery(outletId));
  }

  Future<Map<String, dynamic>> earnLoyaltyPoints({
    required int outletId,
    required Map<String, dynamic> body,
  }) async {
    return _postJson('/api/v1/loyalty/earn', {
      ...body,
      'outlet_id': outletId,
      if (outletId > 0) 'RestroID': outletId,
    });
  }

  // --- Printers (/api/v1/printers) ---
  Future<List<Map<String, dynamic>>> fetchPrinters({
    required int outletId,
  }) async {
    final json = await _getJson('/api/v1/printers', _outletQuery(outletId));
    return _extractList(json, const ['printers']);
  }

  Future<Map<String, dynamic>> createPrinter({
    required int outletId,
    required Map<String, dynamic> body,
  }) async {
    return _postJson('/api/v1/printers', {
      ...body,
      'outlet_id': outletId,
      if (outletId > 0) 'RestroID': outletId,
    });
  }

  Future<Map<String, dynamic>> updatePrinter(
    String printerId,
    Map<String, dynamic> body,
  ) async {
    return _putJson('/api/v1/printers/$printerId', body);
  }

  Future<void> deletePrinter(String printerId) async {
    await _requestJson('DELETE', '/api/v1/printers/$printerId');
  }

  // --- Company & Tax Settings (/api/v1/company/:restaurantId/*) ---
  Future<Map<String, dynamic>> fetchCompanyDetails(int restaurantId) async {
    return _getJson('/api/v1/company/$restaurantId');
  }

  Future<Map<String, dynamic>> updateCompanyDetails(
    int restaurantId,
    Map<String, dynamic> body,
  ) async {
    return _putJson('/api/v1/company/$restaurantId', body);
  }

  Future<Map<String, dynamic>> fetchCompanySettings(int restaurantId) async {
    return _getJson('/api/v1/company/$restaurantId/settings');
  }

  Future<Map<String, dynamic>> updateCompanySettings(
    int restaurantId,
    Map<String, dynamic> body,
  ) async {
    return _putJson('/api/v1/company/$restaurantId/settings', body);
  }

  Future<Map<String, dynamic>> fetchTaxSettings(int restaurantId) async {
    return _getJson('/api/v1/company/$restaurantId/tax-settings');
  }

  // --- Reports & Analytics ---
  Future<Map<String, dynamic>> fetchDashboardKpis({
    required int outletId,
  }) async {
    return _getJson(endpoints.dashboardKpis, _outletQuery(outletId));
  }

  Future<Map<String, dynamic>> fetchDashboardRevenue({
    required int outletId,
    String? startDate,
    String? endDate,
  }) async {
    return _getJson(endpoints.dashboardRevenue, {
      ..._outletQuery(outletId),
      if (startDate != null && startDate.isNotEmpty) 'startDate': startDate,
      if (endDate != null && endDate.isNotEmpty) 'endDate': endDate,
    });
  }

  Future<Map<String, dynamic>> fetchPaymentBreakdownReport({
    required int outletId,
    String? startDate,
    String? endDate,
  }) async {
    return _getJson(endpoints.paymentBreakdown, {
      ..._outletQuery(outletId),
      if (startDate != null && startDate.isNotEmpty) 'startDate': startDate,
      if (endDate != null && endDate.isNotEmpty) 'endDate': endDate,
    });
  }

  Future<Map<String, dynamic>> fetchModifiedOrdersReport({
    required int outletId,
  }) async {
    return _getJson(endpoints.modifiedOrdersReport, _outletQuery(outletId));
  }

  Future<Map<String, dynamic>> fetchCancelledKotsReport({
    required int outletId,
  }) async {
    return _getJson(endpoints.cancelledKotsReport, _outletQuery(outletId));
  }
}

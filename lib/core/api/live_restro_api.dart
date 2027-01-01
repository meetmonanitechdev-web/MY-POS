import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../data/mock_data.dart';
import '../data/rbac_models.dart';

/// Thrown when the connected backend does not expose an SSE stream endpoint
/// (e.g., standard REST-only `pos-api`), allowing the app to switch to fast polling.
class SseUnsupportedException implements Exception {
  const SseUnsupportedException([this.message = 'SSE endpoint not available']);
  final String message;
  @override
  String toString() => message;
}

/// A refusal or failure answered by the server; [message] is written for the person using the app.
class ApiException implements Exception {
  const ApiException(
    this.statusCode,
    this.message, {
    this.code = '',
    this.data = const {},
  });

  final int statusCode;
  final String message;
  final String code;
  final Map<String, dynamic> data;

  @override
  String toString() => message;
}

/// One kitchen ticket; an order can have several.
typedef KitchenKot = ({int kotId, int orderId, KitchenStatus status});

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
    this.dashboardRevenue = '/api/v1/reports/date-range',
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
    this.tables = '/api/v1/admin/tables',
    this.zones = '/api/v1/admin/zones',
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
      dineInRevenue: doubleOrNull(json['dine_in_revenue']) ??
          doubleOrNull(json['dineInRevenue']) ??
          0.0,
      dineInOrders: intOrNull(json['dine_in_orders']) ??
          intOrNull(json['dineInOrders']) ??
          0,
      pickupRevenue: doubleOrNull(json['pickup_revenue']) ??
          doubleOrNull(json['pickupRevenue']) ??
          doubleOrNull(json['takeaway_revenue']) ??
          0.0,
      pickupOrders: intOrNull(json['pickup_orders']) ??
          intOrNull(json['pickupOrders']) ??
          intOrNull(json['takeaway_orders']) ??
          0,
      deliveryRevenue: doubleOrNull(json['delivery_revenue']) ??
          doubleOrNull(json['deliveryRevenue']) ??
          0.0,
      deliveryOrders: intOrNull(json['delivery_orders']) ??
          intOrNull(json['deliveryOrders']) ??
          0,
      totalDiscount: doubleOrNull(json['total_discount']) ??
          doubleOrNull(json['totalDiscount']) ??
          0.0,
      complimentaryOrders: intOrNull(json['complimentary_orders']) ??
          intOrNull(json['complimentaryOrders']) ??
          0,
      complimentaryWaived: doubleOrNull(json['complimentary_waived']) ??
          doubleOrNull(json['complimentaryWaived']) ??
          0.0,
      cancelledOrders: intOrNull(json['cancelled_orders']) ??
          intOrNull(json['cancelledOrders']) ??
          0,
      cancelledAmount: doubleOrNull(json['cancelled_amount']) ??
          doubleOrNull(json['cancelledAmount']) ??
          0.0,
      dueRevenue: doubleOrNull(json['due_revenue']) ??
          doubleOrNull(json['dueRevenue']) ??
          0.0,
      dueOrders: intOrNull(json['due_orders']) ??
          intOrNull(json['dueOrders']) ??
          0,
      totalTax: doubleOrNull(json['total_tax']) ??
          doubleOrNull(json['totalTax']) ??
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
      amount: doubleOrNull(json['amount']) ??
          doubleOrNull(json['total']) ??
          0.0,
      count: intOrNull(json['count']) ??
          intOrNull(json['orders']) ??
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
      ordersCount: intOrNull(json['orders_count']) ??
          intOrNull(json['ordersCount']) ??
          events.map((e) => e.orderRef).toSet().length,
      changesCount: intOrNull(json['changes_count']) ??
          intOrNull(json['changesCount']) ??
          events.length,
      amount: doubleOrNull(json[amountKey]) ??
          doubleOrNull(json['amount']) ??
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
      outletId: intOrNull(json['outlet_id']) ??
          intOrNull(json['RestroID']) ??
          0,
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
              revenue: doubleOrNull(t['revenue']) ??
                  doubleOrNull(t['total']) ??
                  0.0,
              orders: intOrNull(t['orders']) ??
                  intOrNull(t['count']) ??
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
      id: intOrNull(json['id']) ??
          intOrNull(json['RestroID']) ??
          intOrNull(json['outlet_id']) ??
          0,
      name: (json['name'] ??
              json['RestroName'] ??
              json['outlet_name'] ??
              'Outlet')
          .toString(),
      billCount: intOrNull(json['bill_count']) ??
          intOrNull(json['billCount']) ??
          0,
      tableCount: intOrNull(json['table_count']) ??
          intOrNull(json['tableCount']) ??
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
      id: (json['id'] ?? json['addon_id'] ?? '').toString(),
      name: (json['name'] ?? json['addon_name'] ?? '').toString(),
      price: doubleOrNull(json['price'] ?? json['addon_price']) ?? 0.0,
      cost: doubleOrNull(json['cost'] ?? json['addon_cost']) ?? 0.0,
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
    this.addons = const [],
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

  /// Add-ons of this dish as the order screen gets them from the server.
  final List<MenuAddonOption> addons;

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
      addons: addons,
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
    final fixedPrice =
        asD(json['price'] ?? json['Price'] ?? json['item_price']);
    final byWeight = intOrNull(json['is_weight_based']) == 1 ||
        json['is_weight_based'] == true;
    final rawPrice = byWeight || fixedPrice <= 0
        ? asD(json['base_price_per_unit'] ?? fixedPrice)
        : fixedPrice;
    final rawCat = json['category'] ??
        json['category_name'] ??
        (catId != null ? categoryLookup[catId] : null) ??
        'Menu';
    final isVegVal = json['is_veg'] != false &&
        json['is_veg'] != 0 &&
        json['is_veg'] != '0';
    List<Map<String, dynamic>> maps(dynamic v) => [
          for (final e in v is List ? v : const [])
            if (e is Map) Map<String, dynamic>.from(e),
        ];
    final addons = maps(json['addons']).map(MenuAddonOption.fromJson).toList();
    final available = json['is_available'] ?? json['available'];
    return MenuItemOption(
      id: asI(json['id'] ?? json['ItemID'] ?? json['item_id']),
      name: (json['name'] ?? json['ItemName'] ?? json['item_name'] ?? 'Item')
          .toString(),
      price: rawPrice,
      isVeg: isVegVal,
      category: rawCat.toString(),
      isAvailable: available != false && available != 0 && available != '0',
      costPrice: asD(json['cost_price'] ?? json['item_cost']),
      prepTime: asI(json['prep_time'] ?? json['preparation_time'] ?? 15),
      itemCode: (json['item_code'] ?? json['ItemCode'] ?? '').toString(),
      foodType:
          (json['food_type'] ?? (isVegVal ? 'veg' : 'non_veg')).toString(),
      pricingMode:
          (json['pricing_mode'] ?? (byWeight ? 'weight' : 'fixed')).toString(),
      description: (json['description'] ??
              json['Description'] ??
              json['item_description'] ??
              '')
          .toString(),
      isFavorite: json['is_favorite'] == true ||
          json['is_favorite'] == 1 ||
          json['is_favorite'] == '1',
      displayOrder: asI(json['display_order']),
      variants: [
        for (final v in maps(json['variants']))
          if (v['is_available'] != 0 && v['is_available'] != false)
            MenuVariantOption.fromJson(v),
      ],
      addonIds: json['addon_ids'] is List
          ? (json['addon_ids'] as List).map((e) => e.toString()).toList()
          : addons.map((a) => a.id).toList(),
      addons: addons,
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
    this.zoneId,
    this.runningBill = 0.0,
    this.activeOrderId,
    this.elapsedMinutes = 0,
    this.zoneActive = true,
    this.mergedIntoTable,
    this.displayOrder = 0,
    this.orderStatus,
    this.fromStaffTablesEndpoint = false,
  });

  final int id;
  final String name;
  final String shortName;
  final String zone;
  final int? zoneId;
  final int capacity;
  final String status;
  final double runningBill;
  final String? activeOrderId;
  final int elapsedMinutes;
  final bool zoneActive;
  final String? mergedIntoTable;
  final int displayOrder;
  final String? orderStatus;
  final bool fromStaffTablesEndpoint;

  String get displayShortName => shortName.isNotEmpty ? shortName : name;

  bool get isOccupied =>
      status != 'available' &&
      status != 'reserved' &&
      status != 'dirty' &&
      status != 'maintenance' &&
      status != 'settled';

  factory TableOption.fromJson(
    Map<String, dynamic> json, {
    Map<int, String> zoneLookup = const {},
    bool fromStaffTables = false,
  }) {
    double asD(dynamic v) =>
        v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0.0);
    int asI(dynamic v) =>
        v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
    final fullName =
        (json['name'] ?? json['table_number'] ?? 'Table').toString();
    final rawShort = (json['short_name'] ?? '').toString();
    String fallbackShort = fullName;
    if (fullName.contains(' - ') &&
        !fullName.trim().toLowerCase().startsWith('table')) {
      fallbackShort = fullName.split(' - ').last.trim();
    }
    final zid = json['zone_id'] == null ? null : asI(json['zone_id']);
    final rawZone = json['zone'] ??
        json['zone_name'] ??
        (zid != null ? zoneLookup[zid] : null) ??
        (fullName.contains(' - ') &&
                !fullName.trim().toLowerCase().startsWith('table')
            ? fullName.split(' - ').first.trim()
            : null) ??
        'DINING HALL';

    // Exact status resolution matching pos.liverestro.com/tables-select (t3(table)):
    final rawTableStatus = (json['table_status'] ?? json['status'] ?? 'available')
        .toString()
        .trim()
        .toLowerCase();
    final rawOrderId = json['order_id'] ?? json['active_order_id'];
    final hasOrderId = rawOrderId != null &&
        '$rawOrderId'.trim().isNotEmpty &&
        '$rawOrderId'.trim() != '0';
    final rawOrderStatus =
        (json['order_status'] ?? '').toString().trim().toLowerCase();

    const directStatuses = {
      'bill_requested',
      'settled',
      'dirty',
      'reserved',
      'maintenance',
    };
    final String resolvedStatus;
    if (directStatuses.contains(rawTableStatus)) {
      resolvedStatus = rawTableStatus;
    } else if (hasOrderId && rawOrderStatus == 'open') {
      resolvedStatus = 'unsent_kot';
    } else {
      resolvedStatus = rawTableStatus.isEmpty ? 'available' : rawTableStatus;
    }

    final isActiveStatus = resolvedStatus != 'available' &&
        resolvedStatus != 'reserved' &&
        resolvedStatus != 'dirty' &&
        resolvedStatus != 'maintenance' &&
        resolvedStatus != 'settled';

    final orderTotal = asD(json['order_total']);
    final rawRunningBill = asD(json['running_bill']);
    final resolvedBill = isActiveStatus
        ? (orderTotal > 0 ? orderTotal : rawRunningBill)
        : 0.0;

    int elapsed = asI(json['elapsed_minutes']);
    if (elapsed <= 0 && isActiveStatus) {
      final createdRaw = (json['order_created_at'] ?? '').toString().trim();
      if (createdRaw.isNotEmpty) {
        final parsed = DateTime.tryParse(createdRaw.replaceFirst(' ', 'T'));
        if (parsed != null) {
          elapsed = DateTime.now().difference(parsed).inMinutes.clamp(0, 1440);
        }
      }
    }

    final activeOrderId = isActiveStatus && hasOrderId
        ? (rawOrderId is num || RegExp(r'^\d+$').hasMatch('$rawOrderId')
            ? 'ORD-$rawOrderId'
            : '$rawOrderId')
        : json['active_order_id']?.toString();

    final zoneActive = json['zone_active'] == null
        ? true
        : (json['zone_active'] != 0 &&
            json['zone_active'] != false &&
            json['zone_active'] != '0');
    final mergedRaw = json['merged_into_table']?.toString().trim();

    return TableOption(
      id: asI(json['id'] ?? json['table_id']),
      name: fullName,
      shortName: rawShort.isNotEmpty ? rawShort : fallbackShort,
      zone: rawZone.toString().toUpperCase(),
      zoneId: zid,
      capacity: asI(json['capacity'] ?? json['table_capacity'] ?? 4),
      status: resolvedStatus,
      runningBill: resolvedBill,
      activeOrderId: activeOrderId,
      elapsedMinutes: elapsed,
      zoneActive: zoneActive,
      mergedIntoTable:
          (mergedRaw != null && mergedRaw.isNotEmpty) ? mergedRaw : null,
      displayOrder: asI(json['display_order']),
      orderStatus: rawOrderStatus.isEmpty ? null : rawOrderStatus,
      fromStaffTablesEndpoint: fromStaffTables,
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
        _hasCustomClient = client != null,
        _client = client ?? http.Client(),
        endpoints = endpoints ?? const ApiEndpointConfig();

  String baseUrl;
  final bool _hasCustomClient;
  http.Client _client;

  /// New connections after a stuck one. The old client is not closed: a payment may still be on its way in it.
  void _resetClient() {
    if (_hasCustomClient) return;
    _client = http.Client();
  }
  ApiEndpointConfig endpoints;
  String authToken;
  String refreshToken;
  bool supportsSse = true;
  int serverPollIntervalSeconds = 15;

  void Function(String token, String refreshToken)? onTokensUpdated;
  void Function(ApiEndpointConfig endpoints)? onEndpointsUpdated;

  /// Asks a manager for approval; returns the token that repeats the refused request, or null.
  Future<String?> Function(String permissionCode, String message)?
      onApprovalNeeded;

  /// Where this device is; asked only for staff who may log in only at the restaurant.
  Future<({double latitude, double longitude})> Function()? onLocationNeeded;

  /// How the outlet charges tax, for orders that have no bill yet.
  BillTaxRules Function() taxRules = () => const BillTaxRules();

  /// The login is over (7 days without use, account switched off, signed in elsewhere).
  void Function(String message)? onSessionEnded;

  /// Identifies this phone or tablet: the server only takes a PIN alone from a device it knows.
  String deviceId = '';

  /// What did not work after an order was saved (bill, discount, split); null when all went well.
  String? lastWarning;

  static const Duration _timeout = Duration(seconds: 15);
  static const Duration _writeTimeout = Duration(seconds: 25);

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

  /// The `data` of an answer, or the answer itself where the server puts the fields at the top.
  Map<String, dynamic> _dataOf(Map<String, dynamic> json) =>
      json['data'] is Map<String, dynamic>
          ? json['data'] as Map<String, dynamic>
          : json;

  Map<String, dynamic> _tryDecode(String body) {
    try {
      return _asMap(_decodeBody(body));
    } catch (_) {
      return const {}; // a proxy's HTML error page
    }
  }

  ApiException _errorOf(http.Response resp) {
    final answer = _tryDecode(resp.body);
    final text = answer['message'] ??
        answer['error'] ??
        answer['reason']?.toString().replaceAll('_', ' ');
    return ApiException(
      resp.statusCode,
      text is String && text.trim().isNotEmpty
          ? text
          : 'The server could not do this (HTTP ${resp.statusCode})',
      code: (answer['code'] ?? '').toString(),
      data: answer,
    );
  }

  bool _refreshRefused = false;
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
      _refreshRefused = resp.statusCode == 401 || resp.statusCode == 403;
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

  /// A key for one order or payment: sent again with the same key, the server answers as the first time
  /// instead of doing it twice.
  String newRequestKey() => _generateIdempotencyKey();

  String _generateIdempotencyKey() {
    final now = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
    final rand = (identityHashCode(this) ^ now.hashCode).abs().toRadixString(16);
    return '$now-$rand-${(++_idemCounter).toRadixString(16)}';
  }

  int _idemCounter = 0;

  bool _needsIdempotencyKey(String method, String path) {
    if (method != 'POST') return false;
    final p = path.toLowerCase();
    return p == '/api/v1/orders' ||
        p == '/api/v1/orders/hold' ||
        p == '/api/v1/orders/saveprint/takeaway' ||
        p.endsWith('/submit-kot') ||
        p.endsWith('/send-kot') ||
        p.endsWith('/items') ||
        p.endsWith('/items/batch') ||
        p.contains('/bills/generate/') ||
        p.endsWith('/payment') ||
        p.endsWith('/mark-as-due');
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    bool retryAuth = true,
    bool retryOnTimeout = false,
    bool isRetry = false,
    Duration? timeout,
    String? idempotencyKey,
    String? stepUpToken,
  }) async {
    final uri = _uri(path, query);
    final hasBody = body != null;
    final encodedBody = hasBody ? jsonEncode(body) : null;
    final headers = _headers(jsonBody: hasBody);
    final effIdemKey = idempotencyKey ??
        (_needsIdempotencyKey(method, path) ? _generateIdempotencyKey() : null);
    if (effIdemKey != null && effIdemKey.isNotEmpty) {
      headers['Idempotency-Key'] = effIdemKey;
    }
    if (stepUpToken != null && stepUpToken.isNotEmpty) {
      headers['Authorization-StepUp'] = 'Bearer $stepUpToken';
    }

    final effGetTimeout = timeout ?? _timeout;
    final effWriteTimeout = timeout ?? _writeTimeout;
    Future<http.Response> send() => switch (method) {
          'GET' => _client.get(uri, headers: headers).timeout(effGetTimeout),
          'POST' => _client
              .post(uri, headers: headers, body: encodedBody)
              .timeout(effWriteTimeout),
          'PUT' => _client
              .put(uri, headers: headers, body: encodedBody)
              .timeout(effWriteTimeout),
          'PATCH' => _client
              .patch(uri, headers: headers, body: encodedBody)
              .timeout(effWriteTimeout),
          'DELETE' => _client
              .delete(uri, headers: headers, body: encodedBody)
              .timeout(effWriteTimeout),
          _ => throw UnsupportedError('HTTP method $method not supported'),
        };
    final http.Response resp;
    try {
      resp = await send();
    } on TimeoutException {
      if (!isRetry && (retryOnTimeout || method == 'GET')) {
        _resetClient();
        return _requestJson(
          method,
          path,
          query: query,
          body: body,
          retryAuth: retryAuth,
          retryOnTimeout: false,
          isRetry: true,
          timeout: timeout,
          idempotencyKey: effIdemKey,
          stepUpToken: stepUpToken,
        );
      }
      rethrow;
    } on http.ClientException {
      if (!isRetry && (retryOnTimeout || method == 'GET')) {
        _resetClient();
        return _requestJson(
          method,
          path,
          query: query,
          body: body,
          retryAuth: retryAuth,
          retryOnTimeout: false,
          isRetry: true,
          timeout: timeout,
          idempotencyKey: effIdemKey,
          stepUpToken: stepUpToken,
        );
      }
      rethrow;
    }

    // 401 on the login and PIN calls means "wrong PIN", not "log in again"
    final isAuthCall = path.contains('/auth/') || path.contains('/step-up/');
    if (resp.statusCode == 401 && !isAuthCall && authToken.isNotEmpty) {
      if (retryAuth && await _tryRefreshAuth()) {
        return _requestJson(
          method,
          path,
          query: query,
          body: body,
          retryAuth: false,
          idempotencyKey: effIdemKey,
          stepUpToken: stepUpToken,
        );
      }
      if (_refreshRefused || refreshToken.isEmpty || !retryAuth) {
        onSessionEnded?.call(_errorOf(resp).message);
      }
    }

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final error = _errorOf(resp);
      if (error.code == 'APPROVAL_NEEDED' &&
          method != 'GET' && // lists load by themselves: no PIN question for those
          stepUpToken == null &&
          onApprovalNeeded != null) {
        final token = await onApprovalNeeded!(
          (error.data['permission_code'] ?? '').toString(),
          error.message,
        );
        if (token != null && token.isNotEmpty) {
          return _requestJson(
            method,
            path,
            query: query,
            body: body,
            idempotencyKey: effIdemKey,
            stepUpToken: token,
          );
        }
      }
      throw error;
    }
    return _asMap(_decodeBody(resp.body));
  }

  Future<Map<String, dynamic>> _getJson(
    String path, [
    Map<String, String>? query,
  ]) =>
      _requestJson('GET', path, query: query);

  /// A file of the server (PDF, CSV), as it comes.
  Future<Uint8List> _getBytes(
    String path, {
    Map<String, String>? query,
    bool retryAuth = true,
  }) async {
    final resp = await _client
        .get(_uri(path, query), headers: _headers())
        .timeout(_writeTimeout);
    if (resp.statusCode == 401 && retryAuth && await _tryRefreshAuth()) {
      return _getBytes(path, query: query, retryAuth: false);
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) throw _errorOf(resp);
    return resp.bodyBytes;
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body, {
    String? key,
  }) =>
      _requestJson('POST', path, body: body, idempotencyKey: key);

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
          final pollSec = intOrNull(realtime['poll_interval_seconds']);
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

  /// A bill id is not an order id: 'BILL-12' gives an empty text, never order 12.
  String _orderIdParam(String rawId) {
    if (rawId.startsWith('ORD-')) return rawId.substring(4);
    if (rawId.startsWith('BILL-')) return '';
    return rawId;
  }

  int _orderNumberOf(String rawId) {
    final id = int.tryParse(_orderIdParam(rawId)) ?? 0;
    if (id <= 0) {
      throw const ApiException(
          400, 'This order is not on the server yet. Please try again shortly.');
    }
    return id;
  }

  /// The placeholder for a guest without a name is not a customer name for the server.
  static String? _realName(String? name) {
    final n = (name ?? '').trim();
    return n.isEmpty ||
            n.toLowerCase() == 'walk-in guest' ||
            n.toLowerCase() == 'walk-in'
        ? null
        : n;
  }

  static String? _textOrNull(String? v) =>
      (v ?? '').trim().isEmpty ? null : v!.trim();

  static double _money(num v) => double.parse(v.toStringAsFixed(2));

  static String _dayOf(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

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
    final start = startDate ?? defStart ?? '2020-01-01';
    final end = endDate ?? defEnd ?? _dayOf(DateTime.now());
    final query = <String, String>{
      ..._outletQuery(outletId),
      'filter': filter,
      'startDate': start,
      'endDate': end,
      if (fromTime != null && fromTime.isNotEmpty) 'startTime': fromTime,
      if (toTime != null && toTime.isNotEmpty) 'endTime': toTime,
      if (orderType != null && orderType.isNotEmpty)
        'orderType': switch (orderType.toLowerCase()) {
          'dinein' || 'dine_in' || 'dine-in' => 'dine-in',
          'pickup' || 'takeaway' => 'takeaway',
          final other => other,
        },
      if (paymentMethod != null && paymentMethod.isNotEmpty)
        'paymentMethod': paymentMethod,
    };

    // One card without permission or data must not empty the whole dashboard
    Future<Map<String, dynamic>> optional(
        String path, Map<String, String> q) async {
      try {
        return await _getJson(path, q);
      } on ApiException {
        return const {};
      }
    }

    if (outletId == 0) {
      final metrics = _dataOf(await _getJson(
          endpoints.masterDashboardMetrics, {...query, 'outletId': 'ALL'}));
      return DashboardSnapshot.fromJson({
        'outlet_id': 0,
        'restaurant_name': 'All Outlets',
        'sales_metrics': _salesMap(metrics, metrics['order_types']),
        'payment_methods': _dueOnly(metrics),
      });
    }

    final answer = await _getJson(endpoints.dashboardSummary, query);
    final summary = _dataOf(answer);
    if (summary.containsKey('sales_metrics') ||
        summary.containsKey('salesMetrics')) {
      return DashboardSnapshot.fromJson(answer);
    }

    final oneDay = start == end;
    final results = await Future.wait([
      optional('/api/v1/reports/date-range', query),
      optional(endpoints.modifiedOrdersReport, query),
      optional(endpoints.cancelledKotsReport, query),
      if (oneDay)
        optional('/api/v1/reports/hourly-distribution', {...query, 'date': start}),
    ]);
    final report = _dataOf(results[0]);
    final metrics = report['metrics'] is Map<String, dynamic>
        ? report['metrics'] as Map<String, dynamic>
        : <String, dynamic>{
            'total_revenue': summary['totalRevenue'],
            'total_orders': summary['totalOrders'],
          };

    final payments = _dueOnly(metrics);
    for (final row in _extractList(report, const ['paymentBreakdown'])) {
      final raw = (row['payment_method'] ?? '').toString().toLowerCase();
      if (raw == 'complimentary' || raw == 'due') continue;
      final method = OrderRecord.parsePaymentMethod(raw);
      if (method == PaymentMethodType.due) continue;
      final before = payments[method.name] as Map<String, dynamic>? ?? const {};
      payments[method.name] = <String, dynamic>{
        'amount': (doubleOrNull(before['amount']) ?? 0) +
            (doubleOrNull(row['amount']) ?? 0),
        'count':
            (intOrNull(before['count']) ?? 0) + (intOrNull(row['count']) ?? 0),
      };
    }

    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final hours = oneDay
        ? _extractList(results[3], const ['hours', 'distribution'])
        : const <Map<String, dynamic>>[];
    final trend = hours.isNotEmpty
        ? [
            for (final h in hours)
              if ((intOrNull(h['order_count']) ?? 0) > 0)
                <String, dynamic>{
                  'label': switch (intOrNull(h['hour']) ?? 0) {
                    0 => '12 AM',
                    12 => '12 PM',
                    final x when x < 12 => '$x AM',
                    final x => '${x - 12} PM',
                  },
                  'revenue': h['revenue'],
                  'orders': h['order_count'],
                },
          ]
        : [
            for (final d in _extractList(report, const ['dailyTrend']))
              <String, dynamic>{
                'label': switch (DateTime.tryParse('${d['date']}')) {
                  null => '${d['date']}',
                  final day => '${day.day} ${months[day.month - 1]}',
                },
                'revenue': d['revenue'],
                'orders': d['order_count'],
              },
          ];

    return DashboardSnapshot.fromJson({
      'outlet_id': outletId,
      'restaurant_name': '',
      'floor_status': <String, dynamic>{
        'total_tables': summary['totalTableCount'],
        'occupied_tables': summary['activeTableCount'],
      },
      'sales_metrics': _salesMap(metrics, report['orderTypeBreakdown']),
      'payment_methods': payments,
      'daily_trend': trend,
      'modified_orders': _changesMap(results[1], 'modified_order'),
      'cancelled_kot': _changesMap(results[2], 'kot_cancelled'),
    });
  }

  /// Every order of a period with its bill, payments and items, for the report pages. The server counts whole
  /// business days, so an order of 1 AM belongs to the evening before.
  Future<List<OrderRecord>> fetchReportOrders({
    required int outletId,
    required String startDate,
    required String endDate,
  }) async {
    Future<List<Map<String, dynamic>>> rows(
      String report,
      String key, [
      Map<String, String> more = const {},
    ]) async =>
        _extractList(
          await _getJson('/api/v1/reports/$report', {
            ..._outletQuery(outletId),
            'startDate': startDate,
            'endDate': endDate,
            ...more,
          }),
          [key],
        );
    final [sales, free, cancelled, orders] = await Future.wait([
      rows('bill-details', 'bills'),
      rows('bill-details', 'bills', const {'showComplimentary': 'true'}),
      rows('bill-details', 'bills', const {'showCancelled': 'true'}),
      rows('order-details', 'orders'),
    ]);
    // Only the receipts tell how much of a split bill was cash, and how a due bill was paid later
    bool needsReceipts(Map<String, dynamic> b) => const {'part', 'due'}
        .contains('${b['settlement_payment_method']}'.toLowerCase());
    final receipts = sales.any(needsReceipts)
        ? await rows('receipt-register', 'breakdown')
        : const <Map<String, dynamic>>[];

    final orderOfBill = {
      for (final o in orders)
        if (o['bill_id'] != null) '${o['bill_id']}': o,
    };
    OrderRecord ofBill(Map<String, dynamic> b, {bool isFree = false}) {
      final paid = [
        if (needsReceipts(b))
          for (final r in receipts)
            if (r['bill_number'] == b['bill_number'])
              {'method': r['payment_method'], 'amount': r['amount']},
      ];
      return OrderRecord.fromJson({
        ...?orderOfBill.remove('${b['bill_id']}'),
        ...b,
        'discount_type': null,
        'discount_amount': b['discount_value'],
        'is_complimentary': isFree ? 1 : 0,
        if (paid.isNotEmpty)
          'payment_method': paid.length == 1 ? paid.first['method'] : 'part',
        if (paid.length > 1) 'split_payments': paid,
      });
    }

    return [
      for (final b in sales) ofBill(b),
      for (final b in free) ofBill(b, isFree: true),
      for (final b in cancelled) ofBill(b),
      // What is left has no paid bill; one that was paid outside the period is a sale of that other day
      for (final o in orders)
        if (o['bill_id'] == null ||
            (orderOfBill.containsKey('${o['bill_id']}') &&
                o['bill_status'] != 'settled'))
          OrderRecord.fromJson({
            ...o,
            'total': o['bill_total'],
            'bill_status': '${o['status']}'.toLowerCase() == 'cancelled'
                ? 'cancelled'
                : o['bill_status'] ?? 'open',
            if (o['bill_status'] == 'due') 'status_label': 'Due',
          }),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// Items changed after the bill, or after they were sent to the kitchen ([cancelledKot]).
  Future<List<OrderAuditEvent>> fetchReportChanges({
    required int outletId,
    required String startDate,
    required String endDate,
    required bool cancelledKot,
  }) async {
    final json = await _getJson(
      cancelledKot
          ? endpoints.cancelledKotsReport
          : endpoints.modifiedOrdersReport,
      {..._outletQuery(outletId), 'startDate': startDate, 'endDate': endDate},
    );
    final changes =
        _changesMap(json, cancelledKot ? 'kot_cancelled' : 'modified_order');
    return [
      for (final e in changes['events'] as List<Map<String, dynamic>>)
        OrderAuditEvent.fromJson(e),
    ];
  }

  /// Rows of {name, orders_created, total_revenue}, the best first.
  Future<List<Map<String, dynamic>>> fetchStaffPerformance({
    required int outletId,
    required String startDate,
    required String endDate,
  }) async =>
      _extractList(
        await _getJson('/api/v1/reports/staff-performance', {
          ..._outletQuery(outletId),
          'startDate': startDate,
          'endDate': endDate,
        }),
        const ['staff'],
      );

  Map<String, dynamic> _dueOnly(Map<String, dynamic> metrics) => {
        'due': <String, dynamic>{
          'amount': metrics['total_due'],
          'count': metrics['due_orders_count'],
        },
      };

  /// Sales figures of the reports under the names the dashboard cards read.
  Map<String, dynamic> _salesMap(Map<String, dynamic> m, dynamic types) {
    final out = <String, dynamic>{
      'total_revenue': m['total_revenue'],
      'total_orders': m['total_orders'] ?? m['order_count'],
      'total_discount': m['total_discount'],
      'total_tax': m['total_tax'],
      'complimentary_orders': m['complimentary_orders_count'],
      'complimentary_waived': m['complimentary_waived_amount'],
      'cancelled_orders': m['cancelled_orders_count'],
      'cancelled_amount': m['total_cancelled_amount'],
      'due_revenue': m['total_due'],
      'due_orders': m['due_orders_count'],
    };
    for (final t in types is List ? types : const []) {
      if (t is! Map) continue;
      final raw = (t['order_type'] ?? '').toString().toLowerCase();
      final name = raw.contains('dine')
          ? 'dine_in'
          : (raw.contains('deliver') ? 'delivery' : 'pickup');
      out['${name}_revenue'] = (doubleOrNull(out['${name}_revenue']) ?? 0) +
          (doubleOrNull(t['revenue']) ?? 0);
      out['${name}_orders'] = (intOrNull(out['${name}_orders']) ?? 0) +
          (intOrNull(t['count'] ?? t['order_count']) ?? 0);
    }
    return out;
  }

  /// The changed orders and cancelled KOTs reports as the event list of the dashboard.
  Map<String, dynamic> _changesMap(Map<String, dynamic> json, String type) {
    final data = _dataOf(json);
    final summary = data['summary'] is Map ? data['summary'] as Map : const {};
    final removed = doubleOrNull(summary['amount_removed'])?.abs() ?? 0;
    return {
      'orders_count': summary['orders_count'],
      'changes_count': summary['changes_count'],
      'amount': removed,
      'removed_amount': removed,
      'events': <Map<String, dynamic>>[
        for (final o in _extractList(data, const ['orders']))
          for (final c in (o['modifications'] as List?) ?? const [])
            if (c is Map)
              <String, dynamic>{
                'order_ref': 'ORD-${o['order_id']}',
                'bill_number': o['bill_number'] ?? o['order_number'],
                'table_name': o['table_number'] ?? o['order_type'],
                'event_type': type,
                'item_name': c['item_name'],
                'old_qty': c['old_quantity'],
                'new_qty': c['new_quantity'],
                'unit_price': c['price'],
                'removed_amount': -(doubleOrNull(c['amount_impact']) ?? 0),
                'reason': c['reason'],
                'changed_by': c['modified_by_name'],
                'created_at': c['modified_at'],
              },
      ],
    };
  }

  // ── Orders of the lists ──

  Future<List<Map<String, dynamic>>>? _staffTablesInFlight;

  /// Tables with their running orders; the table list and the order list ask for it together, so it is loaded once.
  Future<List<Map<String, dynamic>>> _staffTables(int outletId) =>
      _staffTablesInFlight ??=
          _getJson('/api/v1/orders/staff/tables', _outletQuery(outletId))
              .then((json) => _extractList(json, const ['tables']))
              .whenComplete(() => _staffTablesInFlight = null);

  /// Kitchen tickets of the current business day, as last loaded by [fetchOrders].
  List<KitchenKot> kitchenKots = const [];

  List<OrderRecord> _closedOrders = const [];
  String _closedKey = '';
  DateTime _closedAt = DateTime(2000);
  List<OrderRecord> _recentOrders = const [];
  String _recentKey = '';
  DateTime _recentAt = DateTime(2000);
  bool _isLiveRestroServer = false;

  /// Running orders from the tables, today's takeaway and delivery, paid bills and dues.
  /// Paid bills and dues change less often: they are loaded again when [refreshClosed] is set, for other dates, or
  /// after a minute, as the server takes 500 requests a minute from one internet connection.
  /// `/api/v1/orders/recent/today` is slow on live (~4s), so fast timer polls reuse it for 20s and always fetch
  /// tables + kitchen display in parallel instead of waiting behind it.
  Future<List<OrderRecord>> fetchOrders({
    required int outletId,
    String? startDate,
    String? endDate,
    bool refreshClosed = true,
  }) async {
    final query = _outletQuery(outletId);
    final recentKey = '$outletId';
    final now = DateTime.now();
    final needRecent = refreshClosed ||
        !_isLiveRestroServer ||
        recentKey != _recentKey ||
        now.difference(_recentAt).inSeconds >= 20;

    Future<Map<String, dynamic>?> fetchRecent() async {
      try {
        return await _getJson('/api/v1/orders/recent/today', query);
      } on ApiException catch (e) {
        if (e.statusCode == 403) {
          return const {'success': true};
        } else if (e.statusCode != 404) {
          rethrow;
        }
        return null;
      }
    }

    if (!_isLiveRestroServer) {
      final probe = await fetchRecent();
      if (probe == null || probe['success'] == null) {
        // Not a LiveRestro server: one list with everything. (There, this address is the full history: never used.)
        final json = await _getJson(endpoints.orders, query);
        return _extractList(json, const ['orders', 'bills', 'items'])
            .map(OrderRecord.fromJson)
            .toList();
      }
      _isLiveRestroServer = true;
      _recentOrders = _extractList(probe, const ['orders'])
          .map(OrderRecord.fromJson)
          .where((r) => r.id.isNotEmpty)
          .toList();
      _recentKey = recentKey;
      _recentAt = DateTime.now();
    }

    Future<List<Map<String, dynamic>>> rows(
      String path,
      Map<String, String> q,
      List<String> keys,
    ) async {
      try {
        return _extractList(await _getJson(path, q), keys);
      } on ApiException {
        return const []; // no permission for this list
      }
    }

    final results = await Future.wait([
      _staffTables(outletId)
          .onError<ApiException>((_, __) => const <Map<String, dynamic>>[]),
      rows(endpoints.kitchenDisplay, query, const ['kots']),
      if (needRecent && _recentKey != recentKey || (needRecent && now.difference(_recentAt).inSeconds >= 2))
        fetchRecent()
      else
        Future<Map<String, dynamic>?>.value(null),
    ]);
    final tables = results[0] as List<Map<String, dynamic>>;
    final kots = results[1] as List<Map<String, dynamic>>;
    final recentJson = results[2] as Map<String, dynamic>?;
    if (recentJson != null && recentJson['success'] != null) {
      _recentOrders = _extractList(recentJson, const ['orders'])
          .map(OrderRecord.fromJson)
          .where((r) => r.id.isNotEmpty)
          .toList();
      _recentKey = recentKey;
      _recentAt = DateTime.now();
    }

    final closedKey = '$outletId|$startDate|$endDate';
    if (refreshClosed ||
        closedKey != _closedKey ||
        DateTime.now().difference(_closedAt).inSeconds >= 60) {
      final [settled, dues] = await Future.wait([
        rows(
          endpoints.settledBillsToday,
          {
            ...query,
            'limit': '500',
            if (startDate != null) 'startDate': startDate,
            if (endDate != null) 'endDate': endDate,
          },
          const ['bills'],
        ),
        rows('/api/v1/customers/due-payments', query, const ['customers']),
      ]);
      _closedOrders = [
        for (final row in settled)
          OrderRecord.fromJson({...row, 'bill_status': 'settled'}),
        for (final row in dues)
          OrderRecord.fromJson({
            ...row,
            'bill_status': 'due',
            'payment_method': 'due',
            'total': row['amount_due'] ?? row['total'],
          }),
      ];
      _closedKey = closedKey;
      _closedAt = DateTime.now();
    }

    final byId = <String, OrderRecord>{};
    for (final t in tables) {
      if (intOrNull(t['order_id']) == null || t['merged_into_table_id'] != null) {
        continue;
      }
      final rec = OrderRecord.fromJson(_orderOfTable(t));
      byId[rec.id] = rec;
    }
    for (final rec in _recentOrders) {
      byId.putIfAbsent(rec.id, () => rec);
    }
    for (final rec in _closedOrders) {
      if (rec.id.isNotEmpty) byId[rec.id] = rec;
    }
    _addKitchen(byId, kots);
    return byId.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// What the running order of a table comes to (its `order_total` is at menu prices, without discount and tax);
  /// null when it has no items.
  ({double subtotal, double discount, double tax, double service, double total})?
      _amountsOfTable(Map<String, dynamic> t) {
    final items = doubleOrNull(t['order_total']) ?? 0;
    if (items <= 0) return null;
    final rules = taxRules();
    final base = rules.baseOf(items);
    final typed = doubleOrNull(t['discount_amount']) ?? 0;
    // More than 100 percent can only be rupees saved with the wrong type
    final discount = t['discount_type'] == 'percentage' && typed <= 100
        ? base * typed / 100
        : typed;
    final loyalty = intOrNull(t['bill_id']) == null
        ? 0.0
        : doubleOrNull(t['loyalty_discount']) ?? 0;
    final bogo = rules.baseOf(doubleOrNull(t['bogo_discount']) ?? 0);
    return rules.amounts(base, discount: discount + loyalty + bogo);
  }

  /// The running order of a row of the table list.
  Map<String, dynamic> _orderOfTable(Map<String, dynamic> t) {
    final bill = _amountsOfTable(t);
    final total = bill?.total ?? doubleOrNull(t['running_bill']);
    final bogo = bill == null
        ? 0.0
        : taxRules()
            .baseOf(doubleOrNull(t['bogo_discount']) ?? 0)
            .clamp(0.0, bill.discount);
    return {
      'order_id': t['order_id'],
      'bill_id': t['bill_id'],
      'table_id': t['id'],
      'table_name': t['table_number'],
      'order_type': 'dine-in',
      'order_status': t['order_status'],
      'status': 'open',
      'total_amount': total ?? 0,
      if (bill == null) ...{
        'discount_type': t['discount_type'],
        'discount_amount': t['discount_amount'],
        'cgst': t['cgst'],
        'sgst': t['sgst'],
      } else ...{
        'subtotal': bill.subtotal,
        'discount_amount': bill.discount - bogo,
        'promotion_discount': bogo,
        'tax': bill.tax,
      },
      'promotion_ids': _offerIds(t),
      'created_at': t['order_created_at'],
      'split_payments': _shares(t['bill_split'], total ?? 0),
    };
  }

  /// The BOGO offers saved on a row of an order or its bill.
  List<int> _offerIds(Map<String, dynamic> row) {
    final onBill = row['bill_bogo_offers'];
    final list = onBill is List && onBill.isNotEmpty
        ? [for (final o in onBill) o is Map ? o['id'] : o]
        : '${row['applied_promotion_ids'] ?? row['applied_promotion_id'] ?? ''}'
            .split(',');
    return list.map(intOrNull).nonNulls.where((id) => id > 0).toList();
  }

  /// Saved shares of a bill; a share without an amount is an equal part of what is left.
  List<Map<String, dynamic>> _shares(dynamic raw, double total) {
    dynamic list = raw;
    if (raw is String) {
      try {
        list = jsonDecode(raw);
      } catch (_) {}
    }
    if (list is! List) return const [];
    final shares = list.whereType<Map>().toList();
    final typed = shares.fold<double>(
        0, (s, e) => s + (doubleOrNull(e['amount']) ?? 0));
    final open = shares.where((e) => e['amount'] == null).length;
    final each = open == 0 ? 0.0 : (total - typed).clamp(0, total) / open;
    return [
      for (final e in shares)
        {
          'amount': _money(doubleOrNull(e['amount']) ?? each),
          'method': (e['method'] ?? 'Cash').toString(),
        },
    ];
  }

  /// One OrderRecord per active/recent KOT from GET /api/v1/kitchen/display so
  /// multi-KOT orders show BOTH pending (New Orders) and preparing (Cooking) tickets.
  List<OrderRecord> kitchenTickets = const [];

  /// Puts the kitchen tickets on their orders: an order is as far as its slowest ticket.
  void _addKitchen(
    Map<String, OrderRecord> byId,
    List<Map<String, dynamic>> kots,
  ) {
    final all = <KitchenKot>[];
    final perKotTickets = <OrderRecord>[];
    final byOrder = <int, List<Map<String, dynamic>>>{};
    for (final k in kots) {
      final kotId = intOrNull(k['kot_id'] ?? k['id']);
      final orderId = intOrNull(k['order_id']);
      final raw = (k['status'] ?? '').toString().toLowerCase();
      if (kotId == null || orderId == null || raw == 'cancelled') continue;
      final st = _kotStatus(raw);
      all.add((kotId: kotId, orderId: orderId, status: st));
      (byOrder[orderId] ??= []).add(k);

      final itemsList = [
        for (final i in _extractList(k, const ['items']))
          OrderLineItem.fromJson(i),
      ];
      final parentOrder = byId['ORD-$orderId'];
      perKotTickets.add(
        (parentOrder ??
                OrderRecord.fromJson({
                  'order_id': orderId,
                  'order_number': k['order_number'],
                  'table_id': k['table_id'],
                  'table_name': k['table_name'],
                  'order_type': k['order_type'],
                  'customer_name': k['customer_name'],
                  'customer_phone': k['customer_phone'],
                  'status': 'open',
                  'created_at': k['created_at'],
                }))
            .copyWith(
          kitchenStatus: st,
          kotNumber: (k['kot_number'] ?? '').toString(),
          kotItems: itemsList,
          itemsCount: itemsList.fold<int>(0, (s, i) => s + i.quantity),
          dailyTokenNumber: intOrNull(k['token_number']),
          isKotSent: true,
        ),
      );
    }
    kitchenKots = all;
    kitchenTickets = perKotTickets;

    byOrder.forEach((orderId, tickets) {
      KitchenStatus statusOf(Map<String, dynamic> k) =>
          _kotStatus((k['status'] ?? '').toString().toLowerCase());
      List<OrderLineItem> itemsOf(Iterable<Map<String, dynamic>> list) => [
            for (final k in list)
              for (final i in _extractList(k, const ['items']))
                OrderLineItem.fromJson(i),
          ];
      final slowest = tickets
          .map(statusOf)
          .reduce((a, b) => a.index <= b.index ? a : b);
      final current = tickets.where((k) => statusOf(k) == slowest).toList();
      final id = 'ORD-$orderId';
      final known = byId[id];
      if (known == null && slowest == KitchenStatus.completed) return;
      final first = tickets.first;
      final order = known ??
          OrderRecord.fromJson({
            'order_id': orderId,
            'order_number': first['order_number'],
            'table_id': first['table_id'],
            'table_name': first['table_name'],
            'order_type': first['order_type'],
            'customer_name': first['customer_name'],
            'customer_phone': first['customer_phone'],
            'status': 'open',
            'created_at': first['created_at'],
          });
      byId[id] = order.copyWith(
        kitchenStatus: slowest,
        kotNumber: (current.last['kot_number'] ?? '').toString(),
        kotItems: itemsOf(current),
        itemsCount: order.itemsCount > 0
            ? null
            : itemsOf(tickets).fold<int>(0, (s, i) => s + i.quantity),
        dailyTokenNumber: intOrNull(current.last['token_number']),
        isKotSent: true,
      );
    });
  }

  static KitchenStatus _kotStatus(String raw) => raw == 'bumped'
      ? KitchenStatus.completed
      : OrderRecord.parseKitchenStatus(raw);

  Future<List<OutletOption>> fetchOutlets() async {
    final json = await _getJson(endpoints.outlets);
    final list = _extractList(json, const ['outlets', 'restaurants']);
    return list.map(OutletOption.fromJson).toList();
  }

  /// Unit of each dish sold by weight ('kg'), by item id; an order line of one is sent as one unit of weight.
  final Map<int, String> _weightUnits = {};

  /// The order screen's menu: dishes that can be ordered now, with their sizes and add-ons, and the fixed combos.
  Future<List<MenuItemOption>> fetchMenu({required int outletId}) async {
    final query = _outletQuery(outletId);
    Map<String, dynamic> json = const {};
    // Only for the order of the categories: without it the menu still loads
    final order = _getJson('/api/v1/orders/staff/menu/categories', query)
        .catchError((_) => <String, dynamic>{});
    try {
      json = await _getJson('/api/v1/orders/staff/menu/items', query);
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow;
    }
    var rows = _byCategory(_extractList(json, const ['items']), await order);
    var categories = const <int, String>{};
    if (json['success'] == null) {
      final results = await Future.wait([
        _getJson(endpoints.menuItems, query),
        _getJson(endpoints.menuCategories, query)
            .catchError((_) => <String, dynamic>{}),
      ]);
      rows = _extractList(results[0], const ['items', 'menu_items']);
      categories = _categoryNames(results[1]);
    }
    final items = rows
        .where((raw) => raw['is_available'] != 0 && raw['is_available'] != false)
        .map((raw) => MenuItemOption.fromJson(raw, categoryLookup: categories))
        .where((m) => m.price > 0)
        .toList();
    for (final raw in rows) {
      final id = intOrNull(raw['ItemID'] ?? raw['id']);
      if (id != null && intOrNull(raw['is_weight_based']) == 1) {
        _weightUnits[id] = (raw['unit_type'] ?? 'kg').toString();
      }
    }
    final combos = await _combosAsItems(outletId);
    return [
      ...items,
      // shortcut: combos with choices are left out, add them when the app has a screen to pick the choices
      ...combos.where((c) => c.isAvailable && c.pricingMode != 'dynamic'),
    ];
  }

  /// Categories and dishes in the order the owner gave them, for the "Change order" window.
  Future<
      ({
        List<Map<String, dynamic>> categories,
        List<Map<String, dynamic>> dishes,
      })> fetchMenuOrder() async {
    final results = await Future.wait([
      _getJson('/api/v1/admin/menu/categories'),
      _getJson('/api/v1/admin/menu/items'),
    ]);
    return (
      categories: _extractList(results[0], const ['categories']),
      dishes: _extractList(results[1], const ['items']),
    );
  }

  /// Gives the rows their place in the list; only what moved is sent.
  Future<void> saveMenuOrder(
    List<Map<String, dynamic>> rows, {
    required bool areCategories,
  }) async {
    final path = '/api/v1/admin/menu/${areCategories ? 'categories' : 'items'}';
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (intOrNull(row['display_order']) == i) continue;
      await _putJson('$path/${row['id']}', {
        // The server empties what a category is saved without
        if (areCategories) ...{
          'category_name': row['category_name'],
          'category_description': row['category_description'],
        },
        'display_order': i,
      });
      row['display_order'] = i;
    }
  }

  /// [rows] grouped by category, the categories in the owner's order; unknown ones last.
  List<Map<String, dynamic>> _byCategory(
      List<Map<String, dynamic>> rows, Map<String, dynamic> categories) {
    final place = <int?, int>{};
    for (final c in _extractList(categories, const ['categories'])) {
      place[intOrNull(c['category_id'] ?? c['id'])] = place.length;
    }
    final groups = <int, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      (groups[place[intOrNull(r['category_id'])] ?? place.length] ??= [])
          .add(r);
    }
    return [
      for (final g in groups.keys.toList()..sort()) ...groups[g]!,
    ];
  }

  Map<int, String> _categoryNames(Map<String, dynamic> json) => {
        for (final cat in _extractList(json, const ['categories']))
          if (intOrNull(cat['category_id'] ?? cat['id']) != null)
            intOrNull(cat['category_id'] ?? cat['id'])!:
                (cat['category_name'] ?? cat['name'] ?? '').toString(),
      };

  /// Combos have their own table on the server; in the app they are dishes with a negative id.
  Future<List<MenuItemOption>> _combosAsItems(int outletId) async {
    try {
      return [
        for (final c in await fetchCombos(outletId: outletId))
          if (intOrNull(c['id'] ?? c['combo_id']) != null)
            MenuItemOption(
              id: -intOrNull(c['id'] ?? c['combo_id'])!,
              name: (c['combo_name'] ?? 'Combo').toString(),
              price: doubleOrNull(c['base_price']) ?? 0,
              isVeg: c['is_veg'] != 0 && c['is_veg'] != false,
              category: 'Combos',
              itemCode: 'CMB-${c['id'] ?? c['combo_id']}',
              isAvailable: c['is_available'] != 0 && c['is_available'] != false,
              description: (c['combo_description'] ?? '').toString(),
              displayOrder: intOrNull(c['display_order']) ?? 0,
              pricingMode: (c['combo_type'] ?? 'fixed').toString(),
            ),
      ];
    } on ApiException {
      return const [];
    }
  }

  /// Add-ons of a dish with sizes; the menu itself only has those of dishes without sizes.
  Future<List<MenuAddonOption>> fetchItemAddons(int itemId) async {
    final json = await _getJson('/api/v1/menu/items/$itemId/addons');
    return _extractList(json, const ['addons'])
        .map(MenuAddonOption.fromJson)
        .toList();
  }

  Future<List<TableOption>> fetchTables({required int outletId}) async {
    List<Map<String, dynamic>>? rows;
    try {
      rows = await _staffTables(outletId);
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow;
    }
    if (rows != null && rows.isNotEmpty) {
      return rows
          .where((raw) =>
              (raw['table_status'] ?? raw['status'] ?? '')
                  .toString()
                  .trim()
                  .toLowerCase() !=
              'maintenance')
          .map((raw) {
            final total = _amountsOfTable(raw)?.total;
            return TableOption.fromJson(
              total == null
                  ? raw
                  : {...raw, 'order_total': total, 'running_bill': total},
              fromStaffTables: true,
            );
          })
          .toList()
        ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
    }
    if (baseUrl.toLowerCase().contains('liverestro.com')) return const [];

    // A test or custom server with the simple routes
    final query = _outletQuery(outletId);
    final results = await Future.wait([
      _getJson(endpoints.tables, query),
      _getJson(endpoints.zones, query).catchError((_) => <String, dynamic>{}),
    ]);
    final zoneLookup = <int, String>{
      for (final z in _extractList(results[1], const ['zones']))
        if (intOrNull(z['id'] ?? z['zone_id']) != null)
          intOrNull(z['id'] ?? z['zone_id'])!:
              (z['zone_name'] ?? z['name'] ?? '').toString(),
    };
    return _extractList(results[0], const ['tables'])
        .map((raw) => TableOption.fromJson(raw, zoneLookup: zoneLookup))
        .toList();
  }

  Future<List<QrOrder>> fetchQrOrders({required int outletId}) async {
    final json = await _getJson(endpoints.qrOrdersPending, _outletQuery(outletId));
    final list = _extractList(json, const ['qr_orders', 'orders']);
    return list.map(QrOrder.fromJson).toList();
  }

  /// The running order of a table with its items, or null when the table has none.
  Future<OrderRecord?> fetchTableOrder(int tableId, {String? tableName}) async {
    if (tableId <= 0) return null;
    try {
      final data = _dataOf(await _getJson('/api/v1/orders/table/$tableId'));
      final order = data['order'] is Map ? data['order'] as Map : data;
      final orderId = intOrNull(order['order_id']);
      // This answer leaves the items out once a KOT or bill is printed: the order itself has them
      return orderId == null
          ? null
          : await fetchOrderById('ORD-$orderId', tableName: tableName);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Exact `pos.liverestro.com` bill search endpoint: GET /api/v1/orders/search/by-number/:number
  Future<Map<String, dynamic>?> searchOrderByNumber(String orderNumber) async {
    final cleaned = orderNumber.trim();
    if (cleaned.isEmpty) return null;
    try {
      final res = await _getJson(
        '/api/v1/orders/search/by-number/${Uri.encodeComponent(cleaned)}',
      );
      final data = _dataOf(res);
      if (data['order'] is Map) {
        return {
          'order': Map<String, dynamic>.from(data['order'] as Map),
          'items': _extractList(data, const ['items']),
        };
      }
      return null;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// An order with its items, kitchen tickets and bill; null when there is no such order.
  Future<OrderRecord?> fetchOrderById(String orderId, {String? tableName}) async {
    final id = int.tryParse(_orderIdParam(orderId)) ?? 0;
    if (id <= 0) return null;
    final Map<String, dynamic> data;
    try {
      data = _dataOf(await _getJson('/api/v1/orders/$id'));
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
    final order = Map<String, dynamic>.from(
        data['order'] is Map ? data['order'] as Map : data);
    final items = _extractList(data, const ['items'])
        .where((i) => i['status'] != 'cancelled')
        .toList();
    final tableId = intOrNull(order['table_id']) ?? 0;

    // The tickets of the order, first one first, with the lines as the order has them (sizes, add-ons, notes)
    var kots = <Map<String, dynamic>>[];
    if (tableId > 0) {
      try {
        final byRow = {
          for (final i in items) intOrNull(i['order_item_id']): i,
        };
        kots = [
          for (final k in _extractList(
              await _getJson('/api/v1/kots/table/$tableId'), const ['orders']))
            if (intOrNull(k['order_id']) == id)
              {
                ...k,
                'items': [
                  for (final i in _extractList(k, const ['items']))
                    if (byRow[intOrNull(i['order_item_id'])] != null)
                      byRow[intOrNull(i['order_item_id'])]!,
                ],
              },
        ].reversed.where((k) => (k['items'] as List).isNotEmpty).toList();
      } on ApiException {
        // The order is still right without its tickets
      }
    }

    final hasBill = intOrNull(order['bill_id']) != null;
    final offers = _offerIds(order);
    var offerOff = 0.0;
    if (!hasBill && offers.isNotEmpty) {
      // Until there is a bill the server prices the offers apart from the order
      try {
        final promo = _dataOf(
            await _getJson('/api/v1/orders/$id/promotion'))['promotion'];
        offerOff = taxRules()
            .baseOf(promo is Map ? doubleOrNull(promo['discount']) ?? 0 : 0);
      } on ApiException {
        // The order is still right without the amount of its offer
      }
    }
    final json = <String, dynamic>{
      ...order,
      'items': items,
      'kots': kots,
      'bill_status': order['bill_status'] ?? order['status'],
      'discount_amount': order['discount'] ?? order['discount_amount'],
      'promotion_ids': offers,
      'promotion_discount': hasBill ? order['bill_promotion_discount'] : offerOff,
      if (tableName != null) 'table_name': tableName,
    };
    if (hasBill) {
      json
        ..remove('tax')
        ..addAll({
          'subtotal': order['bill_subtotal'],
          'cgst': order['bill_cgst'],
          'sgst': order['bill_sgst'],
          'total': order['bill_total'],
        });
    }
    final rec = OrderRecord.fromJson(json);
    if (rec.id.isEmpty) return null;
    final itemsTotal = rec.items.fold<double>(0, (s, i) => s + i.lineTotal);
    if (hasBill || itemsTotal <= 0) return rec;
    // Before there is a bill the server adds the tax also to prices that have it, and does not know the discount
    final rules = taxRules();
    final typed = doubleOrNull(json['discount_amount']) ?? 0;
    final base = rules.baseOf(itemsTotal);
    final bill = rules.amounts(
      base,
      discount: offerOff +
          (json['discount_type'] == 'percentage' && typed <= 100
              ? base * typed / 100
              : typed),
    );
    return rec.copyWith(
      subtotal: bill.subtotal,
      discount: bill.discount,
      tax: bill.tax,
      serverTotal: bill.total,
    );
  }

  /// A line as the server takes it: `price` is one unit without its add-ons, which go in `selected_addons`.
  Map<String, dynamic> _itemPayload(OrderLineItem i) {
    final id = i.itemId ?? 0;
    final note = i.specialInstructions.trim();
    final addonLabels = [for (final a in i.addons) '${a['addon_name']} (+'];
    final modifications = i.modifications
        .where((m) => !addonLabels.any(m.startsWith))
        .toList();
    return {
      if (id > 0) 'item_id': id,
      if (id < 0) ...{'is_combo': 1, 'combo_id': -id},
      if (id == 0) 'is_custom': 1,
      'name': i.name,
      'quantity': i.quantity,
      'price': _money(i.unitPrice - i.addonsPrice),
      if (i.variantId != null) 'variant_id': i.variantId,
      if (_weightUnits[id] != null) ...{
        'quantity_value': 1,
        'unit_type': _weightUnits[id],
      },
      if (i.addons.isNotEmpty) 'selected_addons': i.addons,
      if (modifications.isNotEmpty) 'modifications': modifications,
      if (note.isNotEmpty) 'notes': note,
    };
  }

  Future<void> updateStaffTableStatus({
    required int tableId,
    required String status,
  }) async {
    if (tableId <= 0) return;
    await _putJson('/api/v1/orders/staff/table/$tableId', {'status': status});
  }

  Future<void> updateOrderPeopleCount({
    required String orderId,
    required int guestCount,
  }) async {
    final orderParam = _orderIdParam(orderId);
    if (int.tryParse(orderParam) == null) return;
    await _putJson('/api/v1/orders/$orderParam/people-count', {
      'guest_count': guestCount.clamp(0, 500),
    });
  }

  /// Paid QR orders that were rejected or cancelled: the money still has to be sent back by hand.
  Future<List<Map<String, dynamic>>> fetchRefundsDue() async =>
      _extractList(await _getJson('/api/v1/orders/qr/refunds-due'), const []);

  Future<void> markQrRefunded(int orderId) async {
    try {
      await _postJson('/api/v1/orders/$orderId/qr/refunded', const {});
    } on ApiException catch (e) {
      if (e.code != 'NOTHING_DUE') rethrow; // another screen marked it already
    }
  }

  /// Takes money for a due bill; it stays due until all of it is paid.
  Future<void> recordDuePayment(
    int billId,
    double amount,
    PaymentMethodType method, {
    String? key,
  }) =>
      _postJson(
        '/api/v1/customers/$billId/record-payment',
        {'amount': _money(amount), 'payment_method': method.name},
        key: key,
      );

  /// Makes a new order with the same dishes on the same table; it is not in the kitchen yet.
  Future<int> repeatOrder(int orderId, {String? key}) async {
    final data = _dataOf(await _postJson(
        '/api/v1/orders/$orderId/repeat', const {},
        key: key));
    return intOrNull(data['new_order_id']) ?? 0;
  }

  /// [status]: preparing, ready or served.
  Future<void> setDishStatus(int orderItemId, String status) =>
      _requestJson('PATCH', '/api/v1/orders/item/$orderItemId',
          body: {'status': status});

  /// Saves the BOGO offers of an open order; an empty list takes them off. They cannot go with another discount.
  Future<void> saveOrderPromotion(int orderId, List<int> ids) =>
      _putJson('/api/v1/orders/$orderId/promotion', {'promotion_ids': ids});

  Future<Map<String, dynamic>> fetchWhatsAppStatus() async {
    return _getJson('/api/v1/whatsapp/status');
  }

  /// Runs a step after the order itself is safe on the server: a refusal is told, not thrown, so that the order is
  /// not sent a second time.
  Future<void> _afterSaving(String what, Future<void> Function() step) async {
    try {
      await step();
    } on ApiException catch (e) {
      lastWarning = '$what: ${e.message}';
    }
  }

  /// Makes the bill of an order, or brings it in line with the order. What is not sent counts as none on the server,
  /// so the discount always goes along. Nothing is printed here: the app's printer setting decides that.
  Future<Map<String, dynamic>> generateBill({
    required int orderId,
    double discountAmount = 0,
    bool isComplimentary = false,
    String? customerName,
    String? customerPhone,
    List<int>? promotionIds,
    String? key,
  }) async {
    final json = await _postJson(
      endpoints.resolve(endpoints.billGenerate, {'orderId': '$orderId'}),
      {
        // Left out: the offers stay as they are saved
        if (promotionIds != null) 'promotion_ids': promotionIds,
        'discount_type': discountAmount > 0 ? 'flat' : null,
        'discount_amount': _money(discountAmount),
        'is_complimentary': isComplimentary ? 1 : 0,
        if (_realName(customerName) != null)
          'customer_name': _realName(customerName),
        if (_textOrNull(customerPhone) != null)
          'customer_phone': _textOrNull(customerPhone),
      },
      key: key,
    );
    final data = _dataOf(json);
    return data['bill'] is Map<String, dynamic>
        ? data['bill'] as Map<String, dynamic>
        : data;
  }

  /// Shares of a split bill as the server spells them; other words would be saved as Cash.
  List<Map<String, dynamic>> _sharesPayload(List<Map<String, dynamic>> splits) =>
      [
        for (final s in splits)
          {
            'amount': _money(doubleOrNull(s['amount']) ?? 0),
            'method': switch ((s['method'] ?? '').toString().toLowerCase()) {
              'cash' => 'Cash',
              'card' => 'Card',
              'cheque' => 'Cheque',
              final m when m.startsWith('upi') => 'UPI',
              _ => 'Other',
            },
          },
      ];

  Future<void> saveBillSplit(
          int orderId, List<Map<String, dynamic>> splits) async =>
      _putJson('/api/v1/orders/$orderId/bill-split', {
        'shares': splits.length < 2 ? null : _sharesPayload(splits),
      });

  /// The order as the server has it now; null when it could not be loaded, as the order itself is saved.
  Future<OrderRecord?> _savedOrder(int orderId, String? tableName) async {
    try {
      return await fetchOrderById('ORD-$orderId', tableName: tableName);
    } catch (_) {
      return null;
    }
  }

  /// Saves a new order; with [key] a repeat after a lost connection does not make a second one.
  /// Throws only when the order itself was refused; later steps that failed are in [lastWarning].
  Future<OrderRecord> createOrder({
    required int outletId,
    required String tableName,
    int? tableId,
    required String customerName,
    String? customerPhone,
    String? customerAddress,
    required OrderType orderType,
    required List<OrderLineItem> items,
    double discountAmount = 0,
    List<int>? promotionIds,
    double promotionDiscount = 0,
    bool isComplimentary = false,
    int guestCount = 1,
    String action = 'kot',
    PaymentMethodType? paymentMethod,
    List<Map<String, dynamic>> splitPayments = const [],
    String? key,
  }) async {
    lastWarning = null;
    final isDue = paymentMethod == PaymentMethodType.due && !isComplimentary;
    if (isDue && _realName(customerName) == null) throw _dueNeedsName;
    final requestKey = key ?? newRequestKey();
    final payloadItems = items.map(_itemPayload).toList();
    final paysNow = orderType != OrderType.dineIn &&
        (action == 'save_print' || action == 'ebill') &&
        !isDue;

    if (paysNow) {
      // One call makes the order, its KOT and its bill, and settles it. It knows no offers: they go in as a discount
      discountAmount += promotionDiscount;
      final isPart = splitPayments.length > 1 && !isComplimentary;
      final json = await _postJson(
        '/api/v1/orders/saveprint/takeaway',
        {
          'order_type':
              orderType == OrderType.delivery ? 'delivery' : 'takeaway',
          'customer_name': _realName(customerName),
          'customer_phone': _textOrNull(customerPhone),
          'customer_address': _textOrNull(customerAddress),
          'payment_method': isComplimentary
              ? 'complimentary'
              : (isPart
                  ? 'part'
                  : (paymentMethod ?? PaymentMethodType.cash).name),
          if (isPart)
            'split_payments': [
              for (final s in _sharesPayload(splitPayments))
                {...s, 'method': (s['method'] as String).toLowerCase()},
            ],
          if (isComplimentary) 'waived_off_reason': 'Complimentary Order',
          'discount_type': discountAmount > 0 ? 'flat' : null,
          // This call alone takes the discount off the menu prices, before it takes the GST out of them
          'discount_amount': _money(taxRules().atMenuPrices(discountAmount)),
          'skip_printing': action == 'ebill',
          'items': payloadItems,
        },
        key: requestKey,
      );
      final data = _dataOf(json);
      final orderId = intOrNull(data['order_id'] ?? data['orderId']) ?? 0;
      if (action == 'save_print') {
        try {
          await printKot(orderId);
        } on ApiException {
          // No kitchen printer: the ticket is on the kitchen display
        }
      }
      if (data['auto_settled'] == true &&
          !isComplimentary &&
          _textOrNull(customerPhone) != null) {
        try {
          await _postJson('/api/v1/loyalty/earn', {
            'phone': _textOrNull(customerPhone),
            'order_amount': data['total'],
            'order_id': orderId,
          });
        } on ApiException {
          // No loyalty program, or not a member
        }
      }
      if (data['auto_settled'] == false) {
        lastWarning =
            'The order is saved and its bill is open: your role may not settle bills';
      }
      return await _savedOrder(orderId, tableName) ?? OrderRecord.fromJson({
        ...data,
        'order_id': orderId,
        'order_type': orderType.name,
        'customer_name': customerName,
        'customer_phone': customerPhone,
        'items': items.map((i) => i.toJson()).toList(),
      });
    }

    final json = await _postJson(
      endpoints.orders,
      {
        'order_type': switch (orderType) {
          OrderType.dineIn => 'dine-in',
          OrderType.pickup => 'takeaway',
          OrderType.delivery => 'delivery',
        },
        'table_id': tableId,
        'customer_name': _realName(customerName),
        'customer_phone': _textOrNull(customerPhone),
        'delivery_address': _textOrNull(customerAddress),
        'guest_count': guestCount,
        'guest_count_entered': guestCount > 1,
        'discount_amount': discountAmount,
        'action': action,
        'items': payloadItems,
      },
      key: requestKey,
    );
    final data = _dataOf(json);
    final orderId = intOrNull(data['orderId'] ?? data['order_id']) ?? 0;
    if (orderId <= 0) {
      return OrderRecord.fromJson(
          json['order'] is Map<String, dynamic> ? json['order'] : data);
    }

    final postSave = <Future<void>>[
      if (action == 'kot' || action == 'kot_print' || paymentMethod != null)
        _afterSaving(
          'Not sent to the kitchen',
          () => _postJson(
            '/api/v1/orders/$orderId/submit-kot',
            const {'items': [], 'print': false},
            key: '$requestKey-kot',
          ),
        ),
      if (splitPayments.length > 1)
        _afterSaving(
            'Split not saved', () => saveBillSplit(orderId, splitPayments)),
      if (action != 'save_print' && action != 'ebill' && discountAmount > 0)
        _afterSaving('Discount not saved',
            () => saveOrderDiscount(orderId, discountAmount)),
      if (action != 'save_print' &&
          action != 'ebill' &&
          (promotionIds ?? const []).isNotEmpty)
        _afterSaving('BOGO offer not saved',
            () => saveOrderPromotion(orderId, promotionIds!)),
    ];
    if (postSave.isNotEmpty) {
      await Future.wait(postSave);
    }
    if (action == 'save_print' || action == 'ebill') {
      await _afterSaving('Bill not made', () async {
        await generateBill(
          orderId: orderId,
          discountAmount: discountAmount,
          isComplimentary: isComplimentary,
          customerName: customerName,
          customerPhone: customerPhone,
          promotionIds: promotionIds,
          key: '$requestKey-bill',
        );
        if (isDue) {
          await settleBill(
            id: 'ORD-$orderId',
            paymentMethod: PaymentMethodType.due,
            discountAmount: discountAmount,
            customerName: customerName,
            customerPhone: customerPhone,
          );
        } else {
          await _afterBill(orderId, tableId, isComplimentary: isComplimentary);
        }
      });
    }
    return await _savedOrder(orderId, tableName) ?? OrderRecord.fromJson({
      ...data,
      'order_id': orderId,
      'table_id': tableId,
      'table_name': tableName,
      'order_type': orderType.name,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'items': items.map((i) => i.toJson()).toList(),
    });
  }

  /// A free bill is closed at once; for any other the table waits for its payment.
  Future<void> _afterBill(
    int orderId,
    int? tableId, {
    required bool isComplimentary,
  }) async {
    if (isComplimentary) {
      await settleBill(
        id: 'ORD-$orderId',
        paymentMethod: PaymentMethodType.cash,
        isComplimentary: true,
      );
    } else if (tableId != null && tableId > 0) {
      await updateStaffTableStatus(tableId: tableId, status: 'bill_requested');
    }
  }

  Future<void> saveOrderDiscount(int orderId, double rupees) async =>
      _putJson('/api/v1/orders/$orderId/saved-discount', {
        'discount_type': rupees > 0 ? 'flat' : null,
        'discount_amount': _money(rupees),
      });

  Future<Map<String, dynamic>> printKot(int orderId) =>
      _postJson('/api/v1/orders/$orderId/silent-print-latest-kot', const {});

  /// Prints a bill on the restaurant's printer; a paid one by its bill, which staff who may only reprint can do too.
  Future<Map<String, dynamic>> printBill({
    required int orderId,
    int? billId,
    bool isSettled = false,
  }) =>
      _postJson(
        isSettled && billId != null
            ? endpoints.resolve(endpoints.billSilentPrint, {'billId': '$billId'})
            : '/api/v1/bills/order/$orderId/silent-print',
        const {},
      );

  /// Per API guide #3: use /api/v1/admin/tables (floor plan), not old /api/v1/tables.
  Future<TableOption> createTable({
    required String zone,
    required String tableName,
    int capacity = 4,
    int? zoneId,
  }) async {
    final json = await _postJson('/api/v1/admin/tables', {
      if (zoneId != null && zoneId > 0) 'zone_id': zoneId,
      'zone': zone,
      'table_name': tableName,
      'table_number': tableName,
      'table_capacity': capacity,
    });
    final tblJson = (json['table'] as Map<String, dynamic>?) ??
        (json['data'] as Map<String, dynamic>?) ??
        json;
    return TableOption.fromJson(tblJson);
  }

  static const _dueNeedsName = ApiException(400,
      'Enter the customer name first: a due bill has to say who owes the money.');

  /// Records the payment of an order and closes it; the server then frees the table, closes the KOTs and deducts the
  /// stock. Makes the bill first when there is none, or when its discount changed. [due] keeps the bill unpaid under
  /// the customer's name.
  Future<void> settleBill({
    required String id,
    required PaymentMethodType paymentMethod,
    double? discountAmount,
    bool isComplimentary = false,
    String? customerName,
    String? customerPhone,
    List<Map<String, dynamic>> splitPayments = const [],
    String? key,
  }) async {
    final isDue = paymentMethod == PaymentMethodType.due && !isComplimentary;
    final billNumber = int.tryParse(_billIdParam(id));
    if (id.startsWith('BILL-') && billNumber != null) {
      // A server that only knows bills (not LiveRestro's own)
      await _postJson(
        endpoints.resolve(endpoints.billPayment, {'billId': '$billNumber'}),
        {'payment_method': paymentMethod.name},
        key: key,
      );
      return;
    }

    final orderId = _orderNumberOf(id);
    final data = _dataOf(await _getJson('/api/v1/orders/$orderId'));
    final order = data['order'] is Map ? data['order'] as Map : data;
    final name = _realName(customerName) ??
        _realName(order['customer_name']?.toString());
    if (isDue && name == null) throw _dueNeedsName;

    var billId = intOrNull(order['bill_id']);
    var total = doubleOrNull(order['bill_total']) ?? 0;
    var paid = doubleOrNull(order['amount_paid']) ?? 0;
    final typed = doubleOrNull(order['discount']) ?? 0;
    final savedDiscount = order['discount_type'] == 'percentage'
        ? (doubleOrNull(order['bill_subtotal']) ??
                taxRules().baseOf(doubleOrNull(order['subtotal']) ?? 0)) *
            typed /
            100
        : typed;
    final discount = discountAmount ?? savedDiscount;
    if (billId != null && !isDue && order['bill_status'] == 'due' && paid > 0) {
      // The normal payment call refuses a bill that has a payment already
      if (isComplimentary || (discount - savedDiscount).abs() > 0.5) {
        throw const ApiException(400,
            'Part of this bill is paid already: its discount can no longer change.');
      }
      await recordDuePayment(billId, total - paid, paymentMethod, key: key);
      return;
    }
    final isFree = intOrNull(order['is_complimentary']) == 1;
    if (billId == null ||
        isFree != isComplimentary ||
        (discount - savedDiscount).abs() > 0.5) {
      final bill = await generateBill(
        orderId: orderId,
        discountAmount: discount,
        isComplimentary: isComplimentary,
        customerName: name,
        customerPhone: customerPhone,
        key: key == null ? null : '$key-bill',
      );
      billId = intOrNull(bill['bill_id']);
      total = doubleOrNull(bill['total']) ?? 0;
      paid = doubleOrNull(bill['amount_paid']) ?? 0;
    }
    if (billId == null) {
      throw const ApiException(500, 'The bill could not be made. Please try again.');
    }

    if (isDue) {
      await _postJson(
        endpoints.resolve(endpoints.billMarkAsDue, {'billId': '$billId'}),
        {
          'customer_name': name,
          'customer_mobile':
              _textOrNull(customerPhone) ?? order['customer_phone'],
          'customer_address': order['delivery_address'],
        },
        key: key,
      );
      return;
    }

    final amount = _money(total - paid);
    final free = isComplimentary || amount <= 0;
    var shares = splitPayments.length > 1 && !free
        ? _sharesPayload(splitPayments)
        : const <Map<String, dynamic>>[];
    if (shares.isNotEmpty) {
      final sum =
          shares.fold<double>(0, (s, e) => s + (e['amount'] as double));
      final rest = _money(amount - sum);
      if (rest.abs() > 1) {
        throw ApiException(400,
            'The split adds up to ₹${_money(sum)}, but the bill is ₹$amount. Please correct the split.');
      }
      // The bill is rounded to whole rupees: the last share takes the difference
      shares = [
        ...shares.take(shares.length - 1),
        {...shares.last, 'amount': _money(shares.last['amount'] + rest)},
      ];
    }
    await _postJson(
      endpoints.resolve(endpoints.billPayment, {'billId': '$billId'}),
      {
        'amount': free ? 0 : amount,
        'payment_method': free
            ? 'complimentary'
            : (shares.isNotEmpty ? 'part' : paymentMethod.name),
        if (shares.isNotEmpty)
          'split_payments': [
            for (final s in shares)
              {...s, 'method': (s['method'] as String).toLowerCase()},
          ],
        if (free) ...{
          'waived_off_amount': isComplimentary ? _money(total) : 0,
          'waived_off_reason': 'Complimentary Order',
        },
        'customer_name': name,
        'customer_phone':
            _textOrNull(customerPhone) ?? order['customer_phone'],
      },
      key: key,
    );
  }

  /// Per API guide: corrects how a paid bill was paid; it is not paid a second time.
  Future<void> changePaymentMethod(int billId, String method) =>
      _putJson(endpoints.resolve(endpoints.billUpdate, {'billId': '$billId'}),
          {'settlement_payment_method': method});

  Future<void> changeBillDiscount(int billId, double rupees) =>
      _putJson(endpoints.resolve(endpoints.billUpdate, {'billId': '$billId'}), {
        'discount_type': 'flat',
        'discount_amount': _money(rupees),
      });

  Future<void> refundBill(int billId, double amount, String reason) =>
      _postJson('/api/v1/bills/$billId/refund', {
        'refund_amount': _money(amount),
        'reason': reason,
      });

  /// Brings an order on the server in line with the cart: lines of [previousItems] that are gone or smaller are
  /// removed or reduced, [kotItems] are the new lines. Lines are matched by their row on the server, so what another
  /// screen added meanwhile stays. Throws when an item change was refused; later steps that failed are in
  /// [lastWarning].
  Future<void> updateBillItems({
    required String id,
    required List<OrderLineItem> items,
    List<OrderLineItem> previousItems = const [],
    List<OrderLineItem> kotItems = const [],
    double? discountAmount,
    double previousDiscount = 0,
    List<int>? promotionIds,
    bool? isComplimentary,
    String? action,
    int? tableId,
    String? customerName,
    String? customerPhone,
    List<OrderAuditEvent> auditEvents = const [],
    List<Map<String, dynamic>>? splitPayments,
    String? key,
  }) async {
    lastWarning = null;
    final orderId = _orderNumberOf(id);
    final base = '/api/v1/orders/$orderId';
    final requestKey = key ?? newRequestKey();

    final kept = <int, int>{};
    final lines = <int, OrderLineItem>{};
    for (final i in items) {
      final row = i.orderItemId;
      if (row == null) continue;
      kept[row] = (kept[row] ?? 0) + i.quantity;
      lines[row] = i;
    }
    for (final old in previousItems) {
      final row = old.orderItemId;
      if (row == null) continue;
      final now = lines[row];
      try {
        if (now == null) {
          await _requestJson('DELETE', '$base/items/$row');
          continue;
        }
        if (kept[row] != old.quantity) {
          await _putJson('$base/items/$row', {'quantity': kept[row]});
        }
        final addedNotes =
            now.modifications.where((m) => !old.modifications.contains(m));
        final note = now.specialInstructions.trim();
        if (addedNotes.isNotEmpty || note != old.specialInstructions.trim()) {
          await _requestJson('PATCH', '$base/items/$row/notes', body: {
            'notes': [...addedNotes, if (note.isNotEmpty) note].join(', '),
          });
        }
      } on ApiException catch (e) {
        if (e.statusCode != 404) rethrow; // 404: another screen removed it already
      }
    }
    if (auditEvents.isNotEmpty) {
      await _afterSaving(
          'Reason not saved', () => logOrderEvents(orderId, auditEvents));
    }
    if (items.isEmpty && kotItems.isEmpty) {
      // The last item is gone: an empty order would stay open on the server
      if (previousItems.isNotEmpty) {
        await _afterSaving(
          'Empty order not closed',
          () => _postJson('$base/cancel', const {'reason': 'All items removed'}),
        );
      }
      return;
    }

    final added = kotItems.map(_itemPayload).toList();
    if (action == 'kot' || action == 'kot_print') {
      await _postJson(
        '$base/submit-kot',
        {'items': added, 'print': false},
        key: '$requestKey-kot',
      );
    } else if (action != null && added.isNotEmpty) {
      final json = await _postJson(
        '$base/items/batch',
        {'items': added, 'stop_on_error': true},
        key: '$requestKey-items',
      );
      // This call answers 200 even when an item was refused
      final done = intOrNull(json['items_added'] ?? _dataOf(json)['items_added']);
      if (json['success'] == false || (done != null && done < added.length)) {
        final results = _extractList(json, const ['results']);
        final refused = results.where((r) => r['success'] == false);
        throw ApiException(
          400,
          '${done ?? 0} of ${added.length} items added. '
          '${refused.isEmpty ? json['message'] ?? '' : refused.first['message'] ?? refused.first['error'] ?? ''}'
              .trim(),
          data: json,
        );
      }
    }
    if (action == null && discountAmount == null) return;

    if (splitPayments != null) {
      await _afterSaving(
          'Split not saved', () => saveBillSplit(orderId, splitPayments));
    }
    if (action == 'save_print' || action == 'ebill') {
      await _afterSaving('Bill not made', () async {
        await generateBill(
          orderId: orderId,
          discountAmount: discountAmount ?? 0,
          isComplimentary: isComplimentary ?? false,
          customerName: customerName,
          customerPhone: customerPhone,
          promotionIds: promotionIds,
          key: '$requestKey-bill',
        );
        await _afterBill(orderId, tableId,
            isComplimentary: isComplimentary ?? false);
      });
      return;
    }
    if (promotionIds != null) {
      await _afterSaving('BOGO offer not saved', () async {
        final data = _dataOf(await _getJson(base));
        final order = data['order'] is Map ? data['order'] as Map : data;
        if (intOrNull(order['bill_id']) == null) {
          await saveOrderPromotion(orderId, promotionIds);
        } else {
          // A bill has its own copy of the offers
          await generateBill(
            orderId: orderId,
            discountAmount: discountAmount ?? 0,
            isComplimentary: isComplimentary ?? false,
            promotionIds: promotionIds,
            key: '$requestKey-bill',
          );
        }
      });
    }
    if (discountAmount != null &&
        (discountAmount - previousDiscount).abs() > 0.01) {
      await _afterSaving('Discount not saved',
          () => saveOrderDiscount(orderId, discountAmount));
    }
  }

  /// Why items were taken off, for the audit log of the order.
  Future<void> logOrderEvents(int orderId, List<OrderAuditEvent> events) async {
    for (final e in events) {
      await _postJson(
        endpoints.resolve(endpoints.orderLogAction, {'orderId': '$orderId'}),
        {
          'action_type': e.eventType,
          'button_clicked': 'POS app',
          'details': e.toJson(),
        },
      );
    }
  }

  Future<void> updateKitchenStatus({
    required int kotId,
    required KitchenStatus status,
  }) async {
    await _putJson(
      endpoints.resolve(endpoints.kitchenStatus, {'kotId': '$kotId'}),
      {'status': status.apiValue},
    );
  }

  /// Posts a PIN login, and once more with the location when the server asks for it.
  Future<Map<String, dynamic>> _postPinLogin(
      String path, Map<String, dynamic> body) async {
    try {
      return await _postJson(path, body);
    } on ApiException catch (e) {
      if (e.code != 'LOCATION_RESTRICTION' || onLocationNeeded == null) rethrow;
      final here = await onLocationNeeded!();
      return _postJson(path, {
        ...body,
        'latitude': here.latitude,
        'longitude': here.longitude,
      });
    }
  }

  /// Logs in with phone and PIN, or with email and password. A PIN alone works only on a device the server knows
  /// (ApiException 401 "Device is not trusted" otherwise, see [loginWithTotp]).
  Future<Map<String, dynamic>> login({
    required String identifier,
    required String pin,
    String identifyToken = '',
  }) async {
    if (!identifier.contains('@')) {
      try {
        return _startSession(await _postPinLogin('/api/v1/auth/staff/login/pin', {
          if (identifyToken.isNotEmpty) 'identify_token': identifyToken,
          'phone_number': identifier.replaceAll(RegExp(r'\D'), ''),
          'pin': pin,
          'device_id': deviceId,
        }));
      } on ApiException catch (e) {
        if (e.statusCode != 404 || e.code.isNotEmpty) rethrow;
      }
    }
    return _startSession(await _postJson(endpoints.authLogin, {
      'identifier': identifier,
      'email': identifier,
      'pin': pin,
      'password': pin,
    }));
  }

  /// Keeps the tokens of a login answer and returns its user the way the app reads it.
  Map<String, dynamic> _startSession(Map<String, dynamic> json) {
    final data = _dataOf(json);
    final tokens = data['tokens'] is Map ? data['tokens'] as Map : data;
    final token = (tokens['accessToken'] ??
            tokens['access_token'] ??
            tokens['token'] ??
            '')
        .toString();
    if (token.isEmpty) {
      throw ApiException(
          401, (json['message'] ?? 'Login failed. Please try again.').toString());
    }
    authToken = token;
    refreshToken =
        (tokens['refreshToken'] ?? tokens['refresh_token'] ?? '').toString();
    _refreshRefused = false;
    onTokensUpdated?.call(authToken, refreshToken);
    final user = data['user'] is Map ? data['user'] as Map : data;
    return {
      'ok': true,
      'token': token,
      'refresh_token': refreshToken,
      'user': <String, dynamic>{
        'id': user['id'] ?? user['UserID'],
        'name': (user['name'] ??
                user['UserName'] ??
                '${user['FirstName'] ?? ''} ${user['LastName'] ?? ''}')
            .toString()
            .trim(),
        'role': (user['staffRole'] ?? user['role'] ?? 'Staff').toString(),
        'is_owner': user['role'] == 'owner' ||
            user['IsAdmin'] == true ||
            intOrNull(user['IsAdmin']) == 1,
        'outlet_id': intOrNull(user['RestroID'] ?? user['outlet_id']) ?? 0,
        'permissions': <String>{
          for (final key in const ['staffPermissions', 'managerPermissions'])
            for (final p in user[key] is List ? user[key] as List : const [])
              p is Map ? '${p['permission_code'] ?? p['code']}' : '$p',
        }.toList(),
      },
    };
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

  /// Carts on hold, without their items (see [fetchHeldOrder]).
  Future<List<HeldCartOrder>> fetchHeldOrders({required int outletId}) async {
    final json = await _getJson(endpoints.heldOrders, _outletQuery(outletId));
    return _extractList(json, const ['held_orders', 'heldOrders', 'orders'])
        .map(HeldCartOrder.fromJson)
        .toList();
  }

  Future<HeldCartOrder> fetchHeldOrder(String id) async =>
      HeldCartOrder.fromJson(
          _dataOf(await _getJson('${endpoints.heldOrders}/$id')));

  /// Puts a cart on hold for a table. The website opens the same list, so the lines carry its field names too.
  Future<void> createHeldOrder({
    required int tableId,
    required int guestCount,
    required List<OrderLineItem> items,
  }) async {
    if (tableId <= 0) {
      throw const ApiException(400, 'Choose a table first to put an order on hold.');
    }
    await _postJson('/api/v1/orders/hold', {
      'tableId': tableId,
      'guestCount': guestCount,
      'notes': '',
      'items': [
        for (final i in items)
          {
            ...i.asNewLine().toJson(),
            ..._itemPayload(i),
            'id': i.itemId ?? 0,
            'modifiers': i.modifications,
            'modifications': i.modifications,
          },
      ],
    });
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
  }) async {
    await _postJson('${endpoints.heldOrders}/$id/move', {
      'new_table_id': targetTableId,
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
            phone: (m['phone_number'] ??
                    m['phone'] ??
                    m['mobile'] ??
                    m['customer_mobile'] ??
                    '')
                .toString(),
            visits: intOrNull(m['visits']) ?? 1,
          ),
        )
        .where((c) => c.phone.isNotEmpty)
        .toList();
  }

  /// Sends the bill of an order on WhatsApp. `sent_via_api` tells whether it went out; `message` why not.
  Future<Map<String, dynamic>> sendBillWhatsApp({
    required String orderRef,
    required String phone,
    required String customerName,
  }) async {
    try {
      final json = await _postJson(
        '/api/v1/bills/order/${_orderNumberOf(orderRef)}/ebill',
        {
          'customer_name': _realName(customerName) ?? '',
          'customer_phone': phone,
        },
      );
      final ebill = json['ebill'] is Map ? json['ebill'] as Map : const {};
      return {
        ...json,
        'sent_via_api': ebill['sent'] == true,
        'message': ebill['message'] ?? json['message'],
      };
    } on ApiException catch (e) {
      return {'sent_via_api': false, 'message': e.message};
    }
  }

  /// Buy X get Y offers. Those that run at this moment come from a second list, as days and hours count there.
  Future<List<BogoOfferRule>> fetchBogoOffers({required int outletId}) async {
    final query = _outletQuery(outletId);
    final active =
        _extractList(await _getJson('/api/v1/bogo-offers/active', query), const ['offers']);
    final running = {for (final o in active) '${o['promotion_id'] ?? o['id']}'};
    var all = active;
    try {
      all = _extractList(
          await _getJson('/api/v1/bogo-offers', query), const ['offers']);
    } on ApiException {
      // Only who may edit the menu sees the other offers
    }
    return [
      for (final o in all)
        BogoOfferRule.fromJson({
          ...o,
          'runningNow': running.contains('${o['promotion_id'] ?? o['id']}'),
        }),
    ];
  }

  /// Creates or saves an offer; what is set only on the website (days, hours, sizes, categories) stays as it is.
  Future<void> upsertBogoOffer(BogoOfferRule rule) async {
    final kept = rule.serverFields;
    final sizes = {
      for (final i in kept['items'] is List ? kept['items'] as List : const [])
        if (i is Map && i['variants'] is List)
          intOrNull(i['id']): [
            for (final v in i['variants'] as List) v is Map ? v['id'] : v,
          ],
    };
    final body = {
      for (final key in const [
        'description', 'start_date', 'end_date', //
        'days_of_week', 'start_time', 'end_time', 'variant_names',
      ])
        if (kept[key] != null) key: kept[key],
      'name': rule.name,
      'scope': rule.itemIds.isEmpty ? (kept['scope'] ?? 'items') : 'items',
      'itemTargets': [
        for (final id in rule.itemIds)
          {'item_id': id, if (sizes[id] != null) 'variant_ids': sizes[id]},
      ],
      'categoryIds': [
        for (final c
            in kept['categories'] is List ? kept['categories'] as List : const [])
          c is Map ? c['id'] : c,
      ],
      'buy_qty': rule.buyQty,
      'get_qty': rule.getQty,
      'get_discount_percent': rule.discountPercent,
      'is_active': rule.enabled,
    };
    final id = int.tryParse(rule.id) ?? 0;
    if (id > 0) {
      await _putJson('/api/v1/bogo-offers/$id', body);
    } else {
      await _postJson('/api/v1/bogo-offers', body);
    }
  }

  Future<void> toggleBogoOffer(String id, bool isActive) async {
    await _requestJson('PATCH', '/api/v1/bogo-offers/$id/toggle', body: {
      'is_active': isActive,
    });
  }

  Future<void> deleteBogoOffer(String id) async {
    await _requestJson('DELETE', '/api/v1/bogo-offers/$id');
  }

  /// The whole menu for its owner: also dishes that are switched off, and the combos.
  Future<List<MenuItemOption>> fetchAllMenuItems({
    required int outletId,
  }) async {
    final query = _outletQuery(outletId);
    List<Map<String, dynamic>> rows;
    try {
      final results = await Future.wait([
        _getJson('/api/v1/admin/menu/items', query),
        _getJson('/api/v1/admin/menu/variants', query),
        _getJson('/api/v1/admin/menu/categories', query),
      ]);
      final sizes = <int, List<Map<String, dynamic>>>{};
      for (final v in _extractList(results[1], const ['variants'])) {
        (sizes[intOrNull(v['menu_item_id']) ?? 0] ??= []).add(v);
      }
      rows = [
        for (final r in _byCategory(
            _extractList(results[0], const ['items']), results[2]))
          {...r, 'variants': sizes[intOrNull(r['id'])] ?? const []},
      ];
    } on ApiException {
      rows = const [];
    }
    if (rows.isEmpty) {
      rows = _extractList(
          await _getJson(endpoints.menuItems, query), const ['items']);
    }
    return [
      ...rows.map(MenuItemOption.fromJson),
      ...await _combosAsItems(outletId),
    ];
  }

  /// Fields of a dish as the server stores them. By weight, the price is per unit and there is no fixed price.
  Map<String, dynamic> _menuItemBody({
    int? id,
    String? name,
    double? price,
    int? categoryId,
    bool? isVeg,
    bool? isAvailable,
    double? costPrice,
    int? prepTime,
    String? itemCode,
    String? pricingMode,
    String? description,
    bool? isFavorite,
    int? displayOrder,
  }) {
    final unit = _weightUnits[id ?? 0];
    final byWeight =
        pricingMode == null ? unit != null : pricingMode == 'weight';
    return {
      if (name != null) 'item_name': name,
      if (categoryId != null) 'category_id': categoryId,
      if (price != null && byWeight) ...{
        'is_weight_based': 1,
        'unit_type': unit ?? 'kg',
        'base_price_per_unit': price,
        'item_price': null,
      },
      if (price != null && !byWeight) ...{
        'item_price': price,
        if (unit != null) ...{
          'is_weight_based': 0,
          'unit_type': null,
          'base_price_per_unit': null,
        },
      },
      if (isVeg != null) 'is_veg': isVeg ? 1 : 0,
      if (isAvailable != null) 'is_available': isAvailable ? 1 : 0,
      if (costPrice != null) 'item_cost': costPrice,
      if (prepTime != null) 'preparation_time': prepTime,
      if (itemCode != null) 'item_code': itemCode,
      if (description != null) 'item_description': description,
      if (isFavorite != null) 'is_favorite': isFavorite ? 1 : 0,
      if (displayOrder != null) 'display_order': displayOrder,
    };
  }

  /// Id of a menu category by its name; a new name makes a new category.
  Future<int> _categoryId(String name) async {
    final names = _categoryNames(await _getJson(endpoints.menuCategories));
    for (final e in names.entries) {
      if (e.value.trim().toLowerCase() == name.trim().toLowerCase()) return e.key;
    }
    final made =
        await _postJson(endpoints.menuCategories, {'category_name': name.trim()});
    return intOrNull(_dataOf(made)['category_id']) ??
        (throw const ApiException(500, 'The menu category could not be made.'));
  }

  Future<void> createMenuItem({
    required String name,
    required double price,
    required String category,
    bool isVeg = true,
    bool isAvailable = true,
    double costPrice = 0.0,
    int prepTime = 15,
    String itemCode = '',
    String pricingMode = 'fixed',
    String description = '',
    bool isFavorite = false,
    int displayOrder = 0,
    List<MenuVariantOption> variants = const [],
    List<String> addonIds = const [],
  }) async {
    final json = await _postJson(
      '/api/v1/admin/menu/items',
      _menuItemBody(
        name: name,
        price: price,
        categoryId: await _categoryId(category),
        isVeg: isVeg,
        costPrice: costPrice,
        prepTime: prepTime,
        itemCode: itemCode,
        pricingMode: pricingMode,
        description: description,
        isFavorite: isFavorite,
        displayOrder: displayOrder,
      ),
    );
    final id = intOrNull(_dataOf(json)['id'] ?? _dataOf(json)['ItemID']) ?? 0;
    if (id <= 0) return;
    if (!isAvailable) await updateMenuItem(id: id, isAvailable: false);
    if (variants.isNotEmpty) {
      await bulkAssignSizes(itemIds: [id], variants: variants);
    }
    if (addonIds.isNotEmpty) await _setItemAddons(id, addonIds);
  }

  Future<void> _setItemAddons(int itemId, List<String> addonIds) =>
      _putJson('/api/v1/menu/items/$itemId/addons', {
        'addon_ids': addonIds.map(int.tryParse).nonNulls.toList(),
      });

  /// Saves the given fields of a dish; a negative id is a combo.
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
    String? pricingMode,
    String? description,
    bool? isFavorite,
    int? displayOrder,
    List<MenuVariantOption>? variants,
    List<String>? addonIds,
  }) async {
    if (id < 0) {
      await updateCombo('${-id}', {
        if (name != null) 'combo_name': name,
        if (price != null) 'base_price': price,
        if (isVeg != null) 'is_veg': isVeg ? 1 : 0,
        if (isAvailable != null) 'is_available': isAvailable ? 1 : 0,
        if (description != null) 'combo_description': description,
        if (displayOrder != null) 'display_order': displayOrder,
      });
      return;
    }
    final body = _menuItemBody(
      id: id,
      name: name,
      price: price,
      categoryId: category == null ? null : await _categoryId(category),
      isVeg: isVeg,
      isAvailable: isAvailable,
      costPrice: costPrice,
      prepTime: prepTime,
      itemCode: itemCode,
      pricingMode: pricingMode,
      description: description,
      isFavorite: isFavorite,
      displayOrder: displayOrder,
    );
    if (body.isNotEmpty) await _putJson('/api/v1/admin/menu/items/$id', body);
    if (variants != null) await _setSizes(id, variants);
    if (addonIds != null) await _setItemAddons(id, addonIds);
  }

  /// Makes the sizes of a dish the same as [wanted]: a size is matched by its id, else by its name.
  Future<void> _setSizes(int itemId, List<MenuVariantOption> wanted) async {
    final path = '/api/v1/admin/menu/items/$itemId/variants';
    final now = _extractList(await _getJson(path), const ['variants']);
    String nameOf(Map<String, dynamic> v) =>
        (v['variant_name'] ?? '').toString().trim().toLowerCase();
    final added = [...wanted];
    for (final old in now) {
      final id = '${old['id']}';
      var at = added.indexWhere((v) => v.id == id);
      if (at < 0) {
        at = added.indexWhere((v) => v.name.trim().toLowerCase() == nameOf(old));
      }
      if (at < 0) {
        // A size that is switched off was not on the screen, so nobody took it away
        if (intOrNull(old['is_available']) != 0) {
          await _requestJson('DELETE', '$path/$id');
        }
        continue;
      }
      final v = added.removeAt(at);
      if (v.name.trim().toLowerCase() != nameOf(old) ||
          v.price != doubleOrNull(old['variant_price'])) {
        await _putJson('$path/$id', {
          'variant_name': v.name,
          'variant_price': v.price,
        });
      }
    }
    if (added.isNotEmpty) {
      await bulkAssignSizes(itemIds: [itemId], variants: added);
    }
  }

  Future<void> deleteMenuItem(int id) async {
    if (id < 0) return deleteCombo('${-id}');
    await _requestJson('DELETE', '/api/v1/admin/menu/items/$id');
  }

  Future<List<MenuAddonOption>> fetchMenuAddons({required int outletId}) async {
    final json =
        await _getJson('/api/v1/menu/addons', _outletQuery(outletId));
    return _extractList(json, const ['addons'])
        .map(MenuAddonOption.fromJson)
        .toList();
  }

  /// Per API guide #9: PUT /api/v1/menu/addons/{addonId} to update, POST only to create.
  Future<void> upsertMenuAddon({
    String? id,
    required String name,
    required double price,
    double cost = 0.0,
  }) async {
    final body = {'addon_name': name, 'addon_price': price, 'addon_cost': cost};
    if ((int.tryParse(id ?? '') ?? 0) > 0) {
      await _putJson('/api/v1/menu/addons/$id', body);
    } else {
      await _postJson('/api/v1/menu/addons', body);
    }
  }

  Future<void> deleteMenuAddon(String id) async {
    await _requestJson('DELETE', '/api/v1/menu/addons/$id');
  }

  Future<void> createMenuCategory(String name) => _categoryId(name);

  /// Adds sizes to dishes; a size a dish already has gets the new price.
  Future<void> bulkAssignSizes({
    required List<int> itemIds,
    required List<MenuVariantOption> variants,
  }) async {
    await _postJson('/api/v1/admin/menu/variants/bulk', {
      'overwrite': true,
      'items': [
        for (final id in itemIds.where((id) => id > 0))
          {
            'item_id': id,
            'sizes': [
              for (final v in variants)
                {
                  'name': v.name,
                  'price': v.price,
                  if (v.cost > 0) 'cost': v.cost,
                },
            ],
          },
      ],
    });
  }

  /// Turns several dishes into the sizes of the first one; their sales history stays.
  Future<void> mergeIntoSizes({
    required String baseName,
    required Map<int, String> sizeNames,
  }) async {
    await _postJson('/api/v1/admin/menu/variants/merge', {
      'groups': [
        {
          'base_name': baseName,
          'keep_item_id': sizeNames.keys.first,
          'members': [
            for (final e in sizeNames.entries)
              {'item_id': e.key, 'size_name': e.value},
          ],
        },
      ],
    });
  }

  /// The running order of a table; tables are merged and moved by their order.
  Future<int> _orderIdOfTable(int tableId, int outletId) async {
    for (final t in await _staffTables(outletId)) {
      final orderId = intOrNull(t['order_id']);
      if (intOrNull(t['id']) == tableId && orderId != null) return orderId;
    }
    throw const ApiException(404, 'This table has no running order.');
  }

  Future<void> mergeTables({
    required int outletId,
    required List<int> sourceTableIds,
    required int targetTableId,
  }) async {
    final orderId = await _orderIdOfTable(targetTableId, outletId);
    await _postJson('/api/v1/orders/$orderId/merge-tables', {
      'table_ids': sourceTableIds,
    });
  }

  /// Per API guide #5: use POST /api/v1/orders/{orderId}/transfer-table.
  Future<void> shiftTable({
    required int outletId,
    required int sourceTableId,
    required int targetTableId,
  }) async {
    final orderId = await _orderIdOfTable(sourceTableId, outletId);
    await _postJson('/api/v1/orders/$orderId/transfer-table', {
      'from_table_id': sourceTableId,
      'to_table_id': targetTableId,
    });
  }

  /// Per API guide #3: use /api/v1/admin/tables (floor plan), not old /api/v1/tables.
  Future<void> updateTableApi({
    required int tableId,
    required String tableName,
    required int capacity,
    int? zoneId,
    String? status,
  }) async {
    await _putJson('/api/v1/admin/tables/$tableId', {
      'table_number': tableName,
      'table_capacity': capacity,
      if (zoneId != null && zoneId > 0) 'zone_id': zoneId,
      if (status != null && status.isNotEmpty) 'table_status': status,
    });
  }

  /// Per API guide #3: DELETE /api/v1/admin/tables/{tableId}.
  Future<void> deleteTableApi(int tableId) async {
    await _requestJson('DELETE', '/api/v1/admin/tables/$tableId');
  }

  /// Per API guide #7: use /api/v1/admin/zones (dining areas, not kitchen stations /zones).
  Future<List<Map<String, dynamic>>> fetchZones({required int outletId}) async {
    final json = await _getJson('/api/v1/admin/zones', _outletQuery(outletId));
    return _extractList(json, const ['zones']);
  }

  Future<void> createZoneApi({
    required String name,
    String description = '',
    int capacity = 0,
    bool isActive = true,
  }) async {
    await _postJson('/api/v1/admin/zones', {
      'zone_name': name,
      if (description.isNotEmpty) 'zone_description': description,
      'capacity': capacity,
      'is_active': isActive ? 1 : 0,
    });
  }

  Future<void> updateZoneApi({
    required String zoneId,
    required String name,
    String? description,
    bool? isActive,
  }) async {
    await _putJson('/api/v1/admin/zones/$zoneId', {
      'zone_name': name,
      if (description != null) 'zone_description': description,
      if (isActive != null) 'is_active': isActive ? 1 : 0,
    });
  }

  Future<void> deleteZoneApi(String zoneId) async {
    await _requestJson('DELETE', '/api/v1/admin/zones/$zoneId');
  }

  /// Adds dishes from a list of {name, price, cost_price, category, is_veg}; stops at the first one refused.
  Future<int> importMenuItems(List<Map<String, dynamic>> items) async {
    var imported = 0;
    for (final raw in items) {
      final item = MenuItemOption.fromJson(raw);
      try {
        await createMenuItem(
          name: item.name,
          price: item.price,
          category: item.category,
          isVeg: item.isVeg,
          isAvailable: item.isAvailable,
          costPrice: item.costPrice,
          prepTime: item.prepTime,
          itemCode: item.itemCode,
          description: item.description,
          variants: item.variants,
        );
      } on ApiException catch (e) {
        throw ApiException(e.statusCode,
            '$imported of ${items.length} items imported. "${item.name}": ${e.message}');
      }
      imported++;
    }
    return imported;
  }

  /// Staff rows with the names the screens read (id, name, role, phone) next to the server's own.
  Future<List<Map<String, dynamic>>> fetchStaff({required int outletId}) async {
    final json = await _getJson('/api/v1/staff', _outletQuery(outletId));
    return [
      for (final r in _extractList(json, const ['staff']))
        {
          ...r,
          'id': r['UserID'] ?? r['id'],
          'name': r['name'] ??
              '${r['FirstName'] ?? ''} ${r['LastName'] ?? ''}'.trim(),
          'role': r['role_name'] ?? r['role'],
          'phone': r['Contact'] ?? r['phone'] ?? '',
          'status': (r['status'] ?? 'active').toString().toLowerCase(),
        },
    ];
  }

  static Map<String, dynamic> _staffBody({
    required String name,
    required int? roleId,
    String assignedSection = '',
    double salary = 0,
    String joiningDate = '',
  }) {
    final parts = name.trim().split(RegExp(r'\s+'));
    return {
      'firstName': parts.first,
      'lastName': parts.skip(1).join(' '),
      if (roleId != null) 'roleId': roleId,
      if (assignedSection.isNotEmpty) 'assignedSection': assignedSection,
      if (salary > 0) 'salary': salary,
      if (joiningDate.isNotEmpty) 'joiningDate': joiningDate,
    };
  }

  /// Adds a staff member and returns the code they set up their login with.
  Future<String> createStaff({
    required String name,
    required String phone,
    required int roleId,
    String assignedSection = '',
    double salary = 0,
    String joiningDate = '',
    Map<String, dynamic> limits = const {},
  }) async {
    final json = await _postJson('/api/v1/staff', {
      ...limits,
      ..._staffBody(
        name: name,
        roleId: roleId,
        assignedSection: assignedSection,
        salary: salary,
        joiningDate: joiningDate,
      ),
      'phoneNumber': phone,
    });
    if (json['success'] == false) {
      // Answered with 200: somebody already has this phone number
      throw ApiException(
          409, (json['message'] ?? 'This phone number is already used.').toString());
    }
    final data = _dataOf(json);
    return (data['setupCode'] ?? data['setup_code'] ?? '').toString();
  }

  /// One staff member with the limits that the list leaves out: shift, location and tables.
  Future<Map<String, dynamic>> fetchStaffMember(String id) async =>
      _dataOf(await _getJson('/api/v1/staff/$id'));

  Future<void> updateStaff(
    int id, {
    required String name,
    required int? roleId,
    String assignedSection = '',
    double salary = 0,
    String joiningDate = '',
    Map<String, dynamic> limits = const {},
  }) =>
      _putJson(
        '/api/v1/staff/$id',
        {
          ...limits,
          ..._staffBody(
            name: name,
            roleId: roleId,
            assignedSection: assignedSection,
            salary: salary,
            joiningDate: joiningDate,
          ),
        },
      );

  /// Bookings under the names the banquet screens read.
  Future<List<Map<String, dynamic>>> fetchBanquets({
    required int outletId,
  }) async {
    final json = await _getJson(
        '/api/v1/banquets', {..._outletQuery(outletId), 'limit': '500'});
    // The server counts each payment once per item of the booking
    double sum(Map<String, dynamic> b, List<String> keys) =>
        keys.fold(0.0, (s, k) => s + (doubleOrNull(b[k]) ?? 0)) /
        switch (intOrNull(b['item_count'])) {
          final n? when n > 1 => n,
          _ => 1,
        };
    return [
      for (final b in _extractList(json, const ['bookings', 'banquets']))
        {
          ...b,
          'customer_name': b['guest_name'] ?? b['customer_name'],
          'customer_phone': b['guest_phone'] ?? b['customer_phone'],
          'event_date': '${b['event_date'] ?? ''}'.split(RegExp('[T ]')).first,
          'hall_name':
              b['location_address'] ?? b['hall_name'] ?? b['event_title'] ?? '',
          'guest_count': intOrNull(b['party_size'] ?? b['guest_count']) ?? 0,
          'package_amount':
              doubleOrNull(b['estimated_amount'] ?? b['package_amount']) ?? 0.0,
          'advance_paid': b['advance_paid'] != null
              ? doubleOrNull(b['advance_paid']) ?? 0.0
              : sum(b, const [
                  'advance_received',
                  'remaining_received',
                  'settlement_received',
                ]),
          'status': switch ('${b['status'] ?? 'pending'}'.toLowerCase()) {
            final s when s.isNotEmpty => s[0].toUpperCase() + s.substring(1),
            _ => 'Pending',
          },
        },
    ];
  }

  /// Books an event. Returns why the advance could not be recorded, or null when all is saved.
  Future<String?> createBanquet({
    required int outletId,
    required String customerName,
    String phone = '',
    required String eventDate,
    String eventTime = '12:00:00',
    String eventTitle = '',
    required String hallName,
    int guestCount = 50,
    double packageAmount = 0,
    double advancePaid = 0,
    String email = '',
    String notes = '',
  }) async {
    if (phone.trim().isEmpty) {
      throw const ApiException(400, 'Enter the phone number of the customer.');
    }
    final json = await _postJson('/api/v1/banquets', {
      'outlet_id': outletId,
      'guest_name': customerName,
      'guest_phone': phone,
      'event_date': eventDate,
      'event_time': eventTime,
      'event_title': eventTitle.isEmpty ? 'Banquet at $hallName' : eventTitle,
      if (email.isNotEmpty) 'guest_email': email,
      'location_address': hallName,
      'party_size': guestCount,
      'estimated_amount': packageAmount,
      'advance_payment': advancePaid,
      'notes': notes,
    });
    final id = intOrNull(json['banquet_id'] ?? _dataOf(json)['banquet_id']);
    if (id == null || advancePaid <= 0) return null;
    // The booking only notes the advance as due; this records it as received
    try {
      await _postJson('/api/v1/banquets/$id/payment', {
        'payment_stage': 'advance',
        'amount_paid': advancePaid,
        'payment_date': _dayOf(DateTime.now()),
        'payment_method': 'cash',
      });
      return null;
    } on ApiException catch (e) {
      return e.message;
    } on Exception {
      return 'No answer from the server';
    }
  }

  Future<void> updateBanquetStatus(String id, String status) =>
      updateBanquet(id, {'status': status.toLowerCase()});

  /// Changes a booking. Fields that are left out stay as they are; '' empties a text.
  Future<void> updateBanquet(String id, Map<String, dynamic> fields) async {
    await _putJson('/api/v1/banquets/$id', fields);
  }

  /// One booking: `banquet`, its `items`, and its `payments` by stage (advance, remaining, settlement),
  /// each with `amount_due` and `amount_paid`.
  Future<Map<String, dynamic>> fetchBanquet(String id) =>
      _getJson('/api/v1/banquets/$id');

  /// The invoice of a booking as PDF, the same as on the website.
  Future<Uint8List> fetchBanquetInvoice(String id) =>
      _getBytes('/api/v1/banquets/$id/invoice');

  /// `summary`, `bookings`, `cancellations`, `refunds`, `settlements` (payments) and `due_payments`
  /// of the bookings made in a period (YYYY-MM-DD).
  Future<Map<String, dynamic>> fetchBanquetReport({
    required int outletId,
    required String from,
    required String to,
    String status = 'all',
  }) =>
      _getJson('/api/v1/banquets/reports/comprehensive', {
        ..._outletQuery(outletId),
        'start_date': from,
        'end_date': to,
        'status': status,
      });

  /// Exact `pos.liverestro.com/banquets-admin` payment endpoint: POST /api/v1/banquets/{id}/payment
  Future<void> recordBanquetPayment({
    required String id,
    required String paymentStage,
    required double amountPaid,
    required String paymentDate,
    required String paymentMethod,
    String? referenceId,
    String? notes,
  }) async {
    await _postJson('/api/v1/banquets/$id/payment', {
      'payment_stage': paymentStage,
      'amount_paid': amountPaid,
      'payment_date': paymentDate,
      'payment_method': paymentMethod,
      'reference_id':
          (referenceId != null && referenceId.trim().isNotEmpty)
              ? referenceId.trim()
              : null,
      'notes': (notes != null && notes.trim().isNotEmpty) ? notes.trim() : null,
    });
  }

  /// Exact `pos.liverestro.com/banquets-admin` cancellation endpoint: POST /api/v1/banquets/{id}/cancel
  Future<void> cancelBanquetBooking({
    required String id,
    required String cancellationReason,
    required double cancellationFee,
    required double refundAmount,
    required String refundMode,
    String? refundMethod,
  }) async {
    await _postJson('/api/v1/banquets/$id/cancel', {
      'cancellation_reason': cancellationReason,
      'cancellation_fee': refundMode == 'none' ? cancellationFee : 0,
      'refund_amount': refundAmount,
      'refund_mode': refundMode,
      'refund_method': refundAmount > 0 ? refundMethod : null,
    });
  }

  /// Updates QR online/offline status; falls back cleanly to company settings
  /// when /api/v1/settings/qr-orders-online returns HTTP 404 on live server.
  Future<void> setStoreOnline({
    required int outletId,
    required bool isOnline,
  }) async {
    try {
      await _putJson('/api/v1/settings/qr-orders-online', {
        'online': isOnline,
      });
    } on ApiException catch (e) {
      if (e.statusCode == 404 && outletId > 0) {
        await _putJson('/api/v1/company/$outletId/settings', {
          'outlet_id': outletId,
          'is_online': isOnline,
          'settings': {'is_online': isOnline},
        });
        return;
      }
      rethrow;
    }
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

  /// Changes the PIN of the person who is logged in.
  Future<void> changeOwnPin({required String oldPin, required String newPin}) =>
      _postJson('/api/v1/auth/pin/change', {
        'old_pin': oldPin,
        'new_pin': newPin,
        'new_pin_confirm': newPin,
      });

  /// Other devices need the authenticator code at their next login. One that is logged in now stays logged in.
  Future<void> forgetOtherDevices() => _postJson(
      '/api/v1/auth/devices/logout-all-others', {'current_device_id': deviceId});

  Future<bool> verifyManagementPin(String pin) async {
    try {
      final res = await _postJson('/api/v1/auth/verify-pin', {'pin': pin});
      return res['success'] == true ||
          res['ok'] == true ||
          res['valid'] == true ||
          res['verified'] == true;
    } on ApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) return false;
      rethrow; // too many tries, or the server is down: not a wrong PIN
    }
  }

  Future<Map<String, dynamic>> identifyPhone(String phoneNumber) async {
    final res = await _requestJson(
      'POST',
      '/api/v1/auth/login/identify',
      body: {
        'phone_number': phoneNumber,
        'device_id': deviceId,
      },
      retryOnTimeout: true,
      timeout: const Duration(seconds: 12),
    );
    // Normalize live pos.liverestro.com shape into { ok: true, user: {...} }
    if (res['ok'] != true && res['user_found'] == true) {
      return {
        'ok': true,
        'exists': true,
        'identify_token': res['identify_token'],
        'is_trusted_device': res['is_trusted_device'] == true,
        'requires_new_pin': res['requires_new_pin'] == true,
        'user': {
          'name': res['user_name'] ?? phoneNumber,
          'role': res['userType'] ?? 'staff',
          'phone_number': phoneNumber,
        },
      };
    }
    return res;
  }

  /// First step of a new staff member's setup: the code from the owner and their own phone number.
  Future<Map<String, dynamic>> staffSetupIdentify({
    required String setupCode,
    required String phone,
  }) =>
      _postJson('/api/v1/auth/staff/setup/identify', {
        'setup_code': setupCode,
        'staff_phone': phone,
      });

  /// Second step: the key for the authenticator app ([totp_secret]) and the token of the last step.
  Future<Map<String, dynamic>> staffSetupEnrollTotp(String setupToken) async =>
      _dataOf(await _postJson('/api/v1/auth/staff/setup/enroll-totp', {
        'setup_token': setupToken,
      }));

  Future<void> staffSetupComplete({
    required String totpToken,
    required String totpCode,
    required String pin,
  }) =>
      _postJson('/api/v1/auth/staff/setup/complete', {
        'totp_token': totpToken,
        'totp_code': totpCode,
        'pin': pin,
        'pin_confirm': pin,
      });

  /// The restaurant's roles with their permissions.
  Future<List<PosRole>> fetchRoles({required int outletId}) async {
    final rows = _extractList(
        await _getJson('/api/v1/roles', _outletQuery(outletId)),
        const ['roles']);
    return Future.wait([
      for (final r in rows)
        () async {
          final detail = _dataOf(await _getJson('/api/v1/roles/${r['id']}'));
          final codes = detail['permissions'];
          return PosRole.fromServer(r, [
            for (final p in codes is List ? codes : const [])
              p is Map ? '${p['permission_code']}' : '$p',
          ]);
        }(),
    ]);
  }

  /// Ready-made roles (Waiter, Cashier, …) to start a new one from.
  Future<List<PosRole>> fetchRoleTemplates() async => [
        for (final t in _extractList(
            await _getJson('/api/v1/roles/templates'), const ['templates']))
          PosRole.fromServer(t, [
            for (final c in t['permissions'] is List
                ? t['permissions'] as List
                : const [])
              '$c',
          ]),
      ];

  /// Creates a role, or saves it when [roleId] is given. Only the owner may.
  Future<void> saveRole(
    String? roleId, {
    required String name,
    required String description,
    required List<String> permissionCodes,
  }) {
    final body = {
      'name': name,
      'description': description,
      'permissionCodes': permissionCodes,
    };
    return roleId == null
        ? _postJson('/api/v1/roles', body)
        : _putJson('/api/v1/roles/$roleId', body);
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

  /// Takes a staff member off the list; their old orders and bills keep the name.
  Future<void> removeStaff(String staffId) async {
    await _requestJson('DELETE', '/api/v1/staff/$staffId');
  }

  Future<void> restoreStaff(String staffId) async {
    await _postJson('/api/v1/staff/$staffId/restore', const {});
  }

  Future<void> resetStaffPin(String staffId) async {
    await _postJson('/api/v1/staff/$staffId/reset-pin', const {});
  }

  /// Changes some tax settings; the server overwrites all of them, so the others are sent back as they are.
  Future<void> updateTaxSettings(
    int restaurantId,
    Map<String, dynamic> changes,
  ) async {
    final now = _dataOf(await fetchTaxSettings(restaurantId));
    await _putJson('/api/v1/company/$restaurantId/tax-settings', {
      ...now,
      'country': now['country'] ?? 'India',
      ...changes,
    });
  }

  /// Changes some details of the restaurant. The server overwrites all of them, so they are read first; when they
  /// cannot be read nothing is saved, as that would empty the rest.
  Future<void> updateCompanyDetails(
    int restaurantId,
    Map<String, dynamic> changes,
  ) async {
    final now = _dataOf(await fetchCompanyDetails(restaurantId))['restaurant'];
    if (now is! Map || (now['RestroName'] ?? '').toString().isEmpty) {
      throw const ApiException(
          500, 'The restaurant details could not be read. Nothing was changed.');
    }
    await _putJson('/api/v1/company/$restaurantId', {
      ...Map<String, dynamic>.from(now),
      ...changes,
    });
  }

  /// Per API guide #1: first login on a new phone uses authenticator code + pin-new-device.
  Future<Map<String, dynamic>> loginWithTotp({
    required String identifyToken,
    required String totpCode,
    String deviceName = 'POS app',
  }) async {
    return _postJson('/api/v1/auth/staff/login/totp', {
      'identify_token': identifyToken,
      'totp_code': totpCode,
      'device_id': deviceId,
      'device_name': deviceName,
    });
  }

  Future<Map<String, dynamic>> loginPinNewDevice({
    required String totpSessionToken,
    required String pin,
  }) async {
    return _startSession(
        await _postPinLogin('/api/v1/auth/staff/login/pin-new-device', {
      'totp_session_token': totpSessionToken,
      'pin': pin,
    }));
  }

  Future<Map<String, dynamic>> setNewPin({
    required String identifyToken,
    required String newPin,
  }) async {
    return _postJson('/api/v1/auth/login/set-new-pin', {
      'identify_token': identifyToken,
      'new_pin': newPin,
    });
  }

  // ── 4-Step Owner Registration (exact pos.liverestro.com routes) ──

  Future<Map<String, dynamic>> registerStep1Basic({
    required String shopName,
    required String ownerName,
    required String phoneNumber,
    String language = 'en',
  }) async {
    return _dataOf(await _postJson('/api/v1/auth/register/step-1-basic', {
      'shop_name': shopName,
      'owner_name': ownerName,
      'phone_number': phoneNumber,
      'language': language,
    }));
  }

  Future<Map<String, dynamic>> registerStep2VerifyOtp({
    required String registrationToken,
    required String otpCode,
  }) async {
    return _dataOf(await _postJson('/api/v1/auth/register/step-2-verify-otp', {
      'registration_token': registrationToken,
      'otp_code': otpCode,
    }));
  }

  Future<Map<String, dynamic>> registerStep3EnableTotp({
    required String verifiedToken,
    required String phoneNumber,
  }) async {
    return _dataOf(await _postJson('/api/v1/auth/register/step-3-enable-totp', {
      'verified_token': verifiedToken,
      'phone_number': phoneNumber,
    }));
  }

  Future<Map<String, dynamic>> registerStep4ConfirmTotp({
    required String totpToken,
    required String totpCode,
    required String pin,
    required String pinConfirm,
  }) async {
    return _dataOf(await _postJson('/api/v1/auth/register/step-4-confirm-totp', {
      'totp_token': totpToken,
      'totp_code': totpCode,
      'pin': pin,
      'pin_confirm': pinConfirm,
    }));
  }

  // ── 4-Step TOTP Recovery (exact pos.liverestro.com routes) ──

  Future<Map<String, dynamic>> totpRecoveryRequestOtp(String phoneNumber) async {
    return _dataOf(await _postJson('/api/v1/auth/totp-recovery/request-otp', {
      'phone_number': phoneNumber,
    }));
  }

  Future<Map<String, dynamic>> totpRecoveryVerifyOtp({
    required String phoneNumber,
    required String attemptId,
    required String otpCode,
  }) async {
    return _dataOf(await _postJson('/api/v1/auth/totp-recovery/verify-otp', {
      'phone_number': phoneNumber,
      'attempt_id': attemptId,
      'otp_code': otpCode,
    }));
  }

  Future<Map<String, dynamic>> totpRecoveryGenerateQr({
    required String phoneNumber,
    required String verificationToken,
  }) async {
    return _dataOf(await _postJson('/api/v1/auth/totp-recovery/generate-qr', {
      'phone_number': phoneNumber,
      'verification_token': verificationToken,
    }));
  }

  Future<Map<String, dynamic>> totpRecoveryComplete({
    required String phoneNumber,
    required String verificationToken,
    required String totpCode,
    required String pin,
    required String pinConfirm,
    String pinMode = 'keep',
  }) async {
    return _dataOf(await _postJson('/api/v1/auth/totp-recovery/complete', {
      'phone_number': phoneNumber,
      'verification_token': verificationToken,
      'totp_code': totpCode,
      'pin': pin,
      'pin_confirm': pinConfirm,
      'pin_mode': pinMode,
    }));
  }

  Future<Map<String, dynamic>> totpRecoveryForgotPin({
    required String phoneNumber,
    required String verificationToken,
  }) async {
    return _dataOf(await _postJson('/api/v1/auth/totp-recovery/forgot-pin', {
      'phone_number': phoneNumber,
      'verification_token': verificationToken,
    }));
  }

  /// Per API guide Section 1: Manager step-up approval for 403 APPROVAL_NEEDED actions.
  Future<String?> verifyStepUpPin({
    required String pin,
    required String action,
    required String permissionCode,
    String reason = '',
  }) async {
    final res = await _postJson('/api/v1/out-of-role/step-up/verify-pin', {
      'pin': pin,
      'action': action,
      'permissionCode': permissionCode,
      if (reason.isNotEmpty) 'reason': reason,
    });
    final data = res['data'] is Map ? (res['data'] as Map) : res;
    return data['stepUpToken']?.toString();
  }

  /// The server knows the restaurant from the login; the outlet is only for an owner with several restaurants.
  Map<String, String> _outletQuery(int outletId) => {
        if (outletId > 0) ...{'outlet_id': '$outletId', 'RestroID': '$outletId'},
      };

  // --- Combos (/api/v1/menu/combos) ---
  Future<List<Map<String, dynamic>>> fetchCombos({required int outletId}) async {
    final json = await _getJson('/api/v1/menu/combos', _outletQuery(outletId));
    return _extractList(json, const ['combos']);
  }

  /// Makes a combo whose dishes are all included, one of each.
  Future<void> createCombo({
    required String name,
    required double price,
    required String description,
    required List<int> itemIds,
    bool isVeg = true,
  }) async {
    await _postJson('/api/v1/menu/combos', {
      'combo_name': name,
      'base_price': price,
      'combo_type': 'fixed',
      'combo_description': description,
      'is_veg': isVeg ? 1 : 0,
      'is_available': 1,
      'items': [
        for (final id in itemIds.toSet())
          {'item_id': id, 'quantity': 1, 'item_type': 'fixed'},
      ],
    });
  }

  Future<void> updateCombo(String comboId, Map<String, dynamic> body) async {
    await _putJson('/api/v1/menu/combos/$comboId', body);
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

  Future<List<Map<String, dynamic>>> fetchExpenseCategories({
    required int outletId,
  }) async {
    final json =
        await _getJson('/api/v1/expenses/categories', _outletQuery(outletId));
    return _extractList(json, const ['categories']);
  }

  /// Id of an expense category by its name; a new name makes a new category.
  Future<int> expenseCategoryId(String name) async {
    for (final c in await fetchExpenseCategories(outletId: 0)) {
      if ('${c['name']}'.trim().toLowerCase() == name.trim().toLowerCase()) {
        return intOrNull(c['id']) ?? 0;
      }
    }
    final json =
        await _postJson('/api/v1/expenses/categories', {'name': name.trim()});
    return intOrNull(_dataOf(json)['categoryId'] ?? _dataOf(json)['id']) ?? 0;
  }

  Future<void> deleteExpenseCategory(int id) async {
    await _requestJson('DELETE', '/api/v1/expenses/categories/$id');
  }

  /// Saves a draft expense.
  Future<void> createExpense({
    required String category,
    required double amount,
    required String vendor,
    required String date,
    required String notes,
  }) async {
    await _postJson('/api/v1/expenses', {
      'category_id': await expenseCategoryId(category),
      'amount': amount,
      'vendor': vendor,
      'expense_date': date,
      'notes': notes,
    });
  }

  /// [status] is Approved, Rejected or Paid; the server only takes a draft to the first two, and an approved one to Paid.
  Future<void> setExpenseStatus(
    String expenseId,
    String status, {
    String reason = '',
  }) async {
    final step = switch (status) {
      'Approved' => 'approve',
      'Rejected' => 'reject',
      _ => 'paid',
    };
    final effReason = (status == 'Rejected' && reason.trim().isEmpty)
        ? 'No reason provided'
        : reason.trim();
    await _postJson('/api/v1/expenses/$expenseId/$step', {'reason': effReason});
  }

  Future<void> deleteExpense(String expenseId) async {
    await _requestJson('DELETE', '/api/v1/expenses/$expenseId');
  }

  // --- Attendance & Salary (/api/v1/attendance) ---

  Future<List<Map<String, dynamic>>> fetchStaffRaw() async {
    final json = await _getJson('/api/v1/staff');
    return _extractList(json, const ['data', 'staff'])
        .where((s) => '${s['status'] ?? ''}'.toLowerCase() != 'removed')
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchMonthlyAttendance(
      String yearMonth) async {
    final json = await _getJson('/api/v1/attendance/monthly/$yearMonth');
    final list = json['staff'];
    if (list is List) {
      return list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  Future<void> markAttendance({
    required int staffId,
    required String attendanceDate,
    required String status,
    double overtimeHours = 0,
  }) async {
    await _postJson('/api/v1/attendance/mark', {
      'staffId': staffId,
      'attendanceDate': attendanceDate,
      'status': status,
      'overtimeHours': overtimeHours,
    });
  }

  Future<void> saveSalaryConfig({
    required int staffId,
    required double baseSalary,
    required int workingDaysPerMonth,
    required double overtimeRate,
  }) async {
    await _postJson('/api/v1/attendance/salary/config', {
      'staffId': staffId,
      'baseSalary': baseSalary,
      'workingDaysPerMonth': workingDaysPerMonth,
      'overtimeRate': overtimeRate,
    });
    await _putJson('/api/v1/staff/$staffId', {'salary': baseSalary});
  }

  Future<Map<String, dynamic>> calculateSalary({
    required int staffId,
    required String yearMonth,
  }) async {
    final json = await _postJson('/api/v1/attendance/salary/calculate', {
      'staffId': staffId,
      'yearMonth': yearMonth,
    });
    return json['slip'] is Map
        ? Map<String, dynamic>.from(json['slip'] as Map)
        : _dataOf(json);
  }

  /// What is still open with somebody who leaves: this month's slip and advances not yet taken off a salary.
  Future<({String month, bool slipMissing, double advance})> fetchOpenSalary(
      String staffId) async {
    final data = _dataOf(await _getJson('/api/v1/staff/$staffId/open-salary'));
    return (
      month: '${data['month'] ?? ''}',
      slipMissing: data['slipMissing'] == true,
      advance: doubleOrNull(data['pendingAdvance']) ?? 0,
    );
  }

  /// The salary slips made for [yearMonth] (2027-01).
  Future<List<Map<String, dynamic>>> fetchSalarySlips(String yearMonth) async =>
      _extractList(
          await _getJson('/api/v1/attendance/salary/slips/$yearMonth'),
          const ['slips']);

  Future<void> approveSalarySlip(int staffId, String yearMonth) => _putJson(
      '/api/v1/attendance/salary/slip/$staffId/$yearMonth/approve', const {});

  Future<void> rejectSalarySlip(
          int staffId, String yearMonth, String reason) =>
      _putJson('/api/v1/attendance/salary/slip/$staffId/$yearMonth/reject',
          {'reason': reason});

  Future<Map<String, dynamic>> fetchSalaryAdvancesSummary(
      String yearMonth) async {
    final json = await _getJson(
      '/api/v1/attendance/salary/advances',
      {'month': yearMonth},
    );
    return _dataOf(json);
  }

  Future<Map<String, dynamic>> fetchStaffSalaryAdvances(int staffId) async {
    final json = await _getJson('/api/v1/attendance/salary/advances/$staffId');
    return _dataOf(json);
  }

  Future<void> giveStaffSalaryAdvance({
    required int staffId,
    required double amount,
    required String date,
    required String paymentMethod,
    String note = '',
    required String ownerCode,
  }) async {
    await _postJson('/api/v1/attendance/salary/advances/$staffId', {
      'amount': amount,
      'date': date,
      'paymentMethod': paymentMethod,
      'note': note,
      'ownerCode': ownerCode,
    });
  }

  Future<void> deleteStaffSalaryAdvance({
    required int staffId,
    required dynamic advanceId,
  }) async {
    await _requestJson(
      'DELETE',
      '/api/v1/attendance/salary/advances/$staffId/$advanceId',
    );
  }

  // --- Recipes (/api/v1/recipes) ---

  Future<List<Map<String, dynamic>>> fetchRecipes() async {
    final json = await _getJson('/api/v1/recipes');
    return _extractList(json, const ['data', 'recipes']);
  }

  Future<Map<String, dynamic>> fetchRecipeById(dynamic id) async =>
      _dataOf(await _getJson('/api/v1/recipes/$id'));

  Future<Map<String, dynamic>> createRecipe({
    required int menuItemId,
    required double yieldAmount,
    String prepNotes = '',
  }) async =>
      _dataOf(await _postJson('/api/v1/recipes', {
        'menu_item_id': menuItemId,
        'yield_amount': yieldAmount,
        'prep_notes': prepNotes,
      }));

  Future<void> updateRecipe({
    required dynamic id,
    required double yieldAmount,
    String prepNotes = '',
  }) async {
    await _putJson('/api/v1/recipes/$id', {
      'yield_amount': yieldAmount,
      'prep_notes': prepNotes,
    });
  }

  Future<void> deleteRecipe(dynamic id) async {
    await _requestJson('DELETE', '/api/v1/recipes/$id');
  }

  Future<List<Map<String, dynamic>>> fetchRecipeLines(dynamic recipeId) async {
    final json = await _getJson('/api/v1/recipes/$recipeId/lines');
    return _extractList(json, const ['data', 'lines']);
  }

  Future<void> addRecipeLine({
    required dynamic recipeId,
    required int stockItemId,
    required double quantity,
    required String unit,
    bool isOptional = false,
  }) async {
    await _postJson('/api/v1/recipes/$recipeId/lines', {
      'stock_item_id': stockItemId,
      'quantity': quantity,
      'unit': unit,
      'is_optional': isOptional,
    });
  }

  Future<void> updateRecipeLine({
    required dynamic recipeId,
    required dynamic lineId,
    required double quantity,
    required String unit,
    required bool isOptional,
  }) =>
      _putJson('/api/v1/recipes/$recipeId/lines/$lineId', {
        'quantity': quantity,
        'unit': unit,
        'is_optional': isOptional,
      });

  /// `recipe_cost`, `food_cost_percent` and `margin` of one portion of a dish sold at [price].
  Future<Map<String, dynamic>> fetchFoodCost(
          int menuItemId, double price) async =>
      _dataOf(await _getJson(
          '/api/v1/recipes/menu/$menuItemId/cost', {'sale_price': '$price'}));

  Future<void> deleteRecipeLine(dynamic recipeId, dynamic lineId) async {
    await _requestJson('DELETE', '/api/v1/recipes/$recipeId/lines/$lineId');
  }

  Future<List<Map<String, dynamic>>> fetchRecipeModifiers(
      dynamic recipeId) async {
    final json = await _getJson('/api/v1/recipes/$recipeId/modifiers');
    return _extractList(json, const ['data', 'modifiers']);
  }

  Future<Map<String, dynamic>> resolveRecipeDetailed({
    required dynamic recipeId,
    required double quantity,
  }) async =>
      _dataOf(await _postJson('/api/v1/recipes/$recipeId/resolve/detailed', {
        'quantity': quantity,
      }));

  Future<Map<String, dynamic>> calculateRecipeCost({
    required dynamic recipeId,
    required double quantity,
    List<int> modifierIds = const [],
  }) async =>
      _dataOf(await _postJson('/api/v1/recipes/$recipeId/cost', {
        'quantity': quantity,
        'modifier_ids': modifierIds,
      }));

  // --- Stock Management (/api/v1/stock) ---

  Future<Map<String, dynamic>> fetchStockSummary() async =>
      _dataOf(await _getJson('/api/v1/stock/dashboard/summary'));

  Future<List<Map<String, dynamic>>> fetchStockItems({
    String? category,
    String? search,
  }) async {
    final q = <String, String>{};
    if (category != null && category.isNotEmpty) q['category'] = category;
    if (search != null && search.isNotEmpty) q['search'] = search;
    final json = await _getJson('/api/v1/stock/items', q.isEmpty ? null : q);
    return _extractList(json, const ['data', 'items']);
  }

  Future<void> createStockItem(Map<String, dynamic> item) =>
      _postJson('/api/v1/stock/items', item);

  /// One stock item; `batches` too when it is perishable.
  Future<Map<String, dynamic>> fetchStockItem(int id) async =>
      _dataOf(await _getJson('/api/v1/stock/items/$id'));

  /// `total_used`, `days`, `dishes` and `changes` of an item in a period (YYYY-MM-DD).
  Future<Map<String, dynamic>> fetchStockUsage(
          int id, String from, String to) async =>
      _dataOf(await _getJson(
          '/api/v1/stock/items/$id/usage', {'from': from, 'to': to}));

  /// How long the stock lasts, worked out from the last 7 days.
  Future<Map<String, dynamic>> fetchStockForecast(int id) async =>
      _dataOf(await _getJson('/api/v1/stock/items/$id/consumption'));

  Future<List<Map<String, dynamic>>> fetchStockRecipes(int id) async =>
      _extractList(
          await _getJson('/api/v1/stock/items/$id/recipes'), const ['recipes']);

  /// The last 20 purchases of an item.
  Future<List<Map<String, dynamic>>> fetchStockPurchases(int id) async =>
      _extractList(await _getJson('/api/v1/stock/items/$id/conversion-details'),
          const ['purchase_lines']);

  Future<List<Map<String, dynamic>>> fetchExpiringStock() async =>
      _extractList(
          await _getJson(
              '/api/v1/stock/alerts/expiry', const {'daysThreshold': '7'}),
          const ['items']);

  /// Corrects the stock by [quantity] base units: below zero for a loss.
  Future<void> adjustStock({
    required int itemId,
    required String reason,
    required double quantity,
    required double unitCost,
    String description = '',
  }) =>
      _postJson('/api/v1/stock/adjust', {
        'stock_item_id': itemId,
        'reason': reason,
        'quantity_adjusted': quantity,
        'unit_cost': unitCost,
        'description': description,
      });

  Future<List<Map<String, dynamic>>> fetchStockAdjustments() async =>
      _extractList(
          await _getJson('/api/v1/stock/adjust'), const ['adjustments']);

  /// Goods received: a new note, or with [id] a changed one. The stock follows.
  Future<void> saveGrn(Map<String, dynamic> grn, {int? id}) => id == null
      ? _postJson('/api/v1/stock/grn', grn)
      : _requestJson('PATCH', '/api/v1/stock/grn/$id', body: grn);

  Future<Map<String, dynamic>> fetchGrn(int id) async =>
      _dataOf(await _getJson('/api/v1/stock/grn/$id'));

  Future<List<Map<String, dynamic>>> fetchGrnChanges(int id) async =>
      _extractList(
          await _getJson('/api/v1/stock/grn/$id/history'), const ['history']);

  Future<void> deleteGrn(int id, String reason) =>
      _requestJson('DELETE', '/api/v1/stock/grn/$id',
          body: {'delete_reason': reason});

  /// Reads a supplier's bill from a photo: `supplier`, `invoice_date`, `confidence` and `items`.
  /// Names the server does not know yet become stock items.
  Future<Map<String, dynamic>> readBillPhoto(
    Uint8List photo, {
    bool retryAuth = true,
  }) async {
    final isPng = photo.length > 1 && photo[0] == 0x89 && photo[1] == 0x50;
    const line = '----LiveRestroBillPhoto';
    final resp = await _client
        .post(
          _uri('/api/v1/stock/upload', null),
          headers: {
            ..._headers(),
            'Content-Type': 'multipart/form-data; boundary=$line',
          },
          body: Uint8List.fromList([
            ...utf8.encode('--$line\r\n'
                'Content-Disposition: form-data; name="file"; filename="bill.${isPng ? 'png' : 'jpg'}"\r\n'
                'Content-Type: image/${isPng ? 'png' : 'jpeg'}\r\n\r\n'),
            ...photo,
            ...utf8.encode('\r\n--$line--\r\n'),
          ]),
        )
        .timeout(const Duration(minutes: 1));
    if (resp.statusCode == 401 && retryAuth && await _tryRefreshAuth()) {
      return readBillPhoto(photo, retryAuth: false);
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) throw _errorOf(resp);
    final saved = _dataOf(jsonDecode(resp.body) as Map<String, dynamic>);
    return _dataOf(await _requestJson(
      'POST',
      '/api/v1/stock/process-grn-photo',
      body: {'photoPath': saved['filePath']},
      timeout: const Duration(minutes: 2),
    ));
  }

  Future<List<Map<String, dynamic>>> fetchStockGrnHistory() async {
    final json = await _getJson('/api/v1/stock/grn');
    return _extractList(json, const ['data', 'grns', 'records']);
  }

  // --- Reports worked out by the server (/reports, /stock/reports, /cogs) ---
  /// The whole answer: `data` with totals and rows, and for GSTR-1 also `validation`.
  Future<Map<String, dynamic>> fetchServerReport(
    String path, {
    required int outletId,
    Map<String, String> query = const {},
  }) =>
      _getJson('/api/v1/$path', {..._outletQuery(outletId), ...query});

  /// A report as a file: CSV, and for GSTR-1 also Excel, PDF and JSON.
  Future<Uint8List> fetchReportFile(
    String path, {
    required int outletId,
    Map<String, String> query = const {},
  }) =>
      _getBytes('/api/v1/$path', query: {..._outletQuery(outletId), ...query});

  /// Saves the cash of a day and gives its closing report. [actualCash] null = not counted yet.
  Future<Map<String, dynamic>> saveCashierClosing({
    required String date,
    required double openingCash,
    required double? actualCash,
    required String notes,
  }) async =>
      _dataOf(await _postJson('/api/v1/reports/cashier-closing', {
        'date': date,
        'openingCash': openingCash,
        'actualCash': actualCash,
        'notes': notes,
      }));

  // --- Audit Logs (/api/v1/audit-logs) ---
  Future<List<Map<String, dynamic>>> fetchAuditLogs({
    required int outletId,
  }) async {
    final json = await _getJson(
        '/api/v1/audit-logs', {..._outletQuery(outletId), 'limit': '100'});
    return _extractList(json, const ['logs', 'audit_logs']);
  }

  // --- Loyalty Program (/api/v1/loyalty/program) ---
  Future<Map<String, dynamic>> fetchLoyaltyProgram() async {
    final data = _dataOf(await _getJson('/api/v1/loyalty/program'));
    return data['program'] is Map
        ? Map<String, dynamic>.from(data['program'] as Map)
        : data;
  }

  Future<Map<String, dynamic>> fetchLoyaltyStats() async {
    final data = _dataOf(await _getJson('/api/v1/loyalty/stats'));
    return data['stats'] is Map
        ? Map<String, dynamic>.from(data['stats'] as Map)
        : data;
  }

  Future<List<Map<String, dynamic>>> fetchLoyaltyCustomers() async =>
      _extractList(
          await _getJson('/api/v1/loyalty/customers'), const ['customers']);

  /// Points earned and used by one customer, newest first.
  Future<List<Map<String, dynamic>>> fetchLoyaltyTransactions(
          String phone) async =>
      _extractList(
          await _getJson(
              '/api/v1/loyalty/customer/${Uri.encodeComponent(phone)}/transactions'),
          const ['transactions']);

  /// The server overwrites every field, so [body] has to hold all of them.
  Future<void> updateLoyaltyProgram(Map<String, dynamic> body) async {
    await _putJson('/api/v1/loyalty/program', body);
  }

  /// Everything that happened to one order, oldest first.
  Future<List<Map<String, dynamic>>> fetchOrderHistory(int orderId) async =>
      _extractList(await _getJson('/api/v1/logs/order-audit-trail/$orderId'),
          const ['events']);

  // --- Printers (/api/v1/printers) ---
  /// Printers under the names the printer page reads.
  Future<List<Map<String, dynamic>>> fetchPrinters({
    required int outletId,
  }) async {
    final json = await _getJson('/api/v1/printers', _outletQuery(outletId));
    return [
      for (final p in _extractList(json, const ['printers']))
        {
          ...p,
          'id': p['printer_id'] ?? p['id'],
          'role': switch ('${p['print_type']}') {
            'bill' => 'Bill Only',
            'kot' => 'KOT Only',
            'kot-item' => 'Item Wise KOT',
            _ => 'Bill & KOT',
          },
          'type': p['printer_type'] ?? 'thermal',
          'connection_type': switch ('${p['connection_type']}') {
            'network' || 'wifi' || 'lan' || 'ethernet' => 'network',
            'bluetooth' => 'bluetooth',
            _ => 'usb',
          },
          'device_path': '${p['ip_address'] ?? ''}'.isNotEmpty
              ? '${p['ip_address']}:${p['port'] ?? 9100}'
              : p['device_name'] ?? '',
          'is_enabled': p['enabled'] ?? 1,
        },
    ];
  }

  /// Adds a printer, or saves the one with [id]. [device] is an address like 192.168.1.50:9100, or a printer name.
  Future<void> savePrinter({
    String? id,
    required String name,
    required String role,
    required String connection,
    required String device,
    required bool enabled,
  }) async {
    final address = device.split(':');
    final body = {
      'printer_name': name,
      'connection_type': connection,
      'print_type': switch (role) {
        'Bill Only' => 'bill',
        'KOT Only' => 'kot',
        'Item Wise KOT' => 'kot-item',
        _ => 'all',
      },
      'enabled': enabled ? 1 : 0,
      if (connection == 'network') ...{
        'ip_address': address.first.trim(),
        'port': int.tryParse(address.last) ?? 9100,
      } else
        'device_name': device,
    };
    if (id == null) {
      await _postJson('/api/v1/printers', {...body, 'printer_type': 'thermal'});
      return;
    }
    // Without is_default the server takes the main-printer mark off
    final now = _dataOf(await _getJson('/api/v1/printers/$id'));
    final row = now['printer'] is Map ? now['printer'] as Map : now;
    await _putJson('/api/v1/printers/$id', {
      ...body,
      'is_default': intOrNull(row['is_default']) ?? 0,
    });
  }

  /// Whether the print program on the restaurant's PC runs, and the last slips it got.
  Future<({bool online, List<Map<String, dynamic>> jobs})>
      fetchPrintServer() async {
    final status = _dataOf(await _getJson('/api/v1/printer-server/status'));
    final jobs =
        await _getJson('/api/v1/printer-server/jobs', const {'limit': '20'});
    return (
      online: status['status'] == 'online',
      jobs: _extractList(jobs, const ['jobs']),
    );
  }

  Future<void> cancelPrintJob(String jobId) =>
      _postJson('/api/v1/printer-server/jobs/$jobId/cancel', const {});

  /// Prints a slip again that failed.
  Future<void> retryPrintJob(String jobId) =>
      _postJson('/api/v1/printer-server/jobs/$jobId/retry', const {});

  /// 'complete': the printer gets every dish. 'category-wise': only the dishes chosen for it.
  Future<void> setPrinterMode(String printerId, String mode) => _putJson(
      '/api/v1/printers/$printerId/mode', {'print_mode': mode});

  /// The menu by category with what prints on this printer.
  Future<Map<String, dynamic>> fetchPrinterDishes(String printerId) async =>
      _dataOf(await _getJson('/api/v1/printers/$printerId/items'));

  /// Takes one dish, or without [itemId] the whole category, to this printer or away from it. Returns the new state.
  Future<Map<String, dynamic>> choosePrinterDishes(
    String printerId, {
    required int categoryId,
    int? itemId,
    required bool selected,
  }) async =>
      _dataOf(await _putJson('/api/v1/printers/$printerId/items', {
        'category_id': categoryId,
        if (itemId != null) 'item_ids': [itemId],
        'selected': selected,
      }));

  Future<void> testPrinter(String printerId) =>
      _postJson('/api/v1/printers/$printerId/test', const {});

  /// The token the print program logs in with; empty when the restaurant has none.
  Future<String> fetchPrinterToken() async {
    try {
      return '${(await _getJson('/api/v1/printers/token/auth'))['token'] ?? ''}';
    } on ApiException catch (e) {
      if (e.statusCode == 404) return '';
      rethrow;
    }
  }

  Future<void> deletePrinter(String printerId) async {
    await _requestJson('DELETE', '/api/v1/printers/$printerId');
  }

  /// The code in the QR of each table, by table id.
  Future<Map<int, String>> fetchTableQrTokens(
    String publicUrl, {
    required int outletId,
  }) async {
    final zones = _dataOf(await _getJson('/api/v1/qr-codes/customer-menu/all',
        {..._outletQuery(outletId), 'baseUrl': publicUrl}))['zones'];
    return {
      for (final z in zones is Map ? zones.values : const [])
        for (final t
            in z is Map && z['tables'] is List ? z['tables'] as List : const [])
          if (t is Map && intOrNull(t['table_id']) != null && t['token'] != null)
            intOrNull(t['table_id'])!: '${t['token']}',
    };
  }

  // --- Company & Tax Settings (/api/v1/company/:restaurantId/*) ---
  Future<Map<String, dynamic>> fetchCompanyDetails(int restaurantId) async {
    return _getJson('/api/v1/company/$restaurantId');
  }

  /// Where the restaurant is, and if staff with "Geofence Login" may log in only there. Owner only.
  Future<void> updateRestaurantLocation({
    required double latitude,
    required double longitude,
    required double radiusMeters,
    required bool restrict,
  }) =>
      _putJson('/api/v1/restaurant/location', {
        'latitude': latitude,
        'longitude': longitude,
        'radiusMeters': radiusMeters,
        'enableRestriction': restrict,
      });

  /// The newest backups on the server, and how many there are.
  Future<({List<Map<String, dynamic>> rows, int total})> fetchBackups() async {
    final json = await _getJson('/api/v1/backup/list', const {'limit': '20'});
    final rows = _extractList(json, const ['backups']);
    return (rows: rows, total: intOrNull(_dataOf(json)['total']) ?? rows.length);
  }

  Future<Map<String, dynamic>> fetchBackupSchedule() async =>
      _dataOf(await _getJson('/api/v1/backup/schedule/get'));

  /// [schedule] needs every field: the server puts its standard value where one is missing.
  Future<void> saveBackupSchedule(Map<String, dynamic> schedule) =>
      _putJson('/api/v1/backup/schedule/update', schedule);

  // --- WhatsApp e-bills (owner) ---
  Future<Map<String, dynamic>> fetchWhatsAppSettings() async =>
      _dataOf(await _getJson('/api/v1/whatsapp/settings'));

  Future<void> setWhatsAppEnabled(bool enabled) =>
      _putJson('/api/v1/whatsapp/enabled', {'enabled': enabled});

  Future<void> setWhatsAppReview(bool include) =>
      _putJson('/api/v1/whatsapp/settings', {'include_review': include});

  Future<void> sendWhatsAppTest(String phone) =>
      _postJson('/api/v1/whatsapp/test', {'phone': phone});

  /// The e-bill wallet: balance, price of one e-bill and the last 50 movements.
  Future<({Map<String, dynamic> wallet, List<Map<String, dynamic>> moves})>
      fetchWallet() async {
    final json = await _getJson('/api/v1/wallet');
    return (
      wallet: _dataOf(json),
      moves: _extractList(json, const ['transactions']),
    );
  }

  /// The server answers only when the whole backup is written, which can take long.
  Future<void> createBackup() => _requestJson(
        'POST',
        '/api/v1/backup/create',
        body: const {},
        timeout: const Duration(minutes: 3),
      );

  Future<bool> fetchQrOrdersOnline() async {
    try {
      final data = _dataOf(await _getJson('/api/v1/settings/qr-orders-online'));
      return data['online'] != false && data['online'] != 0;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return true;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> fetchTaxSettings(int restaurantId) async {
    return _getJson('/api/v1/company/$restaurantId/tax-settings');
  }
}

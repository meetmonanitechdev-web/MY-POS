import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../api/live_restro_api.dart';
import '../api/server_discovery.dart';
import '../data/mock_data.dart';
import '../data/rbac_models.dart';
import '../storage/prefs_storage.dart';
import '../voice/voice_announcer.dart';

/// Supported receipt & KOT print drivers (silent printing by default).
enum PrinterDriverMode {
  silentAuto('Silent Print (Auto)'),
  bluetooth('Bluetooth Thermal (Silent)'),
  usbOtg('USB Type-C / OTG (Silent)'),
  escposTcp('LAN Thermal :9100 (Silent)'),
  windowsSpooler('PC Windows Printer (Silent)'),
  previewOnly('Thermal Receipt Preview'),
  systemSpooler('System Print / PDF Dialog');

  const PrinterDriverMode(this.label);
  final String label;
}

/// Global reactive state for LiveRestro Admin & POS, synced with the live API.
class AppState extends ChangeNotifier {
  AppState({
    LiveRestroApi? api,
    this.enableLiveSync = true,
    bool? enableAutoDiscovery,
  })  : _api = api ?? LiveRestroApi(),
        _hasCustomApi = api != null,
        _enableAutoDiscovery = enableAutoDiscovery ?? (api == null),
        isAuthenticated = !enableLiveSync,
        _orders = enableLiveSync
            ? <OrderRecord>[]
            : List<OrderRecord>.from(MockData.initialOrders()),
        _pendingQrOrders = enableLiveSync
            ? <QrOrder>[]
            : List<QrOrder>.from(MockData.initialQrOrders()),
        _menuItems = enableLiveSync ? const [] : _fallbackMenu,
        _tables = enableLiveSync ? const [] : fallbackTables,
        _lastUpdated = DateTime.now() {
    _assignDailyTokens();
    if (!_hasCustomApi) {
      _api.onTokensUpdated = (token, refresh) {
        unawaited(PrefsStorage.setString('auth_token', token));
        unawaited(PrefsStorage.setString('refresh_token', refresh));
      };
      _api.onEndpointsUpdated = (cfg) {
        unawaited(
          PrefsStorage.setString('api_endpoints_json', jsonEncode(cfg.toJson())),
        );
      };
    }
    if (enableLiveSync) {
      unawaited(_bootstrapLiveConnection());
      _resetPollTimer(seconds: 15);
    }
  }

  void _resetPollTimer({required int seconds}) {
    _pollTimer?.cancel();
    if (!enableLiveSync || _disposed) return;
    _pollTimer = Timer.periodic(
      Duration(seconds: seconds.clamp(3, 60)),
      (_) => syncFromApi(silent: true),
    );
  }

  static const List<String> dateFilters = [
    "Today's Overview",
    'Yesterday',
    'Last 7 Days',
    'This Month',
    'All Time',
  ];

  static const List<MenuItemOption> _fallbackMenu = [
    MenuItemOption(
      id: 1,
      name: 'Paneer Tikka',
      price: 320,
      isVeg: true,
      category: 'Starters',
    ),
    MenuItemOption(
      id: 2,
      name: 'Butter Chicken',
      price: 410,
      isVeg: false,
      category: 'Mains',
    ),
    MenuItemOption(
      id: 3,
      name: 'Dal Makhani',
      price: 280,
      isVeg: true,
      category: 'Mains',
    ),
    MenuItemOption(
      id: 4,
      name: 'Garlic Naan',
      price: 75,
      isVeg: true,
      category: 'Breads',
    ),
    MenuItemOption(
      id: 5,
      name: 'Veg Biryani',
      price: 310,
      isVeg: true,
      category: 'Rice',
    ),
    MenuItemOption(
      id: 6,
      name: 'Masala Chaas',
      price: 90,
      isVeg: true,
      category: 'Beverages',
    ),
  ];

  static const List<TableOption> fallbackTables = [
    TableOption(
      id: 1,
      name: 'Ac Hall - Table 1',
      shortName: 'Table 1',
      zone: 'AC HALL',
      capacity: 4,
      status: 'available',
    ),
    TableOption(
      id: 2,
      name: 'Ac Hall - Table 2',
      shortName: 'Table 2',
      zone: 'AC HALL',
      capacity: 4,
      status: 'available',
    ),
    TableOption(
      id: 3,
      name: 'Ac Hall - Table 3',
      shortName: 'Table 3',
      zone: 'AC HALL',
      capacity: 4,
      status: 'running_kot',
      runningBill: 1523,
      elapsedMinutes: 42,
    ),
    TableOption(
      id: 4,
      name: 'Dining Hall - Table 1',
      shortName: 'Table 1',
      zone: 'DINING HALL',
      capacity: 4,
      status: 'available',
    ),
    TableOption(
      id: 5,
      name: 'Dining Hall - Table 2',
      shortName: 'Table 2',
      zone: 'DINING HALL',
      capacity: 4,
      status: 'bill_requested',
      runningBill: 1313,
      elapsedMinutes: 18,
    ),
    TableOption(
      id: 6,
      name: 'Dining Hall - Table 3',
      shortName: 'Table 3',
      zone: 'DINING HALL',
      capacity: 6,
      status: 'available',
    ),
  ];

  final LiveRestroApi _api;
  final bool enableLiveSync;
  final bool _hasCustomApi;
  final bool _enableAutoDiscovery;
  Timer? _pollTimer;
  Timer? _reconnectTimer;
  StreamSubscription<Map<String, dynamic>>? _sseSub;
  http.Client? _sseClient;
  bool _disposed = false;
  int _lastSeenRevision = 0;
  int _stateEpoch = 0;
  bool _resyncQueued = false;

  bool isOnline = true;
  bool soundEnabled = true;
  bool showMenuPrices = true;
  bool isKitchenSectionActive = false;
  bool hideRevenue = false;
  bool customerDetailsPickup = true;
  String currentUserPhone = '';
  String currentUserEmail = '';
  String currentUserRoleId = 'role_admin';
  String currentUserPhotoBase64 = '';
  final Map<String, String> _userPhotosByPhone = {};
  final Map<int, Map<String, dynamic>> _outletProfiles = {};

  String userPhotoForPhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.isNotEmpty) {
      final cached = _userPhotosByPhone[digits];
      if (cached != null && cached.isNotEmpty) return cached;
      final u = findUserByPhone(digits);
      if (u != null && u.photoBase64.isNotEmpty) return u.photoBase64;
    }
    return '';
  }

  void _saveUserPhotos() {
    unawaited(
        PrefsStorage.setString('user_photos_json', jsonEncode(_userPhotosByPhone)));
  }

  void _saveOutletProfiles() {
    final enc = <String, dynamic>{
      for (final e in _outletProfiles.entries) '${e.key}': e.value,
    };
    unawaited(PrefsStorage.setString('outlet_profiles_json', jsonEncode(enc)));
  }

  void _saveCurrentOutletProfileToMap() {
    _outletProfiles[selectedOutletId] = {
      'name': customRestaurantName,
      'address': restaurantAddress,
      'phone': restaurantPhone,
      'gstin': restaurantGstin,
      'fssai': restaurantFssai,
      'tagline': restaurantTagline,
      'footer': restaurantFooter,
      'qrBase64': paymentQrBase64,
      'qrEscPosBase64': paymentQrEscPosBase64,
      'upiId': merchantUpiId,
    };
    _saveOutletProfiles();
  }

  void _applyOutletProfile(
    int outletId, {
    String? fallbackName,
    String? fallbackPhone,
  }) {
    final prof = _outletProfiles[outletId];
    if (prof != null) {
      customRestaurantName = (prof['name'] ?? '').toString().trim();
      if (customRestaurantName.isEmpty &&
          fallbackName != null &&
          fallbackName.trim().isNotEmpty) {
        customRestaurantName = fallbackName.trim();
      }
      restaurantAddress = (prof['address'] ?? '').toString();
      restaurantPhone = (prof['phone'] ?? '').toString();
      if (restaurantPhone.isEmpty &&
          fallbackPhone != null &&
          fallbackPhone.trim().isNotEmpty) {
        restaurantPhone = fallbackPhone.trim();
      }
      restaurantGstin = (prof['gstin'] ?? '').toString();
      restaurantFssai = (prof['fssai'] ?? '').toString();
      restaurantTagline = (prof['tagline'] ?? '').toString();
      final ftr = (prof['footer'] ?? '').toString().trim();
      restaurantFooter = ftr.isEmpty ? 'Thank You! Visit Again!' : ftr;
      paymentQrBase64 = (prof['qrBase64'] ?? '').toString();
      paymentQrEscPosBase64 = (prof['qrEscPosBase64'] ?? '').toString();
      merchantUpiId = (prof['upiId'] ?? '').toString();
    } else {
      customRestaurantName = (fallbackName ?? '').trim();
      restaurantAddress = '';
      restaurantPhone = (fallbackPhone ?? '').trim();
      restaurantGstin = '';
      restaurantFssai = '';
      restaurantTagline = '';
      restaurantFooter = 'Thank You! Visit Again!';
      paymentQrBase64 = '';
      paymentQrEscPosBase64 = '';
      merchantUpiId = '';
      if (customRestaurantName.isNotEmpty || restaurantPhone.isNotEmpty) {
        _saveCurrentOutletProfileToMap();
      }
    }
    unawaited(PrefsStorage.setString('selected_outlet_id', '$outletId'));
    unawaited(PrefsStorage.setString('restaurant_name', customRestaurantName));
  }

  String get activeUserEmail {
    if (currentUserEmail.trim().isNotEmpty) return currentUserEmail.trim();
    final digits = currentUserPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.isNotEmpty) return '+91$digits@liverestro.local';
    return 'admin@liverestro.local';
  }

  void updateUserProfile({
    required String name,
    required String email,
    String? photoBase64,
  }) {
    if (name.trim().isNotEmpty) {
      currentUserName = name.trim();
    }
    currentUserEmail = email.trim();
    if (photoBase64 != null) {
      currentUserPhotoBase64 = photoBase64.trim();
    }
    final digits = currentUserPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.isNotEmpty) {
      if (photoBase64 != null) {
        if (currentUserPhotoBase64.isEmpty) {
          _userPhotosByPhone.remove(digits);
        } else {
          _userPhotosByPhone[digits] = currentUserPhotoBase64;
        }
        _saveUserPhotos();
      }
      final idx = _staffUsers.indexWhere((u) => u.phone == digits);
      if (idx >= 0) {
        _staffUsers[idx] = _staffUsers[idx].copyWith(
          name: currentUserName,
          email: currentUserEmail,
          photoBase64: photoBase64 != null
              ? currentUserPhotoBase64
              : _staffUsers[idx].photoBase64,
        );
        unawaited(PrefsStorage.setString(
            'rbac_users_json', PosStaffUser.encodeList(_staffUsers)));
      }
    }
    notifyListeners();
  }
  final List<PosRole> _roles = PosRole.defaultRoles();
  final List<PosStaffUser> _staffUsers = PosStaffUser.defaultUsers().toList();

  List<PosRole> get roles => List.unmodifiable(_roles);
  List<PosStaffUser> get staffUsers => List.unmodifiable(
        _staffUsers.where((u) => u.outletId == selectedOutletId),
      );
  List<PosStaffUser> get allStaffUsers => List.unmodifiable(_staffUsers);

  PosRole get activeRole => _roles.firstWhere(
        (r) => r.id == currentUserRoleId,
        orElse: () => _roles.first,
      );

  bool hasPermission(AppPermission perm) {
    final roleLow = currentUserRole.toLowerCase();
    if (currentUserRoleId == 'role_admin' ||
        roleLow.contains('admin') ||
        roleLow == 'owner' ||
        roleLow == 'offline staff') {
      return true;
    }
    return activeRole.has(perm);
  }

  bool get hasAnyAdminPermission =>
      hasPermission(AppPermission.manageMenu) ||
      hasPermission(AppPermission.manageCombos) ||
      hasPermission(AppPermission.manageStaffRoles) ||
      hasPermission(AppPermission.manageAdminSettings) ||
      hasPermission(AppPermission.viewReports) ||
      hasPermission(AppPermission.manageBanquet);
  double fontScale = 1.0;
  double cgstRate = 0.025;
  double sgstRate = 0.025;
  double taxRate = 0.05;
  double get cgstPercent => cgstRate * 100.0;
  double get sgstPercent => sgstRate * 100.0;
  int get taxPercent => (taxRate * 100).round();
  PrinterDriverMode printerDriverMode = PrinterDriverMode.silentAuto;
  String printerBtName = '';
  String printerBtAddress = '';
  String printerUsbName = '';
  int printerUsbVendorId = 0;
  int printerUsbProductId = 0;
  String printerHost = '';
  int printerPort = 9100;
  int printerPaperWidthMm = 58;
  bool printerAutoCut = true;
  String printerWindowsName = '';
  String googleReviewUrl = 'https://g.page/r/LiveRestro/review';
  String selectedDateFilter = "Today's Overview";
  String dashboardPreset = 'Today';
  DateTime? dashboardFromDate;
  DateTime? dashboardToDate;
  int dashboardFromMinutes = 0;
  int dashboardToMinutes = 23 * 60 + 59;
  OrderType? dashboardOrderType;
  PaymentMethodType? dashboardPaymentMethod;
  int selectedOutletId = 79;
  bool isAuthenticated = true;
  bool initialAdminDashboard = false;
  String rememberedPhone = '';
  String currentUserName = 'Meet Monani';
  String currentUserRole = 'Admin';

  bool get isAdminUser =>
      currentUserRoleId == 'role_admin' ||
      currentUserRole.toLowerCase() == 'admin' ||
      currentUserRole.toLowerCase() == 'owner';
  DateTime _lastUpdated;

  final Set<String> _knownOrderIds = {};
  final List<String> _pendingKitchenAnnouncements = [];
  bool _seededKnownOrders = false;

  bool isApiConnected = false;
  bool isLiveStreamConnected = false;
  bool isSyncing = false;
  bool isDiscoveringServer = false;
  String? lastApiError;
  int liveNoticeSeq = 0;
  String? latestLiveNotice;

  final List<_PendingMutation> _pendingMutations = [];
  final Map<String, String> _localToServerId = {};
  final List<OrderAuditEvent> _localAuditEvents = [];
  List<OrderAuditEvent> get localAuditEvents =>
      List.unmodifiable(_localAuditEvents);

  DashboardSnapshot? _liveDashboard;
  List<OutletOption> _outlets = const [];
  List<MenuItemOption> _menuItems = const [];
  List<MenuAddonOption> _menuAddons = const [];
  List<MenuAddonOption> get menuAddons => _menuAddons;
  List<TableOption> _tables = const [];
  List<OrderRecord> _orders;
  List<QrOrder> _pendingQrOrders;
  List<HeldCartOrder> _heldCartOrders = const [];
  List<BogoOfferRule> _bogoOffers = const [];
  Map<int, int> _liveKotIdByOrderId = const {};

  void _resetOutletScopedCache() {
    _liveDashboard = null;
    _orders = <OrderRecord>[];
    _pendingQrOrders = <QrOrder>[];
    _heldCartOrders = const [];
    _tables = const [];
    _menuItems = const [];
    _menuAddons = const [];
    _bogoOffers = const [];
    _liveKotIdByOrderId = const {};
    _lastCatalogSync = null;
    _knownOrderIds.clear();
    _pendingKitchenAnnouncements.clear();
    _seededKnownOrders = false;
    _lastSeenRevision = 0;
  }

  int get pendingSyncCount => _pendingMutations.length;

  String get apiBaseUrl => _api.baseUrl;
  DateTime get lastUpdated => _lastUpdated;
  DashboardSnapshot? get liveDashboard => _liveDashboard;
  List<OutletOption> get outlets => _outlets;
  List<MenuItemOption> get menuItems => enableLiveSync
      ? _menuItems
      : (_menuItems.isEmpty ? _fallbackMenu : _menuItems);
  List<TableOption> get tables => _tables;
  String get authToken => _api.authToken;
  Future<bool> checkApiHealth() async {
    await syncFromApi(silent: true);
    return isApiConnected;
  }
  OrderRecord resolveOrderWithToken(OrderRecord order) {
    _assignDailyTokens();
    return _orders.firstWhere((e) => e.id == order.id, orElse: () => order);
  }

  void _assignDailyTokens() {
    final byDay = <DateTime, List<int>>{};
    for (var i = 0; i < _orders.length; i++) {
      final o = _orders[i];
      if (o.isCancelled || o.bucket == BillBucket.hold) continue;
      final d = businessDateFor(o.createdAt);
      byDay.putIfAbsent(d, () => <int>[]).add(i);
    }
    for (final indices in byDay.values) {
      indices.sort((a, b) {
        final cmp = _orders[a].createdAt.compareTo(_orders[b].createdAt);
        if (cmp != 0) return cmp;
        return _orders[a].id.compareTo(_orders[b].id);
      });
      for (var seq = 0; seq < indices.length; seq++) {
        final idx = indices[seq];
        final wanted = seq + 1;
        if (_orders[idx].dailyTokenNumber != wanted) {
          _orders[idx] = _orders[idx].copyWith(dailyTokenNumber: wanted);
        }
      }
    }
  }

  @override
  void notifyListeners() {
    _assignDailyTokens();
    super.notifyListeners();
  }

  List<OrderRecord> get allOrders => List.unmodifiable(_orders);
  List<QrOrder> get pendingQrOrders => List.unmodifiable(_pendingQrOrders);
  List<BogoOfferRule> get bogoOffers => List.unmodifiable(_bogoOffers);
  List<HeldCartOrder> get heldCartOrders => List.unmodifiable(_heldCartOrders);

  FloorStats get floorStats =>
      _liveDashboard?.floorStats ??
      (enableLiveSync
          ? const FloorStats(
              totalTables: 0,
              availableTables: 0,
              billRequested: 0,
              expectingVacant: 0,
              occupiedTables: 0,
              holdTables: 0,
              reservedTables: 0,
            )
          : MockData.floorStats);

  /// Public/LAN web base URL used inside table QR codes (never localhost).
  String get publicQrBaseUrl {
    final trimmed = apiBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    if (trimmed.isEmpty ||
        trimmed.contains('127.0.0.1') ||
        trimmed.contains('localhost') ||
        trimmed.contains('liverestro.com')) {
      return 'https://pos.liverestro.com';
    }
    return trimmed;
  }

  final Map<int, String> _tableQrTokens = {};
  final Map<String, String> _tableQrTokensByOutlet = {};

  void _syncActiveOutletQrMap() {
    _tableQrTokens.clear();
    final prefix = '$selectedOutletId:';
    _tableQrTokensByOutlet.forEach((k, v) {
      if (k.startsWith(prefix)) {
        final tid = int.tryParse(k.substring(prefix.length));
        if (tid != null && v.isNotEmpty) _tableQrTokens[tid] = v;
      }
    });
  }

  void cacheTableQrTokens(Map<int, String> tokens) {
    if (tokens.isEmpty) return;
    tokens.forEach((tid, tok) {
      if (tok.trim().isEmpty) return;
      _tableQrTokens[tid] = tok.trim();
      _tableQrTokensByOutlet['$selectedOutletId:$tid'] = tok.trim();
    });
    unawaited(PrefsStorage.setString(
        'table_qr_tokens_json', jsonEncode(_tableQrTokensByOutlet)));
    notifyListeners();
  }

  Future<void> syncTableQrTokens() async {
    if (!enableLiveSync || !isApiConnected) return;
    final cleanApi = apiBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    if (cleanApi.isEmpty) return;
    final base = cleanApi.endsWith('/api/v1') ? cleanApi : '$cleanApi/api/v1';
    try {
      final uri = Uri.parse('$base/qr-codes/customer-menu/all').replace(
        queryParameters: {
          'baseUrl': publicQrBaseUrl,
          if (selectedOutletId > 0) 'outlet_id': '$selectedOutletId',
        },
      );
      final res = await http.get(uri, headers: {
        if (authToken.isNotEmpty) 'Authorization': 'Bearer $authToken',
      }).timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return;
      final body = jsonDecode(res.body);
      final zones = (body is Map && body['data'] is Map)
          ? (body['data'] as Map)['zones']
          : null;
      if (zones is Map) {
        final next = <int, String>{};
        for (final z in zones.values) {
          if (z is Map && z['tables'] is List) {
            for (final t in z['tables'] as List) {
              if (t is Map) {
                final tid = (t['table_id'] as num?)?.toInt();
                final tok = (t['token'] ?? '').toString().trim();
                if (tid != null && tok.isNotEmpty) {
                  next[tid] = tok;
                }
              }
            }
          }
        }
        cacheTableQrTokens(next);
      }
    } catch (_) {}
  }

  /// Generates an opaque token-only QR ordering URL so users cannot tamper with table IDs.
  String tableQrUrl(TableOption t) {
    final tok = _tableQrTokens[t.id];
    if (tok != null && tok.isNotEmpty) {
      return '$publicQrBaseUrl/customer-menu?token=$tok';
    }
    return '$publicQrBaseUrl/customer-menu?token=pending-${t.id}';
  }

  // Loyalty Program Configuration (SS 1)
  bool loyaltyProgramActive = false;
  String loyaltyProgramName = 'Loyalty Rewards';
  String loyaltyProgramDesc = 'Earn points on every order';
  double loyaltyPointsPerRupee = 0.10;
  double loyaltyMinOrderAmount = 0.0;
  double loyaltyRedeemPoints = 100.0;
  double loyaltyRedeemValue = 100.0;
  int loyaltyMinRedeemPoints = 10;
  bool loyaltyAllowPartial = true;
  int? loyaltyExpiryDays;

  void updateLoyaltyConfig({
    required bool active,
    required String name,
    required String desc,
    required double pointsPerRupee,
    required double minOrderAmount,
    required double redeemPoints,
    required double redeemValue,
    required int minRedeemPoints,
    required bool allowPartial,
    int? expiryDays,
  }) {
    loyaltyProgramActive = active;
    loyaltyProgramName = name.trim().isEmpty ? 'Loyalty Rewards' : name.trim();
    loyaltyProgramDesc = desc.trim();
    loyaltyPointsPerRupee = pointsPerRupee;
    loyaltyMinOrderAmount = minOrderAmount;
    loyaltyRedeemPoints = redeemPoints;
    loyaltyRedeemValue = redeemValue;
    loyaltyMinRedeemPoints = minRedeemPoints;
    loyaltyAllowPartial = allowPartial;
    loyaltyExpiryDays = expiryDays;
    recordAuditAction(
      action: 'loyalty.update',
      resource: 'loyalty',
      status: 'Success',
      value: active ? 'Active' : 'Inactive',
    );
    if (enableLiveSync && isApiConnected) {
      unawaited(_api
          .updateLoyaltyProgram(
            outletId: selectedOutletId,
            body: {
              'is_active': active ? 1 : 0,
              'program_name': loyaltyProgramName,
              'description': loyaltyProgramDesc,
              'points_per_rupee': pointsPerRupee,
              'min_order_amount': minOrderAmount,
              'points_redemption_value': redeemPoints,
              'redemption_rupee_value': redeemValue,
              'min_points_to_redeem': minRedeemPoints,
              'allow_partial_redemption': allowPartial ? 1 : 0,
              if (expiryDays != null) 'points_expiry_days': expiryDays,
            },
          )
          .catchError((_) => <String, dynamic>{}));
    }
    notifyListeners();
  }

  // Expense Management State (SS 2-3)
  final List<String> expenseCategories = <String>[
    'Ingredients & Groceries',
    'Rent & Lease',
    'Utilities (Electricity / Gas / Water)',
    'Staff Welfare',
    'Packaging & Supplies',
    'Maintenance & Repairs',
  ];
  final List<ExpenseRecord> expenses = <ExpenseRecord>[];

  void addExpenseCategory(String name) {
    final clean = name.trim();
    if (clean.isEmpty || expenseCategories.contains(clean)) return;
    expenseCategories.add(clean);
    notifyListeners();
  }

  void removeExpenseCategory(String name) {
    expenseCategories.remove(name);
    notifyListeners();
  }

  void addExpense(ExpenseRecord exp) {
    expenses.insert(0, exp);
    recordAuditAction(
      action: 'expense.create',
      resource: 'expense',
      status: 'Success',
      value: '₹${exp.amount.toStringAsFixed(0)}',
    );
    if (enableLiveSync && isApiConnected) {
      unawaited(_api
          .createExpense(
            outletId: selectedOutletId,
            body: {
              'category': exp.category,
              'amount': exp.amount,
              'vendor_name': exp.vendor,
              'expense_date': exp.dateLabel,
              'notes': exp.notes,
              'status': exp.status,
            },
          )
          .catchError((_) => <String, dynamic>{}));
    }
    notifyListeners();
  }

  void updateExpenseStatus(String id, String nextStatus) {
    final idx = expenses.indexWhere((e) => e.id == id);
    if (idx >= 0) {
      expenses[idx] = expenses[idx].copyWith(status: nextStatus);
      recordAuditAction(
        action: 'expense.status',
        resource: 'expense#$id',
        status: 'Success',
        value: nextStatus,
      );
      if (enableLiveSync && isApiConnected && !id.startsWith('exp_')) {
        unawaited(_api
            .updateExpense(id, {'status': nextStatus})
            .catchError((_) => <String, dynamic>{}));
      }
      notifyListeners();
    }
  }

  void deleteExpense(String id) {
    expenses.removeWhere((e) => e.id == id);
    if (enableLiveSync && isApiConnected && !id.startsWith('exp_')) {
      unawaited(_api.deleteExpense(id).catchError((_) {}));
    }
    notifyListeners();
  }

  // ---- Priority 2 & 3 Live API Sync Helpers (API_LIST.md exact routes) ----
  List<Map<String, dynamic>> liveCombos = const [];
  List<Map<String, dynamic>> livePrinters = const [];
  List<Map<String, dynamic>> liveZones = const [];
  List<Map<String, dynamic>> liveLoyaltyCustomers = const [];
  Map<String, dynamic> liveReportsSummary = const {};
  Map<String, dynamic> liveExpenseSummary = const {};
  Map<String, dynamic> liveAuditStats = const {};
  Map<String, dynamic> liveLoyaltyStats = const {};
  Map<String, dynamic> liveDashboardRevenue = const {};
  Map<String, dynamic> livePaymentBreakdown = const {};
  Map<String, dynamic> liveModifiedOrdersReport = const {};
  Map<String, dynamic> liveCancelledKotsReport = const {};

  Future<void> syncLiveReports({String? startDate, String? endDate}) async {
    if (!enableLiveSync || !isApiConnected) return;
    await Future.wait([
      _api
          .fetchDashboardRevenue(
            outletId: selectedOutletId,
            startDate: startDate,
            endDate: endDate,
          )
          .then((m) => liveDashboardRevenue = m)
          .catchError((_) => liveDashboardRevenue),
      _api
          .fetchPaymentBreakdownReport(
            outletId: selectedOutletId,
            startDate: startDate,
            endDate: endDate,
          )
          .then((m) => livePaymentBreakdown = m)
          .catchError((_) => livePaymentBreakdown),
      _api
          .fetchModifiedOrdersReport(outletId: selectedOutletId)
          .then((m) => liveModifiedOrdersReport = m)
          .catchError((_) => liveModifiedOrdersReport),
      _api
          .fetchCancelledKotsReport(outletId: selectedOutletId)
          .then((m) => liveCancelledKotsReport = m)
          .catchError((_) => liveCancelledKotsReport),
    ]);
    notifyListeners();
  }

  Future<void> syncPriority2LiveModules() async {
    if (!enableLiveSync || !isApiConnected) return;
    await Future.wait([
      _api
          .fetchCombos(outletId: selectedOutletId)
          .then((l) => liveCombos = l)
          .catchError((_) => liveCombos),
      _api
          .fetchPrinters(outletId: selectedOutletId)
          .then((l) => livePrinters = l)
          .catchError((_) => livePrinters),
      _api
          .fetchZones(outletId: selectedOutletId)
          .then((l) => liveZones = l)
          .catchError((_) => liveZones),
      _api
          .fetchExpenseCategories(outletId: selectedOutletId)
          .then((rows) {
            for (final r in rows) {
              final cname = (r['name'] ?? r['category_name'] ?? '').toString().trim();
              if (cname.isNotEmpty && !expenseCategories.contains(cname)) {
                expenseCategories.add(cname);
              }
            }
          })
          .catchError((_) {}),
      _api
          .fetchExpenseReportSummary(outletId: selectedOutletId)
          .then((m) => liveExpenseSummary = m)
          .catchError((_) => liveExpenseSummary),
      _api
          .fetchAuditLogStats(outletId: selectedOutletId)
          .then((m) => liveAuditStats = m)
          .catchError((_) => liveAuditStats),
      _api
          .fetchLoyaltyCustomers(outletId: selectedOutletId)
          .then((l) => liveLoyaltyCustomers = l)
          .catchError((_) => liveLoyaltyCustomers),
      _api
          .fetchLoyaltyStats(outletId: selectedOutletId)
          .then((m) => liveLoyaltyStats = m)
          .catchError((_) => liveLoyaltyStats),
      if (selectedOutletId > 0)
        _api
            .fetchCompanyDetails(selectedOutletId)
            .then((res) {
              final d = res['data'] is Map
                  ? Map<String, dynamic>.from(res['data'] as Map)
                  : res;
              final rest = d['restaurant'] is Map
                  ? Map<String, dynamic>.from(d['restaurant'] as Map)
                  : d;
              final name = (rest['RestroName'] ?? rest['restaurant_name'] ?? '').toString().trim();
              final addr = (rest['RestroAddress'] ?? rest['address'] ?? '').toString().trim();
              final ph = (rest['RestroPhone'] ?? rest['phone_number'] ?? '').toString().trim();
              final gst = (rest['gstin'] ?? '').toString().trim();
              final fssai = (rest['fssai_number'] ?? '').toString().trim();
              if (name.isNotEmpty && customRestaurantName.isEmpty) customRestaurantName = name;
              if (addr.isNotEmpty && restaurantAddress.isEmpty) restaurantAddress = addr;
              if (ph.isNotEmpty && restaurantPhone.isEmpty) restaurantPhone = ph;
              if (gst.isNotEmpty && restaurantGstin.isEmpty) restaurantGstin = gst;
              if (fssai.isNotEmpty && restaurantFssai.isEmpty) restaurantFssai = fssai;
            })
            .catchError((_) {}),
      if (selectedOutletId > 0)
        _api
            .fetchCompanySettings(selectedOutletId)
            .then((res) {
              final s = res['data'] is Map
                  ? Map<String, dynamic>.from(res['data'] as Map)
                  : res;
              final open = (s['opening_time'] ?? '').toString().trim();
              final close = (s['closing_time'] ?? '').toString().trim();
              if (open.isNotEmpty) openingTime = open;
              if (close.isNotEmpty) closingTime = close;
              if (s['is_online'] is bool) isOnline = s['is_online'] as bool;
            })
            .catchError((_) {}),
      if (selectedOutletId > 0)
        _api
            .fetchTaxSettings(selectedOutletId)
            .then((res) {
              final t = res['data'] is Map
                  ? Map<String, dynamic>.from(res['data'] as Map)
                  : res;
              final c = double.tryParse('${t['cgst_percent'] ?? ''}');
              final sg = double.tryParse('${t['sgst_percent'] ?? ''}');
              if (c != null && sg != null) {
                cgstRate = (c / 100.0).clamp(0.0, 0.15);
                sgstRate = (sg / 100.0).clamp(0.0, 0.15);
                taxRate = (cgstRate + sgstRate).clamp(0.0, 0.30);
              }
            })
            .catchError((_) {}),
      syncLiveReports(),
      _api
          .fetchCombos(outletId: selectedOutletId)
          .then((l) => liveCombos = l)
          .catchError((_) => liveCombos),
      _api
          .fetchPrinters(outletId: selectedOutletId)
          .then((l) => livePrinters = l)
          .catchError((_) => livePrinters),
      _api
          .fetchLoyaltyProgram(outletId: selectedOutletId)
          .then((res) {
            final p = (res['data'] is Map && (res['data'] as Map)['program'] is Map)
                ? Map<String, dynamic>.from((res['data'] as Map)['program'] as Map)
                : (res['program'] is Map
                    ? Map<String, dynamic>.from(res['program'] as Map)
                    : const <String, dynamic>{});
            if (p.isNotEmpty) {
              loyaltyProgramActive =
                  p['is_active'] == true || p['is_active'] == 1;
              if (p['program_name'] != null) {
                loyaltyProgramName = p['program_name'].toString();
              }
              if (p['description'] != null) {
                loyaltyProgramDesc = p['description'].toString();
              }
            }
          })
          .catchError((_) {}),
      _api
          .fetchAuditLogs(outletId: selectedOutletId)
          .then((rows) {
            if (rows.isNotEmpty) {
              auditActionLogs
                ..clear()
                ..addAll(rows.take(100).map((r) => AuditActionRecord(
                      id: '${r['id'] ?? r['log_id'] ?? ''}',
                      userName: '${r['user_name'] ?? r['actor_name'] ?? 'User'}',
                      userId: '${r['user_id'] ?? r['actor_id'] ?? ''}',
                      action: '${r['action'] ?? 'action'}',
                      resource: '${r['resource'] ?? r['entity_type'] ?? ''}',
                      status: '${r['status'] ?? 'Success'}',
                      value: '${r['value'] ?? '—'}',
                      timestamp: DateTime.tryParse(
                              '${r['created_at'] ?? ''}'.replaceFirst(' ', 'T')) ??
                          DateTime.now(),
                    )));
            }
          })
          .catchError((_) {}),
      _api
          .fetchExpenses(outletId: selectedOutletId)
          .then((rows) {
            if (rows.isNotEmpty) {
              expenses
                ..clear()
                ..addAll(rows.map((r) => ExpenseRecord(
                      id: '${r['id'] ?? r['expense_id'] ?? ''}',
                      category: '${r['category'] ?? r['category_name'] ?? 'General'}',
                      amount: double.tryParse('${r['amount'] ?? 0}') ?? 0.0,
                      vendor: '${r['vendor_name'] ?? r['vendor'] ?? ''}',
                      dateLabel: '${r['expense_date'] ?? r['created_at'] ?? ''}'
                          .split('T')
                          .first
                          .split(' ')
                          .first,
                      notes: '${r['notes'] ?? ''}',
                      status: '${r['status'] ?? 'Draft'}',
                    )));
            }
          })
          .catchError((_) {}),
      _api
          .fetchDashboardKpis(outletId: selectedOutletId)
          .then((m) => liveReportsSummary = m)
          .catchError((_) => liveReportsSummary),
      _api
          .fetchRoles(outletId: selectedOutletId)
          .then((rows) {
            if (rows.isEmpty) return;
            var changed = false;
            for (final r in rows) {
              final rName = (r['name'] ?? '').toString().trim();
              if (rName.isEmpty) continue;
              final isOwner = r['is_owner'] == true ||
                  r['is_owner'] == 1 ||
                  rName.toLowerCase() == 'owner' ||
                  rName.toLowerCase() == 'admin';
              final rId = isOwner ? 'role_admin' : 'srv_role_${r['id'] ?? rName}';
              if (!_roles.any((x) =>
                  x.id == rId || x.name.toLowerCase() == rName.toLowerCase())) {
                _roles.add(PosRole(
                  id: rId,
                  name: rName,
                  description: (r['description'] ?? '').toString(),
                  isSystem: r['is_default'] == 1 || r['is_default'] == true,
                  permissions: isOwner
                      ? AppPermission.values.toSet()
                      : PosRole.defaultRoles().last.permissions,
                ));
                changed = true;
              }
            }
            if (changed) {
              unawaited(PrefsStorage.setString(
                'rbac_roles_json',
                jsonEncode(_roles.map((e) => e.toJson()).toList()),
              ));
            }
          })
          .catchError((_) {}),
      _api
          .fetchStaff(outletId: selectedOutletId)
          .then((rows) {
            if (rows.isEmpty) return;
            var changed = false;
            for (final r in rows) {
              final rawContact =
                  (r['Contact'] ?? r['phone_number'] ?? r['phone'] ?? '').toString();
              var digits = rawContact.replaceAll(RegExp(r'\D'), '');
              if (digits.length > 10) digits = digits.substring(digits.length - 10);
              if (digits.length != 10) continue;
              final fullName =
                  '${r['FirstName'] ?? r['name'] ?? ''} ${r['LastName'] ?? ''}'
                      .trim();
              final roleStr = (r['role'] ?? r['role_name'] ?? 'staff')
                  .toString()
                  .toLowerCase();
              final isAdmin =
                  roleStr.contains('owner') || roleStr.contains('admin');
              final roleId = isAdmin ? 'role_admin' : 'role_user';
              final salaryVal = double.tryParse('${r['salary'] ?? 0}') ?? 0.0;
              final isActive =
                  (r['status'] ?? r['Status'] ?? 'active').toString().toLowerCase() ==
                      'active';
              final srvId = 'srv_${r['UserID'] ?? r['id'] ?? digits}';
              final existingIdx = _staffUsers.indexWhere(
                (u) => u.id == srvId || u.phone == digits,
              );
              if (existingIdx >= 0) {
                final ex = _staffUsers[existingIdx];
                _staffUsers[existingIdx] = ex.copyWith(
                  name: fullName.isNotEmpty ? fullName : ex.name,
                  roleId: isAdmin ? 'role_admin' : ex.roleId,
                  outletId: selectedOutletId,
                  salary: salaryVal > 0 ? salaryVal : ex.salary,
                  assignedSection:
                      (r['assigned_section'] ?? ex.assignedSection).toString(),
                  joiningDate: (r['joining_date'] ?? ex.joiningDate).toString(),
                  setupCode: (r['setup_code'] ?? ex.setupCode).toString(),
                  isActive: isActive,
                );
              } else {
                _staffUsers.add(PosStaffUser(
                  id: srvId,
                  name: fullName.isNotEmpty ? fullName : digits,
                  phone: digits,
                  roleId: roleId,
                  pin: '',
                  outletId: selectedOutletId,
                  businessName: activeRestaurantName,
                  salary: salaryVal,
                  assignedSection: (r['assigned_section'] ?? '').toString(),
                  joiningDate: (r['joining_date'] ?? '').toString(),
                  setupCode: (r['setup_code'] ?? '').toString(),
                  isActive: isActive,
                ));
              }
              changed = true;
            }
            if (changed) {
              unawaited(PrefsStorage.setString(
                'rbac_users_json',
                PosStaffUser.encodeList(_staffUsers),
              ));
            }
          })
          .catchError((_) {}),
    ]);
    notifyListeners();
  }

  Future<void> createLiveCombo({
    required String name,
    required double price,
    required String description,
    required List<int> itemIds,
    bool isVeg = true,
  }) async {
    if (enableLiveSync && isApiConnected) {
      await _api.createCombo(
        outletId: selectedOutletId,
        body: {
          'combo_name': name,
          'name': name,
          'combo_price': price,
          'price': price,
          'description': description,
          'is_veg': isVeg ? 1 : 0,
          'item_ids': itemIds,
        },
      );
      liveCombos = await _api
          .fetchCombos(outletId: selectedOutletId)
          .catchError((_) => liveCombos);
      notifyListeners();
      return;
    }
    await createMenuItemAdmin(
      name: name,
      price: price,
      category: 'Combos',
      isVeg: isVeg,
      itemCode: 'CMB${DateTime.now().millisecondsSinceEpoch % 10000}',
      description: description,
    );
  }

  Future<void> updateLiveCombo({
    required String comboId,
    required Map<String, dynamic> body,
  }) async {
    if (enableLiveSync && isApiConnected && comboId.isNotEmpty) {
      await _api.updateCombo(comboId, body);
      liveCombos = await _api
          .fetchCombos(outletId: selectedOutletId)
          .catchError((_) => liveCombos);
      notifyListeners();
    }
  }

  Future<void> deleteLiveCombo(String comboId) async {
    if (enableLiveSync && isApiConnected && comboId.isNotEmpty) {
      await _api.deleteCombo(comboId);
      liveCombos = await _api
          .fetchCombos(outletId: selectedOutletId)
          .catchError((_) => liveCombos);
      notifyListeners();
    }
  }

  Future<void> createLivePrinter(Map<String, dynamic> body) async {
    if (enableLiveSync && isApiConnected) {
      await _api.createPrinter(outletId: selectedOutletId, body: body);
      livePrinters = await _api
          .fetchPrinters(outletId: selectedOutletId)
          .catchError((_) => livePrinters);
      notifyListeners();
    }
  }

  Future<void> updateLivePrinter(
    String printerId,
    Map<String, dynamic> body,
  ) async {
    if (enableLiveSync && isApiConnected && printerId.isNotEmpty) {
      await _api.updatePrinter(printerId, body);
      livePrinters = await _api
          .fetchPrinters(outletId: selectedOutletId)
          .catchError((_) => livePrinters);
      notifyListeners();
    }
  }

  Future<void> deleteLivePrinter(String printerId) async {
    if (enableLiveSync && isApiConnected && printerId.isNotEmpty) {
      await _api.deletePrinter(printerId);
      livePrinters = await _api
          .fetchPrinters(outletId: selectedOutletId)
          .catchError((_) => livePrinters);
      notifyListeners();
    }
  }

  Future<void> updateCompanySettingsLive(Map<String, dynamic> settings) async {
    if (enableLiveSync && isApiConnected && selectedOutletId > 0) {
      await _api.updateCompanySettings(selectedOutletId, {
        'outlet_id': selectedOutletId,
        ...settings,
        'settings': settings,
      });
    }
    notifyListeners();
  }

  Future<void> earnLoyaltyPointsLive({
    required String customerPhone,
    required double orderAmount,
    String? orderId,
  }) async {
    final digits = customerPhone.replaceAll(RegExp(r'\D'), '');
    if (!enableLiveSync || !isApiConnected || digits.isEmpty || orderAmount <= 0) {
      return;
    }
    try {
      await _api.earnLoyaltyPoints(
        outletId: selectedOutletId,
        body: {
          'customer_phone': digits,
          'order_amount': orderAmount,
          if (orderId != null && orderId.isNotEmpty) 'order_id': orderId,
        },
      );
    } catch (_) {}
  }

  Future<bool> verifyAdminPinLive(String pin) async {
    if (enableLiveSync && isApiConnected) {
      try {
        final ok = await _api.verifyManagementPin(pin);
        if (ok) return true;
      } catch (_) {}
    }
    final validPins = <String>{
      for (final u in staffUsers)
        if (u.isActive &&
            !u.isRemoved &&
            u.pin.trim().isNotEmpty &&
            u.roleId == 'role_admin')
          u.pin.trim(),
    };
    return validPins.contains(pin);
  }

  Future<void> setStaffActiveStatus(PosStaffUser user, bool active) async {
    upsertStaffUser(user.copyWith(isActive: active));
    final srvId = _serverStaffIdFor(user.id);
    if (enableLiveSync && isApiConnected && srvId != null) {
      try {
        if (active) {
          await _api.enableStaff(srvId);
        } else {
          await _api.disableStaff(srvId);
        }
      } catch (_) {}
    }
  }

  Future<void> resetStaffPinLive(PosStaffUser user, {String? newPin}) async {
    if (newPin != null && newPin.trim().isNotEmpty) {
      upsertStaffUser(user.copyWith(pin: newPin.trim()));
    }
    final srvId = _serverStaffIdFor(user.id);
    if (enableLiveSync && isApiConnected && srvId != null) {
      try {
        await _api.resetStaffPin(srvId);
      } catch (_) {}
    }
  }

  String? _serverStaffIdFor(String localId) {
    if (localId.startsWith('srv_')) {
      final raw = localId.substring(4);
      if (int.tryParse(raw) != null) return raw;
    }
    if (int.tryParse(localId) != null) return localId;
    return null;
  }

  String? _zoneIdByName(String zoneName) {
    final target = zoneName.trim().toLowerCase();
    for (final z in liveZones) {
      final name = (z['zone_name'] ?? z['name'] ?? '').toString().trim().toLowerCase();
      if (name == target) {
        final id = (z['zone_id'] ?? z['id'])?.toString();
        if (id != null && id.isNotEmpty) return id;
      }
    }
    return null;
  }

  Future<void> createZoneLive({
    required String name,
    String description = '',
  }) async {
    if (enableLiveSync && isApiConnected && name.trim().isNotEmpty) {
      try {
        await _api.createZoneApi(
          outletId: selectedOutletId,
          name: name.trim(),
          description: description.trim(),
        );
        liveZones = await _api
            .fetchZones(outletId: selectedOutletId)
            .catchError((_) => liveZones);
      } catch (_) {}
    }
  }

  // Audit Logs State (SS 4)
  final List<AuditActionRecord> auditActionLogs = <AuditActionRecord>[
    AuditActionRecord(
      id: 'aud_1',
      userName: 'Meet Monani',
      userId: '238',
      action: 'attendance.mark',
      resource: 'attendance #238',
      status: 'Success',
      value: '-',
      timestamp: DateTime.now().subtract(const Duration(hours: 2)),
    ),
    AuditActionRecord(
      id: 'aud_2',
      userName: 'Meet Monani',
      userId: '238',
      action: 'staff.update',
      resource: 'staff #238',
      status: 'Success',
      value: '-',
      timestamp: DateTime.now().subtract(const Duration(hours: 4)),
    ),
  ];
  final List<String> systemErrorLogs = <String>[];

  void recordAuditAction({
    required String action,
    required String resource,
    String status = 'Success',
    String value = '-',
  }) {
    auditActionLogs.insert(
      0,
      AuditActionRecord(
        id: 'aud_${DateTime.now().millisecondsSinceEpoch}',
        userName: currentUserName,
        userId: '238',
        action: action,
        resource: resource,
        status: status,
        value: value,
        timestamp: DateTime.now(),
      ),
    );
  }

  // Extended Admin Settings (SS 6)
  String restaurantEmail = '+918128010202@liverestro.local';
  String openingTime = '09:00';
  String closingTime = '23:00';
  bool gstInclusivePricing = false;
  bool serviceChargeEnabled = false;
  double serviceChargePercent = 5.0;
  String timezone = 'Asia/Kolkata (IST)';
  String restaurantLatitude = '';
  String restaurantLongitude = '';
  double geofenceRadiusMeters = 1000;
  bool restrictStaffOnSite = false;
  bool notifyEmailOrders = true;
  bool notifyLowInventory = true;
  bool notifyDailySales = true;
  final List<String> backupRecords = <String>[];

  void createBackupSnapshot() {
    final now = DateTime.now();
    final label =
        'Backup ${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} (${_orders.length} orders)';
    backupRecords.insert(0, label);
    recordAuditAction(
      action: 'backup.create',
      resource: 'database',
      status: 'Success',
      value: '${_orders.length} orders',
    );
    notifyListeners();
  }

  void notifyAdminSettingsChanged() {
    notifyListeners();
  }

  String customRestaurantName = '';
  String restaurantAddress = '';
  String restaurantPhone = '';
  String restaurantGstin = '';
  String restaurantFssai = '';
  String restaurantTagline = '';
  String restaurantFooter = 'Thank You! Visit Again!';
  String paymentQrBase64 = '';
  String paymentQrEscPosBase64 = '';
  String merchantUpiId = '';

  String get activeRestaurantName {
    final profName = (_outletProfiles[selectedOutletId]?['name'] ?? '').toString().trim();
    if (profName.isNotEmpty) return profName;
    if (customRestaurantName.trim().isNotEmpty) {
      return customRestaurantName.trim();
    }
    return _liveDashboard?.restaurantName ?? 'LiveRestro';
  }

  bool get hasDashboardSubFilters =>
      dashboardPreset == 'Custom' ||
      dashboardPreset == 'Last 30 Days' ||
      dashboardOrderType != null ||
      dashboardPaymentMethod != null;

  int _parseHhMmMinutes(String hhmm, int fallback) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return fallback;
    final h = int.tryParse(parts[0].trim());
    final m = int.tryParse(parts[1].trim());
    if (h == null || m == null) return fallback;
    return h.clamp(0, 23) * 60 + m.clamp(0, 59);
  }

  static const String defaultOpeningTime = '09:00';
  static const String defaultClosingTime = '23:00';

  int get openingMinutes => _parseHhMmMinutes(openingTime, 9 * 60);
  int get closingMinutes => _parseHhMmMinutes(closingTime, 23 * 60);

  /// True when closing time is on the next calendar day (e.g., 09:00 to 04:00).
  bool get isOvernightOperatingHours => closingMinutes <= openingMinutes;

  bool get isDefaultOperatingHours =>
      openingTime == defaultOpeningTime && closingTime == defaultClosingTime;

  /// Total duration in minutes for 1 full operating day cycle.
  int get operatingDayDurationMinutes => isOvernightOperatingHours
      ? (24 * 60 - openingMinutes) + closingMinutes
      : (closingMinutes - openingMinutes);

  String get operatingDayDurationLabel {
    final total = operatingDayDurationMinutes;
    final h = total ~/ 60;
    final m = total % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  /// Maps any timestamp to its logical business day (1 full day = opening -> closing).
  DateTime businessDateFor(DateTime dt) {
    final cal = DateTime(dt.year, dt.month, dt.day);
    if (!isOvernightOperatingHours) return cal;
    final mins = dt.hour * 60 + dt.minute;
    if (mins < closingMinutes ||
        (mins == closingMinutes && dt.second == 0)) {
      return cal.subtract(const Duration(days: 1));
    }
    return cal;
  }

  DateTime get currentBusinessDayStart {
    final bizToday = businessDateFor(DateTime.now());
    final openM = openingMinutes;
    return DateTime(
        bizToday.year, bizToday.month, bizToday.day, openM ~/ 60, openM % 60);
  }

  DateTime get currentBusinessDayEnd {
    final bizToday = businessDateFor(DateTime.now());
    final closeM = closingMinutes;
    final base = DateTime(bizToday.year, bizToday.month, bizToday.day,
        closeM ~/ 60, closeM % 60, 59);
    return isOvernightOperatingHours ? base.add(const Duration(days: 1)) : base;
  }

  /// True once the current operating-hours cycle has completed (counts as 1 full day).
  bool get isCurrentBusinessDayCompleted =>
      DateTime.now().isAfter(currentBusinessDayEnd);

  void setOperatingHours({String? open, String? close, bool syncServer = true}) {
    if (open != null && open.trim().isNotEmpty) {
      openingTime = open.trim();
      unawaited(PrefsStorage.setString('opening_time', openingTime));
    }
    if (close != null && close.trim().isNotEmpty) {
      closingTime = close.trim();
      unawaited(PrefsStorage.setString('closing_time', closingTime));
    }
    if (syncServer && enableLiveSync) {
      unawaited(_api
          .updateOperatingHours(
            outletId: selectedOutletId,
            openingTime: openingTime,
            closingTime: closingTime,
          )
          .catchError((_) {}));
    }
    notifyListeners();
  }

  void resetOperatingHoursToDefault() {
    setOperatingHours(open: defaultOpeningTime, close: defaultClosingTime);
  }

  (DateTime, DateTime) get effectiveDashboardRange {
    final bizToday = businessDateFor(DateTime.now());
    final todayStart = currentBusinessDayStart;
    final todayEnd = currentBusinessDayEnd;
    switch (dashboardPreset) {
      case 'This Week':
        final weekStart = todayStart.subtract(const Duration(days: 6));
        return (weekStart, todayEnd);
      case 'This Month':
        return (DateTime(bizToday.year, bizToday.month, 1), todayEnd);
      case 'Last 30 Days':
        return (todayStart.subtract(const Duration(days: 29)), todayEnd);
      case 'Custom':
        final f = dashboardFromDate ?? bizToday;
        final t = dashboardToDate ?? bizToday;
        final fromDt = DateTime(
          f.year,
          f.month,
          f.day,
          dashboardFromMinutes ~/ 60,
          dashboardFromMinutes % 60,
        );
        final toDt = DateTime(
          t.year,
          t.month,
          t.day,
          dashboardToMinutes ~/ 60,
          dashboardToMinutes % 60,
          59,
        );
        return (fromDt, toDt);
      default:
        return (todayStart, todayEnd);
    }
  }

  /// Orders filtered locally when running without an API connection or when sub-filters are active.
  bool _matchesDateFilter(DateTime dt) {
    if (dashboardPreset == 'Custom' ||
        dashboardPreset == 'Last 30 Days' ||
        dashboardPreset == 'This Week') {
      final (fromDt, toDt) = effectiveDashboardRange;
      return !dt.isBefore(fromDt) && !dt.isAfter(toDt);
    }
    final bizToday = businessDateFor(DateTime.now());
    final bizOrder = businessDateFor(dt);
    switch (selectedDateFilter) {
      case 'Yesterday':
        return bizOrder == bizToday.subtract(const Duration(days: 1));
      case 'Last 7 Days':
        return !bizOrder.isBefore(bizToday.subtract(const Duration(days: 6)));
      case 'This Month':
        return bizOrder.year == bizToday.year && bizOrder.month == bizToday.month;
      case 'All Time':
        return true;
      default:
        return bizOrder == bizToday;
    }
  }

  List<OrderRecord> get filteredDashboardOrders => _orders.where((order) {
        if (!_matchesDateFilter(order.createdAt)) return false;
        if (dashboardOrderType != null &&
            order.orderType != dashboardOrderType) {
          return false;
        }
        if (dashboardPaymentMethod != null &&
            order.paymentMethod != dashboardPaymentMethod) {
          return false;
        }
        return true;
      }).toList();

  AuditSummary get modifiedOrdersSummary {
    if (_liveDashboard != null) return _liveDashboard!.modifiedOrders;
    final matching = _localAuditEvents
        .where((e) =>
            e.eventType == 'modified_order' && _matchesDateFilter(e.createdAt))
        .toList();
    return AuditSummary(
      ordersCount: matching.map((e) => e.orderRef).toSet().length,
      changesCount: matching.length,
      amount: matching.fold<double>(0, (s, e) => s + e.removedAmount),
      events: matching,
    );
  }

  AuditSummary get cancelledKotSummary {
    if (_liveDashboard != null) return _liveDashboard!.cancelledKot;
    final matching = _localAuditEvents
        .where((e) =>
            e.eventType == 'kot_cancelled' && _matchesDateFilter(e.createdAt))
        .toList();
    return AuditSummary(
      ordersCount: matching.map((e) => e.orderRef).toSet().length,
      changesCount: matching.length,
      amount: matching.fold<double>(0, (s, e) => s + e.removedAmount),
      events: matching,
    );
  }

  List<TrendPoint> get trendPoints =>
      _liveDashboard?.dailyTrend ?? MockData.trendForFilter(selectedDateFilter);

  String formatCurrency(
    double amount, {
    int decimals = 2,
    bool respectHide = true,
  }) {
    if (respectHide && hideRevenue) {
      return '₹••••';
    }
    return '₹${amount.toStringAsFixed(decimals)}';
  }

  String get lastUpdatedLabel {
    final hour12 = _lastUpdated.hour % 12 == 0 ? 12 : _lastUpdated.hour % 12;
    final minute = _lastUpdated.minute.toString().padLeft(2, '0');
    final period = _lastUpdated.hour >= 12 ? 'PM' : 'AM';
    return 'Last updated: ${hour12.toString().padLeft(2, '0')}:$minute $period';
  }

  DateTime? _lastCatalogSync;

  Future<void> syncFromApi({
    bool silent = false,
    bool forceFullCatalog = false,
  }) async {
    if (isSyncing) {
      _resyncQueued = true;
      return;
    }
    isSyncing = true;
    final startEpoch = _stateEpoch;
    if (!silent) notifyListeners();

    try {
      try {
        await _flushPendingMutations();
      } catch (e) {
        lastApiError = e.toString().replaceFirst('Exception: ', '');
      }

      final nowSync = DateTime.now();
      final needFullCatalog = forceFullCatalog ||
          _menuItems.isEmpty ||
          _tables.isEmpty ||
          _lastCatalogSync == null ||
          nowSync.difference(_lastCatalogSync!).inSeconds >= 60;

      final (rangeFrom, rangeTo) = effectiveDashboardRange;
      String fmtIsoDate(DateTime d) =>
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      String fmtHm(int mins) =>
          '${(mins ~/ 60).toString().padLeft(2, '0')}:${(mins % 60).toString().padLeft(2, '0')}';
      var okCount = 0;
      String? firstErr;
      void noteErr(Object e) {
        firstErr ??= e.toString().replaceFirst('Exception: ', '');
      }

      final results = await Future.wait([
        _api
            .fetchDashboard(
              outletId: selectedOutletId,
              filter: selectedDateFilter,
              startDate: fmtIsoDate(rangeFrom),
              endDate: fmtIsoDate(rangeTo),
              fromTime: dashboardPreset == 'Custom'
                  ? fmtHm(dashboardFromMinutes)
                  : null,
              toTime: dashboardPreset == 'Custom'
                  ? fmtHm(dashboardToMinutes)
                  : null,
              orderType: dashboardOrderType?.name,
              paymentMethod: dashboardPaymentMethod?.name,
            )
            .then<DashboardSnapshot?>((d) {
              okCount++;
              return d;
            })
            .catchError((Object e) {
              noteErr(e);
              return _liveDashboard;
            }),
        _api
            .fetchOrders(outletId: selectedOutletId)
            .then<List<OrderRecord>>((l) {
              okCount++;
              return l;
            })
            .catchError((Object e) {
              noteErr(e);
              return _orders;
            }),
        needFullCatalog
            ? _api
                .fetchMenu(outletId: selectedOutletId)
                .then<List<MenuItemOption>>((l) {
                  okCount++;
                  return l;
                })
                .catchError((Object e) {
                  noteErr(e);
                  return _menuItems;
                })
            : Future<List<MenuItemOption>>.value(_menuItems),
        _api
            .fetchTables(outletId: selectedOutletId)
            .then<List<TableOption>>((l) {
              okCount++;
              return l;
            })
            .catchError((Object e) {
              noteErr(e);
              return _tables;
            }),
        _api
            .fetchQrOrders(outletId: selectedOutletId)
            .then<List<QrOrder>>((l) {
              okCount++;
              return l;
            })
            .catchError((Object e) {
              noteErr(e);
              return _pendingQrOrders;
            }),
        needFullCatalog
            ? _api
                .fetchOutlets()
                .then<List<OutletOption>>((l) {
                  okCount++;
                  return l;
                })
                .catchError((Object e) {
                  noteErr(e);
                  return _outlets;
                })
            : Future<List<OutletOption>>.value(_outlets),
        _api
            .fetchHeldOrders(outletId: selectedOutletId)
            .catchError((_) => _heldCartOrders),
        needFullCatalog
            ? _api
                .fetchBogoOffers(outletId: selectedOutletId)
                .catchError((_) => _bogoOffers)
            : Future<List<BogoOfferRule>>.value(_bogoOffers),
        _api
            .fetchKitchenKotIds(outletId: selectedOutletId)
            .catchError((_) => _liveKotIdByOrderId),
      ]);
      if (needFullCatalog && okCount > 0) {
        _lastCatalogSync = nowSync;
      }
      if (_disposed) return;
      if (_stateEpoch != startEpoch) {
        // Local mutations happened while sync was in-flight; discard stale snapshot & resync.
        _resyncQueued = true;
        return;
      }

      if (okCount == 0 && firstErr != null) {
        throw Exception(firstErr);
      }

      final dash = results[0] as DashboardSnapshot?;
      if (dash != null) {
        _liveDashboard = dash;
        isOnline = dash.isOnline;
        if (dash.openingTime.trim().isNotEmpty) {
          openingTime = dash.openingTime.trim();
          unawaited(PrefsStorage.setString('opening_time', openingTime));
        }
        if (dash.closingTime.trim().isNotEmpty) {
          closingTime = dash.closingTime.trim();
          unawaited(PrefsStorage.setString('closing_time', closingTime));
        }
      }
      final fetchedOrders = results[1] as List<OrderRecord>;
      if (!_seededKnownOrders) {
        for (final o in _orders) {
          _knownOrderIds.add(o.id);
        }
        for (final o in fetchedOrders) {
          _knownOrderIds.add(o.id);
        }
        _seededKnownOrders = true;
      } else {
        for (final o in fetchedOrders) {
          if (_knownOrderIds.add(o.id) &&
              o.kitchenStatus == KitchenStatus.newOrder &&
              o.bucket != BillBucket.hold &&
              o.isKotSent &&
              !o.isCancelled) {
            _enqueueOrSpeakKitchenAlert('New order received for ${o.tableName}');
          }
        }
      }
      final rawTables = results[3] as List<TableOption>;
      final tableById = <int, TableOption>{
        for (final t in rawTables)
          if (t.id > 0) t.id: t,
      };
      // Backfill missing tableName from tableId when live pos.liverestro.com
      // returns `table_name: null` on GET /api/v1/orders.
      _orders = fetchedOrders.map((o) {
        if (o.tableId != null &&
            tableById.containsKey(o.tableId) &&
            (o.tableName.isEmpty ||
                o.tableName == 'Counter' ||
                o.tableName == 'Table')) {
          return o.copyWith(tableName: tableById[o.tableId]!.name);
        }
        return o;
      }).toList();
      final fetchedMenu = results[2] as List<MenuItemOption>;
      _menuItems = enableLiveSync
          ? fetchedMenu
          : (fetchedMenu.isNotEmpty ? fetchedMenu : _fallbackMenu);
      // Update KOT lookup BEFORE overlaying tables so hasKot never lags a poll cycle.
      if (results.length > 8 && results[8] is Map<int, int>) {
        _liveKotIdByOrderId = results[8] as Map<int, int>;
      }
      // When tables come from GET /api/v1/orders/staff/tables (the authoritative
      // pos.liverestro.com/tables-select endpoint), trust the server's exact status,
      // order_total, elapsedMinutes, zoneActive, and mergedIntoTable directly.
      final useAuthoritativeTables =
          rawTables.isNotEmpty && rawTables.every((t) => t.fromStaffTablesEndpoint);
      if (useAuthoritativeTables) {
        _tables = rawTables;
      } else {
        // Fallback overlay for mock/non-staff-tables endpoints.
        String normTbl(String s) =>
            s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
        final nowDt = DateTime.now();
        _tables = rawTables.map((t) {
          final tFull = normTbl(t.name);
          final tShort = normTbl(t.shortName);
          final tCombo = normTbl('${t.zone} ${t.shortName}');
          OrderRecord? match;
          for (final o in _orders) {
            if (o.bucket == BillBucket.settled ||
                o.isCancelled ||
                o.orderType != OrderType.dineIn) {
              continue;
            }
            if (o.tableId != null && o.tableId == t.id) {
              match = o;
              break;
            }
            final ok = normTbl(o.tableName);
            if (ok.isEmpty) continue;
            if (ok == tFull || ok == tShort || ok == tCombo) {
              match = o;
              break;
            }
          }
          if (match == null) {
            if (t.status == 'running_kot' ||
                t.status == 'unsent_kot' ||
                t.status == 'saved' ||
                t.status == 'bill_requested') {
              return TableOption(
                id: t.id,
                name: t.name,
                shortName: t.shortName,
                zone: t.zone,
                capacity: t.capacity,
                status: 'available',
                runningBill: 0.0,
              );
            }
            return t;
          }
          final elapsed =
              nowDt.difference(match.createdAt).inMinutes.clamp(0, 1440);
          final hasKot = match.isKotSent ||
              match.kotBatches.isNotEmpty ||
              match.kotNumber.isNotEmpty ||
              (match.orderId != null &&
                  _liveKotIdByOrderId.containsKey(match.orderId));
          final resolvedStatus = match.bucket == BillBucket.hold
              ? 'bill_requested'
              : (hasKot ? 'running_kot' : 'unsent_kot');
          final estimatedRunningBill = (match.tax <= 0 &&
                  match.billId == null &&
                  !match.isComplimentary &&
                  taxRate > 0 &&
                  match.subtotal > 0)
              ? (match.subtotal - match.discount).clamp(0.0, double.infinity) *
                  (1.0 + taxRate)
              : match.total;
          return TableOption(
            id: t.id,
            name: t.name,
            shortName: t.shortName,
            zone: t.zone,
            capacity: t.capacity,
            status: resolvedStatus,
            runningBill:
                estimatedRunningBill > 0 ? estimatedRunningBill : t.runningBill,
            activeOrderId: match.id,
            elapsedMinutes: elapsed,
          );
        }).toList();
      }
      if (_api.baseUrl.toLowerCase().contains('liverestro.com')) {
        // Per API guide: poll floor plan every 5-10s to stay safely under 500 req/min shared limit.
        _resetPollTimer(seconds: 6);
      }
      _pendingQrOrders = results[4] as List<QrOrder>;
      _outlets = results[5] as List<OutletOption>;
      _heldCartOrders = results[6] as List<HeldCartOrder>;
      final fetchedBogo = results[7] as List<BogoOfferRule>;
      if (fetchedBogo.isNotEmpty || _bogoOffers.isEmpty) {
        _bogoOffers = fetchedBogo;
        unawaited(_saveBogoOffers());
      }

      isApiConnected = true;
      lastApiError = null;
      _lastUpdated = DateTime.now();
    } catch (e) {
      isApiConnected = false;
      lastApiError = e.toString();
    } finally {
      isSyncing = false;
      if (!_disposed) {
        notifyListeners();
        if (_resyncQueued && enableLiveSync) {
          _resyncQueued = false;
          unawaited(syncFromApi(silent: true));
        }
      }
    }
  }

  bool _isPermanentSyncError(Object e) {
    final msg = e.toString().toLowerCase();
    return msg.contains('400') ||
        msg.contains('403') ||
        msg.contains('404') ||
        msg.contains('405') ||
        msg.contains('422') ||
        msg.contains('not found') ||
        msg.contains('invalid') ||
        msg.contains('bad request') ||
        msg.contains('unknown column');
  }

  Future<void> _flushPendingMutations() async {
    while (_pendingMutations.isNotEmpty) {
      final m = _pendingMutations.first;
      try {
        switch (m.type) {
          case _MutationType.createOrder:
            final created = await _api.createOrder(
              outletId: m.outletId!,
              tableName: m.tableName!,
              tableId: m.tableId,
              customerName: m.customerName!,
              customerPhone: m.customerPhone,
              orderType: m.orderType!,
              items: m.items!,
              discountAmount: m.discountAmount ?? 0,
              isComplimentary: m.isComplimentary ?? false,
              isLoyalty: m.isLoyalty ?? false,
              taxRate: m.taxRate ?? taxRate,
              guestCount: m.guestCount ?? 1,
              action: m.action ?? 'kot',
              auditEvents: m.auditEvents ?? const [],
            );
            if (m.localId != null && created.id.isNotEmpty) {
              _localToServerId[m.localId!] = created.id;
            }
          case _MutationType.settleBill:
            final resolvedId = _localToServerId[m.targetId!] ?? m.targetId!;
            await _api.settleBill(
              id: resolvedId,
              paymentMethod: m.paymentMethod ?? PaymentMethodType.cash,
            );
          case _MutationType.holdBill:
            final resolvedId = _localToServerId[m.targetId!] ?? m.targetId!;
            await _api.holdBill(id: resolvedId);
          case _MutationType.acceptQr:
            await _api.acceptQrOrder(m.targetId!);
          case _MutationType.declineQr:
            await _api.declineQrOrder(m.targetId!);
          case _MutationType.storeStatus:
            await _api.setStoreOnline(
              outletId: m.outletId!,
              isOnline: m.isOnline!,
            );
          case _MutationType.updateBillItems:
            final resolvedId = _localToServerId[m.targetId!] ?? m.targetId!;
            await _api.updateBillItems(
              id: resolvedId,
              items: m.items ?? const [],
              kotItems: m.kotItems ?? const [],
              discountAmount: m.discountAmount,
              isComplimentary: m.isComplimentary,
              isLoyalty: m.isLoyalty,
              taxRate: m.taxRate ?? taxRate,
              action: m.action,
              auditEvents: m.auditEvents ?? const [],
            );
          case _MutationType.kitchenStatus:
            final resolvedId = _localToServerId[m.targetId!] ?? m.targetId!;
            await _api.updateKitchenStatus(
              id: resolvedId,
              status: m.kitchenStatus ?? KitchenStatus.cooking,
            );
          case _MutationType.addTable:
            await _api.createTable(
              outletId: m.outletId ?? selectedOutletId,
              zone: m.tableZone ?? 'DINING HALL',
              tableName: m.tableName ?? 'Table',
              capacity: m.guestCount ?? 4,
            );
          case _MutationType.auditEvents:
            final resolvedId =
                _localToServerId[m.targetId ?? ''] ?? (m.targetId ?? '');
            await _api.postAuditEvents(
              outletId: m.outletId ?? selectedOutletId,
              orderRef: resolvedId,
              billNumber: m.customerName ?? resolvedId,
              tableName: m.tableName ?? '',
              events: m.auditEvents ?? const [],
            );
        }
        _pendingMutations.removeAt(0);
        _persistOfflineQueue();
      } catch (e) {
        lastApiError = e.toString().replaceFirst('Exception: ', '');
        if (_isPermanentSyncError(e)) {
          // Drop permanently rejected/stale mutations so they never jam the queue.
          _pendingMutations.removeAt(0);
          _persistOfflineQueue();
          continue;
        }
        // Transient network/server error: stop flushing for now, but do not block reads.
        return;
      }
    }
  }

  void clearPendingSyncQueue() {
    _pendingMutations.clear();
    _localToServerId.clear();
    _persistOfflineQueue();
    lastApiError = null;
    notifyListeners();
  }

  void _enqueueMutation(_PendingMutation m) {
    _pendingMutations.add(m);
    _persistOfflineQueue();
    notifyListeners();
  }

  void _persistOfflineQueue() {
    if (_hasCustomApi) return;
    unawaited(
      PrefsStorage.setString(
        'pending_mutations',
        jsonEncode(_pendingMutations.map((m) => m.toJson()).toList()),
      ),
    );
    unawaited(
      PrefsStorage.setString(
        'local_server_ids',
        jsonEncode(_localToServerId),
      ),
    );
  }

  void startLiveStream() {
    if (_disposed) return;
    _stopLiveStream();

    _sseClient = http.Client();
    _sseSub = _api
        .subscribeToEvents(
          outletId: selectedOutletId,
          streamClient: _sseClient,
        )
        .listen(
          (event) {
            if (_disposed) return;
            isLiveStreamConnected = true;
            final rev = (event['revision'] as num?)?.toInt() ?? 0;
            final reason = (event['reason'] ?? '').toString();
            final message = (event['message'] ?? '').toString();

            if (rev > _lastSeenRevision) {
              final isInitial = _lastSeenRevision == 0;
              _lastSeenRevision = rev;
              if (!isInitial) {
                if (reason == 'new_order' ||
                    reason == 'new_qr_order' ||
                    reason == 'db_updated') {
                  latestLiveNotice = message.isNotEmpty
                      ? message
                      : 'Live database update received';
                  liveNoticeSeq++;
                }
                syncFromApi(silent: true);
              } else {
                notifyListeners();
              }
            }
          },
          onError: (err) {
            if (_disposed) return;
            isLiveStreamConnected = false;
            notifyListeners();
            if (err is SseUnsupportedException || !_api.supportsSse) {
              _resetPollTimer(
                seconds: _api.serverPollIntervalSeconds < 15
                    ? _api.serverPollIntervalSeconds
                    : 5,
              );
              return;
            }
            _scheduleReconnect();
          },
          onDone: () {
            if (_disposed) return;
            isLiveStreamConnected = false;
            notifyListeners();
            if (_api.supportsSse) {
              _scheduleReconnect();
            }
          },
          cancelOnError: true,
        );
  }

  void _scheduleReconnect() {
    if (_disposed || !enableLiveSync) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (!_disposed && enableLiveSync) {
        startLiveStream();
      }
    });
  }

  void _stopLiveStream() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _sseSub?.cancel();
    _sseSub = null;
    _sseClient?.close();
    _sseClient = null;
  }

  Future<void> _bootstrapLiveConnection() async {
    if (!_hasCustomApi) {
      final prefs = await Future.wait([
        PrefsStorage.getString('api_base_url'),
        PrefsStorage.getString('auth_token'),
        PrefsStorage.getString('refresh_token'),
        PrefsStorage.getString('api_endpoints_json'),
        PrefsStorage.getString('selected_outlet_id'),
        PrefsStorage.getString('sound_enabled'),
        PrefsStorage.getString('show_menu_prices'),
        PrefsStorage.getString('tax_rate'),
        PrefsStorage.getString('printer_driver_mode'),
        PrefsStorage.getString('printer_bt_name'),
        PrefsStorage.getString('printer_bt_address'),
        PrefsStorage.getString('printer_usb_name'),
        PrefsStorage.getString('printer_usb_vid'),
        PrefsStorage.getString('printer_usb_pid'),
        PrefsStorage.getString('printer_host'),
        PrefsStorage.getString('printer_port'),
        PrefsStorage.getString('printer_paper_mm'),
        PrefsStorage.getString('printer_auto_cut'),
        PrefsStorage.getString('printer_windows_name'),
        PrefsStorage.getString('pending_mutations'),
        PrefsStorage.getString('local_server_ids'),
        PrefsStorage.getString('bogo_offers_json'),
        PrefsStorage.getString('cgst_rate'),
        PrefsStorage.getString('sgst_rate'),
        PrefsStorage.getString('restaurant_name'),
        PrefsStorage.getString('restaurant_address'),
        PrefsStorage.getString('restaurant_phone'),
        PrefsStorage.getString('restaurant_gstin'),
        PrefsStorage.getString('restaurant_footer'),
        PrefsStorage.getString('restaurant_fssai'),
        PrefsStorage.getString('restaurant_tagline'),
        PrefsStorage.getString('payment_qr_base64'),
        PrefsStorage.getString('payment_qr_escpos'),
        PrefsStorage.getString('rbac_roles_json'),
        PrefsStorage.getString('rbac_users_json'),
        PrefsStorage.getString('opening_time'),
        PrefsStorage.getString('closing_time'),
        PrefsStorage.getString('merchant_upi_id'),
        PrefsStorage.getString('remembered_phone'),
        PrefsStorage.getString('outlet_profiles_json'),
        PrefsStorage.getString('user_photos_json'),
        PrefsStorage.getString('table_qr_tokens_json'),
      ]);
      if (_disposed) return;

      final savedUrl = prefs[0];
      final migratedLive = await PrefsStorage.getString('live_server_migrated_v1');
      final authResetV2 = await PrefsStorage.getString('live_auth_reset_v2');
      final queueResetV3 = await PrefsStorage.getString('live_queue_reset_v3');
      if (migratedLive != 'true' || authResetV2 != 'true') {
        _api.baseUrl = 'https://pos.liverestro.com';
        _api.authToken = '';
        _api.refreshToken = '';
        rememberedPhone = '';
        unawaited(PrefsStorage.setString('api_base_url', _api.baseUrl));
        unawaited(PrefsStorage.setString('auth_token', ''));
        unawaited(PrefsStorage.setString('refresh_token', ''));
        unawaited(PrefsStorage.setString('remembered_phone', ''));
        unawaited(PrefsStorage.setString('live_server_migrated_v1', 'true'));
        unawaited(PrefsStorage.setString('live_auth_reset_v2', 'true'));
      } else if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        _api.baseUrl = ServerDiscovery.normalizeBaseUrl(savedUrl);
      } else {
        _api.baseUrl = 'https://pos.liverestro.com';
      }
      if (queueResetV3 != 'true') {
        _pendingMutations.clear();
        _localToServerId.clear();
        unawaited(PrefsStorage.setString('pending_mutations', '[]'));
        unawaited(PrefsStorage.setString('local_server_ids', '{}'));
        unawaited(PrefsStorage.setString('live_queue_reset_v3', 'true'));
      }
      final savedToken = prefs[1];
      final savedRefresh = prefs[2];
      if (savedToken != null && savedToken.isNotEmpty) {
        _api.authToken = savedToken;
        _api.refreshToken = savedRefresh ?? '';
      }
      final savedEndpoints = prefs[3];
      if (savedEndpoints != null && savedEndpoints.isNotEmpty) {
        try {
          final decoded = jsonDecode(savedEndpoints);
          if (decoded is Map<String, dynamic>) {
            _api.endpoints = ApiEndpointConfig.fromJson(decoded);
          }
        } catch (_) {}
      }
      final parsedOutlet = int.tryParse(prefs[4] ?? '');
      if (parsedOutlet != null && parsedOutlet > 0) {
        selectedOutletId = parsedOutlet;
      }
      if (prefs[5] != null) soundEnabled = prefs[5] != 'false';
      if (prefs[6] != null) showMenuPrices = prefs[6] != 'false';
      final parsedTax = double.tryParse(prefs[7] ?? '');
      if (parsedTax != null && parsedTax >= 0 && parsedTax <= 0.30) {
        taxRate = parsedTax;
        cgstRate = parsedTax / 2.0;
        sgstRate = parsedTax / 2.0;
      }
      final parsedCgst = double.tryParse(prefs[22] ?? '');
      final parsedSgst = double.tryParse(prefs[23] ?? '');
      if (parsedCgst != null && parsedCgst >= 0 && parsedCgst <= 0.15) {
        cgstRate = parsedCgst;
      }
      if (parsedSgst != null && parsedSgst >= 0 && parsedSgst <= 0.15) {
        sgstRate = parsedSgst;
      }
      if (parsedCgst != null || parsedSgst != null) {
        taxRate = (cgstRate + sgstRate).clamp(0.0, 0.30).toDouble();
      }
      if (prefs[24] != null) customRestaurantName = prefs[24]!;
      if (prefs[25] != null) restaurantAddress = prefs[25]!;
      if (prefs[26] != null) restaurantPhone = prefs[26]!;
      if (prefs[27] != null) restaurantGstin = prefs[27]!;
      if (prefs[28] != null && prefs[28]!.trim().isNotEmpty) {
        restaurantFooter = prefs[28]!;
      }
      if (prefs[29] != null) restaurantFssai = prefs[29]!;
      if (prefs[30] != null) restaurantTagline = prefs[30]!;
      if (prefs[31] != null) paymentQrBase64 = prefs[31]!;
      if (prefs[32] != null) paymentQrEscPosBase64 = prefs[32]!;
      if (prefs[33] != null && prefs[33]!.isNotEmpty) {
        try {
          final decoded = jsonDecode(prefs[33]!) as List<dynamic>;
          final parsed = decoded
              .whereType<Map<String, dynamic>>()
              .map(PosRole.fromJson)
              .where((r) =>
                  r.id.isNotEmpty &&
                  r.id != 'role_manager' &&
                  r.id != 'role_cashier' &&
                  r.id != 'role_captain' &&
                  r.id != 'role_kitchen')
              .toList();
          if (parsed.isNotEmpty) {
            _roles
              ..clear()
              ..addAll(parsed);
            if (!_roles.any((r) => r.id == 'role_user')) {
              _roles.add(PosRole.defaultRoles().last);
            }
          }
        } catch (_) {}
      }
      if (prefs[34] != null && prefs[34]!.isNotEmpty) {
        try {
          final decoded = jsonDecode(prefs[34]!) as List<dynamic>;
          final parsed = decoded
              .whereType<Map<String, dynamic>>()
              .map(PosStaffUser.fromJson)
              .where((u) =>
                  u.id.isNotEmpty &&
                  u.id != 'user_manager' &&
                  u.id != 'user_cashier' &&
                  u.id != 'user_captain' &&
                  u.id != 'user_kitchen')
              .toList();
          if (parsed.isNotEmpty) {
            _staffUsers
              ..clear()
              ..addAll(parsed);
            for (final def in PosStaffUser.defaultUsers()) {
              if (!_staffUsers.any((u) => u.id == def.id)) {
                _staffUsers.add(def);
              }
            }
          }
        } catch (_) {}
      }
      if (prefs[35] != null && prefs[35]!.trim().isNotEmpty) {
        openingTime = prefs[35]!.trim();
      }
      if (prefs[36] != null && prefs[36]!.trim().isNotEmpty) {
        closingTime = prefs[36]!.trim();
      }
      if (prefs[37] != null) {
        merchantUpiId = prefs[37]!.trim();
      }
      if (prefs[38] != null && prefs[38]!.trim().isNotEmpty) {
        rememberedPhone = prefs[38]!.trim();
      }
      if (prefs[39] != null && prefs[39]!.isNotEmpty) {
        try {
          final decoded = jsonDecode(prefs[39]!) as Map<String, dynamic>;
          decoded.forEach((k, v) {
            final oid = int.tryParse(k);
            if (oid != null && v is Map) {
              _outletProfiles[oid] = Map<String, dynamic>.from(v);
            }
          });
        } catch (_) {}
      }
      if (prefs[40] != null && prefs[40]!.isNotEmpty) {
        try {
          final decoded = jsonDecode(prefs[40]!) as Map<String, dynamic>;
          decoded.forEach((k, v) {
            if (v != null && v.toString().isNotEmpty) {
              _userPhotosByPhone[k] = v.toString();
            }
          });
        } catch (_) {}
      }
      if (prefs[41] != null && prefs[41]!.isNotEmpty) {
        try {
          final decoded = jsonDecode(prefs[41]!) as Map<String, dynamic>;
          decoded.forEach((k, v) {
            if (v != null && v.toString().isNotEmpty) {
              _tableQrTokensByOutlet[k] = v.toString();
            }
          });
        } catch (_) {}
      }
      // Untangle legacy multi-outlet users that were all saved under outletId 79.
      var nextAutoOutlet = _staffUsers.fold<int>(
        79,
        (mx, u) => u.outletId > mx ? u.outletId : mx,
      );
      _outletProfiles.keys.forEach((oid) {
        if (oid > nextAutoOutlet) nextAutoOutlet = oid;
      });
      var fixedUsers = false;
      for (var i = 0; i < _staffUsers.length; i++) {
        final u = _staffUsers[i];
        if (u.id != 'user_admin' &&
            u.id != 'user_staff' &&
            u.roleId == 'role_admin' &&
            u.outletId == 79 &&
            u.businessName.trim().isNotEmpty &&
            u.businessName.trim().toLowerCase() != 'liverestro' &&
            u.businessName.trim().toLowerCase() != 'meet ki coffee') {
          nextAutoOutlet += 1;
          _staffUsers[i] = u.copyWith(outletId: nextAutoOutlet);
          _outletProfiles.putIfAbsent(
            nextAutoOutlet,
            () => {
              'name': u.businessName.trim(),
              'phone': u.phone,
            },
          );
          fixedUsers = true;
        }
      }
      if (fixedUsers) {
        unawaited(PrefsStorage.setString(
            'rbac_users_json', PosStaffUser.encodeList(_staffUsers)));
        _saveOutletProfiles();
      }
      // Seed outlet 79 profile from legacy keys only if not already stored.
      if (!_outletProfiles.containsKey(79) &&
          (customRestaurantName.isNotEmpty ||
              restaurantAddress.isNotEmpty ||
              restaurantPhone.isNotEmpty ||
              paymentQrBase64.isNotEmpty)) {
        final adminMatchesLegacy =
            _staffUsers.any((u) => u.id == 'user_admin');
        if (adminMatchesLegacy) {
          final othersWithSameName = _staffUsers.any(
            (u) =>
                u.id != 'user_admin' &&
                u.outletId != 79 &&
                u.businessName.trim().toLowerCase() ==
                    customRestaurantName.trim().toLowerCase(),
          );
          _outletProfiles[79] = {
            'name': othersWithSameName ? 'Meet Ki Coffee' : customRestaurantName,
            'address': restaurantAddress,
            'phone': restaurantPhone,
            'gstin': restaurantGstin,
            'fssai': restaurantFssai,
            'tagline': restaurantTagline,
            'footer': restaurantFooter,
            'qrBase64': paymentQrBase64,
            'qrEscPosBase64': paymentQrEscPosBase64,
            'upiId': merchantUpiId,
          };
          _saveOutletProfiles();
        }
      }
      if (rememberedPhone.isNotEmpty) {
        final remUser = findUserByPhone(rememberedPhone);
        if (remUser != null) {
          selectedOutletId = remUser.outletId;
          _applyOutletProfile(
            remUser.outletId,
            fallbackName: remUser.businessName,
            fallbackPhone: remUser.phone,
          );
          currentUserPhotoBase64 = userPhotoForPhone(rememberedPhone);
        }
      } else {
        _applyOutletProfile(selectedOutletId);
      }
      _syncActiveOutletQrMap();
      if (prefs[8] != null) {
        printerDriverMode = PrinterDriverMode.values.firstWhere(
          (m) => m.name == prefs[8],
          orElse: () => PrinterDriverMode.silentAuto,
        );
      }
      if (prefs[9] != null) printerBtName = prefs[9]!;
      if (prefs[10] != null) printerBtAddress = prefs[10]!;
      if (prefs[11] != null) printerUsbName = prefs[11]!;
      final vid = int.tryParse(prefs[12] ?? '');
      if (vid != null) printerUsbVendorId = vid;
      final pid = int.tryParse(prefs[13] ?? '');
      if (pid != null) printerUsbProductId = pid;
      if (prefs[14] != null) printerHost = prefs[14]!;
      final pPort = int.tryParse(prefs[15] ?? '');
      if (pPort != null && pPort > 0) printerPort = pPort;
      final pWidth = int.tryParse(prefs[16] ?? '');
      if (pWidth == 58 || pWidth == 76 || pWidth == 80) {
        printerPaperWidthMm = pWidth!;
      }
      if (prefs[17] != null) printerAutoCut = prefs[17] != 'false';
      if (prefs[18] != null) printerWindowsName = prefs[18]!;
      final savedQueue = prefs[19];
      if (savedQueue != null &&
          savedQueue.isNotEmpty &&
          _pendingMutations.isEmpty) {
        try {
          final decoded = jsonDecode(savedQueue) as List<dynamic>;
          for (final entry in decoded.whereType<Map<String, dynamic>>()) {
            final m = _PendingMutation.fromJson(entry);
            if (m != null) _pendingMutations.add(m);
          }
        } catch (_) {}
      }
      final savedIds = prefs[20];
      if (savedIds != null && savedIds.isNotEmpty) {
        try {
          final decoded = jsonDecode(savedIds) as Map<String, dynamic>;
          decoded.forEach((k, v) {
            if (v != null) _localToServerId[k] = v.toString();
          });
        } catch (_) {}
      }
      final savedBogo = prefs[21];
      if (savedBogo != null && savedBogo.isNotEmpty) {
        try {
          final decoded = jsonDecode(savedBogo) as List<dynamic>;
          _bogoOffers = decoded
              .whereType<Map<String, dynamic>>()
              .map(BogoOfferRule.fromJson)
              .toList();
        } catch (_) {}
      }
      notifyListeners();
    }

    await _api.syncServerManifest();
    if (_disposed) return;
    await syncFromApi();
    if (_disposed) return;

    if (!isApiConnected &&
        _enableAutoDiscovery &&
        !_api.baseUrl.toLowerCase().contains('liverestro.com')) {
      await discoverServer(save: true);
      if (_disposed) return;
    }

    if (isAuthenticated && _sseSub == null) {
      startLiveStream();
    }
  }

  Future<String?> discoverServer({bool save = true}) async {
    if (isDiscoveringServer) return null;
    isDiscoveringServer = true;
    notifyListeners();
    try {
      final found = await ServerDiscovery.discoverApiUrl(
        priorityUrls: [_api.baseUrl],
      );
      if (_disposed) return null;
      if (found != null && found.isNotEmpty) {
        _api.baseUrl = found;
        _api.supportsSse = true;
        _lastSeenRevision = 0;
        if (save) {
          await PrefsStorage.setString('api_base_url', found);
        }
        await _api.syncServerManifest();
        await syncFromApi();
        if (!_disposed && enableLiveSync && isAuthenticated) {
          _resetPollTimer(seconds: _api.serverPollIntervalSeconds);
          startLiveStream();
        }
      }
      return found;
    } finally {
      if (!_disposed) {
        isDiscoveringServer = false;
        notifyListeners();
      }
    }
  }

  Future<void> updateApiBaseUrl(String newUrl) async {
    final normalized = ServerDiscovery.normalizeBaseUrl(newUrl);
    if (normalized.isEmpty) return;
    _api.baseUrl = normalized;
    _api.supportsSse = true;
    _lastSeenRevision = 0;
    await PrefsStorage.setString('api_base_url', normalized);
    await _api.syncServerManifest();
    await syncFromApi();
    if (enableLiveSync && isAuthenticated) {
      _resetPollTimer(seconds: _api.serverPollIntervalSeconds);
      startLiveStream();
    }
  }

  Future<void> setOutlet(int outletId) async {
    _stateEpoch++;
    selectedOutletId = outletId;
    _lastSeenRevision = 0;
    _seededKnownOrders = false;
    _knownOrderIds.clear();
    _pendingKitchenAnnouncements.clear();
    notifyListeners();
    unawaited(PrefsStorage.setString('selected_outlet_id', '$outletId'));
    if (enableLiveSync) {
      await syncFromApi();
      startLiveStream();
    }
  }

  void toggleOnline([bool? value]) {
    _stateEpoch++;
    isOnline = value ?? !isOnline;
    notifyListeners();
    if (enableLiveSync) {
      _api
          .setStoreOnline(outletId: selectedOutletId, isOnline: isOnline)
          .then((_) => syncFromApi(silent: true))
          .catchError((_) {
        _enqueueMutation(
          _PendingMutation(
            type: _MutationType.storeStatus,
            outletId: selectedOutletId,
            isOnline: isOnline,
          ),
        );
      });
    }
  }

  int get pendingKitchenAnnouncementCount => _pendingKitchenAnnouncements.length;

  bool get hasActiveKitchenNewOrders => _orders.any(
        (o) =>
            !o.isCancelled &&
            o.bucket != BillBucket.hold &&
            o.kitchenStatus == KitchenStatus.newOrder,
      );

  void _enqueueOrSpeakKitchenAlert(String message) {
    if (!soundEnabled || !hasActiveKitchenNewOrders) return;
    if (isKitchenSectionActive) {
      unawaited(VoiceAnnouncer.speak(message));
      return;
    }
    _pendingKitchenAnnouncements.add(message);
    if (_pendingKitchenAnnouncements.length > 10) {
      _pendingKitchenAnnouncements.removeAt(0);
    }
  }

  void setKitchenSectionActive(bool active) {
    if (isKitchenSectionActive == active) return;
    isKitchenSectionActive = active;
    if (!active) {
      unawaited(VoiceAnnouncer.stop());
      return;
    }
    if (!hasActiveKitchenNewOrders) {
      _pendingKitchenAnnouncements.clear();
      return;
    }
    if (soundEnabled && _pendingKitchenAnnouncements.isNotEmpty) {
      final toSpeak = _pendingKitchenAnnouncements.length > 3
          ? _pendingKitchenAnnouncements
              .sublist(_pendingKitchenAnnouncements.length - 3)
          : List<String>.from(_pendingKitchenAnnouncements);
      _pendingKitchenAnnouncements.clear();
      for (final msg in toSpeak) {
        unawaited(VoiceAnnouncer.speak(msg));
      }
    }
  }

  void toggleSound() {
    soundEnabled = !soundEnabled;
    if (!soundEnabled) {
      _pendingKitchenAnnouncements.clear();
      unawaited(VoiceAnnouncer.stop());
    }
    unawaited(
      PrefsStorage.setString('sound_enabled', soundEnabled ? 'true' : 'false'),
    );
    notifyListeners();
  }

  void toggleShowMenuPrices() {
    showMenuPrices = !showMenuPrices;
    unawaited(
      PrefsStorage.setString(
        'show_menu_prices',
        showMenuPrices ? 'true' : 'false',
      ),
    );
    notifyListeners();
  }

  void setRestaurantProfile({
    String? name,
    String? address,
    String? phone,
    String? gstin,
    String? fssai,
    String? tagline,
    String? footer,
    String? qrBase64,
    String? qrEscPosBase64,
    String? upiId,
  }) {
    if (name != null) {
      customRestaurantName = name.trim();
      unawaited(PrefsStorage.setString('restaurant_name', customRestaurantName));
    }
    if (address != null) {
      restaurantAddress = address.trim();
      unawaited(
          PrefsStorage.setString('restaurant_address', restaurantAddress));
    }
    if (phone != null) {
      restaurantPhone = phone.trim();
      unawaited(PrefsStorage.setString('restaurant_phone', restaurantPhone));
    }
    if (gstin != null) {
      restaurantGstin = gstin.trim();
      unawaited(PrefsStorage.setString('restaurant_gstin', restaurantGstin));
    }
    if (fssai != null) {
      restaurantFssai = fssai.trim();
      unawaited(PrefsStorage.setString('restaurant_fssai', restaurantFssai));
    }
    if (tagline != null) {
      restaurantTagline = tagline.trim();
      unawaited(
          PrefsStorage.setString('restaurant_tagline', restaurantTagline));
    }
    if (footer != null) {
      restaurantFooter = footer.trim().isEmpty
          ? 'Thank You! Visit Again!'
          : footer.trim();
      unawaited(PrefsStorage.setString('restaurant_footer', restaurantFooter));
    }
    if (qrBase64 != null) {
      paymentQrBase64 = qrBase64.trim();
      unawaited(PrefsStorage.setString('payment_qr_base64', paymentQrBase64));
    }
    if (qrEscPosBase64 != null) {
      paymentQrEscPosBase64 = qrEscPosBase64.trim();
      unawaited(
          PrefsStorage.setString('payment_qr_escpos', paymentQrEscPosBase64));
    }
    if (upiId != null) {
      merchantUpiId = upiId.trim();
      unawaited(PrefsStorage.setString('merchant_upi_id', merchantUpiId));
    }
    _saveCurrentOutletProfileToMap();
    if (enableLiveSync && isApiConnected && selectedOutletId > 0) {
      unawaited(_api
          .updateCompanyDetails(selectedOutletId, {
            if (name != null) 'RestroName': customRestaurantName,
            if (address != null) 'RestroAddress': restaurantAddress,
            if (phone != null) 'RestroPhone': restaurantPhone,
            if (gstin != null) 'gstin': restaurantGstin,
            if (fssai != null) 'fssai_number': restaurantFssai,
          })
          .catchError((_) => <String, dynamic>{}));
    }
    notifyListeners();
  }

  void setTaxRate(double rate) {
    final clamped = rate.clamp(0.0, 0.30).toDouble();
    if ((taxRate - clamped).abs() < 0.0001 &&
        (cgstRate - clamped / 2.0).abs() < 0.0001 &&
        (sgstRate - clamped / 2.0).abs() < 0.0001) {
      return;
    }
    cgstRate = clamped / 2.0;
    sgstRate = clamped / 2.0;
    taxRate = clamped;
    unawaited(PrefsStorage.setString('cgst_rate', cgstRate.toString()));
    unawaited(PrefsStorage.setString('sgst_rate', sgstRate.toString()));
    unawaited(PrefsStorage.setString('tax_rate', clamped.toString()));
    if (enableLiveSync && isApiConnected && selectedOutletId > 0) {
      unawaited(_api
          .updateTaxSettings(
            restaurantId: selectedOutletId,
            cgstPercent: cgstRate * 100.0,
            sgstPercent: sgstRate * 100.0,
          )
          .catchError((_) {}));
    }
    notifyListeners();
  }

  void setCgstSgst({double? cgst, double? sgst}) {
    final nextCgst = (cgst ?? cgstRate).clamp(0.0, 0.15).toDouble();
    final nextSgst = (sgst ?? sgstRate).clamp(0.0, 0.15).toDouble();
    if ((cgstRate - nextCgst).abs() < 0.0001 &&
        (sgstRate - nextSgst).abs() < 0.0001) {
      return;
    }
    cgstRate = nextCgst;
    sgstRate = nextSgst;
    taxRate = (cgstRate + sgstRate).clamp(0.0, 0.30).toDouble();
    unawaited(PrefsStorage.setString('cgst_rate', cgstRate.toString()));
    unawaited(PrefsStorage.setString('sgst_rate', sgstRate.toString()));
    unawaited(PrefsStorage.setString('tax_rate', taxRate.toString()));
    if (enableLiveSync && isApiConnected && selectedOutletId > 0) {
      unawaited(_api
          .updateTaxSettings(
            restaurantId: selectedOutletId,
            cgstPercent: cgstRate * 100.0,
            sgstPercent: sgstRate * 100.0,
          )
          .catchError((_) {}));
    }
    notifyListeners();
  }

  void setPrinterConfig({
    PrinterDriverMode? mode,
    String? btName,
    String? btAddress,
    String? usbName,
    int? usbVendorId,
    int? usbProductId,
    String? host,
    int? port,
    int? paperWidthMm,
    bool? autoCut,
    String? windowsName,
  }) {
    if (mode != null) {
      printerDriverMode = mode;
      unawaited(PrefsStorage.setString('printer_driver_mode', mode.name));
    }
    if (btName != null) {
      printerBtName = btName.trim();
      unawaited(PrefsStorage.setString('printer_bt_name', printerBtName));
    }
    if (btAddress != null) {
      printerBtAddress = btAddress.trim();
      unawaited(PrefsStorage.setString('printer_bt_address', printerBtAddress));
    }
    if (usbName != null) {
      printerUsbName = usbName.trim();
      unawaited(PrefsStorage.setString('printer_usb_name', printerUsbName));
    }
    if (usbVendorId != null) {
      printerUsbVendorId = usbVendorId;
      unawaited(PrefsStorage.setString('printer_usb_vid', '$usbVendorId'));
    }
    if (usbProductId != null) {
      printerUsbProductId = usbProductId;
      unawaited(PrefsStorage.setString('printer_usb_pid', '$usbProductId'));
    }
    if (host != null) {
      printerHost = host.trim();
      unawaited(PrefsStorage.setString('printer_host', printerHost));
    }
    if (port != null && port > 0) {
      printerPort = port;
      unawaited(PrefsStorage.setString('printer_port', '$port'));
    }
    if (paperWidthMm == 58 || paperWidthMm == 76 || paperWidthMm == 80) {
      printerPaperWidthMm = paperWidthMm!;
      unawaited(PrefsStorage.setString('printer_paper_mm', '$paperWidthMm'));
    }
    if (autoCut != null) {
      printerAutoCut = autoCut;
      unawaited(
        PrefsStorage.setString('printer_auto_cut', autoCut ? 'true' : 'false'),
      );
    }
    if (windowsName != null) {
      printerWindowsName = windowsName.trim();
      unawaited(
        PrefsStorage.setString('printer_windows_name', printerWindowsName),
      );
    }
    notifyListeners();
  }

  Future<String?> dispatchBackendPrint({
    required String jobType,
    required OrderRecord order,
    required List<OrderLineItem> items,
    String? kotNumberOverride,
    String? modeOverride,
  }) async {
    final backendMode = modeOverride ??
        (printerDriverMode == PrinterDriverMode.escposTcp
            ? 'escpos_tcp'
            : printerDriverMode == PrinterDriverMode.windowsSpooler
                ? 'windows_spooler'
                : 'silent_archive');
    try {
      final resp = await _api.printReceipt(
        mode: backendMode,
        jobType: jobType,
        restaurantName: activeRestaurantName,
        paperWidth: printerPaperWidthMm,
        host: printerHost,
        port: printerPort,
        printerName: printerWindowsName,
        order: {
          'bill_number': order.billNumber,
          'kot_number': kotNumberOverride ?? order.displayKot,
          'table_name': order.tableName,
          'customer_name': order.customerName,
          'created_at': order.createdAt.toString().substring(0, 19),
          'subtotal': order.subtotal,
          'discount': order.discount,
          'tax': order.tax,
          'total': order.total,
          'payment_method': order.paymentMethod.label,
          'merchant_upi_id': merchantUpiId,
          'auto_cut': printerAutoCut,
        },
        items: items,
      );
      if (resp['ok'] == true) return null;
      return (resp['error'] ?? 'Print failed').toString();
    } catch (e) {
      return 'Printer unreachable: $e';
    }
  }

  void toggleHideRevenue() {
    hideRevenue = !hideRevenue;
    notifyListeners();
  }

  void toggleCustomerDetailsPickup(bool value) {
    customerDetailsPickup = value;
    notifyListeners();
  }

  void adjustFontScale(double delta) {
    fontScale = (fontScale + delta).clamp(0.85, 1.25);
    notifyListeners();
  }

  void setDateFilter(String filter) {
    selectedDateFilter = filter;
    dashboardPreset = switch (filter) {
      'Last 7 Days' => 'This Week',
      'This Month' => 'This Month',
      'Last 30 Days' => 'Last 30 Days',
      _ => 'Today',
    };
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (enableLiveSync) {
      syncFromApi();
    }
  }

  void setDashboardAdvancedFilter({
    String? preset,
    DateTime? fromDate,
    DateTime? toDate,
    int? fromMinutes,
    int? toMinutes,
    OrderType? orderType,
    bool clearOrderType = false,
    PaymentMethodType? paymentMethod,
    bool clearPaymentMethod = false,
  }) {
    if (preset != null) {
      dashboardPreset = preset;
      selectedDateFilter = switch (preset) {
        'This Week' => 'Last 7 Days',
        'This Month' => 'This Month',
        'Last 30 Days' => 'Last 7 Days',
        _ => "Today's Overview",
      };
    }
    if (fromDate != null) dashboardFromDate = fromDate;
    if (toDate != null) dashboardToDate = toDate;
    if (fromMinutes != null) dashboardFromMinutes = fromMinutes;
    if (toMinutes != null) dashboardToMinutes = toMinutes;
    if (clearOrderType) {
      dashboardOrderType = null;
    } else if (orderType != null) {
      dashboardOrderType = orderType;
    }
    if (clearPaymentMethod) {
      dashboardPaymentMethod = null;
    } else if (paymentMethod != null) {
      dashboardPaymentMethod = paymentMethod;
    }
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (enableLiveSync) {
      syncFromApi();
    }
  }

  void resetDashboardFilters() {
    dashboardPreset = 'Today';
    selectedDateFilter = "Today's Overview";
    dashboardFromDate = null;
    dashboardToDate = null;
    dashboardFromMinutes = 0;
    dashboardToMinutes = 23 * 60 + 59;
    dashboardOrderType = null;
    dashboardPaymentMethod = null;
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (enableLiveSync) {
      syncFromApi();
    }
  }

  void logout() {
    isAuthenticated = false;
    initialAdminDashboard = false;
    rememberedPhone = '';
    unawaited(PrefsStorage.setString('remembered_phone', ''));
    isKitchenSectionActive = false;
    _pendingKitchenAnnouncements.clear();
    unawaited(VoiceAnnouncer.stop());
    _stopLiveStream();
    if (enableLiveSync) {
      unawaited(_api.logout());
    }
    notifyListeners();
  }

  Future<String?> login({
    required String identifier,
    required String pin,
  }) async {
    final cleanId = identifier.trim();
    final cleanPin = pin.trim();
    if (cleanId.isEmpty || cleanPin.isEmpty) {
      return 'Please enter username/phone and PIN';
    }

    if (enableLiveSync) {
      try {
        final res = await _api.login(identifier: cleanId, pin: cleanPin);
        final user = (res['user'] as Map<String, dynamic>?) ?? const {};
        currentUserName = (user['name'] ?? cleanId).toString();
        currentUserRole = (user['role'] ?? 'User').toString();
        currentUserRoleId =
            (currentUserRole.toLowerCase().contains('admin') ||
                    currentUserRole.toLowerCase() == 'owner')
                ? 'role_admin'
                : 'role_user';
        final outletId = (user['outlet_id'] as num?)?.toInt();
        if (outletId != null && outletId > 0) {
          selectedOutletId = outletId;
        }
        initialAdminDashboard = isAdminUser;
        isAuthenticated = true;
        _lastSeenRevision = 0;
        _seededKnownOrders = false;
        _knownOrderIds.clear();
        _pendingKitchenAnnouncements.clear();
        notifyListeners();
        await _api.syncServerManifest();
        await syncFromApi();
        unawaited(syncPriority2LiveModules());
        startLiveStream();
        return null;
      } catch (e) {
        final msg = e.toString().replaceFirst('Exception: ', '');
        return msg;
      }
    }

    // Offline / unit-test mode: verify strictly against configured accounts.
    final matched = findUserByPhone(cleanId);
    if (matched != null && matched.pin.trim() == cleanPin) {
      final role = _roles.firstWhere(
        (r) => r.id == matched.roleId,
        orElse: () => _roles.first,
      );
      currentUserName = matched.name;
      currentUserPhone = matched.phone;
      currentUserRoleId = role.id;
      currentUserRole = role.name;
      initialAdminDashboard = isAdminUser;
      isAuthenticated = true;
      notifyListeners();
      return null;
    }
    return 'Incorrect phone number or PIN';
  }

  PosStaffUser? findUserByPhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) return null;
    for (final u in _staffUsers) {
      if (u.isActive && !u.isRemoved && u.phone == digits) return u;
    }
    return null;
  }

  Future<PosStaffUser?> identifyUserRemoteOrLocal(String phone) async {
    final local = findUserByPhone(phone);
    if (local != null) return local;
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10 || !enableLiveSync) return null;
    try {
      final res = await _api.identifyPhone(digits);
      if (res['ok'] == true && res['user'] is Map) {
        final u = Map<String, dynamic>.from(res['user'] as Map);
        final roleName = (u['role'] ?? 'User').toString().toLowerCase();
        final isAdmin = roleName.contains('admin') || roleName == 'owner';
        final role = _roles.firstWhere(
          (r) =>
              r.name.toLowerCase() == roleName ||
              r.id == (isAdmin ? 'role_admin' : 'role_user'),
          orElse: () => _roles.last,
        );
        return PosStaffUser(
          id: 'srv_${u['id'] ?? digits}',
          name: (u['name'] ?? digits).toString(),
          phone: digits,
          roleId: role.id,
          pin: '',
          outletId: (u['outlet_id'] as num?)?.toInt() ?? 79,
          businessName: (u['business_name'] ?? '').toString(),
          photoBase64: userPhotoForPhone(digits),
        );
      }
    } catch (_) {}
    return null;
  }

  Future<String?> loginWithPhoneAndPin({
    required String phone,
    required String pin,
  }) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) return 'Enter a valid 10-digit mobile number';
    final cleanPin = pin.trim();
    if (cleanPin.length != 4) return 'Enter your 4-digit security PIN';
    final user = await identifyUserRemoteOrLocal(digits);
    if (user == null) return 'No active account found for $digits';

    if (user.id.startsWith('srv_') ||
        (enableLiveSync &&
            _api.baseUrl.toLowerCase().contains('liverestro.com'))) {
      try {
        final res = await _api.login(identifier: digits, pin: cleanPin);
        final uObj = (res['user'] as Map<String, dynamic>?) ?? const {};
        currentUserName = (uObj['name'] ?? user.name).toString();
        currentUserPhone = digits;
        currentUserPhotoBase64 = userPhotoForPhone(digits);
        final roleName = (uObj['role'] ?? 'User').toString().toLowerCase();
        final isAdmin = roleName.contains('admin') || roleName == 'owner';
        currentUserRoleId = isAdmin ? 'role_admin' : 'role_user';
        currentUserRole = isAdmin ? 'Admin' : 'User';
        final oid = (uObj['outlet_id'] as num?)?.toInt() ?? user.outletId;
        final bizName = (uObj['business_name'] ?? user.businessName).toString();
        selectedOutletId = oid > 0 ? oid : 79;
        _resetOutletScopedCache();
        _applyOutletProfile(
          selectedOutletId,
          fallbackName: bizName,
          fallbackPhone: digits,
        );
        _syncActiveOutletQrMap();
        initialAdminDashboard = isAdminUser;
        rememberedPhone = digits;
        unawaited(PrefsStorage.setString('remembered_phone', digits));
        isAuthenticated = true;
        notifyListeners();
        await syncFromApi();
        unawaited(syncPriority2LiveModules());
        startLiveStream();
        return null;
      } catch (e) {
        return e.toString().replaceFirst('Exception: ', '');
      }
    }

    if (user.pin.trim().isEmpty || cleanPin != user.pin.trim()) {
      return 'Incorrect PIN';
    }
    final role = _roles.firstWhere(
      (r) => r.id == user.roleId,
      orElse: () => _roles.last,
    );
    currentUserName = user.name;
    currentUserPhone = user.phone;
    currentUserEmail = user.email;
    currentUserPhotoBase64 =
        user.photoBase64.isNotEmpty ? user.photoBase64 : userPhotoForPhone(digits);
    currentUserRoleId = role.id;
    currentUserRole = role.name;
    selectedOutletId = user.outletId > 0 ? user.outletId : 79;
    _resetOutletScopedCache();
    _applyOutletProfile(
      selectedOutletId,
      fallbackName: user.businessName,
      fallbackPhone: user.phone,
    );
    _syncActiveOutletQrMap();
    initialAdminDashboard = isAdminUser;
    rememberedPhone = digits;
    unawaited(PrefsStorage.setString('remembered_phone', digits));
    isAuthenticated = true;
    notifyListeners();
    if (enableLiveSync) {
      unawaited(syncFromApi());
      startLiveStream();
    }
    return null;
  }

  Future<String?> registerNewUser({
    required String businessName,
    required String name,
    required String phone,
    required String pin,
  }) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) return 'Enter a valid 10-digit mobile number';
    if (findUserByPhone(digits) != null) {
      return 'An account already exists for $digits';
    }
    final cleanBiz = businessName.trim();
    final cleanName = name.trim();
    final cleanPin = pin.trim();

    int newOutletId = _staffUsers.fold<int>(
          79,
          (mx, u) => u.outletId > mx ? u.outletId : mx,
        ) +
        1;
    _outletProfiles.keys.forEach((oid) {
      if (oid >= newOutletId) newOutletId = oid + 1;
    });
    String newUserId = 'user_${DateTime.now().millisecondsSinceEpoch}';

    if (enableLiveSync && isApiConnected) {
      try {
        final res = await _api.registerAccount(
          businessName: cleanBiz,
          name: cleanName,
          phone: digits,
          pin: cleanPin,
        );
        final uObj = (res['user'] as Map<String, dynamic>?) ?? const {};
        final srvOid = (uObj['outlet_id'] as num?)?.toInt();
        if (srvOid != null && srvOid > 0) newOutletId = srvOid;
        if (uObj['id'] != null) newUserId = 'srv_${uObj['id']}';
      } catch (e) {
        final msg = e.toString().replaceFirst('Exception: ', '');
        if (msg.toLowerCase().contains('already registered')) {
          return msg;
        }
      }
    }

    // Preserve the previously active outlet's profile before switching!
    _saveCurrentOutletProfileToMap();

    final newUser = PosStaffUser(
      id: newUserId,
      name: cleanName,
      phone: digits,
      roleId: 'role_admin',
      pin: cleanPin,
      businessName: cleanBiz,
      outletId: newOutletId,
    );
    _staffUsers.add(newUser);
    unawaited(
        PrefsStorage.setString('rbac_users_json', PosStaffUser.encodeList(_staffUsers)));

    // Store the new outlet's profile strictly under its OWN outletId (never touching outlet 79!).
    _outletProfiles[newOutletId] = {
      'name': cleanBiz,
      'phone': digits,
      'address': '',
      'gstin': '',
      'fssai': '',
      'tagline': '',
      'footer': 'Thank You! Visit Again!',
      'qrBase64': '',
      'qrEscPosBase64': '',
      'upiId': '',
    };
    _saveOutletProfiles();

    selectedOutletId = newOutletId;
    _resetOutletScopedCache();
    _applyOutletProfile(newOutletId, fallbackName: cleanBiz, fallbackPhone: digits);
    _syncActiveOutletQrMap();

    currentUserName = newUser.name;
    currentUserPhone = newUser.phone;
    currentUserEmail = '';
    currentUserPhotoBase64 = '';
    currentUserRoleId = 'role_admin';
    currentUserRole = 'Admin';
    initialAdminDashboard = true;
    rememberedPhone = digits;
    unawaited(PrefsStorage.setString('remembered_phone', digits));
    isAuthenticated = true;
    notifyListeners();
    if (enableLiveSync) {
      unawaited(syncFromApi());
      startLiveStream();
    }
    return null;
  }

  Future<String?> setupStaffWithCode({
    required String phone,
    required String setupCode,
    required String newPin,
  }) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final idx = _staffUsers.indexWhere((u) => u.isActive && !u.isRemoved && u.phone == digits);
    if (idx < 0) return 'No staff invite found for $digits';
    final u = _staffUsers[idx];
    if (u.setupCode.trim().isEmpty || u.setupCode != setupCode.trim()) {
      return 'Invalid staff setup code';
    }
    _staffUsers[idx] = u.copyWith(pin: newPin.trim());
    unawaited(
        PrefsStorage.setString('rbac_users_json', PosStaffUser.encodeList(_staffUsers)));
    notifyListeners();
    return null;
  }

  void upsertRole(PosRole role) {
    final idx = _roles.indexWhere((r) => r.id == role.id);
    final isNew = idx < 0;
    if (idx >= 0) {
      _roles[idx] = role;
    } else {
      _roles.add(role);
    }
    unawaited(PrefsStorage.setString(
      'rbac_roles_json',
      jsonEncode(_roles.map((r) => r.toJson()).toList()),
    ));
    if (enableLiveSync) {
      final permNames = role.permissions.map((p) => p.name).toList();
      if (isNew) {
        unawaited(_api
            .createRole(
              outletId: selectedOutletId,
              name: role.name,
              description: role.description,
              permissions: permNames,
            )
            .catchError((_) => <String, dynamic>{}));
      } else {
        unawaited(_api
            .updateRole(
              role.id,
              name: role.name,
              description: role.description,
              permissions: permNames,
            )
            .catchError((_) => <String, dynamic>{}));
      }
    }
    notifyListeners();
  }

  void deleteRole(String roleId) {
    _roles.removeWhere((r) => r.id == roleId && !r.isSystem);
    unawaited(PrefsStorage.setString(
      'rbac_roles_json',
      jsonEncode(_roles.map((r) => r.toJson()).toList()),
    ));
    if (enableLiveSync) {
      unawaited(_api.deleteRoleApi(roleId).catchError((_) {}));
    }
    notifyListeners();
  }

  void upsertStaffUser(PosStaffUser user) {
    final scoped = user.outletId <= 0 || user.outletId == 79 && selectedOutletId != 79
        ? user.copyWith(
            outletId: selectedOutletId,
            businessName: user.businessName.isEmpty
                ? activeRestaurantName
                : user.businessName,
          )
        : user;
    final idx = _staffUsers.indexWhere((u) => u.id == scoped.id);
    final isNew = idx < 0;
    if (idx >= 0) {
      _staffUsers[idx] = scoped;
    } else {
      _staffUsers.add(scoped);
    }
    unawaited(
        PrefsStorage.setString('rbac_users_json', PosStaffUser.encodeList(_staffUsers)));
    if (enableLiveSync && isNew) {
      final roleName = _roles
          .firstWhere((r) => r.id == scoped.roleId, orElse: () => _roles.first)
          .name;
      unawaited(_api
          .createStaff(
            outletId: selectedOutletId,
            name: scoped.name,
            role: roleName,
            phone: scoped.phone,
          )
          .catchError((_) {}));
    }
    notifyListeners();
  }

  void deleteStaffUser(String userId) {
    if (userId == 'user_admin') return;
    _staffUsers.removeWhere((u) => u.id == userId);
    unawaited(
        PrefsStorage.setString('rbac_users_json', PosStaffUser.encodeList(_staffUsers)));
    notifyListeners();
  }

  void refreshData() {
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (enableLiveSync) {
      unawaited(syncFromApi(forceFullCatalog: true));
    }
  }

  void acceptQrOrder(String id) {
    final index = _pendingQrOrders.indexWhere((o) => o.id == id);
    if (index < 0) return;
    _stateEpoch++;

    final qr = _pendingQrOrders.removeAt(index);
    _orders.insert(
      0,
      OrderRecord(
        id: qr.id,
        billNumber: 'LR-${qr.id.replaceAll('QR-', '')}',
        tableName: qr.tableName,
        customerName: qr.customerName,
        orderType: OrderType.dineIn,
        bucket: BillBucket.recent,
        statusLabel: 'Preparing',
        paymentMethod: PaymentMethodType.upi,
        itemsCount: 3,
        subtotal: qr.amount,
        discount: 0,
        tax: qr.amount * taxRate,
        createdAt: DateTime.now(),
        items: [
          OrderLineItem(
            name: qr.itemsSummary,
            quantity: 1,
            unitPrice: qr.amount,
          ),
        ],
      ),
    );
    _lastUpdated = DateTime.now();
    _knownOrderIds.add(qr.id);
    _syncTableLocal(
      tableName: qr.tableName,
      status: 'running_kot',
      runningBill: qr.amount,
      activeOrderId: qr.id,
    );
    _enqueueOrSpeakKitchenAlert('New Q R order for ${qr.tableName}');
    notifyListeners();

    if (enableLiveSync) {
      if (isApiConnected) {
        _api
            .acceptQrOrder(id)
            .then((_) => syncFromApi(silent: true))
            .catchError((_) {
          _enqueueMutation(
            _PendingMutation(type: _MutationType.acceptQr, targetId: id),
          );
        });
      } else {
        _enqueueMutation(
          _PendingMutation(type: _MutationType.acceptQr, targetId: id),
        );
      }
    }
  }

  void dismissQrOrder(String id) {
    _stateEpoch++;
    _pendingQrOrders.removeWhere((o) => o.id == id);
    notifyListeners();

    if (enableLiveSync) {
      if (isApiConnected) {
        _api
            .declineQrOrder(id)
            .then((_) => syncFromApi(silent: true))
            .catchError((_) {
          _enqueueMutation(
            _PendingMutation(type: _MutationType.declineQr, targetId: id),
          );
        });
      } else {
        _enqueueMutation(
          _PendingMutation(type: _MutationType.declineQr, targetId: id),
        );
      }
    }
  }

  void _syncTableLocal({
    required String tableName,
    int? tableId,
    required String status,
    required double runningBill,
    String? activeOrderId,
  }) {
    final idx = _tables.indexWhere(
      (t) =>
          (tableId != null && t.id == tableId) ||
          t.name.toLowerCase() == tableName.toLowerCase(),
    );
    if (idx < 0) return;
    final t = _tables[idx];
    final nextList = List<TableOption>.from(_tables);
    nextList[idx] = TableOption(
      id: t.id,
      name: t.name,
      shortName: t.shortName,
      zone: t.zone,
      capacity: t.capacity,
      status: status,
      runningBill: runningBill,
      activeOrderId: activeOrderId,
      elapsedMinutes: status == 'available' ? 0 : t.elapsedMinutes,
    );
    _tables = nextList;
  }

  void settleOrder(
    String id, {
    PaymentMethodType? paymentMethod,
  }) {
    _stateEpoch++;
    final chosenMethod = paymentMethod ?? PaymentMethodType.cash;
    final index = _orders.indexWhere((o) => o.id == id);
    if (index >= 0) {
      final settledOrder = _orders[index].copyWith(
        bucket: BillBucket.settled,
        statusLabel: 'Settled',
        paymentMethod: paymentMethod ?? _orders[index].paymentMethod,
      );
      _orders[index] = settledOrder;
      _syncTableLocal(
        tableName: settledOrder.tableName,
        status: 'available',
        runningBill: 0.0,
      );
      _lastUpdated = DateTime.now();
      notifyListeners();
      // Per API guide #15: POST /bills/{id}/payment already awards loyalty points.
      // Only call /loyalty/earn separately after Takeaway/Delivery Save & Print.
    }

    if (enableLiveSync) {
      if (isApiConnected && !_localToServerId.containsKey(id) && !id.startsWith('LOCAL-')) {
        final tblId = index >= 0 ? _orders[index].tableId : null;
        _api
            .settleBill(
              id: id,
              paymentMethod: chosenMethod,
              tableId: tblId,
            )
            .then((_) => syncFromApi(silent: true))
            .catchError((Object e) {
          lastApiError = e.toString().replaceFirst('Exception: ', '');
          if (_isPermanentSyncError(e)) {
            notifyListeners();
            return;
          }
          _enqueueMutation(
            _PendingMutation(
              type: _MutationType.settleBill,
              targetId: id,
              paymentMethod: chosenMethod,
            ),
          );
        });
      } else {
        _enqueueMutation(
          _PendingMutation(
            type: _MutationType.settleBill,
            targetId: id,
            paymentMethod: chosenMethod,
          ),
        );
      }
    }
  }

  /// Places cart items on hold WITHOUT reserving or occupying the table.
  Future<HeldCartOrder> holdCartOrder({
    required int? tableId,
    required String tableName,
    required int guestCount,
    required List<OrderLineItem> items,
  }) async {
    _stateEpoch++;
    final localId = 'HELD-${DateTime.now().millisecondsSinceEpoch}';
    final held = HeldCartOrder(
      id: localId,
      outletId: selectedOutletId,
      tableId: tableId ?? 0,
      tableName: tableName,
      guestCount: guestCount,
      heldBy: currentUserName,
      heldAt: DateTime.now(),
      items: List<OrderLineItem>.from(items),
    );
    _heldCartOrders = [held, ..._heldCartOrders];
    _pendingKitchenAnnouncements.removeWhere(
      (msg) => msg.toLowerCase().contains(tableName.toLowerCase()),
    );
    _lastUpdated = DateTime.now();
    notifyListeners();

    if (enableLiveSync && isApiConnected) {
      try {
        final created = await _api.createHeldOrder(
          outletId: selectedOutletId,
          tableId: tableId,
          tableName: tableName,
          guestCount: guestCount,
          heldBy: currentUserName,
          items: items,
        );
        if (created != null) {
          _heldCartOrders = _heldCartOrders
              .map((h) => h.id == localId ? created : h)
              .toList();
          notifyListeners();
          return created;
        }
      } catch (_) {}
    }
    return held;
  }

  Future<void> resumeHeldCartOrder(String id) async {
    _stateEpoch++;
    _heldCartOrders = _heldCartOrders.where((h) => h.id != id).toList();
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (enableLiveSync && isApiConnected && !id.startsWith('HELD-')) {
      try {
        await _api.resumeHeldOrder(id);
      } catch (_) {}
    }
  }

  Future<void> discardHeldCartOrder(String id) async {
    _stateEpoch++;
    _heldCartOrders = _heldCartOrders.where((h) => h.id != id).toList();
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (enableLiveSync && isApiConnected && !id.startsWith('HELD-')) {
      try {
        await _api.discardHeldOrder(id);
      } catch (_) {}
    }
  }

  Future<void> moveHeldCartOrder(String id, TableOption targetTable) async {
    _stateEpoch++;
    _heldCartOrders = _heldCartOrders
        .map(
          (h) => h.id == id
              ? h.copyWith(tableId: targetTable.id, tableName: targetTable.name)
              : h,
        )
        .toList();
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (enableLiveSync && isApiConnected && !id.startsWith('HELD-')) {
      try {
        await _api.moveHeldOrder(
          id,
          targetTableId: targetTable.id,
          targetTableName: targetTable.name,
        );
      } catch (_) {}
    }
  }

  void holdOrder(String id) {
    _stateEpoch++;
    final index = _orders.indexWhere((o) => o.id == id);
    if (index >= 0) {
      final heldOrder = _orders[index].copyWith(
        bucket: BillBucket.hold,
        statusLabel: 'Hold',
      );
      _orders[index] = heldOrder;
      _pendingKitchenAnnouncements.removeWhere(
        (msg) => msg.toLowerCase().contains(heldOrder.tableName.toLowerCase()),
      );
      if (!hasActiveKitchenNewOrders) {
        _pendingKitchenAnnouncements.clear();
        unawaited(VoiceAnnouncer.stop());
      }
      _syncTableLocal(
        tableName: heldOrder.tableName,
        status: 'hold',
        runningBill: heldOrder.total,
        activeOrderId: heldOrder.id,
      );
      _lastUpdated = DateTime.now();
      notifyListeners();
    }

    if (enableLiveSync) {
      if (isApiConnected && !_localToServerId.containsKey(id) && !id.startsWith('LOCAL-')) {
        _api
            .holdBill(id: id)
            .then((_) => syncFromApi(silent: true))
            .catchError((_) {
          _enqueueMutation(
            _PendingMutation(type: _MutationType.holdBill, targetId: id),
          );
        });
      } else {
        _enqueueMutation(
          _PendingMutation(type: _MutationType.holdBill, targetId: id),
        );
      }
    }
  }

  String _tableStatusForAction(
    String? action,
    bool isComplimentary, {
    String? fallbackStatus,
  }) {
    if (isComplimentary) return 'available';
    switch (action) {
      case 'hold':
        return 'hold';
      case 'save_print':
      case 'ebill':
        return 'bill_requested';
      case 'save':
        return 'saved';
      case 'kot':
      case 'kot_print':
        return 'running_kot';
      default:
        return fallbackStatus ?? 'running_kot';
    }
  }

  Future<void> recordAuditEvents({
    required String orderRef,
    required String billNumber,
    required String tableName,
    required List<OrderAuditEvent> events,
  }) async {
    if (events.isEmpty) return;
    _localAuditEvents.insertAll(0, events);
    _lastUpdated = DateTime.now();
    notifyListeners();

    if (enableLiveSync) {
      if (isApiConnected &&
          !_localToServerId.containsKey(orderRef) &&
          !orderRef.startsWith('LOCAL-')) {
        try {
          await _api.postAuditEvents(
            outletId: selectedOutletId,
            orderRef: orderRef,
            billNumber: billNumber,
            tableName: tableName,
            events: events,
          );
          await syncFromApi(silent: true);
          return;
        } catch (_) {}
      }
      _enqueueMutation(
        _PendingMutation(
          type: _MutationType.auditEvents,
          targetId: orderRef,
          outletId: selectedOutletId,
          customerName: billNumber,
          tableName: tableName,
          auditEvents: events,
        ),
      );
    }
  }

  Future<void> updateBillItems(
    String id,
    List<OrderLineItem> updatedItems, {
    List<OrderLineItem> kotItems = const [],
    double? discountAmount,
    bool? isComplimentary,
    bool? isLoyalty,
    String? action,
    List<OrderAuditEvent> auditEvents = const [],
    List<Map<String, dynamic>> splitPayments = const [],
  }) async {
    _stateEpoch++;
    if (auditEvents.isNotEmpty) {
      _localAuditEvents.insertAll(0, auditEvents);
    }
    final cleanItems = updatedItems.where((i) => i.quantity > 0).toList();
    final cleanKotItems = kotItems.where((i) => i.quantity > 0).toList();
    final newSubtotal = cleanItems.fold<double>(0, (s, i) => s + i.lineTotal);
    final disc = discountAmount ?? 0.0;
    final comp = isComplimentary ?? false;
    final newTax =
        comp ? 0.0 : (newSubtotal - disc).clamp(0.0, double.infinity) * taxRate;
    final newCount = cleanItems.fold<int>(0, (s, i) => s + i.quantity);
    final kotFlag =
        (action == 'kot' || action == 'kot_print') ? true : null;
    final isNewKotDispatch =
        (action == 'kot' || action == 'kot_print') && cleanKotItems.isNotEmpty;

    final index = _orders.indexWhere((o) => o.id == id);
    if (index >= 0) {
      final prev = _orders[index];
      var updatedBatches = prev.kotBatches;
      if (isNewKotDispatch) {
        final nextNum = prev.kotBatches.length + 1;
        updatedBatches = [
          ...prev.kotBatches,
          KotBatch(
            kotNumber: 'KOT #$nextNum',
            createdAt: DateTime.now(),
            items: cleanKotItems,
          ),
        ];
      } else if (prev.kotBatches.isNotEmpty) {
        // Keep existing KOT batches aligned when a KOT item is reduced/cancelled.
        final remainingByKey = <String, int>{};
        for (final it in cleanItems) {
          remainingByKey[it.variantKey] =
              (remainingByKey[it.variantKey] ?? 0) + it.quantity;
        }
        updatedBatches = prev.kotBatches
            .map((batch) {
              final nextBatchItems = <OrderLineItem>[];
              for (final bi in batch.items) {
                final avail = remainingByKey[bi.variantKey] ?? 0;
                if (avail <= 0) continue;
                final take = bi.quantity <= avail ? bi.quantity : avail;
                remainingByKey[bi.variantKey] = avail - take;
                nextBatchItems.add(bi.copyWith(quantity: take));
              }
              return KotBatch(
                kotNumber: batch.kotNumber,
                createdAt: batch.createdAt,
                status: batch.status,
                items: nextBatchItems,
              );
            })
            .where((b) => b.items.isNotEmpty)
            .toList();
      }
      final updatedOrder = prev.copyWith(
        items: cleanItems,
        kotItems: isNewKotDispatch ? cleanKotItems : prev.kotItems,
        kotBatches: updatedBatches,
        kitchenStatus:
            isNewKotDispatch ? KitchenStatus.newOrder : prev.kitchenStatus,
        itemsCount: newCount,
        subtotal: newSubtotal,
        discount: discountAmount ?? prev.discount,
        tax: newTax,
        isComplimentary: isComplimentary ?? prev.isComplimentary,
        isLoyalty: isLoyalty ?? prev.isLoyalty,
        isKotSent: kotFlag ?? prev.isKotSent,
        splitPayments:
            splitPayments.isNotEmpty ? splitPayments : prev.splitPayments,
        bucket: comp
            ? BillBucket.settled
            : (action == 'hold'
                ? BillBucket.hold
                : (action != null && prev.bucket == BillBucket.hold
                    ? BillBucket.recent
                    : prev.bucket)),
        statusLabel: comp
            ? 'Complimentary'
            : (action == 'hold'
                ? 'Hold'
                : (action != null && prev.bucket == BillBucket.hold
                    ? 'Open'
                    : prev.statusLabel)),
      );
      _orders[index] = updatedOrder;
      if (isNewKotDispatch) {
        _enqueueOrSpeakKitchenAlert(
          'New KOT for ${updatedOrder.tableName}',
        );
      }
      if (updatedOrder.orderType == OrderType.dineIn) {
        final existingTable = _tables.where(
          (t) => t.name.toLowerCase() == updatedOrder.tableName.toLowerCase(),
        );
        final prevStatus =
            existingTable.isNotEmpty ? existingTable.first.status : null;
        _syncTableLocal(
          tableName: updatedOrder.tableName,
          status: _tableStatusForAction(
            action,
            comp,
            fallbackStatus: prevStatus,
          ),
          runningBill: comp ? 0.0 : updatedOrder.total,
          activeOrderId: comp ? null : updatedOrder.id,
        );
      }
      _lastUpdated = DateTime.now();
      notifyListeners();
    }

    if (enableLiveSync) {
      if (isApiConnected &&
          !_localToServerId.containsKey(id) &&
          !id.startsWith('LOCAL-')) {
        final orderTableId = index >= 0 ? _orders[index].tableId : null;
        try {
          await _api.updateBillItems(
            id: id,
            items: cleanItems,
            kotItems: cleanKotItems,
            discountAmount: discountAmount,
            isComplimentary: isComplimentary,
            isLoyalty: isLoyalty,
            taxRate: taxRate,
            action: action,
            tableId: orderTableId,
            auditEvents: auditEvents,
          );
          await syncFromApi(silent: true);
          return;
        } catch (e) {
          lastApiError = e.toString().replaceFirst('Exception: ', '');
          // Only queue offline for genuine network/timeout failures, NOT server 4xx/5xx rejections.
          if (_isPermanentSyncError(e)) {
            notifyListeners();
            return;
          }
        }
      }
      _enqueueMutation(
        _PendingMutation(
          type: _MutationType.updateBillItems,
          targetId: id,
          items: cleanItems,
          kotItems: cleanKotItems,
          discountAmount: discountAmount,
          isComplimentary: isComplimentary,
          isLoyalty: isLoyalty,
          taxRate: taxRate,
          action: action,
          auditEvents: auditEvents,
        ),
      );
    }
  }

  void updateKitchenStatus(String id, KitchenStatus nextStatus) {
    final index = _orders.indexWhere((o) => o.id == id);
    if (index >= 0) {
      final statusStr = switch (nextStatus) {
        KitchenStatus.newOrder => 'Open',
        KitchenStatus.cooking => 'Cooking',
        KitchenStatus.ready => 'Ready',
        KitchenStatus.completed => 'Served',
      };
      _orders[index] = _orders[index].copyWith(
        kitchenStatus: nextStatus,
        statusLabel: statusStr,
      );
      _lastUpdated = DateTime.now();
      notifyListeners();
    }

    if (enableLiveSync) {
      if (isApiConnected &&
          !_localToServerId.containsKey(id) &&
          !id.startsWith('LOCAL-')) {
        // Resolve the real live `kot_id` from GET /api/v1/kitchen/display when available.
        final matchedOrder = index >= 0 ? _orders[index] : null;
        final liveKotId = matchedOrder?.orderId != null
            ? _liveKotIdByOrderId[matchedOrder!.orderId!]
            : null;
        final apiTargetId = liveKotId != null ? '$liveKotId' : id;
        _api
            .updateKitchenStatus(id: apiTargetId, status: nextStatus)
            .then((_) => syncFromApi(silent: true))
            .catchError((_) {
          _enqueueMutation(
            _PendingMutation(
              type: _MutationType.kitchenStatus,
              targetId: apiTargetId,
              kitchenStatus: nextStatus,
            ),
          );
        });
      } else {
        _enqueueMutation(
          _PendingMutation(
            type: _MutationType.kitchenStatus,
            targetId: id,
            kitchenStatus: nextStatus,
          ),
        );
      }
    }
  }

  Future<TableOption> addTable({
    required String zone,
    required String tableName,
    int capacity = 4,
  }) async {
    final cleanZone = zone.trim().isEmpty ? 'DINING HALL' : zone.trim().toUpperCase();
    final cleanName = tableName.trim();
    if (enableLiveSync && isApiConnected) {
      try {
        final created = await _api.createTable(
          outletId: selectedOutletId,
          zone: cleanZone,
          tableName: cleanName,
          capacity: capacity,
        );
        await syncFromApi(silent: true);
        unawaited(syncTableQrTokens());
        return created;
      } catch (_) {
        // Fallback to local insert + sync queue below
      }
    }
    final local = TableOption(
      id: 90000 + _tables.length + 1,
      name: '$cleanZone - $cleanName',
      shortName: cleanName,
      zone: cleanZone,
      capacity: capacity,
      status: 'available',
    );
    _tables = [..._tables, local];
    if (enableLiveSync) {
      _enqueueMutation(
        _PendingMutation(
          type: _MutationType.addTable,
          outletId: selectedOutletId,
          tableZone: cleanZone,
          tableName: cleanName,
          guestCount: capacity,
        ),
      );
    } else {
      notifyListeners();
    }
    return local;
  }

  void removeTableById(int tableId) {
    _tables = _tables.where((t) => t.id != tableId).toList();
    notifyListeners();
    if (enableLiveSync && isApiConnected && tableId > 0) {
      unawaited(_api
          .deleteTableApi(tableId)
          .then((_) => syncFromApi(silent: true))
          .catchError((_) {}));
    }
  }

  void updateTable({
    required int tableId,
    required String tableName,
    required int capacity,
    String? zone,
    String? status,
  }) {
    final cleanName = tableName.trim();
    if (cleanName.isEmpty) return;
    _tables = _tables.map((t) {
      if (t.id != tableId) return t;
      final z = (zone != null && zone.trim().isNotEmpty)
          ? zone.trim()
          : (t.zone.isEmpty ? 'Main Hall' : t.zone);
      return TableOption(
        id: t.id,
        name: '$z - $cleanName',
        shortName: cleanName,
        zone: z,
        capacity: capacity.clamp(1, 50),
        status: status ?? t.status,
        runningBill: t.runningBill,
        activeOrderId: t.activeOrderId,
        elapsedMinutes: t.elapsedMinutes,
      );
    }).toList();
    notifyListeners();
    if (enableLiveSync && isApiConnected && tableId > 0) {
      unawaited(_api
          .updateTableApi(
            tableId: tableId,
            tableName: cleanName,
            capacity: capacity.clamp(1, 50),
            zone: zone?.trim(),
            status: status,
          )
          .then((_) => syncFromApi(silent: true))
          .catchError((_) {}));
    }
  }

  /// Fetches the live open order for a table directly via `GET /api/v1/orders/table/{tableId}`
  /// (with fallback to `GET /api/v1/orders/{orderId}`), so older orders from previous
  /// business days (e.g. `14h 42m`) always open, print, and settle properly.
  Future<OrderRecord?> fetchLiveTableOrder(TableOption table) async {
    if (!enableLiveSync || !isApiConnected) return null;
    OrderRecord? rec = await _api.fetchTableOrder(table.id);
    if (rec == null && (table.activeOrderId ?? '').isNotEmpty) {
      rec = await _api.fetchOrderById(table.activeOrderId!);
    }
    if (rec == null) return null;
    final enriched = (rec.tableName.isEmpty ||
            rec.tableName == 'Counter' ||
            rec.tableName == 'Table')
        ? rec.copyWith(tableName: table.name)
        : rec;
    final idx = _orders.indexWhere(
      (o) =>
          o.id == enriched.id ||
          (enriched.orderId != null &&
              enriched.orderId! > 0 &&
              o.orderId == enriched.orderId),
    );
    if (idx >= 0) {
      _orders[idx] = enriched;
    } else {
      _orders.insert(0, enriched);
    }
    notifyListeners();
    return enriched;
  }

  Future<void> splitTableOrder({
    required int tableId,
    required List<Map<String, dynamic>> items,
  }) async {
    if (enableLiveSync && isApiConnected && tableId > 0) {
      String? oid;
      for (final t in _tables) {
        if (t.id == tableId && (t.activeOrderId ?? '').isNotEmpty) {
          oid = t.activeOrderId;
          break;
        }
      }
      await _api.splitTable(
        tableId: tableId,
        items: items,
        orderId: oid,
      );
      await syncFromApi(silent: true);
    }
  }

  void renameZone(
    String oldZone,
    String newZone, {
    String? description,
    bool? isActive,
  }) {
    final cleanNew = newZone.trim();
    if (cleanNew.isEmpty) return;
    final zoneId = _zoneIdByName(oldZone);
    _tables = _tables.map((t) {
      final z = t.zone.isEmpty ? 'Main Hall' : t.zone;
      if (z.toLowerCase() == oldZone.toLowerCase()) {
        return TableOption(
          id: t.id,
          name: '$cleanNew - ${t.shortName}',
          shortName: t.shortName,
          zone: cleanNew,
          capacity: t.capacity,
          status: t.status,
        );
      }
      return t;
    }).toList();
    notifyListeners();
    if (enableLiveSync && isApiConnected && zoneId != null) {
      unawaited(_api
          .updateZoneApi(
            zoneId: zoneId,
            name: cleanNew,
            description: description,
            isActive: isActive,
          )
          .then((_) async {
            liveZones = await _api
                .fetchZones(outletId: selectedOutletId)
                .catchError((_) => liveZones);
          })
          .catchError((_) {}));
    }
  }

  void deleteZone(String zoneName) {
    final zoneId = _zoneIdByName(zoneName);
    _tables = _tables
        .where((t) =>
            (t.zone.isEmpty ? 'Main Hall' : t.zone).toLowerCase() !=
            zoneName.toLowerCase())
        .toList();
    notifyListeners();
    if (enableLiveSync && isApiConnected && zoneId != null) {
      unawaited(_api
          .deleteZoneApi(zoneId)
          .then((_) async {
            liveZones = await _api
                .fetchZones(outletId: selectedOutletId)
                .catchError((_) => liveZones);
          })
          .catchError((_) {}));
    }
  }

  Future<void> setGoogleReviewUrl(String url) async {
    googleReviewUrl = url.trim();
    notifyListeners();
    await PrefsStorage.setString('google_review_url', googleReviewUrl);
  }

  Future<void> _saveBogoOffers() async {
    final encoded = jsonEncode(_bogoOffers.map((e) => e.toJson()).toList());
    await PrefsStorage.setString('bogo_offers_json', encoded);
  }

  Future<void> upsertBogoOffer(BogoOfferRule rule) async {
    final idx = _bogoOffers.indexWhere((r) => r.id == rule.id);
    final next = List<BogoOfferRule>.from(_bogoOffers);
    if (idx >= 0) {
      next[idx] = rule;
    } else {
      next.add(rule);
    }
    _bogoOffers = next;
    notifyListeners();
    await _saveBogoOffers();
    if (enableLiveSync && isApiConnected) {
      try {
        await _api.upsertBogoOffer(selectedOutletId, rule);
      } catch (_) {}
    }
  }

  Future<void> deleteBogoOffer(String id) async {
    _bogoOffers = _bogoOffers.where((r) => r.id != id).toList();
    notifyListeners();
    await _saveBogoOffers();
    if (enableLiveSync && isApiConnected) {
      try {
        await _api.deleteBogoOffer(id);
      } catch (_) {}
    }
  }

  Future<void> syncNow() async {
    try {
      await _flushPendingMutations();
    } catch (e) {
      lastApiError = e.toString().replaceFirst('Exception: ', '');
    }
    await syncFromApi(forceFullCatalog: true);
    if (isApiConnected) {
      unawaited(syncPriority2LiveModules());
    }
  }

  Future<List<MenuItemOption>> fetchAllMenuItemsAdmin() async {
    if (isApiConnected) {
      try {
        return await _api.fetchAllMenuItems(outletId: selectedOutletId);
      } catch (_) {}
    }
    return menuItems;
  }

  Future<void> createMenuItemAdmin({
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
    if (isApiConnected) {
      final created = await _api.createMenuItem(
        outletId: selectedOutletId,
        name: name,
        price: price,
        category: category,
        isVeg: isVeg,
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
      if (isAvailable) {
        _menuItems = [..._menuItems, created];
        notifyListeners();
      }
      await syncFromApi(silent: true);
      return;
    }
    _menuItems = [
      ...menuItems,
      MenuItemOption(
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
      ),
    ];
    notifyListeners();
  }

  Future<void> updateMenuItemAdmin({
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
    if (isApiConnected) {
      await _api.updateMenuItem(
        id: id,
        name: name,
        price: price,
        category: category,
        isVeg: isVeg,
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
      await syncFromApi(silent: true);
      return;
    }
    _menuItems = menuItems
        .map(
          (m) => m.id == id
              ? m.copyWith(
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
                )
              : m,
        )
        .toList();
    notifyListeners();
  }

  Future<void> deleteMenuItemAdmin(int id) async {
    if (isApiConnected) {
      await _api.deleteMenuItem(id);
      await syncFromApi(silent: true);
      return;
    }
    _menuItems = menuItems.where((m) => m.id != id).toList();
    notifyListeners();
  }

  Future<List<MenuAddonOption>> fetchMenuAddonsAdmin() async {
    if (!isApiConnected) return _menuAddons;
    final list = await _api.fetchMenuAddons(outletId: selectedOutletId);
    _menuAddons = list;
    return list;
  }

  Future<void> upsertMenuAddonAdmin({
    String? id,
    required String name,
    required double price,
    double cost = 0.0,
  }) async {
    if (!isApiConnected) return;
    await _api.upsertMenuAddon(
      outletId: selectedOutletId,
      id: id,
      name: name,
      price: price,
      cost: cost,
    );
  }

  Future<void> deleteMenuAddonAdmin(String id) async {
    if (!isApiConnected) return;
    await _api.deleteMenuAddon(id);
  }

  Future<void> createMenuCategoryAdmin(String name) async {
    if (!isApiConnected) return;
    await _api.createMenuCategory(outletId: selectedOutletId, name: name);
    await syncFromApi(silent: true);
  }

  Future<void> bulkAssignSizesAdmin({
    required List<int> itemIds,
    required List<MenuVariantOption> variants,
  }) async {
    if (isApiConnected) {
      await _api.bulkAssignSizes(itemIds: itemIds, variants: variants);
      await syncFromApi(silent: true);
      return;
    }
    _menuItems = menuItems
        .map((m) => itemIds.contains(m.id) ? m.copyWith(variants: variants) : m)
        .toList();
    notifyListeners();
  }

  Future<void> mergeTablesAdmin(
    List<int> sourceTableIds,
    int targetTableId,
  ) async {
    if (isApiConnected) {
      String? oid;
      for (final t in _tables) {
        if (t.id == targetTableId && (t.activeOrderId ?? '').isNotEmpty) {
          oid = t.activeOrderId;
          break;
        }
      }
      await _api.mergeTables(
        sourceTableIds: sourceTableIds,
        targetTableId: targetTableId,
        orderId: oid,
      );
      await syncFromApi(silent: true);
      return;
    }
    notifyListeners();
  }

  Future<void> shiftTableAdmin(int sourceTableId, int targetTableId) async {
    if (isApiConnected) {
      String? oid;
      for (final t in _tables) {
        if (t.id == sourceTableId && (t.activeOrderId ?? '').isNotEmpty) {
          oid = t.activeOrderId;
          break;
        }
      }
      await _api.shiftTable(
        sourceTableId: sourceTableId,
        targetTableId: targetTableId,
        orderId: oid,
      );
      await syncFromApi(silent: true);
      return;
    }
    notifyListeners();
  }

  Future<int> importMenuItemsAdmin(List<Map<String, dynamic>> items) async {
    if (!isApiConnected) return 0;
    final count = await _api.importMenuItems(
      outletId: selectedOutletId,
      items: items,
    );
    await syncFromApi(silent: true);
    return count;
  }

  Future<List<Map<String, dynamic>>> fetchStaffAdmin() async {
    if (isApiConnected) {
      try {
        return await _api.fetchStaff(outletId: selectedOutletId);
      } catch (_) {}
    }
    return [
      {
        'id': 1,
        'name': currentUserName,
        'role': currentUserRole,
        'phone': '',
        'status': 'active',
      },
    ];
  }

  Future<void> createStaffAdmin({
    required String name,
    required String role,
    String phone = '',
  }) async {
    if (isApiConnected) {
      await _api.createStaff(
        outletId: selectedOutletId,
        name: name,
        role: role,
        phone: phone,
      );
    }
  }

  Future<void> updateStaffAdmin(int id, {required String status, String? role}) async {
    if (isApiConnected) {
      await _api.updateStaff(id, status: status, role: role);
    }
  }

  Future<List<Map<String, dynamic>>> fetchBanquetsAdmin() async {
    if (isApiConnected) {
      try {
        return await _api.fetchBanquets(outletId: selectedOutletId);
      } catch (_) {}
    }
    return const [];
  }

  Future<void> createBanquetAdmin({
    required String customerName,
    String phone = '',
    required String eventDate,
    required String hallName,
    int guestCount = 50,
    double packageAmount = 0,
    double advancePaid = 0,
  }) async {
    if (isApiConnected) {
      await _api.createBanquet(
        outletId: selectedOutletId,
        customerName: customerName,
        phone: phone,
        eventDate: eventDate,
        hallName: hallName,
        guestCount: guestCount,
        packageAmount: packageAmount,
        advancePaid: advancePaid,
      );
    }
  }

  Future<void> updateBanquetStatusAdmin(String id, String status) async {
    if (isApiConnected) {
      await _api.updateBanquetStatus(id, status);
    }
  }

  /// Searches existing customers by 3+ phone digits across live backend + local order history.
  Future<List<({String name, String phone, int visits})>>
      searchCustomersByPhone(String prefix) async {
    final digits = prefix.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 3) return const [];

    final byPhone = <String, ({String name, String phone, int visits})>{};

    if (enableLiveSync && isApiConnected) {
      try {
        final remote = await _api.searchCustomersByPhone(
          digits,
          outletId: selectedOutletId,
        );
        for (final c in remote) {
          byPhone[c.phone] = c;
        }
      } catch (_) {}
    }

    for (final o in _orders) {
      final phone = (o.customerPhone ?? '').replaceAll(RegExp(r'\D'), '');
      final name = o.customerName.trim();
      if (phone.contains(digits) &&
          name.isNotEmpty &&
          name.toLowerCase() != 'walk-in guest') {
        final prev = byPhone[phone];
        if (prev == null) {
          byPhone[phone] = (name: name, phone: phone, visits: 1);
        } else if (prev.name.isEmpty) {
          byPhone[phone] = (name: name, phone: phone, visits: prev.visits + 1);
        }
      }
    }

    final list = byPhone.values.toList()
      ..sort((a, b) => b.visits.compareTo(a.visits));
    return list;
  }

  Future<Map<String, dynamic>> logEBillSent({
    required String billId,
    required String phone,
    required String customerName,
    required String message,
  }) async {
    if (enableLiveSync && isApiConnected && !billId.startsWith('LOCAL-')) {
      try {
        return await _api.sendBillWhatsApp(
          billId: billId,
          phone: phone,
          customerName: customerName,
          message: message,
          googleReviewUrl: googleReviewUrl,
        );
      } catch (e) {
        return {'ok': false, 'sent_via_api': false, 'error': e.toString()};
      }
    }
    return {'ok': false, 'sent_via_api': false, 'whatsapp_configured': false};
  }

  Future<void> updateSettledPaymentMethod(
    String id,
    PaymentMethodType newMethod,
  ) async {
    _stateEpoch++;
    final index = _orders.indexWhere((o) => o.id == id);
    if (index >= 0) {
      _orders[index] = _orders[index].copyWith(paymentMethod: newMethod);
      _lastUpdated = DateTime.now();
      notifyListeners();
    }
    if (enableLiveSync &&
        isApiConnected &&
        !_localToServerId.containsKey(id) &&
        !id.startsWith('LOCAL-')) {
      try {
        await _api.settleBill(id: id, paymentMethod: newMethod);
        await syncFromApi(silent: true);
      } catch (_) {}
    }
  }

  Future<void> refundOrder(
    String id, {
    String reason = 'Customer refund',
  }) async {
    _stateEpoch++;
    final index = _orders.indexWhere((o) => o.id == id);
    OrderRecord? target;
    if (index >= 0) {
      target = _orders[index];
      _orders[index] = target.copyWith(
        isCancelled: true,
        statusLabel: 'Refunded',
        kitchenStatus: KitchenStatus.completed,
      );
      _localAuditEvents.insert(
        0,
        OrderAuditEvent(
          orderRef: target.id,
          billNumber: target.billNumber,
          tableName: target.tableName,
          eventType: 'modified_order',
          itemName: 'Full Bill Refund',
          oldQty: target.itemsCount,
          newQty: 0,
          unitPrice: target.total,
          removedAmount: target.total,
          reason: reason,
          createdAt: DateTime.now(),
        ),
      );
      _lastUpdated = DateTime.now();
      notifyListeners();
    }
    if (enableLiveSync &&
        isApiConnected &&
        target != null &&
        !_localToServerId.containsKey(id) &&
        !id.startsWith('LOCAL-')) {
      try {
        await _api.updateBillItems(
          id: id,
          items: target.items,
          isComplimentary: true,
          auditEvents: _localAuditEvents.take(1).toList(),
        );
        await syncFromApi(silent: true);
      } catch (_) {}
    }
  }

  Future<OrderRecord> placeOrder({
    required String tableName,
    int? tableId,
    required String customerName,
    String? customerPhone,
    required OrderType orderType,
    required List<OrderLineItem> items,
    double discountAmount = 0,
    bool isComplimentary = false,
    bool isLoyalty = false,
    int guestCount = 1,
    String action = 'kot',
    PaymentMethodType? paymentMethod,
    List<OrderAuditEvent> auditEvents = const [],
    List<Map<String, dynamic>> splitPayments = const [],
  }) async {
    _stateEpoch++;
    if (auditEvents.isNotEmpty) {
      _localAuditEvents.insertAll(0, auditEvents);
    }
    if (enableLiveSync && isApiConnected) {
      try {
        final created = await _api.createOrder(
          outletId: selectedOutletId,
          tableName: tableName,
          tableId: tableId,
          customerName: customerName,
          customerPhone: customerPhone,
          orderType: orderType,
          items: items,
          discountAmount: discountAmount,
          isComplimentary: isComplimentary,
          isLoyalty: isLoyalty,
          taxRate: taxRate,
          guestCount: guestCount,
          action: action,
          auditEvents: auditEvents,
          splitPayments: splitPayments,
        );
        if (orderType != OrderType.dineIn &&
            paymentMethod != null &&
            paymentMethod != PaymentMethodType.due &&
            !isComplimentary) {
          await _api.settleBill(id: created.id, paymentMethod: paymentMethod);
        }
        await syncFromApi(silent: true);
        return resolveOrderWithToken(created);
      } catch (_) {
        // Fall through to offline insert + sync queue
      }
    }

    final subtotal = items.fold<double>(0, (s, i) => s + i.lineTotal);
    final itemsCount = items.fold<int>(0, (s, i) => s + i.quantity);
    final isKotAction = action == 'kot' || action == 'kot_print';
    final isDirectSettled = orderType != OrderType.dineIn &&
        paymentMethod != null &&
        paymentMethod != PaymentMethodType.due &&
        !isComplimentary;
    final localOrder = addMockOrder(
      tableName: tableName,
      customerName: customerName,
      customerPhone: customerPhone,
      orderType: orderType,
      itemsCount: itemsCount,
      subtotal: subtotal,
      discount: discountAmount,
      paymentMethod: isDirectSettled ? paymentMethod : PaymentMethodType.due,
      items: items,
      splitPayments: splitPayments,
      kotBatches: isKotAction
          ? [
              KotBatch(
                kotNumber: 'KOT #1',
                createdAt: DateTime.now(),
                items: items,
              ),
            ]
          : const [],
      useLocalPrefix: enableLiveSync,
      bucket: isComplimentary || isDirectSettled
          ? BillBucket.settled
          : (action == 'hold' ? BillBucket.hold : BillBucket.recent),
      statusLabel: isComplimentary
          ? 'Complimentary'
          : (isDirectSettled
              ? 'Settled'
              : (action == 'hold' ? 'Hold' : 'Open')),
      isComplimentary: isComplimentary,
      isLoyalty: isLoyalty,
      isKotSent: isKotAction,
    );

    if (orderType == OrderType.dineIn) {
      _syncTableLocal(
        tableName: tableName,
        tableId: tableId,
        status: _tableStatusForAction(action, isComplimentary),
        runningBill: isComplimentary ? 0.0 : localOrder.total,
        activeOrderId: isComplimentary ? null : localOrder.id,
      );
      notifyListeners();
    }

    if (!isComplimentary && isKotAction) {
      _enqueueOrSpeakKitchenAlert('New order received for $tableName');
    }

    if (enableLiveSync) {
      _enqueueMutation(
        _PendingMutation(
          type: _MutationType.createOrder,
          localId: localOrder.id,
          outletId: selectedOutletId,
          tableName: tableName,
          tableId: tableId,
          customerName: customerName,
          customerPhone: customerPhone,
          orderType: orderType,
          items: items,
          discountAmount: discountAmount,
          isComplimentary: isComplimentary,
          isLoyalty: isLoyalty,
          taxRate: taxRate,
          guestCount: guestCount,
          action: action,
          auditEvents: auditEvents,
        ),
      );
    }

    return resolveOrderWithToken(localOrder);
  }

  OrderRecord addMockOrder({
    required String tableName,
    required String customerName,
    String? customerPhone,
    required OrderType orderType,
    required int itemsCount,
    required double subtotal,
    double discount = 0,
    required PaymentMethodType paymentMethod,
    List<OrderLineItem> items = const [],
    List<KotBatch> kotBatches = const [],
    bool useLocalPrefix = false,
    BillBucket bucket = BillBucket.recent,
    String statusLabel = 'Open',
    bool isComplimentary = false,
    bool isLoyalty = false,
    bool isKotSent = false,
    List<Map<String, dynamic>> splitPayments = const [],
  }) {
    final seq = 1050 + _orders.length;
    final idPrefix = useLocalPrefix ? 'LOCAL' : 'ORD';
    final tax = isComplimentary
        ? 0.0
        : (subtotal - discount).clamp(0.0, double.infinity) * taxRate;
    final created = OrderRecord(
      id: '$idPrefix-$seq',
      billNumber: 'LR-$seq',
      tableName: tableName,
      customerName: customerName,
      customerPhone: customerPhone,
      orderType: orderType,
      bucket: bucket,
      statusLabel: statusLabel,
      paymentMethod: paymentMethod,
      itemsCount: itemsCount,
      subtotal: subtotal,
      discount: discount,
      tax: tax,
      createdAt: DateTime.now(),
      items: items,
      kotItems: kotBatches.isNotEmpty ? kotBatches.last.items : const [],
      kotBatches: kotBatches,
      isComplimentary: isComplimentary,
      isLoyalty: isLoyalty,
      isKotSent: isKotSent,
      splitPayments: splitPayments,
    );
    _orders.insert(0, created);
    _lastUpdated = DateTime.now();
    notifyListeners();
    return created;
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _stopLiveStream();
    super.dispose();
  }
}

/// InheritedNotifier exposing [AppState] down the widget tree.
class AppStateScope extends InheritedNotifier<AppState> {
  const AppStateScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'No AppStateScope found in context.');
    return scope!.notifier!;
  }
}

enum _MutationType {
  createOrder,
  settleBill,
  holdBill,
  acceptQr,
  declineQr,
  storeStatus,
  updateBillItems,
  kitchenStatus,
  addTable,
  auditEvents,
}

class _PendingMutation {
  const _PendingMutation({
    required this.type,
    this.localId,
    this.targetId,
    this.outletId,
    this.tableZone,
    this.tableName,
    this.tableId,
    this.customerName,
    this.customerPhone,
    this.orderType,
    this.items,
    this.kotItems,
    this.paymentMethod,
    this.isOnline,
    this.kitchenStatus,
    this.discountAmount,
    this.isComplimentary,
    this.isLoyalty,
    this.taxRate,
    this.guestCount,
    this.action,
    this.auditEvents,
  });

  final _MutationType type;
  final String? localId;
  final String? targetId;
  final int? outletId;
  final String? tableZone;
  final String? tableName;
  final int? tableId;
  final String? customerName;
  final String? customerPhone;
  final OrderType? orderType;
  final List<OrderLineItem>? items;
  final List<OrderLineItem>? kotItems;
  final PaymentMethodType? paymentMethod;
  final bool? isOnline;
  final KitchenStatus? kitchenStatus;
  final double? discountAmount;
  final bool? isComplimentary;
  final bool? isLoyalty;
  final double? taxRate;
  final int? guestCount;
  final String? action;
  final List<OrderAuditEvent>? auditEvents;

  Map<String, dynamic> toJson() => {
        'type': type.name,
        if (localId != null) 'local_id': localId,
        if (targetId != null) 'target_id': targetId,
        if (outletId != null) 'outlet_id': outletId,
        if (tableZone != null) 'table_zone': tableZone,
        if (tableName != null) 'table_name': tableName,
        if (tableId != null) 'table_id': tableId,
        if (customerName != null) 'customer_name': customerName,
        if (customerPhone != null) 'customer_phone': customerPhone,
        if (orderType != null) 'order_type': orderType!.name,
        if (items != null) 'items': items!.map((i) => i.toJson()).toList(),
        if (kotItems != null)
          'kot_items': kotItems!.map((i) => i.toJson()).toList(),
        if (paymentMethod != null) 'payment_method': paymentMethod!.name,
        if (isOnline != null) 'is_online': isOnline,
        if (kitchenStatus != null) 'kitchen_status': kitchenStatus!.name,
        if (discountAmount != null) 'discount_amount': discountAmount,
        if (isComplimentary != null) 'is_complimentary': isComplimentary,
        if (isLoyalty != null) 'is_loyalty': isLoyalty,
        if (taxRate != null) 'tax_rate': taxRate,
        if (guestCount != null) 'guest_count': guestCount,
        if (action != null) 'action': action,
        if (auditEvents != null)
          'audit_events': auditEvents!.map((e) => e.toJson()).toList(),
      };

  static _PendingMutation? fromJson(Map<String, dynamic> json) {
    final typeName = json['type']?.toString();
    final matched = _MutationType.values.where((t) => t.name == typeName);
    if (matched.isEmpty) return null;
    final otStr = json['order_type']?.toString();
    final pmStr = json['payment_method']?.toString();
    final ksStr = json['kitchen_status']?.toString();
    final rawItems = json['items'] as List<dynamic>?;
    final rawKotItems = json['kot_items'] as List<dynamic>?;
    final rawAudits = json['audit_events'] as List<dynamic>?;

    return _PendingMutation(
      type: matched.first,
      localId: json['local_id']?.toString(),
      targetId: json['target_id']?.toString(),
      outletId: (json['outlet_id'] as num?)?.toInt(),
      tableZone: json['table_zone']?.toString(),
      tableName: json['table_name']?.toString(),
      tableId: (json['table_id'] as num?)?.toInt(),
      customerName: json['customer_name']?.toString(),
      customerPhone: json['customer_phone']?.toString(),
      orderType: otStr == null
          ? null
          : OrderType.values.firstWhere(
              (e) => e.name == otStr,
              orElse: () => OrderType.dineIn,
            ),
      items: rawItems
          ?.whereType<Map<String, dynamic>>()
          .map(OrderLineItem.fromJson)
          .toList(),
      kotItems: rawKotItems
          ?.whereType<Map<String, dynamic>>()
          .map(OrderLineItem.fromJson)
          .toList(),
      paymentMethod: pmStr == null
          ? null
          : PaymentMethodType.values.firstWhere(
              (e) => e.name == pmStr,
              orElse: () => PaymentMethodType.cash,
            ),
      isOnline: json['is_online'] as bool?,
      kitchenStatus: ksStr == null
          ? null
          : KitchenStatus.values.firstWhere(
              (e) => e.name == ksStr,
              orElse: () => KitchenStatus.cooking,
            ),
      discountAmount: (json['discount_amount'] as num?)?.toDouble(),
      isComplimentary: json['is_complimentary'] as bool?,
      isLoyalty: json['is_loyalty'] as bool?,
      taxRate: (json['tax_rate'] as num?)?.toDouble(),
      guestCount: (json['guest_count'] as num?)?.toInt(),
      action: json['action']?.toString(),
      auditEvents: rawAudits
          ?.whereType<Map<String, dynamic>>()
          .map(OrderAuditEvent.fromJson)
          .toList(),
    );
  }
}

class ExpenseRecord {
  const ExpenseRecord({
    required this.id,
    required this.category,
    required this.amount,
    required this.vendor,
    required this.dateLabel,
    required this.notes,
    this.attachmentName = '',
    this.status = 'Draft',
  });

  final String id;
  final String category;
  final double amount;
  final String vendor;
  final String dateLabel;
  final String notes;
  final String attachmentName;
  final String status;

  ExpenseRecord copyWith({String? status}) => ExpenseRecord(
        id: id,
        category: category,
        amount: amount,
        vendor: vendor,
        dateLabel: dateLabel,
        notes: notes,
        attachmentName: attachmentName,
        status: status ?? this.status,
      );
}

class AuditActionRecord {
  const AuditActionRecord({
    required this.id,
    required this.userName,
    required this.userId,
    required this.action,
    required this.resource,
    required this.status,
    required this.value,
    required this.timestamp,
  });

  final String id;
  final String userName;
  final String userId;
  final String action;
  final String resource;
  final String status;
  final String value;
  final DateTime timestamp;
}

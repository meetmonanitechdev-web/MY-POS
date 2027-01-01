import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../api/live_restro_api.dart';
import '../api/server_discovery.dart';
import '../data/mock_data.dart';
import '../data/rbac_models.dart';
import '../location/device_location.dart';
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
/// Coordinates as typed (empty when not set), and the radius in meters staff may log in from.
typedef RestaurantLocation = ({
  String latitude,
  String longitude,
  double radius,
  bool restrict,
});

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
    _api.onApprovalNeeded = _askManager;
    _api.onLocationNeeded = devicePosition;
    _api.taxRules = () => taxRules;
    _api.onSessionEnded = _endSession;
    if (enableLiveSync) {
      auditActionLogs.clear();
      restaurantEmail = '';
      currentUserName = '';
      currentUserRoleId = 'role_user';
      currentUserRole = '';
      if (api == null) _staffUsers.clear();
    }
    if (!_hasCustomApi) {
      if (enableLiveSync) selectedOutletId = 0; // the login tells the outlet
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
      _resetPollTimer(seconds: 4);
    }
  }

  void _resetPollTimer({required int seconds}) {
    _pollTimer?.cancel();
    if (!enableLiveSync || _disposed) return;
    _pollTimer = Timer.periodic(
      Duration(seconds: seconds.clamp(3, 60)),
      (_) => syncFromApi(silent: true, poll: true),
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

  /// The role of the login with the permissions the server gave it.
  PosRole? _sessionRole;

  PosRole get activeRole =>
      _sessionRole ??
      _roles.firstWhere(
        (r) => r.id == currentUserRoleId,
        orElse: () => const PosRole(
            id: '', name: 'User', description: '', permissions: {}),
      );

  bool hasPermission(AppPermission perm) {
    if (_sessionRole != null) return _sessionRole!.has(perm);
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

  /// CGST and SGST; other countries have one tax, kept here as two halves.
  bool isTaxSplit = true;

  /// Works out every amount of a bill the way the server does.
  BillTaxRules get taxRules => BillTaxRules(
        cgstPercent: cgstPercent,
        sgstPercent: sgstPercent,
        isSplit: isTaxSplit,
        gstInclusive: gstInclusivePricing,
        servicePercent: serviceChargeEnabled ? serviceChargePercent : 0,
      );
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
  String currentUserId = '';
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

  void _resetOutletScopedCache() {
    _reports.clear();
    _liveDashboard = null;
    _orders = <OrderRecord>[];
    _pendingQrOrders = <QrOrder>[];
    refundsDue = const [];
    _heldCartOrders = const [];
    _tables = const [];
    _menuItems = const [];
    _menuAddons = const [];
    _bogoOffers = const [];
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
  LiveRestroApi get apiClient => _api;
  Future<bool> checkApiHealth() async {
    await syncFromApi(silent: true);
    return isApiConnected;
  }
  OrderRecord resolveOrderWithToken(OrderRecord order) {
    _assignDailyTokens();
    return _orders.firstWhere((e) => e.id == order.id, orElse: () => order);
  }

  void _assignDailyTokens() {
    if (enableLiveSync) return; // the server numbers the tokens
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

  /// Paid QR orders that were rejected or cancelled and whose money still has to be sent back.
  List<Map<String, dynamic>> refundsDue = const [];

  Future<String?> markQrRefunded(Map<String, dynamic> refund) => _sendNow(
      () => _api.markQrRefunded(intOrNull(refund['order_id']) ?? 0));

  /// Takes a part of what a due bill still owes. Returns null, or why it was refused.
  Future<String?> payPartOfDue(
          OrderRecord order, double amount, PaymentMethodType method) =>
      _sendNow(() => _api.recordDuePayment(order.billId!, amount, method,
          key: _api.newRequestKey()));

  Future<String?> repeatOrder(OrderRecord order) => _sendNow(() async {
        await _api.repeatOrder(order.orderId ?? 0, key: _api.newRequestKey());
      });

  Future<String?> setDishReady(int orderItemId, bool ready) => _sendNow(
      () => _api.setDishStatus(orderItemId, ready ? 'ready' : 'preparing'));

  /// Sends a change that is not kept for later, and loads what the server has now. Null, or why it was refused.
  Future<String?> _sendNow(Future<void> Function() send) async {
    String? refused;
    try {
      await send();
    } on Exception catch (e) {
      refused = _reasonOf(e);
    }
    await syncFromApi(silent: true, forceFullCatalog: true);
    return refused;
  }

  /// What a BOGO offer takes off this cart, at menu prices.
  BogoEvaluation bogoFor(BogoOfferRule rule, List<OrderLineItem> cart) =>
      rule.evaluateForCart(
        cart,
        {for (final m in _menuItems) m.id: m.name},
        categoryById: {for (final m in _menuItems) m.id: m.category},
        sizeById: {
          for (final m in _menuItems)
            for (final v in m.variants)
              if (int.tryParse(v.id) != null) int.parse(v.id): v.name,
        },
      );
  List<BogoOfferRule> get bogoOffers => List.unmodifiable(_bogoOffers);
  List<HeldCartOrder> get heldCartOrders => List.unmodifiable(_heldCartOrders);

  List<OrderRecord> get liveKdsTickets => _api.kitchenTickets;

  FloorStats get floorStats {
    if (enableLiveSync && _tables.isNotEmpty) {
      final billReq =
          _tables.where((t) => t.status == 'bill_requested').length;
      final occ = _tables
          .where((t) =>
              t.status == 'running_kot' ||
              t.status == 'occupied' ||
              t.status == 'unsent_kot' ||
              t.status == 'saved' ||
              t.status == 'hold')
          .length;
      final resv = _tables.where((t) => t.status == 'reserved').length;
      final avail = (_tables.length - billReq - occ - resv)
          .clamp(0, _tables.length)
          .toInt();
      return FloorStats(
        totalTables: _tables.length,
        availableTables: avail,
        billRequested: billReq,
        expectingVacant: _liveDashboard?.floorStats.expectingVacant ?? 0,
        occupiedTables: occ,
        holdTables: _heldCartOrders.length,
        reservedTables: resv,
      );
    }
    return _liveDashboard?.floorStats ??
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
  }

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
    try {
      cacheTableQrTokens(await _api.fetchTableQrTokens(publicQrBaseUrl,
          outletId: selectedOutletId));
    } catch (_) {
      // The codes of the last time still work
    }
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
    _push(() => _api.updateLoyaltyProgram({
          'is_enabled': active,
          'program_name': loyaltyProgramName,
          'program_description': loyaltyProgramDesc,
          'points_earn_per_rupee': pointsPerRupee,
          'min_order_amount': minOrderAmount,
          // Rupees for one point
          'points_redeem_value':
              redeemPoints > 0 ? redeemValue / redeemPoints : redeemValue,
          'min_points_to_redeem': minRedeemPoints,
          'allow_partial_redemption': allowPartial,
          'points_expiry_days': expiryDays,
        }));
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
  final Map<String, int> _expenseCategoryIds = {};

  void addExpenseCategory(String name) {
    final clean = name.trim();
    if (clean.isEmpty || expenseCategories.contains(clean)) return;
    expenseCategories.add(clean);
    _push(() => _api.expenseCategoryId(clean));
    notifyListeners();
  }

  void removeExpenseCategory(String name) {
    expenseCategories.remove(name);
    final id = _expenseCategoryIds[name];
    if (id != null) _push(() => _api.deleteExpenseCategory(id));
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
    _push(() => _api.createExpense(
          category: exp.category,
          amount: exp.amount,
          vendor: exp.vendor,
          date: exp.dateLabel,
          notes: exp.notes,
        ));
    notifyListeners();
  }

  void updateExpenseStatus(String id, String nextStatus, {String reason = ''}) {
    final idx = expenses.indexWhere((e) => e.id == id);
    if (idx >= 0) {
      expenses[idx] = expenses[idx].copyWith(status: nextStatus);
      recordAuditAction(
        action: 'expense.status',
        resource: 'expense#$id',
        status: 'Success',
        value: nextStatus,
      );
      _push(() => _api.setExpenseStatus(id, nextStatus, reason: reason));
      notifyListeners();
    }
  }

  void deleteExpense(String id) {
    expenses.removeWhere((e) => e.id == id);
    _push(() => _api.deleteExpense(id));
    notifyListeners();
  }

  // ---- Talking to the server ----

  /// Asks a manager for their PIN; set by the screen that is open.
  Future<String?> Function(String message)? askManagerPin;

  Future<String?> _askManager(String permissionCode, String message) async {
    final pin = await askManagerPin?.call(message);
    if (pin == null || pin.isEmpty) return null;
    return _api.verifyStepUpPin(
      pin: pin,
      action: permissionCode,
      permissionCode: permissionCode,
      reason: message,
    );
  }

  bool liveNoticeIsError = false;

  /// Shows a message on whatever screen is open.
  void _tell(String message, {bool isError = false}) {
    latestLiveNotice = message;
    liveNoticeIsError = isError;
    liveNoticeSeq++;
    notifyListeners();
  }

  static String _reasonOf(Object e) => switch (e) {
        ApiException() => e.message,
        TimeoutException() => 'The server did not answer in time',
        http.ClientException() => 'No connection to the server',
        _ => e.toString().replaceFirst('Exception: ', ''),
      };

  /// True when the server never answered, broke down, is too busy, or wants a new login: the same request may be
  /// sent again later. Anything else is its decision, which another try does not change.
  static bool _mayRetry(Object e) =>
      e is! ApiException ||
      e.statusCode >= 500 ||
      const {401, 408, 429}.contains(e.statusCode) ||
      e.code == 'REQUEST_IN_PROGRESS';

  Future<void> _lastPush = Future.value();

  /// Saves an admin change on the server, one after the other. A refusal is shown, and either way the server's own
  /// data is loaded again, so the screen never keeps something the server does not have. True when it was saved.
  Future<bool> _push(Future<void> Function() save) {
    if (!enableLiveSync) return Future.value(true);
    if (!isApiConnected) {
      _tell('No connection to the server. This was not saved.', isError: true);
      return Future.value(false);
    }
    final done = _lastPush.then((_) async {
      var saved = true;
      try {
        await save();
      } catch (e) {
        saved = false;
        _tell(_reasonOf(e), isError: true);
      }
      await syncPriority2LiveModules();
      await syncFromApi(silent: true, forceFullCatalog: true);
      return saved;
    });
    _lastPush = done;
    return done;
  }

  // ---- Lists of the admin pages ----
  List<Map<String, dynamic>> livePrinters = const [];
  List<Map<String, dynamic>> liveZones = const [];

  Future<void> syncPriority2LiveModules() async {
    if (!enableLiveSync || !isApiConnected) return;
    final outletId = selectedOutletId;
    // Each list on its own: a login without one permission still gets the others
    Future<void> load<T>(Future<T> Function() fetch, void Function(T) use) async {
      try {
        final result = await fetch();
        if (!_disposed && outletId == selectedOutletId) use(result);
      } on Exception {
        // Not allowed for this role, or no connection: the last list stays
      }
    }

    Map<String, dynamic> dataOf(Map<String, dynamic> res) => res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : res;

    await Future.wait([
      load(() => _api.fetchPrinters(outletId: outletId), (l) => livePrinters = l),
      load(() => _api.fetchZones(outletId: outletId), (l) => liveZones = l),
      load(() => _api.fetchExpenseCategories(outletId: outletId), (rows) {
        final ids = {
          for (final r in rows)
            if (intOrNull(r['id']) != null) '${r['name']}': intOrNull(r['id'])!,
        };
        _expenseCategoryIds
          ..clear()
          ..addAll(ids);
        if (ids.isNotEmpty) {
          expenseCategories
            ..clear()
            ..addAll(ids.keys);
        }
      }),
      if (outletId > 0) ...[
        load(() => _api.fetchCompanyDetails(outletId), (res) {
          final data = dataOf(res);
          if (data['restaurant'] is Map) {
            _useRestaurantRow(data['restaurant'] as Map);
          }
        }),
        load(() => _api.fetchTaxSettings(outletId),
            (res) => _useTaxSettings(dataOf(res))),
      ],
      load(_api.fetchLoyaltyProgram, (p) {
        if (p['program_name'] == null) return;
        loyaltyProgramActive = p['is_enabled'] == true || p['is_enabled'] == 1;
        loyaltyProgramName = '${p['program_name']}';
        loyaltyProgramDesc = '${p['program_description'] ?? ''}';
        loyaltyPointsPerRupee = doubleOrNull(p['points_earn_per_rupee']) ?? 0.1;
        loyaltyMinOrderAmount = doubleOrNull(p['min_order_amount']) ?? 0;
        loyaltyRedeemPoints = 100;
        loyaltyRedeemValue = (doubleOrNull(p['points_redeem_value']) ?? 1) * 100;
        loyaltyMinRedeemPoints = intOrNull(p['min_points_to_redeem']) ?? 0;
        loyaltyAllowPartial = p['allow_partial_redemption'] != 0 &&
            p['allow_partial_redemption'] != false;
        loyaltyExpiryDays = intOrNull(p['points_expiry_days']);
      }),
      load(() => _api.fetchAuditLogs(outletId: outletId), (rows) {
        auditActionLogs
          ..clear()
          ..addAll(rows.map(_auditRecordOf));
      }),
      load(() => _api.fetchExpenses(outletId: outletId), (rows) {
        expenses
          ..clear()
          ..addAll(rows.map((r) => ExpenseRecord(
                id: '${r['id'] ?? ''}',
                category: '${r['category_name'] ?? 'General'}',
                amount: doubleOrNull(r['amount']) ?? 0,
                vendor: '${r['vendor'] ?? ''}',
                dateLabel:
                    '${r['expense_date'] ?? ''}'.split(RegExp('[T ]')).first,
                notes: '${r['notes'] ?? ''}',
                status: _capitalized('${r['status'] ?? 'draft'}'),
              )));
      }),
      // The staff list names the roles, so those come first
      load(() => _api.fetchRoles(outletId: outletId), _useServerRoles).then(
          (_) => load(() => _api.fetchStaff(outletId: outletId), _useServerStaff)),
    ]);
    if (!_disposed) notifyListeners();
  }

  static String _capitalized(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

  void _useRestaurantRow(Map<dynamic, dynamic> row) {
    if (_restaurantChanges.isNotEmpty) return; // somebody is typing
    String? text(String key) {
      final v = (row[key] ?? '').toString().trim();
      return v.isEmpty ? null : v;
    }

    customRestaurantName = text('RestroName') ?? customRestaurantName;
    restaurantAddress = text('RestroAddress') ?? restaurantAddress;
    restaurantPhone = text('RestroPhone') ?? restaurantPhone;
    restaurantEmail = text('RestroEmail') ?? restaurantEmail;
    restaurantGstin = text('gstin_number') ?? text('GST_Number') ?? restaurantGstin;
    restaurantFssai = text('license_number') ?? restaurantFssai;
    merchantUpiId = text('upi_id') ?? merchantUpiId;
    googleReviewUrl = text('google_review_url') ?? googleReviewUrl;
    restaurantLocation = (
      latitude: '${doubleOrNull(row['latitude']) ?? ''}',
      longitude: '${doubleOrNull(row['longitude']) ?? ''}',
      radius: doubleOrNull(row['geofence_radius_meters']) ?? 1000,
      restrict: row['location_restriction_enabled'] == true ||
          intOrNull(row['location_restriction_enabled']) == 1,
    );
    // The server has 09:00:00, the app 09:00
    final open = text('opening_time'), close = text('closing_time');
    if (open != null && open.length >= 5) openingTime = open.substring(0, 5);
    if (close != null && close.length >= 5) closingTime = close.substring(0, 5);
    unawaited(PrefsStorage.setString('opening_time', openingTime));
    unawaited(PrefsStorage.setString('closing_time', closingTime));
    unawaited(PrefsStorage.setString('restaurant_name', customRestaurantName));
    _saveCurrentOutletProfileToMap();
  }

  void _useTaxSettings(Map<String, dynamic> t) {
    var c = doubleOrNull(t['cgst_percentage']);
    var s = doubleOrNull(t['sgst_percentage']);
    final whole = doubleOrNull(t['tax_percentage']) ?? 0;
    final type = '${t['tax_type'] ?? ''}'.trim();
    isTaxSplit = type.isEmpty || type == 'split';
    if (!isTaxSplit || (type.isEmpty && (c ?? 0) + (s ?? 0) <= 0 && whole > 0)) {
      c = s = whole / 2;
    }
    if (c != null && s != null) {
      cgstRate = (c / 100.0).clamp(0.0, 0.5);
      sgstRate = (s / 100.0).clamp(0.0, 0.5);
      taxRate = cgstRate + sgstRate;
      unawaited(PrefsStorage.setString('cgst_rate', '$cgstRate'));
      unawaited(PrefsStorage.setString('sgst_rate', '$sgstRate'));
      unawaited(PrefsStorage.setString('tax_rate', '$taxRate'));
    }
    bool on(String key) => t[key] == true || intOrNull(t[key]) == 1;
    gstInclusivePricing = on('gst_inclusive');
    serviceChargeEnabled = on('service_charge_enabled');
    serviceChargePercent =
        doubleOrNull(t['service_charge_percentage']) ?? serviceChargePercent;
    // The amounts must also be right after a restart without internet
    unawaited(PrefsStorage.setString('tax_settings_json', jsonEncode(t)));
  }

  AuditActionRecord _auditRecordOf(Map<String, dynamic> r) {
    final name = '${r['FirstName'] ?? ''} ${r['LastName'] ?? ''}'.trim();
    final resource =
        '${r['resource_type'] ?? ''} ${r['resource_id'] == null ? '' : '#${r['resource_id']}'}';
    return AuditActionRecord(
      id: '${r['id'] ?? ''}',
      userName: name.isEmpty ? 'User' : name,
      userId: '${r['user_id'] ?? ''}',
      action: '${r['action'] ?? 'action'}',
      resource: resource.trim(),
      status: '${r['status']}'.toLowerCase() == 'success' ? 'Success' : 'Failed',
      value: '${r['value'] ?? r['amount'] ?? '—'}',
      timestamp:
          DateTime.tryParse('${r['created_at'] ?? ''}'.replaceFirst(' ', 'T'))
                  ?.toLocal() ??
              DateTime.now(),
    );
  }

  /// Admin stays the app's own role for the owner; all others are the server's.
  void _useServerRoles(List<PosRole> roles) {
    if (roles.isEmpty) return;
    _roles
      ..removeWhere((r) => r.id != 'role_admin')
      ..addAll(roles.where((r) => !r.isSystem));
    unawaited(PrefsStorage.setString(
      'rbac_roles_json',
      jsonEncode(_roles.map((e) => e.toJson()).toList()),
    ));
  }

  void _useServerStaff(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return;
    final before = {for (final u in _staffUsers) u.id: u};
    final next = <PosStaffUser>[];
    for (final r in rows) {
      var digits = '${r['phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
      if (digits.length > 10) digits = digits.substring(digits.length - 10);
      final id = 'srv_${r['id']}';
      final old = before[id];
      final isOwner = '${r['role']}'.toLowerCase() == 'owner';
      final isActive = r['status'] == 'active';
      next.add(PosStaffUser(
        id: id,
        name: '${r['name']}'.isEmpty ? digits : '${r['name']}',
        phone: digits,
        roleId: isOwner ? 'role_admin' : 'srv_role_${r['role_id']}',
        pin: '',
        setupCode: '${r['setup_code'] ?? ''}',
        businessName: activeRestaurantName,
        outletId: selectedOutletId,
        email: old?.email ?? '',
        photoBase64: old?.photoBase64 ?? '',
        assignedSection: '${r['assigned_section'] ?? ''}',
        joiningDate: '${r['joining_date'] ?? ''}'.split(RegExp('[T ]')).first,
        salary: doubleOrNull(r['salary']) ?? 0,
        geofenceLogin: old?.geofenceLogin ?? false,
        shiftRestrictions: old?.shiftRestrictions ?? false,
        allowAllTables: old?.allowAllTables ?? true,
        isActive: isActive,
        isRemoved: r['status'] == 'removed',
        isInvited: r['status'] == 'invited',
      ));
    }
    _staffUsers
      ..clear()
      ..addAll(next);
    unawaited(PrefsStorage.setString(
        'rbac_users_json', PosStaffUser.encodeList(_staffUsers)));
  }

  Future<void> createLiveCombo({
    required String name,
    required double price,
    required String description,
    required List<int> itemIds,
    bool isVeg = true,
  }) async {
    if (enableLiveSync) {
      await _api.createCombo(
        name: name,
        price: price,
        description: description,
        itemIds: itemIds,
        isVeg: isVeg,
      );
      await syncFromApi(silent: true, forceFullCatalog: true);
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

  /// Adds a printer, or saves the one with [id]. Throws when the server refuses.
  Future<void> savePrinterLive({
    String? id,
    required String name,
    required String role,
    required String connection,
    required String device,
    required bool enabled,
  }) async {
    if (!enableLiveSync) return;
    await _api.savePrinter(
      id: id,
      name: name,
      role: role,
      connection: connection,
      device: device,
      enabled: enabled,
    );
    livePrinters = await _api.fetchPrinters(outletId: selectedOutletId);
    notifyListeners();
  }

  Future<void> setPrinterModeLive(String id, String mode) async {
    await _api.setPrinterMode(id, mode);
    livePrinters = await _api.fetchPrinters(outletId: selectedOutletId);
    notifyListeners();
  }

  Future<void> deletePrinterLive(String id) async {
    await _api.deletePrinter(id);
    livePrinters = await _api.fetchPrinters(outletId: selectedOutletId);
    notifyListeners();
  }

  Future<({bool online, List<Map<String, dynamic>> jobs})> fetchPrintServer() =>
      _api.fetchPrintServer();
  Future<void> cancelPrintJob(String jobId) => _api.cancelPrintJob(jobId);
  Future<void> retryPrintJob(String jobId) => _api.retryPrintJob(jobId);
  Future<void> testPrinter(String id) => _api.testPrinter(id);
  Future<String> fetchPrinterToken() => _api.fetchPrinterToken();

  /// Saves what the settings page has besides the restaurant details and the GST rates.
  Future<void> saveBillingSettingsLive() => _push(() async {
        if (selectedOutletId <= 0) return;
        await _api.updateTaxSettings(selectedOutletId, {
          'gst_inclusive': gstInclusivePricing ? 1 : 0,
          'service_charge_enabled': serviceChargeEnabled ? 1 : 0,
          'service_charge_percentage': serviceChargePercent,
        });
      });

  Future<bool> verifyAdminPinLive(String pin) async {
    // Throws when the server cannot check it, so that the reason is shown and not "wrong PIN"
    if (enableLiveSync) return _api.verifyManagementPin(pin);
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
    _storeStaffUser(user.copyWith(isActive: active, isRemoved: false));
    final id = _serverStaffIdFor(user.id);
    if (id == null) return;
    await _push(() => !active
        ? _api.disableStaff(id)
        : (user.isRemoved ? _api.restoreStaff(id) : _api.enableStaff(id)));
  }

  /// On the server a PIN is only taken away: the staff member chooses the new one at the next login.
  Future<void> resetStaffPinLive(PosStaffUser user, {String? newPin}) async {
    if (!enableLiveSync) {
      if (newPin != null && newPin.trim().isNotEmpty) {
        _storeStaffUser(user.copyWith(pin: newPin.trim()));
      }
      return;
    }
    final id = _serverStaffIdFor(user.id);
    if (id == null) return;
    await _push(() async {
      await _api.resetStaffPin(id);
      _tell('PIN reset: ${user.name} chooses a new PIN at the next login');
    });
  }

  /// What is still open with somebody who is about to be removed; null when the server does not know them.
  Future<({String month, bool slipMissing, double advance})?> fetchOpenSalary(
      PosStaffUser user) async {
    final id = _serverStaffIdFor(user.id);
    return !enableLiveSync || id == null ? null : _api.fetchOpenSalary(id);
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

  /// The server's row of a zone (zone_description, is_active), or null.
  Map<String, dynamic>? zoneRow(String zoneName) {
    final id = _zoneIdByName(zoneName);
    return liveZones
        .where((z) => id != null && '${z['zone_id'] ?? z['id']}' == id)
        .firstOrNull;
  }

  /// Makes a zone with [tables] tables. Throws when the server refuses; what was made until then stays.
  Future<void> createZoneLive({
    required String name,
    String description = '',
    bool isActive = true,
    int capacity = 0,
    int tables = 0,
    int seats = 4,
  }) async {
    if (!enableLiveSync) {
      for (var i = 1; i <= tables; i++) {
        await addTable(zone: name, tableName: 'Table $i', capacity: seats);
      }
      return;
    }
    try {
      await _api.createZoneApi(
        name: name,
        description: description,
        capacity: capacity,
        isActive: isActive,
      );
      liveZones = await _api.fetchZones(outletId: selectedOutletId);
      for (var i = 1; i <= tables; i++) {
        await _api.createTable(
          zone: name,
          zoneId: int.tryParse(_zoneIdByName(name) ?? ''),
          tableName: 'Table $i',
          capacity: seats,
        );
      }
    } finally {
      await syncPriority2LiveModules();
      await syncFromApi(silent: true, forceFullCatalog: true);
      unawaited(syncTableQrTokens());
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
        userId: currentUserId,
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
  RestaurantLocation restaurantLocation =
      (latitude: '', longitude: '', radius: 1000, restrict: false);
  bool notifyEmailOrders = true;
  bool notifyLowInventory = true;
  bool notifyDailySales = true;

  /// Saves where the restaurant is. The server's reason is shown when it refuses.
  Future<bool> saveRestaurantLocation(RestaurantLocation to) async {
    final saved = await _push(() => _api.updateRestaurantLocation(
          latitude: double.parse(to.latitude),
          longitude: double.parse(to.longitude),
          radiusMeters: to.radius,
          restrict: to.restrict,
        ));
    if (saved) {
      restaurantLocation = to;
      notifyListeners();
    }
    return saved;
  }

  Future<({List<Map<String, dynamic>> rows, int total})>
      fetchBackupsAdmin() async => enableLiveSync
          ? await _api.fetchBackups()
          : (rows: const <Map<String, dynamic>>[], total: 0);

  /// Null without a server.
  Future<Map<String, dynamic>?> fetchBackupScheduleAdmin() async =>
      enableLiveSync ? await _api.fetchBackupSchedule() : null;

  Future<void> createBackupAdmin() async {
    if (!enableLiveSync) {
      throw const ApiException(400, 'Backups are made on the server. Log in first.');
    }
    await _api.createBackup();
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
    final liveName = _liveDashboard?.restaurantName ?? '';
    return liveName.isEmpty ? 'LiveRestro' : liveName;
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

  /// Maps any timestamp to its logical business day. Like on the server, a night that ends after midnight belongs to
  /// the day it began, and the day changes halfway through the closed hours: a bill made just after closing still
  /// counts for that night.
  DateTime businessDateFor(DateTime dt) {
    final cal = DateTime(dt.year, dt.month, dt.day);
    if (!isOvernightOperatingHours) return cal;
    final mins = dt.hour * 60 + dt.minute;
    return mins < (openingMinutes + closingMinutes) ~/ 2
        ? DateTime(dt.year, dt.month, dt.day - 1)
        : cal;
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
    if (syncServer) {
      _changeRestaurant({
        'opening_time': openingTime,
        'closing_time': closingTime,
      });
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

  final Map<String, ({Object? data, DateTime at})> _reports = {};
  final Set<String> _reportsLoading = {};

  /// Data of a report page, which asks for it while it is drawn. What is missing, older than 5 minutes or from before
  /// a change is loaded, and the page is drawn again. Null until something came.
  T? _report<T extends Object>(
    String name,
    DateTime start,
    DateTime end,
    Future<T> Function(String startDate, String endDate) load,
  ) {
    String iso(DateTime d) => d.toIso8601String().substring(0, 10);
    final from = iso(start), to = iso(end);
    final key = '$name|$selectedOutletId|$from|$to';
    final have = _reports[key];
    final isFresh =
        have != null && DateTime.now().difference(have.at).inMinutes < 5;
    if (!isFresh && _reportsLoading.add(key)) {
      load(from, to).then<void>((data) {
        _reports[key] = (data: data, at: DateTime.now());
      }).catchError((Object e) {
        _reports[key] = (data: have?.data, at: DateTime.now());
        if (!_disposed) _tell(_reasonOf(e), isError: true);
      }).whenComplete(() {
        _reportsLoading.remove(key);
        if (!_disposed) notifyListeners();
      });
    }
    return have?.data as T?;
  }

  /// From the first moment of [start]'s day to the last one of [end]'s day.
  static bool _isInDays(DateTime t, DateTime start, DateTime end) =>
      !t.isBefore(DateTime(start.year, start.month, start.day)) &&
      t.isBefore(DateTime(end.year, end.month, end.day + 1));

  /// Every order of a period (whole days) for the report pages.
  List<OrderRecord> reportOrders(DateTime start, DateTime end) =>
      (enableLiveSync
          ? _report(
              'orders',
              start,
              end,
              (from, to) => _api.fetchReportOrders(
                outletId: selectedOutletId,
                startDate: from,
                endDate: to,
              ),
            )
          : null) ??
      _orders.where((o) => _isInDays(o.createdAt, start, end)).toList();

  /// The sales among [reportOrders]. For the server a bill is a sale once it is settled: no dues, no running orders.
  List<OrderRecord> reportSales(DateTime start, DateTime end) =>
      reportOrders(start, end)
          .where((o) =>
              !o.isCancelled &&
              !o.isComplimentary &&
              (!enableLiveSync ||
                  (o.bucket == BillBucket.settled && o.billId != null)))
          .toList();

  /// Items changed after the bill, or after they were sent to the kitchen ([cancelledKot]).
  List<OrderAuditEvent> reportChanges(
    DateTime start,
    DateTime end, {
    required bool cancelledKot,
  }) =>
      (enableLiveSync
          ? _report(
              cancelledKot ? 'cancelled-kots' : 'modified-orders',
              start,
              end,
              (from, to) => _api.fetchReportChanges(
                outletId: selectedOutletId,
                startDate: from,
                endDate: to,
                cancelledKot: cancelledKot,
              ),
            )
          : null) ??
      (cancelledKot ? cancelledKotSummary : modifiedOrdersSummary)
          .events
          .where((e) => _isInDays(e.createdAt, start, end))
          .toList();

  /// Rows of {name, orders_created, total_revenue}.
  List<Map<String, dynamic>> reportStaff(DateTime start, DateTime end) =>
      (enableLiveSync
          ? _report(
              'staff',
              start,
              end,
              (from, to) => _api.fetchStaffPerformance(
                outletId: selectedOutletId,
                startDate: from,
                endDate: to,
              ),
            )
          : null) ??
      const [];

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
  DateTime? _lastDashboardSync;
  bool _queuedPoll = true;
  bool _queuedCatalog = false;

  /// Loads what the screens show. [poll] is the timer: it leaves the slower lists (reports, paid bills) for once a
  /// minute, as all devices of a restaurant share 500 requests a minute.
  Future<void> syncFromApi({
    bool silent = false,
    bool forceFullCatalog = false,
    bool poll = false,
  }) async {
    // Nothing to load before the login
    if (enableLiveSync && !_hasCustomApi && authToken.isEmpty) return;
    if (isSyncing) {
      _resyncQueued = true;
      _queuedPoll = _queuedPoll && poll;
      _queuedCatalog = _queuedCatalog || forceFullCatalog;
      return;
    }
    isSyncing = true;
    if (!poll) {
      // Something changed, or the user asked: an open report loads again
      _reports.updateAll((_, r) => (data: r.data, at: DateTime(2000)));
    }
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

      final needDashboard = !poll ||
          _liveDashboard == null ||
          _lastDashboardSync == null ||
          nowSync.difference(_lastDashboardSync!).inSeconds >= 60;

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
        if (!needDashboard)
          Future<DashboardSnapshot?>.value(_liveDashboard)
        else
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
            .fetchOrders(
              outletId: selectedOutletId,
              startDate: fmtIsoDate(rangeFrom),
              endDate: fmtIsoDate(rangeTo),
              refreshClosed: !poll,
            )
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
        if (needFullCatalog && !_hasCustomApi)
          _api.fetchQrOrdersOnline().catchError((_) => isOnline)
        else
          Future<bool>.value(isOnline),
        needFullCatalog
            ? _api.fetchRefundsDue().catchError((_) => refundsDue)
            : Future<List<Map<String, dynamic>>>.value(refundsDue),
      ]);
      if (needFullCatalog && okCount > 0) {
        _lastCatalogSync = nowSync;
      }
      if (needDashboard && okCount > 0) _lastDashboardSync = nowSync;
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
        if (_hasCustomApi) isOnline = dash.isOnline;
        if (dash.openingTime.trim().isNotEmpty) {
          openingTime = dash.openingTime.trim();
          unawaited(PrefsStorage.setString('opening_time', openingTime));
        }
        if (dash.closingTime.trim().isNotEmpty) {
          closingTime = dash.closingTime.trim();
          unawaited(PrefsStorage.setString('closing_time', closingTime));
        }
      }
      if (!_hasCustomApi) isOnline = results[8] as bool;
      final before = {for (final o in _orders) o.id: o};
      final waiting = {
        for (final m in _pendingMutations)
          if (m.type == _MutationType.createOrder) m.localId,
      };
      final fetchedOrders = [
        // Orders that are still only on this device
        ..._orders.where((o) => waiting.contains(o.id)),
        for (final o in results[1] as List<OrderRecord>)
          _withKnownItems(o, before[o.id]),
      ];
      final newTickets = {
        for (final k in _api.kitchenKots)
          if (k.status == KitchenStatus.newOrder) 'KOT-${k.kotId}': k.orderId,
      };
      if (!_seededKnownOrders) {
        for (final o in _orders) {
          _knownOrderIds.add(o.id);
        }
        for (final o in fetchedOrders) {
          _knownOrderIds.add(o.id);
        }
        _knownOrderIds.addAll(newTickets.keys);
        _seededKnownOrders = true;
      } else if (newTickets.isNotEmpty) {
        newTickets.forEach((ticket, orderId) {
          if (!_knownOrderIds.add(ticket)) return;
          final order = fetchedOrders.where((o) => o.orderId == orderId);
          _enqueueOrSpeakKitchenAlert('New KOT'
              '${order.isEmpty ? '' : ' for ${order.first.tableName}'}');
        });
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
              match.kotNumber.isNotEmpty;
          final resolvedStatus = match.bucket == BillBucket.hold
              ? 'bill_requested'
              : (hasKot ? 'running_kot' : 'unsent_kot');
          final estimatedRunningBill = (match.tax <= 0 &&
                  match.billId == null &&
                  !match.isComplimentary &&
                  taxRate > 0 &&
                  match.subtotal > 0)
              ? taxRules.amounts(match.subtotal, discount: match.discount).total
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
        // Fast 4s floor-plan poll: lightweight endpoints only (~60 req/min, well under 500 req/min limit).
        _resetPollTimer(seconds: 4);
      }
      _pendingQrOrders = results[4] as List<QrOrder>;
      refundsDue = results[9] as List<Map<String, dynamic>>;
      _outlets = results[5] as List<OutletOption>;
      _heldCartOrders = [
        ..._heldCartOrders.where((h) => h.id.startsWith('HELD-')),
        ...results[6] as List<HeldCartOrder>,
      ];
      final fetchedBogo = results[7] as List<BogoOfferRule>;
      if (!_hasCustomApi || fetchedBogo.isNotEmpty || _bogoOffers.isEmpty) {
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
          final poll = _queuedPoll, catalog = _queuedCatalog;
          _resyncQueued = false;
          _queuedPoll = true;
          _queuedCatalog = false;
          unawaited(
              syncFromApi(silent: true, poll: poll, forceFullCatalog: catalog));
        }
      }
    }
  }

  /// The lists come without bill number and items: the number stays with its bill,
  /// the items that were loaded before as long as the total did not change.
  OrderRecord _withKnownItems(OrderRecord next, OrderRecord? prev) {
    if (prev != null &&
        next.billId == prev.billId &&
        next.billNumber == next.id) {
      next = next.copyWith(billNumber: prev.billNumber);
    }
    if (prev == null ||
        next.items.isNotEmpty ||
        prev.items.isEmpty ||
        (prev.total - next.total).abs() > 1) {
      return next;
    }
    return next.copyWith(items: prev.items, kotBatches: prev.kotBatches);
  }

  bool _flushing = false;

  /// Sends what was done without internet, in the order it was done.
  Future<void> _flushPendingMutations() async {
    if (_flushing) return;
    _flushing = true;
    try {
      while (_pendingMutations.isNotEmpty) {
        final m = _pendingMutations.first;
        try {
          await _sendQueued(m);
        } catch (e) {
          lastApiError = _reasonOf(e);
          // No connection yet: the rest waits, but reading goes on
          if (_mayRetry(e)) return;
          _reportRefused(m, _reasonOf(e));
        }
        _pendingMutations.remove(m);
        _persistOfflineQueue();
      }
    } finally {
      _flushing = false;
    }
  }

  Future<void> _sendQueued(_PendingMutation m) async {
    final id = serverIdOf(m.targetId ?? '');
    switch (m.type) {
      case _MutationType.createOrder:
        final created = await _api.createOrder(
          outletId: m.outletId!,
          tableName: m.tableName!,
          tableId: m.tableId,
          customerName: m.customerName!,
          customerPhone: m.customerPhone,
          customerAddress: m.customerAddress,
          orderType: m.orderType!,
          items: m.items!,
          discountAmount: m.discountAmount ?? 0,
          promotionIds: m.promotionIds,
          promotionDiscount: m.promotionDiscount ?? 0,
          isComplimentary: m.isComplimentary ?? false,
          guestCount: m.guestCount ?? 1,
          action: m.action ?? 'kot',
          paymentMethod: m.paymentMethod,
          splitPayments: m.splitPayments ?? const [],
          key: m.clientKey,
        );
        if (m.localId != null && created.id.isNotEmpty) {
          _localToServerId[m.localId!] = created.id;
        }
      case _MutationType.settleBill:
      case _MutationType.holdBill:
        await _api.settleBill(
          id: id,
          paymentMethod: m.type == _MutationType.holdBill
              ? PaymentMethodType.due
              : m.paymentMethod ?? PaymentMethodType.cash,
          discountAmount: m.discountAmount,
          isComplimentary: m.isComplimentary ?? false,
          customerName: m.customerName,
          customerPhone: m.customerPhone,
          splitPayments: m.splitPayments ?? const [],
          key: m.clientKey,
        );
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
        await _api.updateBillItems(
          id: id,
          items: m.items ?? const [],
          previousItems: m.previousItems ?? const [],
          kotItems: m.kotItems ?? const [],
          discountAmount: m.discountAmount,
          previousDiscount: m.previousDiscount ?? 0,
          promotionIds: m.promotionIds,
          isComplimentary: m.isComplimentary,
          action: m.action,
          tableId: m.tableId,
          customerName: m.customerName,
          customerPhone: m.customerPhone,
          auditEvents: m.auditEvents ?? const [],
          splitPayments: m.splitPayments,
          key: m.clientKey,
        );
      case _MutationType.kitchenStatus:
        await _sendKitchenStatus(
            m.kotIds ?? const [], m.kitchenStatus ?? KitchenStatus.cooking);
      case _MutationType.addTable:
        await _createTable(m.tableZone ?? 'DINING HALL', m.tableName ?? 'Table',
            m.guestCount ?? 4);
      case _MutationType.auditEvents:
        await _logEvents(id, m.auditEvents ?? const []);
    }
    final warning = _api.lastWarning;
    _api.lastWarning = null;
    if (warning != null) _keepError('${m.tableName ?? id}: $warning');
  }

  /// The server refused something that was done without internet. It is not sent again, so staff must read what is
  /// missing there; it also stays under Logs & Audits > Error Logs.
  void _reportRefused(_PendingMutation m, String reason) {
    var what = switch (m.type) {
      _MutationType.createOrder => 'Order',
      _MutationType.settleBill =>
        '${(m.paymentMethod ?? PaymentMethodType.cash).label} payment',
      _MutationType.holdBill => 'Due bill',
      _MutationType.acceptQr || _MutationType.declineQr => 'QR order',
      _MutationType.storeStatus => 'Store status',
      _MutationType.updateBillItems => 'Change of the order',
      _MutationType.kitchenStatus => 'Kitchen status',
      _MutationType.addTable => 'New table',
      _MutationType.auditEvents => 'Reason of a removed item',
    };
    what = '$what ${m.tableName ?? serverIdOf(m.targetId ?? '')}'.trim();
    final items = m.type == _MutationType.createOrder ? m.items : m.kotItems;
    if (items != null && items.isNotEmpty) {
      final sum = items.fold<double>(0, (s, i) => s + i.lineTotal);
      what += ' (${items.map((i) => '${i.quantity}x ${i.name}').join(', ')}, '
          'Rs ${sum.toStringAsFixed(2)})';
    }
    if (m.type == _MutationType.createOrder) {
      // Nothing can follow an order that does not exist
      for (final next in _pendingMutations.where((n) => n.targetId == m.localId)) {
        if (next.type == _MutationType.settleBill) {
          what += ', paid by ${next.paymentMethod?.label ?? 'Cash'}';
        }
      }
      _pendingMutations.removeWhere((n) => n.targetId == m.localId);
    }
    _keepError('Not saved on the server: $what. $reason');
  }

  void _keepError(String message) {
    systemErrorLogs.insert(0, '${_nowLabel()}  $message');
    if (systemErrorLogs.length > 100) systemErrorLogs.removeLast();
    if (!_hasCustomApi) {
      unawaited(
          PrefsStorage.setString('error_logs', jsonEncode(systemErrorLogs)));
    }
    _tell(message, isError: true);
  }

  static String _nowLabel() =>
      DateTime.now().toString().substring(0, 16); // 2026-12-31 18:05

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
    if (enableLiveSync && isApiConnected && !_flushing) {
      unawaited(_flushPendingMutations());
    }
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
            final rev = intOrNull(event['revision']) ?? 0;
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
                    : 10,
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
        PrefsStorage.getString('device_id'),
        PrefsStorage.getString('google_review_url'),
        PrefsStorage.getString('error_logs'),
        PrefsStorage.getString('tax_settings_json'),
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
      // The server remembers a device by this name after its first login
      _api.deviceId = prefs[42] ?? '';
      if (_api.deviceId.isEmpty) {
        final rnd = Random.secure();
        _api.deviceId = 'pos-app-${[
          for (var i = 0; i < 16; i++)
            rnd.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ].join()}';
        unawaited(PrefsStorage.setString('device_id', _api.deviceId));
      }
      if ((prefs[43] ?? '').isNotEmpty) googleReviewUrl = prefs[43]!;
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
      if ((prefs[45] ?? '').isNotEmpty) {
        try {
          _useTaxSettings(jsonDecode(prefs[45]!) as Map<String, dynamic>);
        } catch (_) {}
      }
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
              ..addAll(parsed.where((u) => u.id.startsWith('srv_')));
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
      final remembered =
          rememberedPhone.isEmpty ? null : findUserByPhone(rememberedPhone);
      _applyOutletProfile(
        selectedOutletId,
        fallbackName: remembered?.businessName,
      );
      currentUserPhotoBase64 = userPhotoForPhone(rememberedPhone);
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
      if ((prefs[44] ?? '').isNotEmpty) {
        try {
          systemErrorLogs.addAll(
              (jsonDecode(prefs[44]!) as List<dynamic>).map((e) => '$e'));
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
      final wanted = isOnline;
      _api
          .setStoreOnline(outletId: selectedOutletId, isOnline: wanted)
          .then((_) => syncFromApi(silent: true))
          .catchError((Object e) {
        if (!_mayRetry(e)) {
          isOnline = !wanted;
          _tell(_reasonOf(e), isError: true);
          return;
        }
        _enqueueMutation(
          _PendingMutation(
            type: _MutationType.storeStatus,
            outletId: selectedOutletId,
            isOnline: wanted,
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
    void changed(String key, String? next, String now) {
      if (next != null && next.trim() != now) {
        _changeRestaurant({key: next.trim()});
      }
    }

    if ((name ?? '').trim().isNotEmpty) {
      changed('RestroName', name, activeRestaurantName);
    }
    changed('RestroAddress', address, restaurantAddress);
    changed('RestroPhone', phone, restaurantPhone);
    changed('gstin_number', gstin, restaurantGstin);
    changed('license_number', fssai, restaurantFssai);
    changed('upi_id', upiId, merchantUpiId);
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
    notifyListeners();
  }

  void setRestaurantEmail(String email) {
    final clean = email.trim();
    if (clean == restaurantEmail) return;
    restaurantEmail = clean;
    _changeRestaurant({'RestroEmail': clean});
  }

  final Map<String, dynamic> _restaurantChanges = {};
  Timer? _restaurantTimer;

  /// Restaurant details go to the server together, a moment after the last change: some fields call this on every key.
  void _changeRestaurant(Map<String, dynamic> changes) {
    if (!enableLiveSync) return;
    _restaurantChanges.addAll(changes);
    _restaurantTimer?.cancel();
    _restaurantTimer = Timer(const Duration(seconds: 2), () {
      final all = Map<String, dynamic>.from(_restaurantChanges);
      final outletId = selectedOutletId;
      _restaurantChanges.clear();
      if (_disposed || outletId <= 0) return;
      _push(() => _api.updateCompanyDetails(outletId, all));
    });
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
    _pushTaxRates();
    notifyListeners();
  }

  void _pushTaxRates() {
    final cgst = cgstRate * 100.0, sgst = sgstRate * 100.0;
    isTaxSplit = true;
    final outletId = selectedOutletId;
    if (outletId <= 0) return;
    _push(() => _api.updateTaxSettings(outletId, {
          'tax_type': 'split',
          'cgst_percentage': cgst,
          'sgst_percentage': sgst,
          'tax_percentage': cgst + sgst,
        }));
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
    _pushTaxRates();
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

  /// Prints on the restaurant's own printer through the server; returns null, or why it did not work.
  Future<String?> dispatchBackendPrint({
    required String jobType,
    required OrderRecord order,
  }) async {
    final orderId = order.orderId ?? 0;
    if (orderId <= 0) return 'This order is not on the server yet';
    try {
      if (jobType == 'kot') {
        await _api.printKot(orderId);
      } else {
        await _api.printBill(
          orderId: orderId,
          billId: order.billId,
          isSettled: order.bucket == BillBucket.settled,
        );
      }
      return null;
    } on Exception catch (e) {
      return _reasonOf(e);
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

  /// The server ended the login: back to the PIN screen. Orders waiting for the internet stay on this device.
  /// Shown on the login screen when the server ended the session.
  String? sessionEndedMessage;

  void _endSession(String message) {
    _api.authToken = '';
    _api.refreshToken = '';
    _api.onTokensUpdated?.call('', '');
    if (!isAuthenticated) return;
    isAuthenticated = false;
    lastApiError = message;
    sessionEndedMessage = message;
    _stopLiveStream();
    notifyListeners();
  }

  void logout() {
    isAuthenticated = false;
    _sessionRole = null;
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
        _useLogin(res['user'] as Map<String, dynamic>, cleanId);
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
        return _reasonOf(e);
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

  /// Name, role, permissions and outlet of a login answer.
  void _useLogin(Map<String, dynamic> user, String fallbackName) {
    final name = (user['name'] ?? '').toString();
    final isOwner = user['is_owner'] == true;
    currentUserId = '${user['id'] ?? ''}';
    currentUserName = name.isEmpty ? fallbackName : name;
    currentUserRole = isOwner ? 'Owner' : (user['role'] ?? 'Staff').toString();
    currentUserRoleId = isOwner ? 'role_admin' : 'session';
    _sessionRole = PosRole(
      id: currentUserRoleId,
      name: currentUserRole,
      description: '',
      permissions: isOwner
          ? AppPermission.values.toSet()
          : AppPermission.fromServerCodes([
              for (final p in user['permissions'] as List? ?? const []) '$p',
            ]),
    );
    final outletId = intOrNull(user['outlet_id']) ?? 0;
    if (outletId > 0) selectedOutletId = outletId;
    unawaited(
        PrefsStorage.setString('selected_outlet_id', '$selectedOutletId'));
    initialAdminDashboard = isAdminUser;
  }

  PosStaffUser? findUserByPhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) return null;
    for (final u in _staffUsers) {
      if (u.isActive && !u.isRemoved && u.phone == digits) return u;
    }
    return null;
  }

  // What the server said about the phone number of the login
  String _identifiedPhone = '';
  String _identifyToken = '';
  bool _deviceTrusted = false;
  bool _needsNewPin = false;

  /// True when the last identified phone requires Google Authenticator (new/untrusted device).
  bool get loginNeedsTotp => !_deviceTrusted && _identifyToken.isNotEmpty;

  /// True when the last identified phone requires setting a new PIN.
  bool get loginNeedsNewPin => _needsNewPin;

  /// Looks up who logs in; null when there is no account. Throws when the server cannot be asked.
  Future<PosStaffUser?> identifyUserRemoteOrLocal(String phone) async {
    if (!enableLiveSync) return findUserByPhone(phone);
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) return null;
    final res = await _api.identifyPhone(digits);
    if (res['ok'] != true || res['user'] is! Map) return null;
    _identifiedPhone = digits;
    _identifyToken = '${res['identify_token'] ?? ''}';
    // A test server without these fields takes the PIN at once
    _deviceTrusted = res['is_trusted_device'] != false;
    _needsNewPin = res['requires_new_pin'] == true;
    final u = Map<String, dynamic>.from(res['user'] as Map);
    final role = (u['role'] ?? '').toString().toLowerCase();
    return PosStaffUser(
      id: 'srv_${u['id'] ?? digits}',
      name: (u['name'] ?? digits).toString(),
      phone: digits,
      roleId: role == 'owner' || role == 'admin' ? 'role_admin' : 'role_user',
      pin: '',
      outletId: selectedOutletId,
      businessName: (u['business_name'] ?? '').toString(),
      photoBase64: userPhotoForPhone(digits),
    );
  }

  /// [askCode] asks for the 6 digits of the authenticator app, which the server wants once on a new device;
  /// [confirmNewPin] asks for the PIN again when a manager has reset it and this one becomes the new one.
  /// Returns null after the login, or what went wrong.
  Future<String?> loginWithPhoneAndPin({
    required String phone,
    required String pin,
    String? totpCode,
    Future<String?> Function()? askCode,
    Future<String?> Function()? confirmNewPin,
  }) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) return 'Enter a valid 10-digit mobile number';
    if (!RegExp(r'^[6-9]').hasMatch(digits)) {
      return 'Mobile number must start with 6, 7, 8, or 9';
    }
    final cleanPin = pin.trim();
    if (cleanPin.length != 4) return 'Enter your 4-digit security PIN';

    if (enableLiveSync) {
      try {
        // Always asked again: the answer is only good for 15 minutes
        if (await identifyUserRemoteOrLocal(digits) == null) {
          return 'No active account found for $digits';
        }
        if (_needsNewPin) {
          final again = await confirmNewPin?.call();
          if (again == null) return 'Your PIN was reset. Choose a new one.';
          if (again != cleanPin) return 'PINs do not match. Please try again.';
          await _api.setNewPin(identifyToken: _identifyToken, newPin: cleanPin);
        }
        final Map<String, dynamic> res;
        if (_deviceTrusted) {
          res = await _api.login(
            identifier: _identifiedPhone,
            pin: cleanPin,
            identifyToken: _identifyToken,
          );
        } else {
          final provided = totpCode?.trim();
          final code = (provided != null && provided.isNotEmpty)
              ? provided
              : await askCode?.call();
          if (code == null || code.isEmpty) {
            return 'This device is new: the code of your authenticator app is needed once.';
          }
          final step =
              await _api.loginWithTotp(identifyToken: _identifyToken, totpCode: code);
          final data = step['data'] is Map ? step['data'] as Map : step;
          res = await _api.loginPinNewDevice(
            totpSessionToken: '${data['totp_session_token'] ?? ''}',
            pin: cleanPin,
          );
        }
        final user = res['user'] as Map<String, dynamic>;
        _useLogin(user, digits);
        currentUserPhone = digits;
        currentUserPhotoBase64 = userPhotoForPhone(digits);
        _resetOutletScopedCache();
        _applyOutletProfile(
          selectedOutletId,
          fallbackName: (user['business_name'] ?? '').toString(),
        );
        _syncActiveOutletQrMap();
        rememberedPhone = digits;
        unawaited(PrefsStorage.setString('remembered_phone', digits));
        isAuthenticated = true;
        sessionEndedMessage = null;
        notifyListeners();
        await syncFromApi();
        unawaited(syncPriority2LiveModules());
        startLiveStream();
        return null;
      } catch (e) {
        return _reasonOf(e);
      }
    }

    final user = findUserByPhone(digits);
    if (user == null) return 'No active account found for $digits';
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
    return null;
  }

  Future<String?> registerNewUser({
    required String businessName,
    required String name,
    required String phone,
    required String pin,
  }) async {
    // The server registers a restaurant in four steps (email, SMS code, PIN, authenticator app)
    if (enableLiveSync) {
      return 'New restaurants register on $publicQrBaseUrl. Then log in here with your phone number.';
    }
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) return 'Enter a valid 10-digit mobile number';
    if (!RegExp(r'^[6-9]').hasMatch(digits)) {
      return 'Mobile number must start with 6, 7, 8, or 9';
    }
    if (findUserByPhone(digits) != null) {
      return 'An account already exists for $digits';
    }
    final cleanBiz = businessName.trim();
    final cleanName = name.trim();

    var newOutletId = _staffUsers.fold<int>(
          79,
          (mx, u) => u.outletId > mx ? u.outletId : mx,
        ) +
        1;
    for (final oid in _outletProfiles.keys) {
      if (oid >= newOutletId) newOutletId = oid + 1;
    }

    // Preserve the previously active outlet's profile before switching!
    _saveCurrentOutletProfileToMap();

    final newUser = PosStaffUser(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
      name: cleanName,
      phone: digits,
      roleId: 'role_admin',
      pin: pin.trim(),
      businessName: cleanBiz,
      outletId: newOutletId,
    );
    _staffUsers.add(newUser);
    unawaited(
        PrefsStorage.setString('rbac_users_json', PosStaffUser.encodeList(_staffUsers)));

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
    return null;
  }

  /// First login of a new staff member with the code from the owner. [askCode] shows the key for the authenticator
  /// app and asks for its 6 digits.
  Future<String?> setupStaffWithCode({
    required String phone,
    required String setupCode,
    required String newPin,
    Future<String?> Function(String authenticatorKey)? askCode,
  }) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (enableLiveSync) {
      try {
        final found = await _api.staffSetupIdentify(
            setupCode: setupCode.trim(), phone: digits);
        final data = found['data'] is Map ? found['data'] as Map : found;
        final enroll = await _api.staffSetupEnrollTotp('${data['setup_token']}');
        final code = await askCode?.call('${enroll['totp_secret'] ?? ''}');
        if (code == null || code.isEmpty) {
          return 'The code of your authenticator app is needed to finish.';
        }
        await _api.staffSetupComplete(
          totpToken: '${enroll['totp_token'] ?? ''}',
          totpCode: code,
          pin: newPin.trim(),
        );
        return null;
      } catch (e) {
        return _reasonOf(e);
      }
    }
    final idx = _staffUsers.indexWhere((u) => u.isActive && !u.isRemoved && u.phone == digits);
    if (idx < 0) return 'No staff invite found for $digits';
    final u = _staffUsers[idx];
    if (u.setupCode.trim().isEmpty || u.setupCode != setupCode.trim()) {
      return 'Invalid staff setup code';
    }
    _storeStaffUser(u.copyWith(pin: newPin.trim()));
    return null;
  }

  // ── LiveRestro multi-step auth helpers (Register / Staff Setup / TOTP Recovery) ──

  Future<Map<String, dynamic>> registerStep1Basic({
    required String shopName,
    required String ownerName,
    required String phoneNumber,
    String language = 'en',
  }) =>
      _api.registerStep1Basic(
        shopName: shopName,
        ownerName: ownerName,
        phoneNumber: phoneNumber,
        language: language,
      );

  Future<Map<String, dynamic>> registerStep2VerifyOtp({
    required String registrationToken,
    required String otpCode,
  }) =>
      _api.registerStep2VerifyOtp(
        registrationToken: registrationToken,
        otpCode: otpCode,
      );

  Future<Map<String, dynamic>> registerStep3EnableTotp({
    required String verifiedToken,
    required String phoneNumber,
  }) =>
      _api.registerStep3EnableTotp(
        verifiedToken: verifiedToken,
        phoneNumber: phoneNumber,
      );

  Future<Map<String, dynamic>> registerStep4ConfirmTotp({
    required String totpToken,
    required String totpCode,
    required String pin,
    required String pinConfirm,
  }) =>
      _api.registerStep4ConfirmTotp(
        totpToken: totpToken,
        totpCode: totpCode,
        pin: pin,
        pinConfirm: pinConfirm,
      );

  Future<Map<String, dynamic>> staffSetupIdentifyRemote({
    required String setupCode,
    required String phone,
  }) async {
    final res = await _api.staffSetupIdentify(setupCode: setupCode, phone: phone);
    return res['data'] is Map
        ? Map<String, dynamic>.from(res['data'] as Map)
        : res;
  }

  Future<Map<String, dynamic>> staffSetupEnrollTotpRemote(String setupToken) =>
      _api.staffSetupEnrollTotp(setupToken);

  Future<void> staffSetupCompleteRemote({
    required String totpToken,
    required String totpCode,
    required String pin,
  }) =>
      _api.staffSetupComplete(
        totpToken: totpToken,
        totpCode: totpCode,
        pin: pin,
      );

  Future<Map<String, dynamic>> totpRecoveryRequestOtp(String phoneNumber) =>
      _api.totpRecoveryRequestOtp(phoneNumber);

  Future<Map<String, dynamic>> totpRecoveryVerifyOtp({
    required String phoneNumber,
    required String attemptId,
    required String otpCode,
  }) =>
      _api.totpRecoveryVerifyOtp(
        phoneNumber: phoneNumber,
        attemptId: attemptId,
        otpCode: otpCode,
      );

  Future<Map<String, dynamic>> totpRecoveryGenerateQr({
    required String phoneNumber,
    required String verificationToken,
  }) =>
      _api.totpRecoveryGenerateQr(
        phoneNumber: phoneNumber,
        verificationToken: verificationToken,
      );

  Future<Map<String, dynamic>> totpRecoveryComplete({
    required String phoneNumber,
    required String verificationToken,
    required String totpCode,
    required String pin,
    required String pinConfirm,
    String pinMode = 'keep',
  }) =>
      _api.totpRecoveryComplete(
        phoneNumber: phoneNumber,
        verificationToken: verificationToken,
        totpCode: totpCode,
        pin: pin,
        pinConfirm: pinConfirm,
        pinMode: pinMode,
      );

  static int? _serverRoleId(String roleId) => roleId.startsWith('srv_role_')
      ? int.tryParse(roleId.substring('srv_role_'.length))
      : null;

  void upsertRole(PosRole role) {
    final idx = _roles.indexWhere((r) => r.id == role.id);
    if (idx >= 0) {
      _roles[idx] = role;
    } else {
      _roles.add(role);
    }
    unawaited(PrefsStorage.setString(
      'rbac_roles_json',
      jsonEncode(_roles.map((r) => r.toJson()).toList()),
    ));
    if (role.id != 'role_admin') {
      _push(() => _api.saveRole(
            _serverRoleId(role.id)?.toString(),
            name: role.name,
            description: role.description,
            permissionCodes: role.codesToSave(),
          ));
    }
    notifyListeners();
  }

  void deleteRole(String roleId) {
    _roles.removeWhere((r) => r.id == roleId && !r.isSystem);
    unawaited(PrefsStorage.setString(
      'rbac_roles_json',
      jsonEncode(_roles.map((r) => r.toJson()).toList()),
    ));
    final serverId = _serverRoleId(roleId);
    if (serverId != null) _push(() => _api.deleteRoleApi('$serverId'));
    notifyListeners();
  }

  void _storeStaffUser(PosStaffUser user) {
    final idx = _staffUsers.indexWhere((u) => u.id == user.id);
    if (idx >= 0) {
      _staffUsers[idx] = user;
    } else {
      _staffUsers.add(user);
    }
    unawaited(
        PrefsStorage.setString('rbac_users_json', PosStaffUser.encodeList(_staffUsers)));
    notifyListeners();
  }

  /// The shift, location and tables of a staff member as the server has them; null for one only on this device.
  Future<Map<String, dynamic>?> fetchStaffLimits(PosStaffUser user) async {
    final serverId = _serverStaffIdFor(user.id);
    if (!enableLiveSync || serverId == null) return null;
    return _api.fetchStaffMember(serverId);
  }

  /// Adds or saves a staff member. `setupCode` is what a new one needs for the first login.
  /// [limits] is the shift, location and tables in the server's words; what is left out stays as it is.
  Future<({bool saved, String setupCode})> upsertStaffUser(
    PosStaffUser user, {
    Map<String, dynamic> limits = const {},
  }) async {
    final scoped = user.outletId <= 0 || user.outletId == 79 && selectedOutletId != 79
        ? user.copyWith(
            outletId: selectedOutletId,
            businessName: user.businessName.isEmpty
                ? activeRestaurantName
                : user.businessName,
          )
        : user;
    _storeStaffUser(scoped);
    if (!enableLiveSync) return (saved: true, setupCode: '');

    final serverId = _serverStaffIdFor(scoped.id);
    if (scoped.isRemoved && serverId != null) {
      return (
        saved: await _push(() => _api.removeStaff(serverId)),
        setupCode: '',
      );
    }
    var code = '';
    final saved = await _push(() async {
      final roleId = _serverRoleId(scoped.roleId);
      if (roleId == null && scoped.roleId != 'role_admin') {
        throw const ApiException(400, 'Choose a role for this staff member first.');
      }
      if (serverId != null) {
        await _api.updateStaff(
          int.parse(serverId),
          name: scoped.name,
          roleId: roleId,
          assignedSection: scoped.assignedSection,
          salary: scoped.salary,
          joiningDate: scoped.joiningDate,
          limits: limits,
        );
        return;
      }
      if (roleId == null) {
        throw const ApiException(
            400, 'A second owner cannot be added. Choose another role.');
      }
      code = await _api.createStaff(
        name: scoped.name,
        phone: scoped.phone,
        roleId: roleId,
        assignedSection: scoped.assignedSection,
        salary: scoped.salary,
        joiningDate: scoped.joiningDate,
        limits: limits,
      );
    });
    return (saved: saved, setupCode: code);
  }

  void deleteStaffUser(String userId) {
    if (userId == 'user_admin') return;
    final serverId = _serverStaffIdFor(userId);
    _staffUsers.removeWhere((u) => u.id == userId);
    unawaited(
        PrefsStorage.setString('rbac_users_json', PosStaffUser.encodeList(_staffUsers)));
    if (serverId != null) _push(() => _api.removeStaff(serverId));
    notifyListeners();
  }

  void refreshData() {
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (enableLiveSync) {
      unawaited(syncFromApi(forceFullCatalog: true));
    }
  }

  /// An order made without internet gets its real id when it is sent; a screen may still hold the first one.
  String serverIdOf(String id) => _localToServerId[id] ?? id;

  bool _isOnServer(String id) => !id.startsWith('LOCAL-');

  /// Sends a change now. Without an answer it waits in the queue; a refusal is shown, returned as text, and the
  /// server's data loaded again.
  Future<String?> _sendOrQueue(
    Future<void> Function() send,
    _PendingMutation later,
  ) async {
    if (!enableLiveSync) return null;
    final id = later.targetId ?? '';
    if (!isApiConnected ||
        !_isOnServer(id) ||
        (id.isNotEmpty && _pendingMutations.any((m) => m.targetId == id))) {
      _enqueueMutation(later);
      return null;
    }
    String? refused;
    try {
      await send();
      final warning = _api.lastWarning;
      _api.lastWarning = null;
      if (warning != null) _tell(warning, isError: true);
    } catch (e) {
      if (_mayRetry(e)) {
        _enqueueMutation(later);
        return null;
      }
      refused = _reasonOf(e);
      _tell(refused, isError: true);
    }
    await syncFromApi(silent: true);
    return refused;
  }

  void acceptQrOrder(String id) {
    final index = _pendingQrOrders.indexWhere((o) => o.id == id);
    if (index < 0) return;
    _stateEpoch++;

    final qr = _pendingQrOrders.removeAt(index);
    final bill = taxRules.amounts(taxRules.baseOf(qr.amount));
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
        itemsCount: 1,
        subtotal: bill.subtotal,
        discount: 0,
        tax: bill.tax,
        serverTotal: bill.total,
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
      runningBill: bill.total,
      activeOrderId: qr.id,
    );
    _enqueueOrSpeakKitchenAlert('New Q R order for ${qr.tableName}');
    notifyListeners();

    if (enableLiveSync) {
      if (isApiConnected) {
        _sendOrQueue(
          () => _api.acceptQrOrder(id),
          _PendingMutation(type: _MutationType.acceptQr, targetId: id),
        );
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
        _sendOrQueue(
          () => _api.declineQrOrder(id),
          _PendingMutation(type: _MutationType.declineQr, targetId: id),
        );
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
    final hasId = tableId != null && tableId > 0;
    final idx = _tables.indexWhere(
      (t) => hasId
          ? t.id == tableId
          : t.name.toLowerCase() == tableName.toLowerCase(),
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
      zoneActive: t.zoneActive,
      fromStaffTablesEndpoint: t.fromStaffTablesEndpoint,
    );
    _tables = nextList;
  }

  /// Takes the payment of an order (due: writes it on the customer's name). Returns null, or why it was refused.
  Future<String?> settleOrder(
    String id, {
    PaymentMethodType? paymentMethod,
    double? discountAmount,
    String? customerName,
    String? customerPhone,
    List<Map<String, dynamic>>? splitPayments,
  }) async {
    id = serverIdOf(id);
    _stateEpoch++;
    final chosenMethod = paymentMethod ?? PaymentMethodType.cash;
    final isDue = chosenMethod == PaymentMethodType.due;
    final index = _orders.indexWhere((o) => o.id == id);
    final before = index >= 0 ? _orders[index] : null;
    if (before != null) {
      final bill = discountAmount == null
          ? null
          : taxRules.amounts(before.subtotal, discount: discountAmount);
      _orders[index] = before.copyWith(
        bucket: isDue ? BillBucket.hold : BillBucket.settled,
        statusLabel: isDue ? 'Due' : 'Settled',
        paymentMethod: chosenMethod,
        discount: discountAmount,
        tax: bill?.tax,
        serverTotal: bill?.total,
        splitPayments: splitPayments,
      );
      _syncTableLocal(
        tableName: before.tableName,
        tableId: before.tableId,
        status: 'available',
        runningBill: 0.0,
      );
      _lastUpdated = DateTime.now();
      notifyListeners();
    }
    final splits = splitPayments ?? before?.splitPayments ?? const [];
    final name = customerName ?? before?.customerName;
    final phone = customerPhone ?? before?.customerPhone;
    final free = before?.isComplimentary ?? false;
    final key = _api.newRequestKey();
    return _sendOrQueue(
      () => _api.settleBill(
        id: id,
        paymentMethod: chosenMethod,
        discountAmount: discountAmount,
        isComplimentary: free,
        customerName: name,
        customerPhone: phone,
        splitPayments: splits,
        key: key,
      ),
      _PendingMutation(
        type: _MutationType.settleBill,
        targetId: id,
        tableName: before?.tableName,
        paymentMethod: chosenMethod,
        discountAmount: discountAmount,
        isComplimentary: free,
        customerName: name,
        customerPhone: phone,
        splitPayments: splits,
        clientKey: key,
      ),
    );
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

    if (enableLiveSync) {
      try {
        await _api.createHeldOrder(
          tableId: tableId ?? 0,
          guestCount: guestCount,
          items: items,
        );
        _heldCartOrders = await _api.fetchHeldOrders(outletId: selectedOutletId);
        notifyListeners();
      } on ApiException {
        _heldCartOrders =
            _heldCartOrders.where((h) => h.id != localId).toList();
        notifyListeners();
        rethrow; // the cart is still on the screen: nothing is lost
      } on Exception {
        // shortcut: without internet the cart is held on this device only, until the app is closed; queue it if asked
      }
    }
    return held;
  }

  /// A cart on hold with its items; the server's list comes without them.
  Future<HeldCartOrder> loadHeldCart(HeldCartOrder held) async {
    if (held.items.isNotEmpty || held.id.startsWith('HELD-') || !enableLiveSync) {
      return held;
    }
    return _api.fetchHeldOrder(held.id);
  }

  static String errorText(Object e) => _reasonOf(e);

  Future<void> resumeHeldCartOrder(String id) =>
      _changeHeld(id, () => _api.resumeHeldOrder(id));

  Future<void> _changeHeld(String id, Future<void> Function() send) async {
    _stateEpoch++;
    _heldCartOrders = _heldCartOrders.where((h) => h.id != id).toList();
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (!enableLiveSync || id.startsWith('HELD-')) return;
    try {
      await send();
    } on Exception catch (e) {
      _tell(_reasonOf(e), isError: true);
      await syncFromApi(silent: true);
    }
  }

  Future<void> discardHeldCartOrder(String id) =>
      _changeHeld(id, () => _api.discardHeldOrder(id));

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
    if (enableLiveSync && !id.startsWith('HELD-')) {
      try {
        await _api.moveHeldOrder(id, targetTableId: targetTable.id);
      } on Exception catch (e) {
        _tell(_reasonOf(e), isError: true);
        await syncFromApi(silent: true);
      }
    }
  }

  void holdOrder(String id, {String? customerName, String? customerPhone}) {
    id = serverIdOf(id);
    _stateEpoch++;
    final index = _orders.indexWhere((o) => o.id == id);
    final before = index >= 0 ? _orders[index] : null;
    final name = customerName ?? before?.customerName;
    final phone = customerPhone ?? before?.customerPhone;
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

    _sendOrQueue(
      () => _api.settleBill(
        id: id,
        paymentMethod: PaymentMethodType.due,
        customerName: name,
        customerPhone: phone,
      ),
      _PendingMutation(
        type: _MutationType.holdBill,
        targetId: id,
        tableName: before?.tableName,
        customerName: name,
        customerPhone: phone,
      ),
    );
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

    await _sendOrQueue(
      () => _logEvents(orderRef, events),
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

  Future<void> _logEvents(String id, List<OrderAuditEvent> events) async {
    final orderId = int.tryParse(id.replaceFirst('ORD-', ''));
    if (orderId != null) await _api.logOrderEvents(orderId, events);
  }

  /// Saves a changed cart. [kotItems] are its new lines, for every [action]; [previousItems] what the cart was
  /// loaded with. Returns null, or why the server refused.
  Future<String?> updateBillItems(
    String id,
    List<OrderLineItem> updatedItems, {
    List<OrderLineItem>? previousItems,
    List<OrderLineItem> kotItems = const [],
    double? discountAmount,
    List<int>? promotionIds,
    double promotionDiscount = 0,
    bool? isComplimentary,
    bool? isLoyalty,
    String? action,
    List<OrderAuditEvent> auditEvents = const [],
    List<Map<String, dynamic>> splitPayments = const [],
    String? customerName,
    String? customerPhone,
  }) async {
    id = serverIdOf(id);
    _stateEpoch++;
    if (auditEvents.isNotEmpty) {
      _localAuditEvents.insertAll(0, auditEvents);
    }
    final cleanItems = updatedItems.where((i) => i.quantity > 0).toList();
    final cleanKotItems = kotItems.where((i) => i.quantity > 0).toList();
    final disc = (discountAmount ?? 0.0) + promotionDiscount;
    final comp = isComplimentary ?? false;
    final bill = taxRules.amounts(
      taxRules.baseOf(cleanItems.fold<double>(0, (s, i) => s + i.lineTotal)),
      discount: disc,
    );
    final newCount = cleanItems.fold<int>(0, (s, i) => s + i.quantity);
    final kotFlag =
        (action == 'kot' || action == 'kot_print') ? true : null;
    final isNewKotDispatch =
        (action == 'kot' || action == 'kot_print') && cleanKotItems.isNotEmpty;

    final index = _orders.indexWhere((o) => o.id == id);
    final before = index >= 0 ? _orders[index] : null;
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
        subtotal: bill.subtotal,
        discount: discountAmount == null ? prev.discount : disc,
        promotionIds: promotionIds,
        promotionDiscount: discountAmount == null ? null : promotionDiscount,
        tax: comp ? 0.0 : bill.tax,
        serverTotal: bill.total,
        isComplimentary: isComplimentary ?? prev.isComplimentary,
        isLoyalty: isLoyalty ?? prev.isLoyalty,
        customerName: customerName,
        customerPhone: customerPhone,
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
      if (isNewKotDispatch && !(enableLiveSync && isApiConnected)) {
        _enqueueOrSpeakKitchenAlert(
          'New KOT for ${updatedOrder.tableName}',
        );
      }
      if (updatedOrder.orderType == OrderType.dineIn) {
        final hasId = updatedOrder.tableId != null && updatedOrder.tableId! > 0;
        final existingTable = _tables.where(
          (t) => hasId
              ? t.id == updatedOrder.tableId
              : t.name.toLowerCase() == updatedOrder.tableName.toLowerCase(),
        );
        final prevStatus =
            existingTable.isNotEmpty ? existingTable.first.status : null;
        _syncTableLocal(
          tableName: updatedOrder.tableName,
          tableId: updatedOrder.tableId,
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

    if (!enableLiveSync) return null;
    final inQueue = _editQueuedOrder(id, cleanItems, {
      if (discountAmount != null) 'discount_amount': discountAmount,
      if (discountAmount != null) 'promotion_discount': promotionDiscount,
      if (promotionIds != null) 'promotion_ids': promotionIds,
      if (isComplimentary != null) 'is_complimentary': isComplimentary,
      if (splitPayments.isNotEmpty) 'split_payments': splitPayments,
      if (customerName != null) 'customer_name': customerName,
      if (customerPhone != null) 'customer_phone': customerPhone,
    });
    if (inQueue &&
        (cleanItems.isEmpty || (action != 'save_print' && action != 'ebill'))) {
      return null;
    }
    final known = previousItems ?? before?.items ?? const <OrderLineItem>[];
    final splits = splitPayments.isEmpty && (before?.splitPayments ?? const []).isEmpty
        ? null
        : splitPayments;
    final key = _api.newRequestKey();
    final refused = await _sendOrQueue(
      () async {
        await _api.updateBillItems(
          id: id,
          items: cleanItems,
          previousItems: known,
          kotItems: cleanKotItems,
          discountAmount: discountAmount,
          previousDiscount: before?.typedDiscount ?? 0,
          promotionIds: promotionIds,
          isComplimentary: isComplimentary,
          action: action,
          tableId: before?.tableId,
          customerName: customerName ?? before?.customerName,
          customerPhone: customerPhone ?? before?.customerPhone,
          auditEvents: auditEvents,
          splitPayments: splits,
          key: key,
        );
        try {
          await loadOrder(id, tableName: before?.tableName);
        } on Exception {
          // It is saved: the next refresh shows it
        }
      },
      _PendingMutation(
        type: _MutationType.updateBillItems,
        targetId: id,
        tableName: before?.tableName,
        items: cleanItems,
        previousItems: known,
        kotItems: inQueue ? const [] : cleanKotItems,
        discountAmount: discountAmount,
        previousDiscount: before?.typedDiscount ?? 0,
        promotionIds: promotionIds,
        isComplimentary: isComplimentary,
        action: action,
        tableId: before?.tableId,
        customerName: customerName ?? before?.customerName,
        customerPhone: customerPhone ?? before?.customerPhone,
        auditEvents: auditEvents,
        splitPayments: splits,
        clientKey: key,
      ),
    );
    if (refused != null) {
      // Part of the change may be saved: the server's order counts
      try {
        await loadOrder(id, tableName: before?.tableName);
      } on Exception {
        if (index >= 0 && before != null) {
          final at = _orders.indexWhere((o) => o.id == id);
          if (at >= 0) _orders[at] = before;
        }
      }
    }
    return refused;
  }

  /// Changes an order that still waits for the internet; an emptied one is not sent at all.
  bool _editQueuedOrder(
    String id,
    List<OrderLineItem> items,
    Map<String, dynamic> changes,
  ) {
    final at = _pendingMutations.indexWhere(
        (m) => m.type == _MutationType.createOrder && m.localId == id);
    // The first of the queue may be on its way to the server right now
    if (at < 0 || (at == 0 && _flushing)) return false;
    if (items.isEmpty) {
      _pendingMutations.removeWhere((m) => m.localId == id || m.targetId == id);
      _orders.removeWhere((o) => o.id == id);
    } else {
      _pendingMutations[at] = _pendingMutations[at].withChanges({
        ...changes,
        'items': [for (final i in items) i.toJson()],
      });
    }
    _persistOfflineQueue();
    notifyListeners();
    return true;
  }

  /// Loads an order with its items and keeps it; null when the server has no such order.
  Future<OrderRecord?> loadOrder(String id, {String? tableName}) async {
    id = serverIdOf(id);
    if (!enableLiveSync || !_isOnServer(id)) return null;
    final rec = await _api.fetchOrderById(id, tableName: tableName);
    return rec == null ? null : _keepOrder(rec);
  }

  OrderRecord _keepOrder(OrderRecord rec) {
    final idx = _orders.indexWhere(
      (o) =>
          o.id == rec.id ||
          ((rec.orderId ?? 0) > 0 && o.orderId == rec.orderId),
    );
    if (idx < 0) {
      _orders.insert(0, rec);
      notifyListeners();
      return rec;
    }
    // The kitchen display knows the state of the tickets, the paid list how it was paid
    final old = _orders[idx];
    final kept = rec.copyWith(
      kitchenStatus: old.kitchenStatus,
      dailyTokenNumber: old.dailyTokenNumber,
      kotNumber: rec.kotNumber.isEmpty ? old.kotNumber : null,
      kotItems: rec.kotItems.isEmpty ? old.kotItems : null,
      isKotSent: rec.isKotSent || old.isKotSent,
      bucket: old.bucket == BillBucket.settled ? old.bucket : null,
      paymentMethod: old.bucket == BillBucket.settled ? old.paymentMethod : null,
    );
    _orders[idx] = kept;
    notifyListeners();
    return kept;
  }

  void updateKitchenStatus(String id, KitchenStatus nextStatus) {
    final index = _orders.indexWhere((o) => o.id == id);
    final before = index >= 0 ? _orders[index] : null;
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

    // The card stands for the tickets of the order that are in the same state
    final tickets = [
      for (final k in _api.kitchenKots)
        if (k.orderId == before?.orderId && k.status == before?.kitchenStatus)
          k.kotId,
    ];
    if (tickets.isEmpty) return;
    _sendOrQueue(
      () => _sendKitchenStatus(tickets, nextStatus),
      _PendingMutation(
        type: _MutationType.kitchenStatus,
        kotIds: tickets,
        kitchenStatus: nextStatus,
      ),
    );
  }

  Future<void> _sendKitchenStatus(List<int> kotIds, KitchenStatus status) async {
    for (final kotId in kotIds) {
      await _api.updateKitchenStatus(kotId: kotId, status: status);
    }
  }

  /// Adds a table on the server, and its zone when that is new.
  Future<TableOption> _createTable(String zone, String name, int capacity) async {
    int? zoneId;
    if (!_hasCustomApi) {
      int? find() => int.tryParse(_zoneIdByName(zone) ?? '');
      liveZones = await _api.fetchZones(outletId: selectedOutletId);
      zoneId = find();
      if (zoneId == null) {
        await _api.createZoneApi(name: zone);
        liveZones = await _api.fetchZones(outletId: selectedOutletId);
        zoneId = find();
      }
    }
    return _api.createTable(
      zone: zone,
      zoneId: zoneId,
      tableName: name,
      capacity: capacity,
    );
  }

  /// Searches a bill/order by number using `GET /api/v1/orders/search/by-number/{number}` on live.
  /// Returns `{ 'order': Map, 'items': List<Map> }` when found, or null if not found.
  Future<Map<String, dynamic>?> searchOrderByNumber(String orderNumber) async {
    final cleaned = orderNumber.trim();
    if (cleaned.isEmpty) return null;
    if (enableLiveSync) {
      return _api.searchOrderByNumber(cleaned);
    }
    final q = cleaned.toLowerCase();
    final match = _orders.where((o) =>
        o.billNumber.toLowerCase() == q ||
        o.id.toLowerCase() == q ||
        o.id.toLowerCase() == 'ord-$q');
    if (match.isEmpty) return null;
    final o = match.first;
    return {
      'order': {
        'order_id': o.orderId ?? o.id,
        'order_number': o.billNumber.isNotEmpty ? o.billNumber : o.id,
        'status': o.bucket == BillBucket.settled
            ? 'settled'
            : (o.isCancelled ? 'cancelled' : 'open'),
        'order_type': o.orderType.label,
        'table_id': o.tableId,
        'table_name': o.tableName,
        'customer_name': o.customerName,
        'customer_phone': o.customerPhone,
        'subtotal': o.subtotal,
        'tax_amount': o.tax,
        'discount_amount': o.discount,
        'service_charge': 0.0,
        'total': o.total,
        'created_at': o.createdAt.toIso8601String(),
      },
      'items': [
        for (final it in o.items)
          {
            'ItemName': it.name,
            'Price': it.unitPrice,
            'quantity': it.quantity,
            'notes': it.specialInstructions,
          },
      ],
    };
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
        final created = await _createTable(cleanZone, cleanName, capacity);
        await syncFromApi(silent: true);
        unawaited(syncTableQrTokens());
        return created;
      } catch (e) {
        if (!_mayRetry(e)) rethrow;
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
    _push(() => _api.deleteTableApi(tableId));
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
    final at = _tables.indexWhere((t) => t.id == tableId);
    final old = at >= 0 ? _tables[at] : null;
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
        zoneId: t.zoneId,
        capacity: capacity.clamp(1, 50),
        status: status ?? t.status,
        runningBill: t.runningBill,
        activeOrderId: t.activeOrderId,
        elapsedMinutes: t.elapsedMinutes,
      );
    }).toList();
    notifyListeners();
    if (old == null) return;
    // "Ac Hall - Table 1" shows as "Table 1": the part before it stays
    final serverName = old.name.endsWith(old.shortName)
        ? old.name.substring(0, old.name.length - old.shortName.length) + cleanName
        : cleanName;
    _push(() => _api.updateTableApi(
          tableId: tableId,
          tableName: serverName,
          capacity: capacity.clamp(1, 50),
          zoneId: int.tryParse(_zoneIdByName(zone ?? '') ?? ''),
          status: status == old.status ? null : status,
        ));
  }

  /// The running order of a table with its items; null when the table is free. Throws when it cannot be loaded.
  Future<OrderRecord?> fetchLiveTableOrder(TableOption table) async {
    if (!enableLiveSync || !isApiConnected) return null;
    final rec = await _api.fetchTableOrder(table.id, tableName: table.name) ??
        ((table.activeOrderId ?? '').isEmpty
            ? null
            : await _api.fetchOrderById(table.activeOrderId!,
                tableName: table.name));
    return rec == null ? null : _keepOrder(rec);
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
    if (zoneId == null) return;
    // The screen shows zones in capitals: the same name in capitals is not a new name
    final now = liveZones
        .where((z) => '${z['id'] ?? z['zone_id']}' == zoneId)
        .map((z) => '${z['zone_name'] ?? ''}')
        .firstOrNull;
    final name = now != null && now.toLowerCase() == cleanNew.toLowerCase()
        ? now
        : cleanNew;
    _push(() => _api.updateZoneApi(
          zoneId: zoneId,
          name: name,
          description: description,
          isActive: isActive,
        ));
  }

  void deleteZone(String zoneName) {
    final zoneId = _zoneIdByName(zoneName);
    _tables = _tables
        .where((t) =>
            (t.zone.isEmpty ? 'Main Hall' : t.zone).toLowerCase() !=
            zoneName.toLowerCase())
        .toList();
    notifyListeners();
    if (zoneId != null) _push(() => _api.deleteZoneApi(zoneId));
  }

  Future<void> setGoogleReviewUrl(String url) async {
    googleReviewUrl = url.trim();
    _changeRestaurant({'google_review_url': googleReviewUrl});
    notifyListeners();
    await PrefsStorage.setString('google_review_url', googleReviewUrl);
  }

  Future<void> _saveBogoOffers() async {
    final encoded = jsonEncode(_bogoOffers.map((e) => e.toJson()).toList());
    await PrefsStorage.setString('bogo_offers_json', encoded);
  }

  /// True when it was saved; a refusal is shown.
  Future<bool> upsertBogoOffer(BogoOfferRule rule) async {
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
    return _push(() => _api.upsertBogoOffer(rule));
  }

  Future<bool> deleteBogoOffer(String id) async {
    _bogoOffers = _bogoOffers.where((r) => r.id != id).toList();
    notifyListeners();
    await _saveBogoOffers();
    return _push(() => _api.deleteBogoOffer(id));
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
    if (enableLiveSync) {
      try {
        return await _api.fetchAllMenuItems(outletId: selectedOutletId);
      } on Exception catch (e) {
        _tell(_reasonOf(e), isError: true);
      }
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
    if (enableLiveSync) {
      await _api.createMenuItem(
        name: name,
        price: price,
        category: category,
        isVeg: isVeg,
        isAvailable: isAvailable,
        costPrice: costPrice,
        prepTime: prepTime,
        itemCode: itemCode,
        pricingMode: pricingMode,
        description: description,
        isFavorite: isFavorite,
        displayOrder: displayOrder,
        variants: variants,
        addonIds: addonIds,
      );
      await syncFromApi(silent: true, forceFullCatalog: true);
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
    if (enableLiveSync) {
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
        pricingMode: pricingMode,
        description: description,
        isFavorite: isFavorite,
        displayOrder: displayOrder,
        variants: variants,
        addonIds: addonIds,
      );
      await syncFromApi(silent: true, forceFullCatalog: true);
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

  /// Saves new sizes of several dishes; the menu is loaded once at the end.
  Future<void> setSizesAdmin(Map<int, List<MenuVariantOption>> sizes) async {
    if (!enableLiveSync) {
      for (final e in sizes.entries) {
        await updateMenuItemAdmin(id: e.key, variants: e.value);
      }
      return;
    }
    try {
      for (final e in sizes.entries) {
        await _api.updateMenuItem(id: e.key, variants: e.value);
      }
    } finally {
      await syncFromApi(silent: true, forceFullCatalog: true);
    }
  }

  Future<void> deleteMenuItemAdmin(int id) async {
    if (enableLiveSync) {
      await _api.deleteMenuItem(id);
      await syncFromApi(silent: true, forceFullCatalog: true);
      return;
    }
    _menuItems = menuItems.where((m) => m.id != id).toList();
    notifyListeners();
  }

  Future<List<MenuAddonOption>> fetchMenuAddonsAdmin() async {
    if (!enableLiveSync) return _menuAddons;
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
    if (!enableLiveSync) return;
    await _api.upsertMenuAddon(
      id: id,
      name: name,
      price: price,
      cost: cost,
    );
  }

  Future<void> deleteMenuAddonAdmin(String id) async {
    if (!enableLiveSync) return;
    await _api.deleteMenuAddon(id);
  }

  final Map<int, List<MenuAddonOption>> _itemAddons = {};

  /// Add-ons that can go on a dish. The menu only brings them for dishes without sizes; the others are asked once.
  Future<List<MenuAddonOption>> addonsOf(MenuItemOption item) async {
    if (!enableLiveSync) {
      return [
        for (final a in _menuAddons)
          if (item.addonIds.contains(a.id)) a,
      ];
    }
    if (item.id <= 0 || item.variants.isEmpty) return item.addons;
    return _itemAddons[item.id] ??= await _api.fetchItemAddons(item.id);
  }

  Future<void> createMenuCategoryAdmin(String name) async {
    if (!enableLiveSync) return;
    await _api.createMenuCategory(name);
    await syncFromApi(silent: true, forceFullCatalog: true);
  }

  Future<void> bulkAssignSizesAdmin({
    required List<int> itemIds,
    required List<MenuVariantOption> variants,
  }) async {
    if (enableLiveSync) {
      await _api.bulkAssignSizes(itemIds: itemIds, variants: variants);
      await syncFromApi(silent: true, forceFullCatalog: true);
      return;
    }
    _menuItems = menuItems
        .map((m) => itemIds.contains(m.id) ? m.copyWith(variants: variants) : m)
        .toList();
    notifyListeners();
  }

  /// Turns dishes into the sizes of the first one ([sizeNames]: item id -> size name).
  Future<void> mergeIntoSizesAdmin(
    String baseName,
    Map<int, String> sizeNames,
  ) async {
    if (!enableLiveSync) {
      final variants = [
        for (final m in menuItems)
          if (sizeNames[m.id] case final name?)
            MenuVariantOption(
              id: name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_'),
              name: name,
              price: m.price,
            ),
      ];
      await updateMenuItemAdmin(
          id: sizeNames.keys.first, name: baseName, variants: variants);
      for (final id in sizeNames.keys.skip(1)) {
        await deleteMenuItemAdmin(id);
      }
      return;
    }
    await _api.mergeIntoSizes(baseName: baseName, sizeNames: sizeNames);
    await syncFromApi(silent: true, forceFullCatalog: true);
  }

  Future<void> mergeTablesAdmin(
    List<int> sourceTableIds,
    int targetTableId,
  ) async {
    if (enableLiveSync) {
      await _api.mergeTables(
        outletId: selectedOutletId,
        sourceTableIds: sourceTableIds,
        targetTableId: targetTableId,
      );
      await syncFromApi(silent: true);
    }
    notifyListeners();
  }

  Future<void> shiftTableAdmin(int sourceTableId, int targetTableId) async {
    if (enableLiveSync) {
      await _api.shiftTable(
        outletId: selectedOutletId,
        sourceTableId: sourceTableId,
        targetTableId: targetTableId,
      );
      await syncFromApi(silent: true);
    }
    notifyListeners();
  }

  Future<int> importMenuItemsAdmin(List<Map<String, dynamic>> items) async {
    if (!enableLiveSync) return 0;
    try {
      return await _api.importMenuItems(items);
    } finally {
      await syncFromApi(silent: true, forceFullCatalog: true);
    }
  }

  Future<List<Map<String, dynamic>>> fetchStaffAdmin() async {
    if (enableLiveSync) {
      try {
        return await _api.fetchStaff(outletId: selectedOutletId);
      } on Exception catch (e) {
        _tell(_reasonOf(e), isError: true);
        return const [];
      }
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

  /// Adds a staff member and returns the code for their first login ('' without a server).
  Future<String> createStaffAdmin({
    required String name,
    required String role,
    String phone = '',
  }) async {
    if (!enableLiveSync) return '';
    final roles = await _api.fetchRoles(outletId: selectedOutletId);
    _useServerRoles(roles);
    final roleId = roles
        .where((r) => r.name.toLowerCase() == role.toLowerCase())
        .map((r) => _serverRoleId(r.id))
        .firstOrNull;
    if (roleId == null) {
      throw ApiException(400, 'There is no role "$role" yet. Make it under Roles & Permissions.');
    }
    return _api.createStaff(name: name, phone: phone, roleId: roleId);
  }

  Future<void> updateStaffAdmin(int id, {required String status}) async {
    if (!enableLiveSync) return;
    await (status == 'active' ? _api.enableStaff('$id') : _api.disableStaff('$id'));
  }

  Future<List<Map<String, dynamic>>> fetchBanquetsAdmin() async {
    if (enableLiveSync) {
      try {
        return await _api.fetchBanquets(outletId: selectedOutletId);
      } on Exception catch (e) {
        _tell(_reasonOf(e), isError: true);
      }
    }
    return const [];
  }

  /// Books an event. Returns why the advance could not be recorded, or null when all is saved.
  Future<String?> createBanquetAdmin({
    required String customerName,
    String phone = '',
    required String eventDate,
    required String eventTime,
    String eventTitle = '',
    required String hallName,
    int guestCount = 50,
    double packageAmount = 0,
    double advancePaid = 0,
    String email = '',
    String notes = '',
  }) async {
    if (!enableLiveSync) return null;
    return _api.createBanquet(
      outletId: selectedOutletId,
      customerName: customerName,
      phone: phone,
      eventDate: eventDate,
      eventTime: eventTime,
      eventTitle: eventTitle,
      hallName: hallName,
      guestCount: guestCount,
      packageAmount: packageAmount,
      advancePaid: advancePaid,
      email: email,
      notes: notes,
    );
  }

  Future<void> updateBanquetStatusAdmin(String id, String status) async {
    if (enableLiveSync) {
      await _api.updateBanquetStatus(id, status);
    }
  }

  Future<List<Map<String, dynamic>>> fetchBanquetPaymentsAdmin(
          String id) async =>
      enableLiveSync
          ? [
              for (final p in (await _api.fetchBanquet(id))['payments'] as List? ?? const [])
                Map<String, dynamic>.from(p as Map),
            ]
          : const [];

  Future<void> recordBanquetPaymentAdmin({
    required String id,
    required String paymentStage,
    required double amountPaid,
    required String paymentDate,
    required String paymentMethod,
    String? referenceId,
    String? notes,
  }) async {
    if (enableLiveSync) {
      await _api.recordBanquetPayment(
        id: id,
        paymentStage: paymentStage,
        amountPaid: amountPaid,
        paymentDate: paymentDate,
        paymentMethod: paymentMethod,
        referenceId: referenceId,
        notes: notes,
      );
    }
  }

  Future<void> cancelBanquetBookingAdmin({
    required String id,
    required String cancellationReason,
    required double cancellationFee,
    required double refundAmount,
    required String refundMode,
    String? refundMethod,
  }) async {
    if (enableLiveSync) {
      await _api.cancelBanquetBooking(
        id: id,
        cancellationReason: cancellationReason,
        cancellationFee: cancellationFee,
        refundAmount: refundAmount,
        refundMode: refundMode,
        refundMethod: refundMethod,
      );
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
          orderRef: billId,
          phone: phone,
          customerName: customerName,
        );
      } on Exception catch (e) {
        return {'sent_via_api': false, 'message': _reasonOf(e)};
      }
    }
    return {'ok': false, 'sent_via_api': false, 'whatsapp_configured': false};
  }

  /// A correction of a paid bill. Not queued without internet: it has to be seen that it worked.
  Future<String?> _correctBill(
    String id,
    OrderRecord Function(OrderRecord) local,
    Future<void> Function(int billId, OrderRecord order) send,
  ) async {
    _stateEpoch++;
    final index = _orders.indexWhere((o) => o.id == id);
    if (index < 0) return 'This bill is not in the list any more';
    final before = _orders[index];
    _orders[index] = local(before);
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (!enableLiveSync) return null;
    String? refused;
    try {
      final billId = before.billId;
      if (billId == null) {
        throw const ApiException(400, 'This bill is not on the server yet');
      }
      await send(billId, before);
    } on Exception catch (e) {
      refused = _reasonOf(e);
      final at = _orders.indexWhere((o) => o.id == id);
      if (at >= 0) _orders[at] = before;
      notifyListeners();
    }
    await syncFromApi(silent: true);
    return refused;
  }

  /// Corrects how a paid bill was paid. Returns null, or why it was refused.
  Future<String?> updateSettledPaymentMethod(
    String id,
    PaymentMethodType newMethod, {
    String? serverCode,
  }) =>
      _correctBill(
        id,
        (o) => o.copyWith(paymentMethod: newMethod),
        (billId, _) => _api.changePaymentMethod(billId, serverCode ?? newMethod.name),
      );

  Future<String?> updateSettledDiscount(String id, double rupees) =>
      _correctBill(
        id,
        (o) {
          final off = rupees + o.promotionDiscount;
          final bill = taxRules.amounts(o.subtotal, discount: off);
          return o.copyWith(
            discount: off,
            tax: bill.tax,
            serverTotal: bill.total,
          );
        },
        (billId, _) => _api.changeBillDiscount(billId, rupees),
      );

  Future<String?> refundOrder(
    String id, {
    String reason = 'Customer refund',
  }) {
    final target = _orders.where((o) => o.id == id).firstOrNull;
    if (target != null) {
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
    }
    return _correctBill(
      id,
      (o) => o.copyWith(
        isCancelled: true,
        statusLabel: 'Refunded',
        kitchenStatus: KitchenStatus.completed,
      ),
      (billId, order) => _api.refundBill(billId, order.total, reason),
    );
  }

  /// Saves a new order. Throws an ApiException when the server refuses it; without internet it is kept and sent later.
  Future<OrderRecord> placeOrder({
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
    // The same key in the queue: when only the answer got lost, the server does not make the order twice
    final key = _api.newRequestKey();
    if (enableLiveSync && isApiConnected) {
      try {
        final created = await _api.createOrder(
          outletId: selectedOutletId,
          tableName: tableName,
          tableId: tableId,
          customerName: customerName,
          customerPhone: customerPhone,
          customerAddress: customerAddress,
          orderType: orderType,
          items: items,
          discountAmount: discountAmount,
          promotionIds: promotionIds,
          promotionDiscount: promotionDiscount,
          isComplimentary: isComplimentary,
          guestCount: guestCount,
          action: action,
          paymentMethod: paymentMethod,
          splitPayments: splitPayments,
          key: key,
        );
        final warning = _api.lastWarning;
        _api.lastWarning = null;
        final kept = _keepOrder(created);
        await syncFromApi(silent: true);
        if (warning != null) _tell(warning, isError: true);
        return _orders.firstWhere((o) => o.id == kept.id, orElse: () => kept);
      } catch (e) {
        if (!_mayRetry(e)) rethrow;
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
      discount: discountAmount + promotionDiscount,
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
          customerAddress: customerAddress,
          orderType: orderType,
          items: items,
          discountAmount: discountAmount,
          promotionIds: promotionIds,
          promotionDiscount: promotionDiscount,
          isComplimentary: isComplimentary,
          guestCount: guestCount,
          action: action,
          paymentMethod: paymentMethod,
          splitPayments: splitPayments,
          clientKey: key,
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
    // A used number would lead to the order that had it before (see serverIdOf)
    final id = useLocalPrefix
        ? 'LOCAL-${DateTime.now().microsecondsSinceEpoch}'
        : 'ORD-$seq';
    final bill = taxRules.amounts(taxRules.baseOf(subtotal), discount: discount);
    final created = OrderRecord(
      id: id,
      billNumber: 'LR-$seq',
      tableName: tableName,
      customerName: customerName,
      customerPhone: customerPhone,
      orderType: orderType,
      bucket: bucket,
      statusLabel: statusLabel,
      paymentMethod: paymentMethod,
      itemsCount: itemsCount,
      subtotal: bill.subtotal,
      discount: discount,
      tax: isComplimentary ? 0.0 : bill.tax,
      serverTotal: bill.total,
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
    _restaurantTimer?.cancel();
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
    this.guestCount,
    this.action,
    this.auditEvents,
    this.customerAddress,
    this.previousItems,
    this.previousDiscount,
    this.splitPayments,
    this.kotIds,
    this.promotionIds,
    this.promotionDiscount,
    this.clientKey,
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
  final int? guestCount;
  final String? action;
  final List<OrderAuditEvent>? auditEvents;
  final String? customerAddress;
  final List<OrderLineItem>? previousItems;
  final double? previousDiscount;
  final List<Map<String, dynamic>>? splitPayments;
  final List<int>? kotIds;
  final List<int>? promotionIds;
  final double? promotionDiscount;

  /// Sent with every try, so the server does the change once
  final String? clientKey;

  _PendingMutation withChanges(Map<String, dynamic> changes) =>
      fromJson({...toJson(), ...changes})!;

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
        if (guestCount != null) 'guest_count': guestCount,
        if (action != null) 'action': action,
        if (customerAddress != null) 'customer_address': customerAddress,
        if (previousItems != null)
          'previous_items': previousItems!.map((i) => i.toJson()).toList(),
        if (previousDiscount != null) 'previous_discount': previousDiscount,
        if (splitPayments != null) 'split_payments': splitPayments,
        if (kotIds != null) 'kot_ids': kotIds,
        if (promotionIds != null) 'promotion_ids': promotionIds,
        if (promotionDiscount != null) 'promotion_discount': promotionDiscount,
        if (clientKey != null) 'client_key': clientKey,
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
    final rawPrevious = json['previous_items'] as List<dynamic>?;
    final rawSplits = json['split_payments'] as List<dynamic>?;
    final rawKots = json['kot_ids'] as List<dynamic>?;
    final rawOffers = json['promotion_ids'] as List<dynamic>?;

    return _PendingMutation(
      type: matched.first,
      localId: json['local_id']?.toString(),
      targetId: json['target_id']?.toString(),
      outletId: intOrNull(json['outlet_id']),
      tableZone: json['table_zone']?.toString(),
      tableName: json['table_name']?.toString(),
      tableId: intOrNull(json['table_id']),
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
      discountAmount: doubleOrNull(json['discount_amount']),
      isComplimentary: json['is_complimentary'] as bool?,
      guestCount: intOrNull(json['guest_count']),
      action: json['action']?.toString(),
      customerAddress: json['customer_address']?.toString(),
      previousItems: rawPrevious
          ?.whereType<Map<String, dynamic>>()
          .map(OrderLineItem.fromJson)
          .toList(),
      previousDiscount: doubleOrNull(json['previous_discount']),
      splitPayments: rawSplits?.whereType<Map<String, dynamic>>().toList(),
      kotIds: rawKots?.map(intOrNull).nonNulls.toList(),
      promotionIds: rawOffers?.map(intOrNull).nonNulls.toList(),
      promotionDiscount: doubleOrNull(json['promotion_discount']),
      clientKey: json['client_key']?.toString(),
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

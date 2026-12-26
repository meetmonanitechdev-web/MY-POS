import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../api/live_restro_api.dart';
import '../api/server_discovery.dart';
import '../data/mock_data.dart';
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
        _orders = List<OrderRecord>.from(MockData.initialOrders()),
        _pendingQrOrders = List<QrOrder>.from(MockData.initialQrOrders()),
        _lastUpdated = DateTime.now() {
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
  String currentUserName = 'Meet Monani';
  String currentUserRole = 'Owner';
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

  DashboardSnapshot? _liveDashboard;
  List<OutletOption> _outlets = const [];
  List<MenuItemOption> _menuItems = _fallbackMenu;
  List<MenuAddonOption> _menuAddons = const [];
  List<MenuAddonOption> get menuAddons => _menuAddons;
  List<TableOption> _tables = fallbackTables;
  List<OrderRecord> _orders;
  List<QrOrder> _pendingQrOrders;
  List<HeldCartOrder> _heldCartOrders = const [];
  List<BogoOfferRule> _bogoOffers = const [];

  int get pendingSyncCount => _pendingMutations.length;

  String get apiBaseUrl => _api.baseUrl;
  DateTime get lastUpdated => _lastUpdated;
  DashboardSnapshot? get liveDashboard => _liveDashboard;
  List<OutletOption> get outlets => _outlets;
  List<MenuItemOption> get menuItems =>
      _menuItems.isEmpty ? _fallbackMenu : _menuItems;
  List<TableOption> get tables => _tables;
  List<OrderRecord> get allOrders => List.unmodifiable(_orders);
  List<QrOrder> get pendingQrOrders => List.unmodifiable(_pendingQrOrders);
  List<BogoOfferRule> get bogoOffers => List.unmodifiable(_bogoOffers);
  List<HeldCartOrder> get heldCartOrders => List.unmodifiable(_heldCartOrders);

  FloorStats get floorStats =>
      _liveDashboard?.floorStats ?? MockData.floorStats;

  String customRestaurantName = '';
  String restaurantAddress = '';
  String restaurantPhone = '';
  String restaurantGstin = '';
  String restaurantFssai = '';
  String restaurantTagline = '';
  String restaurantFooter = 'Thank You! Visit Again!';
  String paymentQrBase64 = '';
  String paymentQrEscPosBase64 = '';

  String get activeRestaurantName =>
      customRestaurantName.trim().isNotEmpty
          ? customRestaurantName.trim()
          : (_liveDashboard?.restaurantName ?? 'LiveRestro');

  bool get hasDashboardSubFilters =>
      dashboardPreset == 'Custom' ||
      dashboardPreset == 'Last 30 Days' ||
      dashboardOrderType != null ||
      dashboardPaymentMethod != null;

  (DateTime, DateTime) get effectiveDashboardRange {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);
    switch (dashboardPreset) {
      case 'This Week':
        final weekStart = todayStart.subtract(const Duration(days: 6));
        return (weekStart, todayEnd);
      case 'This Month':
        return (DateTime(now.year, now.month, 1), todayEnd);
      case 'Last 30 Days':
        return (todayStart.subtract(const Duration(days: 29)), todayEnd);
      case 'Custom':
        final f = dashboardFromDate ?? todayStart;
        final t = dashboardToDate ?? todayStart;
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
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dt.year, dt.month, dt.day);
    switch (selectedDateFilter) {
      case 'Yesterday':
        return d == today.subtract(const Duration(days: 1));
      case 'Last 7 Days':
        return !d.isBefore(today.subtract(const Duration(days: 6)));
      case 'This Month':
        return d.year == today.year && d.month == today.month;
      case 'All Time':
        return true;
      default:
        return d == today;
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

  Future<void> syncFromApi({bool silent = false}) async {
    if (isSyncing) {
      _resyncQueued = true;
      return;
    }
    isSyncing = true;
    final startEpoch = _stateEpoch;
    if (!silent) notifyListeners();

    try {
      await _flushPendingMutations();

      final (rangeFrom, rangeTo) = effectiveDashboardRange;
      String fmtIsoDate(DateTime d) =>
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      String fmtHm(int mins) =>
          '${(mins ~/ 60).toString().padLeft(2, '0')}:${(mins % 60).toString().padLeft(2, '0')}';
      final results = await Future.wait([
        _api.fetchDashboard(
          outletId: selectedOutletId,
          filter: selectedDateFilter,
          startDate: fmtIsoDate(rangeFrom),
          endDate: fmtIsoDate(rangeTo),
          fromTime:
              dashboardPreset == 'Custom' ? fmtHm(dashboardFromMinutes) : null,
          toTime:
              dashboardPreset == 'Custom' ? fmtHm(dashboardToMinutes) : null,
          orderType: dashboardOrderType?.name,
          paymentMethod: dashboardPaymentMethod?.name,
        ),
        _api.fetchOrders(outletId: selectedOutletId),
        _api.fetchMenu(outletId: selectedOutletId),
        _api.fetchTables(outletId: selectedOutletId),
        _api.fetchQrOrders(outletId: selectedOutletId),
        _api.fetchOutlets(),
        _api
            .fetchHeldOrders(outletId: selectedOutletId)
            .catchError((_) => _heldCartOrders),
        _api
            .fetchBogoOffers(outletId: selectedOutletId)
            .catchError((_) => _bogoOffers),
      ]);
      if (_disposed) return;
      if (_stateEpoch != startEpoch) {
        // Local mutations happened while sync was in-flight; discard stale snapshot & resync.
        _resyncQueued = true;
        return;
      }

      final dash = results[0] as DashboardSnapshot;
      _liveDashboard = dash;
      isOnline = dash.isOnline;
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
      _orders = fetchedOrders;
      final fetchedMenu = results[2] as List<MenuItemOption>;
      _menuItems = fetchedMenu.isNotEmpty ? fetchedMenu : _fallbackMenu;
      _tables = results[3] as List<TableOption>;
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

  Future<void> _flushPendingMutations() async {
    while (_pendingMutations.isNotEmpty) {
      final m = _pendingMutations.first;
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
    }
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
      ]);
      if (_disposed) return;

      final savedUrl = prefs[0];
      if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        _api.baseUrl = ServerDiscovery.normalizeBaseUrl(savedUrl);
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

    if (!isApiConnected && _enableAutoDiscovery) {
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

  bool get hasActiveKitchenNewOrders => _orders.any(
        (o) =>
            !o.isCancelled &&
            o.bucket != BillBucket.hold &&
            o.kitchenStatus == KitchenStatus.newOrder,
      );

  void _enqueueOrSpeakKitchenAlert(String message) {
    if (!soundEnabled || !hasActiveKitchenNewOrders) return;
    if (isKitchenSectionActive) {
      _pendingKitchenAnnouncements.clear();
      unawaited(VoiceAnnouncer.speak(message));
    } else {
      if (_pendingKitchenAnnouncements.length > 5) {
        _pendingKitchenAnnouncements.removeAt(0);
      }
      _pendingKitchenAnnouncements.add(message);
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
      final latest = _pendingKitchenAnnouncements.last;
      _pendingKitchenAnnouncements.clear();
      unawaited(VoiceAnnouncer.speak(latest));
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
        currentUserRole = (user['role'] ?? 'Owner').toString();
        final outletId = (user['outlet_id'] as num?)?.toInt();
        if (outletId != null && outletId > 0) {
          selectedOutletId = outletId;
        }
        isAuthenticated = true;
        _lastSeenRevision = 0;
        _seededKnownOrders = false;
        _knownOrderIds.clear();
        _pendingKitchenAnnouncements.clear();
        notifyListeners();
        await _api.syncServerManifest();
        await syncFromApi();
        startLiveStream();
        return null;
      } catch (e) {
        final msg = e.toString().replaceFirst('Exception: ', '');
        final low = msg.toLowerCase();
        // Only fall back offline if server itself is unreachable
        final isAuthReject = low.contains('invalid') ||
            low.contains('incorrect') ||
            low.contains('unauthorized') ||
            low.contains('http 401') ||
            low.contains('http 403');
        if (!isAuthReject) {
          if (cleanPin == '1234' || cleanPin == '1111') {
            currentUserName = cleanId;
            currentUserRole = 'Offline Staff';
            isAuthenticated = true;
            notifyListeners();
            return null;
          }
        }
        return msg;
      }
    }

    // Offline / unit-test mode
    if (cleanPin == '1234' || cleanPin == '1111') {
      currentUserName = cleanId;
      currentUserRole = 'Owner';
      isAuthenticated = true;
      notifyListeners();
      return null;
    }
    return 'Incorrect PIN';
  }

  void demoLogin({
    String name = 'bhavya dubal',
    String role = 'Owner',
    int outletId = 79,
  }) {
    currentUserName = name;
    currentUserRole = role;
    selectedOutletId = outletId;
    isAuthenticated = true;
    notifyListeners();
    if (enableLiveSync) {
      syncFromApi();
      startLiveStream();
    }
  }

  void refreshData() {
    _lastUpdated = DateTime.now();
    notifyListeners();
    if (enableLiveSync) {
      syncFromApi();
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
    }

    if (enableLiveSync) {
      if (isApiConnected && !_localToServerId.containsKey(id) && !id.startsWith('LOCAL-')) {
        _api
            .settleBill(id: id, paymentMethod: chosenMethod)
            .then((_) => syncFromApi(silent: true))
            .catchError((_) {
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
            auditEvents: auditEvents,
          );
          await syncFromApi(silent: true);
          return;
        } catch (_) {
          // Queue offline below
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
        _api
            .updateKitchenStatus(id: id, status: nextStatus)
            .then((_) => syncFromApi(silent: true))
            .catchError((_) {
          _enqueueMutation(
            _PendingMutation(
              type: _MutationType.kitchenStatus,
              targetId: id,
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
    await _flushPendingMutations();
    await syncFromApi();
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
      await _api.mergeTables(
        sourceTableIds: sourceTableIds,
        targetTableId: targetTableId,
      );
      await syncFromApi(silent: true);
      return;
    }
    notifyListeners();
  }

  Future<void> shiftTableAdmin(int sourceTableId, int targetTableId) async {
    if (isApiConnected) {
      await _api.shiftTable(
        sourceTableId: sourceTableId,
        targetTableId: targetTableId,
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
        return created;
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

    return localOrder;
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

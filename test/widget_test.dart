import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:live_restro/core/api/live_restro_api.dart';
import 'package:live_restro/core/api/server_discovery.dart';
import 'package:live_restro/core/data/mock_data.dart';
import 'package:live_restro/core/printing/escpos_builder.dart';
import 'package:live_restro/core/printing/receipt_printer.dart';
import 'package:live_restro/core/qr/qr_encoder.dart';
import 'package:live_restro/core/state/app_state.dart';
import 'package:live_restro/core/widgets/edit_bill_sheet.dart';
import 'package:live_restro/features/admin/access_management_dialog.dart';
import 'package:live_restro/features/admin/admin_operations_pages.dart';
import 'package:live_restro/features/admin/admin_screens.dart';
import 'package:live_restro/main.dart';

void main() {
  testWidgets(
      'All LiveRestro components work cleanly on 360px phone without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final state = AppState(enableLiveSync: false);
    addTearDown(state.dispose);

    await tester.pumpWidget(LiveRestroApp(appState: state));
    await tester.pumpAndSettle();

    // 1. Dashboard Header, Privacy Eye & Date Filter (no Search/Online pill in top bar)
    expect(find.bySemanticsLabel('LiveRestro'), findsOneWidget);
    expect(find.text('Welcome back, Meet Monani'), findsOneWidget);
    expect(find.byTooltip('Search'), findsNothing);
    expect(find.text('Online'), findsNothing);

    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    expect(find.textContaining('₹••••'), findsWidgets);
    await tester.tap(find.byTooltip('Show amounts'));
    await tester.pumpAndSettle();

    // Switch Date Filter
    await tester.tap(find.text("Today's Overview").first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 7 Days').last);
    await tester.pumpAndSettle();

    // Switch Dashboard Tabs: Sales Metrics (1st) -> Payment Methods (2nd) -> Floor Status (3rd)
    expect(find.text('Total Revenue'), findsOneWidget);

    await tester.tap(find.text('Payment Methods'));
    await tester.pumpAndSettle();
    expect(find.text('UPI / QR'), findsOneWidget);

    await tester.tap(find.text('Floor Status'));
    await tester.pumpAndSettle();
    expect(find.text('Available Tables'), findsOneWidget);

    // 2. Pending Orders (QR) Dialog -> Accept one QR order
    await tester.tap(find.byTooltip('Pending Orders (QR)'));
    await tester.pumpAndSettle();
    expect(find.text('Pending Orders (QR)'), findsOneWidget);
    await tester.tap(find.text('Accept').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // 3. New Order -> Table View -> Pickup with Customer Details & KOT submit
    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsOneWidget);
    expect(find.text('Payment'), findsNothing);
    await tester.tap(find.text('Pickup').first);
    await tester.pumpAndSettle();
    expect(find.text('Customer Name'), findsOneWidget);
    expect(find.text('Phone Number *'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Customer Name'),
      'Meet Test',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Phone Number *'),
      '9999988888',
    );

    // Add 1x Paneer Tikka & verify Pickup enables Save & Print / EBill + payment selector
    await tester.tap(find.text('Paneer Tikka').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();
    expect(find.text('SELECT PAYMENT METHOD'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'KOT').last).onPressed,
      isNull,
    );
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Hold').last).onPressed,
      isNull,
    );
    await tester.tap(find.text('Due').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save & Print').last);
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsOneWidget);

    // 5. Bills screen -> tap newly placed order, settle with Card
    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Meet Test'), findsOneWidget);

    await tester.tap(find.textContaining('Meet Test'));
    await tester.pumpAndSettle();
    expect(find.text('9999988888'), findsOneWidget);
    expect(find.text('Paneer Tikka'), findsOneWidget);

    await tester.tap(find.text('Settle Bill'));
    await tester.pumpAndSettle();
    expect(find.text('Select Payment Mode'), findsOneWidget);
    await tester.tap(find.text('Card'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Confirm'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settled'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Meet Test'), findsOneWidget);
    expect(find.textContaining('Card'), findsWidgets);

    await tester.tap(find.text('Hold'));
    await tester.pumpAndSettle();

    // 6. Kitchen Display -> tap a ticket opens OrderDetailSheet
    await tester.tap(find.text('Kitchen'));
    await tester.pumpAndSettle();
    expect(find.text('Kitchen Display'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('KOT-1044'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('KOT-1044'));
    await tester.pumpAndSettle();
    expect(find.textContaining('6 qty'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    // 7. Admin -> Access Management PIN Gate -> Admin Mode (Dashboard, Role, Staff, Reports & Analysis, Setting) -> POS
    await tester.tap(find.text('Admin'));
    await tester.pumpAndSettle();
    expect(find.text('Access Management'), findsOneWidget);
    for (final d in ['1', '2', '3', '4']) {
      await tester.tap(find.text(d).last);
      await tester.pump();
    }
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();
    expect(find.text('Role'), findsOneWidget);
    expect(find.text('Staff'), findsOneWidget);
    expect(find.text('Reports & Analysis'), findsOneWidget);
    expect(find.text('Setting'), findsOneWidget);
    await tester.tap(find.text('Setting'));
    await tester.pumpAndSettle();
    expect(find.text('Outlet / Restaurant Details (Shown on Bills)'), findsOneWidget);
    await tester.tap(find.text('POS'));
    await tester.pumpAndSettle();

    // 8. Drawer: toggle Online OFF, Customer Details (Pickup) OFF, Font Size, Order Details
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Customer Details (Pickup)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_circle_outline).last);
    await tester.pumpAndSettle();
    expect(find.text('105%'), findsOneWidget);

    await tester.tap(find.text('Order Details'));
    await tester.pumpAndSettle();
    expect(find.text('Order Details'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('LR-1041'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('LR-1041'));
    await tester.pumpAndSettle();
    expect(find.textContaining('5 qty'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(state.isOnline, isFalse);
    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pickup').first);
    await tester.pumpAndSettle();
    expect(find.text('Customer Name'), findsNothing);
  });

  testWidgets('Dashboard renders live API revenue, floor stats, and menu',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/v1/admin/dashboard/today-summary') {
        return http.Response(
          jsonEncode({
            'outlet_id': 79,
            'restaurant_name': 'bhavya',
            'is_online': true,
            'floor_status': {
              'total_tables': 21,
              'available_tables': 14,
              'bill_requested': 1,
              'expecting_vacant': 1,
              'occupied_tables': 6,
              'occupancy_rate': 29,
              'hold_tables': 0,
              'reserved_tables': 0,
            },
            'sales_metrics': {
              'total_revenue': 11655.0,
              'total_orders': 16,
              'dine_in_revenue': 11655.0,
              'dine_in_orders': 16,
              'pickup_revenue': 0.0,
              'pickup_orders': 0,
              'delivery_revenue': 0.0,
              'delivery_orders': 0,
              'total_discount': 0.0,
              'complimentary_orders': 0,
              'complimentary_waived': 0.0,
              'cancelled_orders': 0,
              'cancelled_amount': 0.0,
              'due_revenue': 1522.5,
              'due_orders': 1,
              'total_tax': 555.0,
            },
            'payment_methods': {
              'cash': {'amount': 10132.5, 'count': 9},
              'upi': {'amount': 0.0, 'count': 0},
              'card': {'amount': 0.0, 'count': 0},
              'online': {'amount': 0.0, 'count': 0},
              'due': {'amount': 1522.5, 'count': 1},
            },
            'daily_trend': [
              {'label': '5 AM', 'revenue': 9660.0, 'orders': 15},
              {'label': '10 AM', 'revenue': 1995.0, 'orders': 1},
            ],
          }),
          200,
        );
      }
      if (path == '/api/v1/orders') {
        return http.Response(jsonEncode({'all_buckets': true, 'orders': []}), 200);
      }
      if (path == '/api/v1/menu/items') {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 351,
                'name': 'Pizza Margherita',
                'price': 200.0,
                'is_veg': true,
                'category': 'Pizza',
              }
            ],
          }),
          200,
        );
      }
      if (path == '/api/v1/menu/categories') {
        return http.Response(jsonEncode({'categories': []}), 200);
      }
      if (path == '/api/v1/tables') {
        return http.Response(
          jsonEncode({
            'tables': [
              {
                'id': 12547,
                'name': 'Ac hall - Table 1',
                'capacity': 4,
                'status': 'available',
              }
            ],
          }),
          200,
        );
      }
      if (path == '/api/v1/zones') {
        return http.Response(jsonEncode({'zones': []}), 200);
      }
      if (path == '/api/v1/orders/qr/pending') {
        return http.Response(jsonEncode({'qr_orders': []}), 200);
      }
      if (path == '/api/v1/auth/outlets') {
        return http.Response(
          jsonEncode({
            'outlets': [
              {'id': 79, 'name': 'bhavya', 'bill_count': 84, 'table_count': 21},
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    });

    final api = LiveRestroApi(
      baseUrl: 'http://127.0.0.1:8080',
      client: mockClient,
    );
    final state = AppState(api: api, enableLiveSync: false);
    addTearDown(state.dispose);

    await tester.pumpWidget(LiveRestroApp(appState: state));
    await state.syncFromApi();
    await tester.pumpAndSettle();

    expect(find.text('Live DB'), findsOneWidget);
    expect(find.textContaining('₹11655.00'), findsWidgets);
    await tester.tap(find.text('Floor Status'));
    await tester.pumpAndSettle();
    expect(find.text('14/21'), findsOneWidget);

    // Check live DB menu in New Order (Table View -> select Table)
    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table 1').first);
    await tester.pumpAndSettle();
    expect(find.text('Pizza Margherita'), findsOneWidget);
  });

  test('LiveRestroApi parses SSE sync events from /api/v1/events', () async {
    final ssePayload = [
      'event: sync\n',
      'data: {"revision":1,"reason":"connected","message":"Connected"}\n\n',
      ': keepalive\n\n',
      'event: sync\n',
      'data: {"revision":2,"reason":"new_order","message":"New order LR-9001 placed"}\n\n',
    ].join();

    final mockStreamClient = MockClient.streaming((request, bodyStream) async {
      expect(request.url.path, '/api/v1/events');
      return http.StreamedResponse(
        Stream.value(utf8.encode(ssePayload)),
        200,
        headers: {'content-type': 'text/event-stream'},
      );
    });

    final api = LiveRestroApi();
    final events = await api
        .subscribeToEvents(outletId: 79, streamClient: mockStreamClient)
        .toList();

    expect(events.length, 2);
    expect(events[0]['reason'], 'connected');
    expect(events[1]['revision'], 2);
    expect(events[1]['reason'], 'new_order');
    expect(events[1]['message'], 'New order LR-9001 placed');
  });

  test('LiveRestroApi syncServerManifest updates routes & sends Bearer token',
      () async {
    String? seenAuthHeader;
    String? seenOrdersPath;

    final mockClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/v1/app-config') {
        return http.Response(
          jsonEncode({
            'ok': true,
            'endpoints': {
              'orders': '/api/v2/custom-orders',
            },
            'realtime': {
              'sse_enabled': false,
              'poll_interval_seconds': 5,
            },
          }),
          200,
        );
      }
      if (path == '/api/v1/auth/login') {
        return http.Response(
          jsonEncode({
            'ok': true,
            'token': 'jwt-test-token-123',
            'refreshToken': 'jwt-refresh-456',
            'user': {'id': 7, 'name': 'Bhavya', 'role': 'Owner', 'outlet_id': 79},
          }),
          200,
        );
      }
      if (path == '/api/v2/custom-orders') {
        seenAuthHeader = request.headers['Authorization'];
        seenOrdersPath = path;
        return http.Response(jsonEncode({'all_buckets': true, 'orders': []}), 200);
      }
      return http.Response('{}', 200);
    });

    final api = LiveRestroApi(
      baseUrl: 'http://127.0.0.1:8080',
      client: mockClient,
    );
    final applied = await api.syncServerManifest();
    expect(applied, isTrue);
    expect(api.endpoints.orders, '/api/v2/custom-orders');
    expect(api.supportsSse, isFalse);
    expect(api.serverPollIntervalSeconds, 5);

    await api.login(identifier: 'bhavya@test.com', pin: 'secret');
    expect(api.authToken, 'jwt-test-token-123');

    await api.fetchOrders(outletId: 79);
    expect(seenOrdersPath, '/api/v2/custom-orders');
    expect(seenAuthHeader, 'Bearer jwt-test-token-123');
  });

  test('AppState queues offline orders & settlements and flushes on reconnect',
      () async {
    var serverOnline = false;
    final recordedCalls = <String>[];

    final mockClient = MockClient((request) async {
      if (!serverOnline) {
        return http.Response('offline', 503);
      }
      final path = request.url.path;
      recordedCalls.add('${request.method} $path');

      if (path == '/api/v1/orders' && request.method == 'POST') {
        final decodedBody = jsonDecode(request.body) as Map<String, dynamic>;
        expect(decodedBody['discount_amount'], 25.0);
        expect(decodedBody['action'], 'hold');
        return http.Response(
          jsonEncode({
            'ok': true,
            'order': {
              'id': 'BILL-999',
              'bill_number': 'LR-999',
              'table_name': 'Table 2',
              'customer_name': 'Offline Guest',
              'order_type': 'dineIn',
              'bucket': 'recent',
              'status_label': 'Open',
              'payment_method': 'due',
              'items_count': 1,
              'subtotal': 200.0,
              'discount': 0.0,
              'tax': 10.0,
              'total': 210.0,
              'created_at': '2026-12-14 18:35:00',
              'items': [],
            },
          }),
          201,
        );
      }
      if (path == '/api/v1/admin/dashboard/today-summary') {
        return http.Response(
          jsonEncode({
            'outlet_id': 79,
            'restaurant_name': 'bhavya',
            'is_online': true,
            'floor_status': {},
            'sales_metrics': {},
            'payment_methods': {},
            'daily_trend': [],
          }),
          200,
        );
      }
      if (path == '/api/v1/orders') return http.Response('{"all_buckets":true,"orders":[]}', 200);
      if (path == '/api/v1/menu/items') return http.Response('{"items":[]}', 200);
      if (path == '/api/v1/menu/categories') return http.Response('{"categories":[]}', 200);
      if (path == '/api/v1/tables') return http.Response('{"tables":[]}', 200);
      if (path == '/api/v1/zones') return http.Response('{"zones":[]}', 200);
      if (path == '/api/v1/orders/qr/pending') return http.Response('{"qr_orders":[]}', 200);
      if (path == '/api/v1/auth/outlets') return http.Response('{"outlets":[]}', 200);
      return http.Response('{"ok":true}', 200);
    });

    final state = AppState(
      api: LiveRestroApi(client: mockClient),
      enableLiveSync: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(state.isApiConnected, isFalse);

    // Place and settle an order while offline (verifies discount & action survive reconnect)
    final localOrder = await state.placeOrder(
      tableName: 'Table 2',
      customerName: 'Offline Guest',
      orderType: OrderType.dineIn,
      discountAmount: 25.0,
      action: 'hold',
      items: const [
        OrderLineItem(name: 'Pizza Margherita', quantity: 1, unitPrice: 200),
      ],
    );
    expect(localOrder.id.startsWith('LOCAL-'), isTrue);
    state.settleOrder(localOrder.id, paymentMethod: PaymentMethodType.upi);
    expect(state.pendingSyncCount, 2);

    // Restore connection and sync
    serverOnline = true;
    await state.syncFromApi();

    expect(state.isApiConnected, isTrue);
    expect(state.pendingSyncCount, 0);
    expect(recordedCalls.take(2).toList(), [
      'POST /api/v1/orders',
      'POST /api/v1/bills/999/payment',
    ]);

    state.dispose();
  });

  testWidgets(
      'Edit Bill, Kitchen 5-tab workflow (no payment popup), and Logout/Login work on 360px phone',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final state = AppState(enableLiveSync: false);
    addTearDown(state.dispose);

    await tester.pumpWidget(LiveRestroApp(appState: state));
    await tester.pumpAndSettle();

    // 1. Bills -> Edit existing open bill (LR-1044 has 6 items originally)
    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsWidgets);
    await tester.tap(find.text('Edit').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('Edit Bill • LR-1044'), findsOneWidget);
    await tester.ensureVisible(find.byType(TextField).last);
    await tester.enterText(find.byType(TextField).last, 'Dal Makhani');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('KOT Print'));
    await tester.pumpAndSettle();

    // Confirm updated count (7 items) appears in Bills list; Eye sheet merges same items & shows QTY column
    expect(find.textContaining('7 items'), findsOneWidget);
    await tester.tap(find.textContaining('LR-1044').first);
    await tester.pumpAndSettle();
    expect(find.text('QTY'), findsOneWidget);
    expect(find.text('PRICE'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    // 2. Kitchen 5-tab workflow (Start -> Ready -> Serve -> Completed, NO settle dialog)
    await tester.tap(find.text('Kitchen'));
    await tester.pumpAndSettle();
    expect(find.text('Kitchen Display'), findsOneWidget);
    expect(find.textContaining('KOT-1044'), findsOneWidget);

    await tester.tap(find.text('Start').first);
    await tester.pumpAndSettle();
    expect(find.text('Select Payment Mode'), findsNothing);

    // Switch to Cooking tab -> verify KOT-1044 moved there
    await tester.ensureVisible(find.textContaining('Cooking'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Cooking'));
    await tester.pumpAndSettle();
    expect(find.textContaining('KOT-1044'), findsOneWidget);

    // Check Prep List aggregates items currently cooking
    await tester.ensureVisible(find.textContaining('Prep List'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Prep List'));
    await tester.pumpAndSettle();
    expect(find.text('Prep List - Cook These Items'), findsOneWidget);
    expect(find.textContaining('COOK'), findsWidgets);

    // Back to Cooking -> mark Ready (NO payment popup)
    await tester.ensureVisible(find.textContaining('Cooking'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Cooking'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Ready').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Ready').first);
    await tester.pumpAndSettle();
    expect(find.text('Select Payment Mode'), findsNothing);

    // Switch to Ready tab -> tap Serve (NO payment popup)
    await tester.ensureVisible(find.textContaining('Ready (').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Ready (').first);
    await tester.pumpAndSettle();
    expect(find.text('Ready to Serve'), findsOneWidget);
    await tester.ensureVisible(find.text('Serve').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Serve').first);
    await tester.pumpAndSettle();
    expect(find.text('Select Payment Mode'), findsNothing);

    // Switch to Completed tab -> verify Print button
    await tester.ensureVisible(find.textContaining('Completed (').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Completed (').first);
    await tester.pumpAndSettle();
    expect(find.text('Print'), findsWidgets);

    // 3. Logout from drawer -> navigates to LoginScreen -> Admin opens Admin Dashboard first, User opens POS Dashboard
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Logout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();

    expect(find.text('Login to Your Account'), findsOneWidget);
    expect(find.text('Quick Role Fill (Demo Accounts)'), findsNothing);
    expect(find.text('Check Account'), findsOneWidget);

    // Log in as User (9876543210 + 2222) -> opens POS User Dashboard directly
    await tester.enterText(find.byType(TextField).first, '9876543210');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check Account'));
    await tester.pumpAndSettle();

    expect(find.text('Enter Your PIN'), findsOneWidget);
    for (final d in ['2', '2', '2', '2']) {
      await tester.tap(find.text(d).last);
      await tester.pump();
    }
    await tester.ensureVisible(find.text('LOGIN'));
    await tester.tap(find.text('LOGIN'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back, POS User'), findsOneWidget);
    // Staff User cannot access Admin Dashboard even if they try to invoke Admin PIN dialog
    expect(state.isAdminUser, isFalse);
    final staffAdminAllowed = await showAccessManagementPinDialog(
      tester.element(find.text('Welcome back, POS User')),
      state,
    );
    expect(staffAdminAllowed, isFalse);
    await tester.pumpAndSettle();

    // Logout & log in as Admin (8128010202 + 1234) -> opens Admin Dashboard first
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Logout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '8128010202');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check Account'));
    await tester.pumpAndSettle();

    for (final d in ['1', '2', '3', '4']) {
      await tester.tap(find.text(d).last);
      await tester.pump();
    }
    await tester.ensureVisible(find.text('LOGIN'));
    await tester.tap(find.text('LOGIN'));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(find.text('POS'), findsOneWidget);
    expect(find.text('Role'), findsOneWidget);

    // Admin can switch to POS Dashboard when desired
    await tester.tap(find.text('POS').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 600));
    expect(find.text('Welcome back, Meet Monani'), findsOneWidget);
    expect(state.rememberedPhone, '8128010202');

    // Simulating app reopen while NOT logged out -> remembers phone & opens directly on Enter Your PIN
    state.isAuthenticated = false;
    await tester.pumpWidget(LiveRestroApp(appState: state));
    await tester.pumpAndSettle();
    expect(find.text('Enter Your PIN'), findsOneWidget);

    // Explicit logout clears rememberedPhone -> returns to Step 1 Phone Number
    state.logout();
    expect(state.rememberedPhone, isEmpty);
  });

  test('ServerDiscovery.normalizeBaseUrl formats bare IPs and ports cleanly', () {
    expect(
      ServerDiscovery.normalizeBaseUrl('192.168.29.12'),
      'http://192.168.29.12:8080',
    );
    expect(
      ServerDiscovery.normalizeBaseUrl('http://192.168.1.5:8080/'),
      'http://192.168.1.5:8080',
    );
    expect(
      ServerDiscovery.normalizeBaseUrl('https://my-pos.example.com/'),
      'https://my-pos.example.com',
    );
  });

  testWidgets(
      'New Order Table View, Add Table, POS Menu, Modify Item dialog & Hold work on 360px phone',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final state = AppState(enableLiveSync: false);
    addTearDown(state.dispose);

    await tester.pumpWidget(LiveRestroApp(appState: state));
    await tester.pumpAndSettle();

    // Open New Order -> Table View
    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsOneWidget);
    expect(find.text('AC HALL'), findsOneWidget);
    expect(find.text('DINING HALL'), findsOneWidget);

    // Add Table -> creates Table 9 cleanly
    await tester.tap(find.text('Add Table'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Table Name'),
      'Table 9',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Add Table').last);
    await tester.pumpAndSettle();
    expect(find.text('Table 9'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // Tap Table 1 to open POS workspace
    await tester.tap(find.text('Table 1').first);
    await tester.pumpAndSettle();
    expect(find.text('Ac Hall - Table 1'), findsOneWidget);
    expect(find.text('Search items...'), findsOneWidget);

    // Toggle Hide / Show prices (prices start visible -> button says 'Hide')
    expect(state.showMenuPrices, isTrue);
    await tester.tap(find.text('Hide'));
    await tester.pumpAndSettle();
    expect(state.showMenuPrices, isFalse);
    expect(find.text('Show'), findsOneWidget);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(state.showMenuPrices, isTrue);

    // Inline + / - quantity adjustment directly on menu card without opening Cart
    await tester.tap(find.text('Butter Chicken').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 items • Cart'), findsOneWidget);

    final butterCard = find
        .ancestor(
          of: find.text('Butter Chicken').first,
          matching: find.byType(Container),
        )
        .first;
    await tester.tap(
      find.descendant(of: butterCard, matching: find.byIcon(Icons.add)).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('2 items • Cart'), findsOneWidget);

    await tester.tap(
      find.descendant(of: butterCard, matching: find.byIcon(Icons.remove)).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 items • Cart'), findsOneWidget);

    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();
    expect(find.text('ITEMS'), findsOneWidget);
    expect(find.text('Save & Print'), findsOneWidget);
    expect(find.text('EBill'), findsOneWidget);
    expect(find.text('KOT Print'), findsOneWidget);

    // Tap Modify pencil icon
    await tester.tap(find.byTooltip('Modify item'));
    await tester.pumpAndSettle();
    expect(find.text('Modify Item'), findsOneWidget);
    expect(find.text('Recipe Modifications'), findsOneWidget);

    await tester.tap(find.text('No Onion'));
    await tester.tap(find.text('Extra Spicy'));
    await tester.enterText(
      find.byType(TextField).last,
      'Make it hot',
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    expect(find.textContaining('No Onion, Extra Spicy'), findsOneWidget);
    expect(find.textContaining('Note: Make it hot'), findsOneWidget);

    // Place on Hold from cart sheet -> opens Held Orders dialog without reserving table
    await tester.tap(find.widgetWithText(FilledButton, 'Hold').last);
    await tester.pumpAndSettle();
    expect(find.text('Held Orders'), findsOneWidget);
    expect(find.textContaining('Ac Hall - Table 1'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsOneWidget);
    expect(state.heldCartOrders.length, 1);

    // Tapping the table with held items opens "Held Items Found!" popup
    await tester.tap(find.text('Table 1').first);
    await tester.pumpAndSettle();
    expect(find.text('Held Items Found!'), findsOneWidget);
    expect(find.text("Discard (Customer didn't return)"), findsOneWidget);
    expect(find.text('Merge (Same customer, add to order)'), findsOneWidget);
    expect(find.text('Move (Transfer to different table)'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel'));
    await tester.pumpAndSettle();

    // Kitchen-only voice gating & bidirectional mute sync (Kitchen <-> Top AppBar)
    expect(state.isKitchenSectionActive, isFalse);
    await tester.tap(find.text('Kitchen'));
    await tester.pumpAndSettle();
    expect(state.isKitchenSectionActive, isTrue);
    expect(find.text('Voice On'), findsOneWidget);
    expect(find.byIcon(Icons.volume_up_rounded), findsNWidgets(2));

    // Tap Mute in Kitchen -> updates BOTH Kitchen and Top Bar
    await tester.tap(find.text('Voice On'));
    await tester.pumpAndSettle();
    expect(state.soundEnabled, isFalse);
    expect(find.text('Muted'), findsOneWidget);
    expect(find.byIcon(Icons.volume_off_rounded), findsNWidgets(2));

    // Top Bar sound icon is display-only status (tapping it must not toggle sound)
    expect(find.byTooltip('Kitchen voice muted'), findsOneWidget);
    await tester.tap(find.byTooltip('Kitchen voice muted'));
    await tester.pumpAndSettle();
    expect(state.soundEnabled, isFalse);

    // Toggle back on from Kitchen's single mute/unmute button -> updates Top Bar status too
    await tester.tap(find.text('Muted'));
    await tester.pumpAndSettle();
    expect(state.soundEnabled, isTrue);
    expect(find.text('Voice On'), findsOneWidget);
    expect(find.byIcon(Icons.volume_up_rounded), findsNWidgets(2));
    expect(find.byTooltip('Kitchen voice active'), findsOneWidget);

    // Top bar has Account initials avatar (MM) with My Profile & Logout menu
    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.byTooltip('Account'), findsOneWidget);
    expect(find.text('Refresh'), findsNothing);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    expect(find.text('My Profile'), findsOneWidget);
    expect(find.text('Logout'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dashboard'));
    await tester.pumpAndSettle();
    expect(state.isKitchenSectionActive, isFalse);

    // Delivery mode -> outside Save & Print / KOT button removed; open Cart -> only Save & Print & EBill enabled
    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delivery').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paneer Tikka').first);
    await tester.pumpAndSettle();

    // No external Save & Print or KOT button on mobile bottom bar outside Cart
    expect(find.widgetWithText(FilledButton, 'KOT'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Save & Print'), findsNothing);
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();

    expect(find.text('SELECT PAYMENT METHOD'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save').last).onPressed,
      isNull,
    );
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save & Print').last).onPressed,
      isNotNull,
    );
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'EBill').last).onPressed,
      isNotNull,
    );
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'KOT').last).onPressed,
      isNull,
    );
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'KOT Print').last).onPressed,
      isNull,
    );
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Hold').last).onPressed,
      isNull,
    );

    // Submitting Delivery without a 10-digit mobile number is blocked
    await tester.tap(find.widgetWithText(FilledButton, 'Save & Print').last);
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextField, 'Phone *').last,
      '9876543210',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save & Print').last);
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsOneWidget);
  });

  testWidgets(
      'Variant keys keep modified items separate in NewOrder & EditBillSheet',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final state = AppState(enableLiveSync: false);
    addTearDown(state.dispose);

    await tester.pumpWidget(LiveRestroApp(appState: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table 2').first);
    await tester.pumpAndSettle();

    // Add 1 Paneer Tikka and customize it with No Onion
    await tester.tap(find.text('Paneer Tikka').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Modify item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No Onion'));
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No Onion'), findsOneWidget);

    // Close cart sheet and add plain Paneer Tikka -> must NOT merge with No Onion
    await tester.tap(find.byTooltip('Close Cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paneer Tikka').first);
    await tester.pumpAndSettle();
    expect(find.text('2 items • Cart'), findsOneWidget);

    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Paneer Tikka'),
      ),
      findsNWidgets(2),
    );
    expect(find.textContaining('No Onion'), findsOneWidget);
    await tester.tap(find.byTooltip('Close Cart'));
    await tester.pumpAndSettle();

    // EditBillSheet also keeps variant rows separate
    final multiVariantOrder = OrderRecord(
      id: 'BILL-VAR-1',
      billNumber: 'LR-VAR-1',
      tableName: 'Table 4',
      customerName: 'Test Guest',
      orderType: OrderType.dineIn,
      bucket: BillBucket.recent,
      statusLabel: 'Open',
      paymentMethod: PaymentMethodType.due,
      itemsCount: 2,
      subtotal: 640,
      discount: 0,
      tax: 32,
      createdAt: DateTime.now(),
      items: const [
        OrderLineItem(
          itemId: 1,
          name: 'Paneer Tikka',
          quantity: 1,
          unitPrice: 320,
          modifications: ['No Onion'],
        ),
        OrderLineItem(
          itemId: 1,
          name: 'Paneer Tikka',
          quantity: 1,
          unitPrice: 320,
        ),
      ],
    );

    final ctx = tester.element(find.text('Search items...'));
    // ignore: use_build_context_synchronously
    final future = showEditBillSheet(ctx, multiVariantOrder);
    await tester.pumpAndSettle();
    expect(find.text('Paneer Tikka'), findsWidgets);
    expect(find.textContaining('No Onion'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    await future;
  });

  testWidgets(
      'Configurable Tax Rate in Settings & Functional Loyalty flow work end-to-end',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final state = AppState(enableLiveSync: false);
    addTearDown(state.dispose);

    // 1. Change tax rate in AdminSettingsPortalPage to 12% (6% CGST + 6% SGST)
    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: const MaterialApp(
          home: Scaffold(body: AdminSettingsPortalPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('GST / Tax Rate'), findsNothing);
    state.setTaxRate(0.12);
    await tester.pumpAndSettle();
    expect(state.taxRate, closeTo(0.12, 0.0001));
    await tester.scrollUntilVisible(
      find.text('12.00%'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('12.00%'), findsOneWidget);

    // 2. Place Loyalty order in full app & verify 12% tax + Loyalty badge
    await tester.pumpWidget(LiveRestroApp(appState: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table 2').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paneer Tikka').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('CGST (6.0%)'), findsOneWidget);
    expect(find.textContaining('SGST (6.0%)'), findsOneWidget);

    // Tap Loyalty checkbox -> Loyalty Program dialog
    await tester.tap(find.text('Loyalty'));
    await tester.pumpAndSettle();
    expect(find.text('Loyalty Program'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '9898989898');
    await tester.enterText(find.byType(TextField).last, 'Riya Shah');
    await tester.tap(find.text('Apply Loyalty'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'KOT').last);
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsOneWidget);

    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    expect(find.text('Riya Shah • Dine-In • 1 item'), findsOneWidget);
    expect(find.text('Loyalty'), findsWidgets);
  });

  testWidgets(
      'Table colors, KOT lock/unlock, Decrease Item dialog, Cancelled KOT dashboard, and Back gesture',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final state = AppState(enableLiveSync: false);
    addTearDown(state.dispose);

    await tester.pumpWidget(LiveRestroApp(appState: state));
    await tester.pumpAndSettle();

    // Navigate Dashboard -> New Order -> Table 2
    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table 2').first);
    await tester.pumpAndSettle();

    // Pick Up & Delivery tabs are hidden when ordering on a table; no +/- beside table name or external KOT button
    expect(find.text('Pick Up'), findsNothing);
    expect(find.text('Delivery'), findsNothing);
    expect(find.byIcon(Icons.remove_circle_outline), findsNothing);
    expect(find.widgetWithText(FilledButton, 'KOT'), findsNothing);

    // Add 2 Paneer Tikka -> open Cart -> click KOT
    await tester.tap(find.text('Paneer Tikka').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paneer Tikka').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'KOT').last);
    await tester.pumpAndSettle();

    // All actions return back to Table View; Table 2 is now running_kot (Yellow)
    expect(find.text('Table View'), findsOneWidget);
    expect(
      state.tables.firstWhere((t) => t.shortName == 'Table 2').status,
      'running_kot',
    );

    // Reopen Table 2 -> KOT & KOT Print stay disabled until new item is added
    await tester.tap(find.text('Table 2').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();

    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'KOT').last).onPressed,
      isNull,
    );
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'KOT Print').last).onPressed,
      isNull,
    );

    // Decrease item -> triggers Decrease Item dialog with Quick reasons
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byIcon(Icons.remove),
      ).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Decrease Item: Paneer Tikka'), findsOneWidget);
    expect(find.text('Decrease from 2 to 1 • Unit price: ₹320.00'), findsOneWidget);
    await tester.tap(find.text('Customer cancelled'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm').last);
    await tester.pumpAndSettle();
    expect(state.cancelledKotSummary.ordersCount, 1);
    expect(state.cancelledKotSummary.amount, closeTo(320.0, 0.01));

    // Close Cart, add Butter Chicken -> KOT and KOT Print re-enable
    await tester.tap(find.byTooltip('Close Cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Butter Chicken').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'KOT').last).onPressed,
      isNotNull,
    );
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'KOT Print').last).onPressed,
      isNotNull,
    );

    // Send incremental KOT for ONLY Butter Chicken -> verify kitchenDisplayItems contains only Butter Chicken
    await tester.tap(find.widgetWithText(FilledButton, 'KOT').last);
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsOneWidget);
    final kotOrder = state.allOrders.firstWhere(
      (o) => o.tableName.contains('Table 2') && o.bucket == BillBucket.recent,
    );
    expect(kotOrder.items.length, 2);
    expect(kotOrder.kitchenDisplayItems.length, 1);
    expect(kotOrder.kitchenDisplayItems.first.name, 'Butter Chicken');

    // Reopen Yellow Table 2 -> verify KOT #1 and KOT #2 sections display separately, Save -> Blue
    await tester.tap(find.text('Table 2').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();
    expect(find.text('KOT #1'), findsOneWidget);
    expect(find.text('KOT #2'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsOneWidget);
    expect(
      state.tables.firstWhere((t) => t.shortName == 'Table 2').status,
      'saved',
    );

    // Reopen Blue Table 2 -> Save button is disabled until items change; Save & Print turns it Green
    await tester.tap(find.text('Table 2').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save').last).onPressed,
      isNull,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save & Print').last);
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsOneWidget);
    expect(
      state.tables.firstWhere((t) => t.shortName == 'Table 2').status,
      'bill_requested',
    );

    // Tapping Green (bill_requested) Table 2 opens Menu directly with locked billed KOT #1 & KOT #2 items
    await tester.tap(find.text('Table 2').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_outline), findsNWidgets(2));
    expect(find.text('KOT #1'), findsOneWidget);
    expect(find.text('KOT #2'), findsOneWidget);
    await tester.tap(find.byTooltip('Close Cart'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Garlic Naan').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();
    expect(find.text('New Items'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save & Print').last);
    await tester.pumpAndSettle();

    // Now settle Green Table 2 via Table card's Settle Payment button -> table returns to normal White
    await tester.tap(find.byTooltip('Settle Payment').first);
    await tester.pumpAndSettle();
    expect(find.text('Select Payment Mode'), findsOneWidget);
    await tester.tap(find.textContaining('Confirm').last);
    await tester.pumpAndSettle();
    expect(
      state.tables.firstWhere((t) => t.shortName == 'Table 2').status,
      'available',
    );

    // Test system Back gesture: POS Workspace -> Table View -> Dashboard
    await tester.tap(find.text('Table 3').first);
    await tester.pumpAndSettle();
    expect(find.text('Search items...'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Table View'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Modified Orders'), findsOneWidget);
    expect(find.text('Cancelled KOT'), findsOneWidget);
    expect(find.textContaining('-₹320.00 removed'), findsOneWidget);
  });

  test('AppState queues offline addTable and flushes on reconnect', () async {
    var online = false;
    final postedTables = <Map<String, dynamic>>[];

    final mockClient = MockClient((req) async {
      if (req.method == 'POST' && req.url.path == '/api/v1/admin/tables') {
        if (!online) return http.Response('offline', 503);
        postedTables.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode({
            'ok': true,
            'table': {
              'id': 888,
              'name': 'ROOF TOP - T-99',
              'short_name': 'T-99',
              'zone': 'ROOF TOP',
              'capacity': 6,
              'status': 'available',
            },
          }),
          201,
        );
      }
      if (!online) return http.Response('offline', 503);
      if (req.url.path == '/api/v1/admin/dashboard/today-summary') {
        return http.Response(
          jsonEncode({
            'outlet_id': 79,
            'restaurant_name': 'LiveRestro Kitchen',
            'is_online': true,
            'floor_status': {'total_tables': 16, 'available_tables': 16},
            'sales_metrics': {},
            'payment_methods': {},
            'daily_trend': [],
          }),
          200,
        );
      }
      if (req.url.path == '/api/v1/orders') return http.Response('{"all_buckets":true,"orders":[]}', 200);
      if (req.url.path == '/api/v1/menu/items') return http.Response('{"items":[]}', 200);
      if (req.url.path == '/api/v1/menu/categories') return http.Response('{"categories":[]}', 200);
      if (req.url.path == '/api/v1/tables') return http.Response('{"tables":[]}', 200);
      if (req.url.path == '/api/v1/zones') return http.Response('{"zones":[]}', 200);
      if (req.url.path == '/api/v1/orders/qr/pending') return http.Response('{"qr_orders":[]}', 200);
      if (req.url.path == '/api/v1/auth/outlets') return http.Response('{"outlets":[]}', 200);
      return http.Response('{}', 200);
    });

    final api = LiveRestroApi(
      baseUrl: 'http://127.0.0.1:8080',
      client: mockClient,
    );
    final state = AppState(
      api: api,
      enableLiveSync: true,
      enableAutoDiscovery: false,
    );
    addTearDown(state.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await state.addTable(zone: 'ROOF TOP', tableName: 'T-99', capacity: 6);
    expect(state.pendingSyncCount, 1);

    online = true;
    await state.syncFromApi();
    expect(state.pendingSyncCount, 0);
    expect(postedTables.length, 1);
    expect(postedTables.first['table_name'], 'T-99');
    expect(postedTables.first['zone'], 'ROOF TOP');
  });

  testWidgets('ReceiptPrinter formats incremental KOT, Tax Invoice, and Settings Driver UI',
      (WidgetTester tester) async {
    final sampleOrder = OrderRecord(
      id: 'BILL-55',
      billNumber: 'LR-55',
      kotNumber: 'KOT #2',
      tableName: 'Table 4',
      customerName: 'Meet Monani',
      orderType: OrderType.dineIn,
      bucket: BillBucket.recent,
      statusLabel: 'Open',
      paymentMethod: PaymentMethodType.upi,
      itemsCount: 4,
      subtotal: 1280,
      discount: 0,
      tax: 64,
      createdAt: DateTime(2026, 12, 16, 17, 6),
      items: const [
        OrderLineItem(name: 'Pizza Margherita', quantity: 3, unitPrice: 300),
        OrderLineItem(name: 'Dabeli', quantity: 1, unitPrice: 380),
      ],
    );

    final kotHtml = ReceiptPrinter.buildKotHtml(
      restaurantName: 'LiveRestro',
      kotNumber: 'KOT #2',
      tableName: 'Table 4',
      timestamp: DateTime(2026, 12, 16, 17, 6),
      kotItems: const [OrderLineItem(name: 'Dabeli', quantity: 1, unitPrice: 380)],
    );
    expect(kotHtml.contains('1 x Dabeli'), isTrue);
    expect(kotHtml.contains('Pizza Margherita'), isFalse);

    final billHtml = ReceiptPrinter.buildBillHtml(
      sampleOrder,
      restaurantName: 'LiveRestro',
      restaurantGstin: '29ABCDE1234F1Z5',
      restaurantFssai: '11223344556677',
      paymentQrBase64: 'iVBORw0KGgo=',
      taxPercent: 5,
    );
    expect(billHtml.contains('TAX INVOICE'), isTrue);
    expect(billHtml.contains('Pizza Margherita'), isTrue);
    expect(billHtml.contains('GRAND TOTAL'), isTrue);
    expect(billHtml.contains('GSTIN: 29ABCDE1234F1Z5'), isTrue);
    expect(billHtml.contains('FSSAI: 11223344556677'), isTrue);
    expect(billHtml.contains('Token No.'), isTrue);
    expect(billHtml.contains('SCAN TO PAY'), isTrue);

    final kotBytes = EscPosBuilder.buildKotBytes(
      restaurantName: 'LiveRestro',
      kotNumber: 'KOT #2',
      tableName: 'Table 4',
      timestamp: DateTime(2026, 12, 16, 17, 6),
      kotItems: const [OrderLineItem(name: 'Dabeli', quantity: 1, unitPrice: 380)],
    );
    final kotText = String.fromCharCodes(kotBytes);
    expect(kotText.contains('KOT #2'), isTrue);
    expect(kotText.contains('1 x Dabeli'), isTrue);
    expect(kotText.contains('Pizza Margherita'), isFalse);

    final billBytes = EscPosBuilder.buildBillBytes(
      sampleOrder,
      restaurantName: 'LiveRestro ✨',
      taxPercent: 5,
      paperWidthMm: 58,
    );
    final billText = String.fromCharCodes(billBytes);
    expect(billText.contains('ITEM'), isTrue);
    expect(billText.contains('QTY'), isTrue);
    expect(billText.contains('UNIT'), isTrue);
    expect(billText.contains('TOTAL'), isTrue);
    expect(billText.contains('Token No.'), isTrue);
    expect(billText.contains('GRAND TOTAL'), isTrue);
    expect(billText.contains('Rs.1344.00'), isTrue);
    expect(billText.contains('\r\n'), isTrue);

    // Default bill bytes use universal ESC/POS Font A Dark Bold (12x24 -> ESC M 0: 0x1B 0x4D 0x00, ESC E 1)
    expect(
      billBytes.sublist(0, 14),
      equals([0x1B, 0x40, 0x1B, 0x52, 0x00, 0x1B, 0x32, 0x1B, 0x4D, 0x00, 0x1B, 0x74, 0x00, 0x1B]),
    );
    expect(EscPosBuilder.columnsForPaper(58), 32);
    expect(EscPosBuilder.columnsForPaper(80), 48);

    // Verify GS V B 0 auto-cut command is present by default, and omitted when autoCut: false
    expect(
      billBytes.sublist(billBytes.length - 4),
      equals([0x1D, 0x56, 0x42, 0x00]),
    );
    final noCutBytes = EscPosBuilder.buildBillBytes(
      sampleOrder,
      restaurantName: 'LiveRestro',
      taxPercent: 5,
      paperWidthMm: 58,
      autoCut: false,
    );
    expect(
      noCutBytes.sublist(noCutBytes.length - 4) == const [0x1D, 0x56, 0x42, 0x00],
      isFalse,
    );

    // Strip ESC/POS control sequences and verify NO printable line exceeds 32 chars on 58mm
    String stripEscPos(List<int> raw) {
      final buf = StringBuffer();
      for (var i = 0; i < raw.length; i++) {
        final b = raw[i];
        if (b == 0x1B) {
          if (i + 1 < raw.length && raw[i + 1] == 0x40) {
            i += 1; // ESC @
          } else {
            i += 2; // 3-byte ESC command (ESC !/M/t/a/d)
          }
          continue;
        }
        if (b == 0x1D) {
          if (i + 2 < raw.length && raw[i + 1] == 0x56 && raw[i + 2] == 0x42) {
            i += 3; // 4-byte GS V B n cut
          } else {
            i += 2; // 3-byte GS command
          }
          continue;
        }
        buf.writeCharCode(b);
      }
      return buf.toString();
    }

    final clean58Lines = stripEscPos(billBytes)
        .split('\r\n')
        .where((l) => l.isNotEmpty)
        .toList();
    for (final line in clean58Lines) {
      expect(line.length, lessThanOrEqualTo(32), reason: '58mm overflow: "$line"');
    }

    final billBytes80 = EscPosBuilder.buildBillBytes(
      sampleOrder,
      restaurantName: 'LiveRestro Fine Dine & Kitchen',
      taxPercent: 5,
      paperWidthMm: 80,
    );
    for (final line in stripEscPos(billBytes80).split('\r\n').where((l) => l.isNotEmpty)) {
      expect(line.length, lessThanOrEqualTo(48), reason: '80mm overflow: "$line"');
    }

    const printerChannel = MethodChannel('com.liverestro/printer');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(printerChannel, (call) async {
      switch (call.method) {
        case 'getPrinterDiagnostics':
          return <String, dynamic>{
            'bluetoothSupported': true,
            'bluetoothEnabled': true,
            'btConnectGranted': true,
            'btScanGranted': true,
            'pairedCount': 2,
            'pairedPrinterCount': 1,
            'usbHostSupported': true,
            'usbCount': 0,
            'usbPrinterCount': 0,
            'usbSummary': '',
          };
        case 'listBluetoothPrinters':
          return <Map<String, dynamic>>[
            <String, dynamic>{
              'name': 'table_221',
              'address': '00:11:22:33:87:F8',
              'isPrinter': true,
              'paired': true,
              'transport': 'dual',
            },
          ];
        case 'scanBluetoothPrinters':
          return <Map<String, dynamic>>[
            <String, dynamic>{
              'name': 'table_221',
              'address': '00:11:22:33:87:F8',
              'isPrinter': true,
              'paired': true,
              'transport': 'dual',
            },
            <String, dynamic>{
              'name': 'RPP02N-BLE',
              'address': 'AA:BB:CC:DD:EE:11',
              'isPrinter': true,
              'paired': false,
              'transport': 'ble',
            },
          ];
        default:
          return null;
      }
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(printerChannel, null);
    });

    final state = AppState(enableLiveSync: false);
    addTearDown(state.dispose);
    expect(state.printerDriverMode, PrinterDriverMode.silentAuto);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Receipt & KOT Printer Driver'));
    expect(find.text('Receipt & KOT Printer Driver'), findsOneWidget);
    await tester.ensureVisible(find.text('Pick USB'));
    expect(find.text('Pick BT'), findsOneWidget);
    expect(find.text('Pick USB'), findsOneWidget);

    await tester.ensureVisible(find.text('Pick BT'));
    await tester.tap(find.text('Pick BT'));
    await tester.pumpAndSettle();
    expect(find.text('Select Bluetooth Printer'), findsOneWidget);
    expect(find.text('table_221'), findsOneWidget);
    await tester.tap(find.text('Scan Nearby'));
    await tester.pumpAndSettle();
    expect(find.text('RPP02N-BLE'), findsOneWidget);
    await tester.tap(find.text('table_221'));
    await tester.pumpAndSettle();
    expect(state.printerBtAddress, '00:11:22:33:87:F8');

    await tester.ensureVisible(find.text('Silent Print (Auto)'));
    await tester.tap(find.text('Silent Print (Auto)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thermal Receipt Preview').last);
    await tester.pumpAndSettle();
    expect(state.printerDriverMode, PrinterDriverMode.previewOnly);

    await tester.ensureVisible(find.text('Test Print Bill'));
    await tester.tap(find.text('Test Print Bill'));
    await tester.pumpAndSettle();
    expect(find.text('TAX INVOICE / BILL'), findsOneWidget);
    expect(find.text('GRAND TOTAL'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
  });

  testWidgets('BOGO applies on original price and Discount applies after BOGO',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState(enableLiveSync: false);
    addTearDown(state.dispose);
    final paneer = state.menuItems.firstWhere((m) => m.name == 'Paneer Tikka');
    final other = state.menuItems.firstWhere((m) => m.id != paneer.id);
    await state.upsertBogoOffer(
      BogoOfferRule(
        id: 'bogo_paneer',
        name: 'Buy 1 Get 1',
        buyQty: 1,
        getQty: 1,
        itemIds: [paneer.id],
      ),
    );
    await state.upsertBogoOffer(
      BogoOfferRule(
        id: 'bogo_other',
        name: 'Buy 1 Get 1',
        buyQty: 1,
        getQty: 1,
        itemIds: [other.id],
      ),
    );

    await tester.pumpWidget(LiveRestroApp(appState: state));
    await tester.pumpAndSettle();

    // Open New Order -> Table 1 -> add 2x Paneer Tikka (2 * 320 = 640)
    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table 1').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paneer Tikka').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paneer Tikka').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();

    // Tap BOGO -> opens BOGO Offer popup showing -₹320.00 and missing item guidance
    await tester.tap(find.text('BOGO'));
    await tester.pumpAndSettle();
    expect(find.text('BOGO Offer'), findsOneWidget);
    expect(find.text('-₹320.00'), findsOneWidget);
    expect(find.textContaining('Add 2 more'), findsOneWidget);

    await tester.tap(find.text('-₹320.00'));
    await tester.pumpAndSettle();
    expect(find.text('₹336.00'), findsWidgets);

    // Enable Discount -> switch to % -> enter 50
    // Must apply 50% on post-BOGO 320 (= 160), NOT original 640 (= 0 total!)
    await tester.tap(find.text('Discount'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('%'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Enter %'), '50');
    await tester.pumpAndSettle();
    expect(find.text('Disc (-₹160.00)'), findsOneWidget);
    expect(find.text('₹168.00'), findsWidgets);

    // Disable BOGO via popup -> same 50% discount applies on original 640 (= 320), total = 336.00
    await tester.tap(find.text('BOGO -₹320'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('-₹320.00'));
    await tester.pumpAndSettle();
    expect(find.text('Disc (-₹320.00)'), findsOneWidget);
    expect(find.text('₹336.00'), findsWidgets);
  });

  testWidgets('E-Bill opens Customer Details popup with 3-digit autocomplete',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState(enableLiveSync: false);
    state.addMockOrder(
      tableName: 'Table 1',
      customerName: 'Rakesh Shah',
      customerPhone: '9664858334',
      orderType: OrderType.pickup,
      itemsCount: 1,
      subtotal: 200,
      discount: 0,
      paymentMethod: PaymentMethodType.cash,
      bucket: BillBucket.settled,
      statusLabel: 'Settled',
    );
    addTearDown(state.dispose);

    await tester.pumpWidget(LiveRestroApp(appState: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pickup').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paneer Tikka').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cart').last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'EBill').last);
    await tester.pumpAndSettle();
    expect(find.text('Send E-Bill'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('SMS'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Mobile Number *'),
      '966',
    );
    await tester.pumpAndSettle();
    expect(find.text('Rakesh Shah'), findsOneWidget);

    await tester.tap(find.text('Rakesh Shah'));
    await tester.pumpAndSettle();
    expect(find.text('9664858334'), findsWidgets);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('Resumed held order stays in Hold if user presses Back',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState(enableLiveSync: false);
    addTearDown(state.dispose);
    await state.holdCartOrder(
      tableId: 3,
      tableName: 'AC Hall - Table 3',
      guestCount: 1,
      items: const [
        OrderLineItem(itemId: 1, name: 'Paneer Tikka', quantity: 2, unitPrice: 320),
      ],
    );
    expect(state.heldCartOrders.length, 1);

    await tester.pumpWidget(LiveRestroApp(appState: state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('New Order'));
    await tester.pumpAndSettle();

    // Open Held Orders popup -> tap Resume -> enters workspace
    await tester.tap(find.textContaining('Hold'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resume'));
    await tester.pumpAndSettle();
    expect(find.text('2 items • Cart'), findsOneWidget);

    // Press Back -> returns to Tables, held order must STILL be in Hold!
    await tester.tap(find.text('Tables'));
    await tester.pumpAndSettle();
    expect(state.heldCartOrders.length, 1);
  });

  testWidgets('Responsive across narrow phone, landscape phone, and tablet ratios',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1.0;

    for (final sz in const [
      Size(320, 640),
      Size(640, 360),
      Size(1024, 768),
    ]) {
      tester.view.physicalSize = sz;
      final state = AppState(enableLiveSync: false);
      addTearDown(state.dispose);
      await tester.pumpWidget(
        LiveRestroApp(key: ValueKey(sz), appState: state),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sales Metrics'), findsOneWidget);

      await tester.tap(find.text('New Order'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Table 1').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Table 1').first);
      await tester.pumpAndSettle();
      expect(find.text('All Items'), findsOneWidget);

      await tester.tap(find.text('Admin'));
      await tester.pumpAndSettle();
      expect(find.text('Access Management'), findsOneWidget);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });

  test('Overnight operating hours, updateTable, and publicQrBaseUrl behave properly', () async {
    final state = AppState(enableLiveSync: false);
    addTearDown(state.dispose);

    // 09:00 -> 04:00 next day counts 02:30 AM on Dec 30 as Dec 29 business day
    state.setOperatingHours(open: '09:00', close: '04:00');
    expect(state.isOvernightOperatingHours, isTrue);
    expect(
      state.businessDateFor(DateTime(2026, 12, 30, 2, 30)),
      DateTime(2026, 12, 29),
    );
    expect(
      state.businessDateFor(DateTime(2026, 12, 29, 23, 45)),
      DateTime(2026, 12, 29),
    );
    expect(
      state.businessDateFor(DateTime(2026, 12, 30, 9, 5)),
      DateTime(2026, 12, 30),
    );

    // Public QR base URL never emits localhost/127.0.0.1
    expect(state.publicQrBaseUrl, 'https://pos.liverestro.com');
    await state.updateApiBaseUrl('http://127.0.0.1:8080');
    expect(state.publicQrBaseUrl, 'https://pos.liverestro.com');
    await state.updateApiBaseUrl('http://192.168.29.100:8080');
    expect(state.publicQrBaseUrl, 'http://192.168.29.100:8080');
    final qrUrl = state.tableQrUrl(state.tables.first);
    expect(qrUrl.contains('?token='), isTrue);
    expect(qrUrl.contains('table_id='), isFalse);
    expect(qrUrl.contains('outlet_id='), isFalse);

    // Table edit updates name, capacity, zone, and status
    final first = state.tables.first;
    state.updateTable(
      tableId: first.id,
      tableName: 'VIP-9',
      capacity: 8,
      zone: 'Roof Top',
      status: 'occupied',
    );
    final updated = state.tables.firstWhere((t) => t.id == first.id);
    expect(updated.shortName, 'VIP-9');
    expect(updated.capacity, 8);
    expect(updated.zone, 'Roof Top');
    expect(updated.isOccupied, isTrue);

    // Daily Token No starts from 1 per day, paise-only Round Off & dynamic exact UPI QR
    final roDown = BillMath.roundOffPaise(342.40);
    expect(roDown.roundOff, closeTo(-0.40, 0.001));
    expect(roDown.grandTotal, closeTo(342.00, 0.001));

    final roUp = BillMath.roundOffPaise(342.65);
    expect(roUp.roundOff, closeTo(0.35, 0.001));
    expect(roUp.grandTotal, closeTo(343.00, 0.001));

    // Tokens in same business day start at 1
    final tokensToday = state.allOrders
        .where((o) =>
            !o.isCancelled &&
            o.bucket != BillBucket.hold &&
            state.businessDateFor(o.createdAt) ==
                state.businessDateFor(DateTime.now()))
        .map((o) => int.parse(o.displayToken))
        .toList()
      ..sort();
    expect(tokensToday.first, 1);

    final sampleOrder = state.allOrders.first.copyWith(subtotal: 342.65);
    final pricedOrder = OrderRecord(
      id: 'T-PAISE',
      billNumber: 'LR-9001',
      tableName: 'Table 1',
      customerName: 'Guest',
      orderType: OrderType.dineIn,
      bucket: BillBucket.recent,
      statusLabel: 'Open',
      paymentMethod: PaymentMethodType.upi,
      itemsCount: 1,
      subtotal: 342.65,
      discount: 0,
      tax: 0,
      createdAt: sampleOrder.createdAt,
      dailyTokenNumber: 1,
    );
    final html = ReceiptPrinter.buildBillHtml(
      pricedOrder,
      restaurantName: 'Super Sales',
      merchantUpiId: 'merchant@okicici',
      taxPercent: 0,
    );
    expect(html.contains('ROUND OFF'), isTrue);
    expect(html.contains('+₹0.35'), isTrue);
    expect(html.contains('₹343.00'), isTrue);
    expect(html.contains('SCAN TO PAY ₹343.00'), isTrue);
    expect(html.contains('UPI: merchant@okicici'), isTrue);
    expect(html.contains('<svg '), isTrue);

    final pngUri = QrMatrixEncoder.toPngDataUri('upi://pay?pa=merchant@okicici&am=343.00');
    expect(pngUri.startsWith('data:image/png;base64,'), isTrue);
    final pngBytes = base64Decode(pngUri.substring(pngUri.indexOf(',') + 1));
    expect(pngBytes.take(4).toList(), [137, 80, 78, 71]);

    final escBytes = EscPosBuilder.buildSplitBillsBytes(
      pricedOrder,
      restaurantName: 'Super Sales',
      merchantUpiId: 'merchant@okicici',
      taxPercent: 0,
      paperWidthMm: 80,
    );
    final escText = String.fromCharCodes(escBytes);
    expect(escText.contains('ROUND OFF'), isTrue);
    expect(escText.contains('SCAN TO PAY Rs.343.00'), isTrue);
    expect(escBytes.contains(0x1D) && escText.contains('v0'), isTrue);

    // Split bill generates per-split QRs with exact split amount in HTML & ESC/POS
    final splitOrder = pricedOrder.copyWith(
      splitPayments: const [
        {'amount': 143.0, 'method': 'UPI'},
        {'amount': 200.0, 'method': 'Cash'},
      ],
    );
    final splitHtml = ReceiptPrinter.buildBillHtml(
      splitOrder,
      restaurantName: 'Super Sales',
      merchantUpiId: 'merchant@okicici',
      taxPercent: 0,
    );
    expect(splitHtml.contains('SPLIT 1 OF 2'), isTrue);
    expect(splitHtml.contains('SPLIT 2 OF 2'), isTrue);
    expect(splitHtml.contains('SCAN TO PAY ₹143.00'), isTrue);
    expect(splitHtml.contains('SCAN TO PAY ₹200.00'), isTrue);
    expect('<svg '.allMatches(splitHtml).length, 2);

    final splitEscText = String.fromCharCodes(
      EscPosBuilder.buildSplitBillsBytes(
        splitOrder,
        restaurantName: 'Super Sales',
        merchantUpiId: 'merchant@okicici',
        taxPercent: 0,
      ),
    );
    expect(splitEscText.contains('SCAN TO PAY Rs.143.00'), isTrue);
    expect(splitEscText.contains('SCAN TO PAY Rs.200.00'), isTrue);

    // Add-ons / notes print on KOT only, never on Bills
    const notedItem = OrderLineItem(
      name: 'Paneer Tikka',
      quantity: 1,
      unitPrice: 320,
      modifications: ['Extra Cheese'],
      specialInstructions: 'Less spicy',
    );
    final notedOrder = pricedOrder.copyWith(items: const [notedItem]);
    final billNoNotesHtml = ReceiptPrinter.buildBillHtml(
      notedOrder,
      restaurantName: 'Super Sales',
      taxPercent: 0,
    );
    expect(billNoNotesHtml.contains('Extra Cheese'), isFalse);
    expect(billNoNotesHtml.contains('Less spicy'), isFalse);
    final billNoNotesEsc = String.fromCharCodes(
      EscPosBuilder.buildSplitBillsBytes(
        notedOrder,
        restaurantName: 'Super Sales',
        taxPercent: 0,
      ),
    );
    expect(billNoNotesEsc.contains('Extra Cheese'), isFalse);
    expect(billNoNotesEsc.contains('Less spicy'), isFalse);
    final kotWithNotesHtml = ReceiptPrinter.buildKotHtml(
      restaurantName: 'Super Sales',
      kotNumber: 'KOT-1',
      tableName: 'Table 1',
      timestamp: DateTime.now(),
      kotItems: const [notedItem],
    );
    expect(kotWithNotesHtml.contains('Extra Cheese'), isTrue);
    expect(kotWithNotesHtml.contains('Less spicy'), isTrue);
    final kotWithNotesEsc = String.fromCharCodes(
      EscPosBuilder.buildKotBytes(
        restaurantName: 'Super Sales',
        kotNumber: 'KOT-1',
        tableName: 'Table 1',
        timestamp: DateTime.now(),
        kotItems: const [notedItem],
        paperWidthMm: 80,
      ),
    );
    expect(kotWithNotesEsc.contains('Extra Cheese'), isTrue);
    expect(kotWithNotesEsc.contains('Less spicy'), isTrue);

    // Deferred KOT voice plays only when entering Kitchen tab
    state.setKitchenSectionActive(false);
    await state.placeOrder(
      tableName: 'Ac hall - Table 3',
      customerName: 'Voice Test',
      orderType: OrderType.dineIn,
      items: const [OrderLineItem(name: 'Paneer Tikka', quantity: 1, unitPrice: 200)],
      action: 'kot',
    );
    expect(state.pendingKitchenAnnouncementCount, greaterThan(0));
    state.setKitchenSectionActive(true);
    expect(state.pendingKitchenAnnouncementCount, 0);
  });
}

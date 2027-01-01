import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:live_restro/core/api/live_restro_api.dart';
import 'package:live_restro/core/state/app_state.dart';
import 'package:live_restro/core/widgets/bill_search_dialog.dart';
import 'package:live_restro/features/admin/attendance_salary_page.dart';
import 'package:live_restro/features/admin/recipes_page.dart';
import 'package:live_restro/features/admin/stock_management_page.dart';

void main() {
  test('Exact API contracts for Expense, Banquet, Attendance, Recipes, Stock & Bill Search',
      () async {
    final recorded = <({String method, String path, String body})>[];

    final client = MockClient((req) async {
      recorded.add((
        method: req.method,
        path: req.url.path,
        body: req.body,
      ));
      if (req.url.path == '/api/v1/orders/search/by-number/53') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'order': {
                'order_id': 43261,
                'order_number': '53',
                'status': 'settled',
                'order_type': 'dine-in',
                'subtotal': '500.00',
                'tax_amount': '25.00',
                'total': '525.00',
              },
              'items': [
                {'ItemName': 'Sev Tameta', 'Price': '250.00', 'quantity': 2},
              ],
            },
          }),
          200,
        );
      }
      if (req.url.path == '/api/v1/orders/search/by-number/99999') {
        return http.Response(
          jsonEncode({'success': false, 'message': 'Order not found'}),
          404,
        );
      }
      if (req.url.path == '/api/v1/attendance/salary/calculate') {
        return http.Response(
          jsonEncode({
            'success': true,
            'slip': {
              'baseSalary': 15000,
              'presentDays': 20,
              'halfDays': 2,
              'absentDays': 4,
              'bonusOvertime': 500,
              'netSalary': 12615,
              'advanceDeducted': 2000,
              'payable': 10615,
            },
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
    });

    final api = LiveRestroApi(
      baseUrl: 'https://pos.liverestro.com',
      client: client,
    );

    // 1. Bill Search (200 + 404)
    final found = await api.searchOrderByNumber('53');
    expect(found, isNotNull);
    expect(found!['order']['order_id'], 43261);
    expect((found['items'] as List).length, 1);

    final missing = await api.searchOrderByNumber('99999');
    expect(missing, isNull);

    // 2. Expense workflow (reason required on reject default)
    await api.setExpenseStatus('42', 'Approved', reason: 'Looks good');
    await api.setExpenseStatus('42', 'Rejected');
    await api.setExpenseStatus('42', 'Paid', reason: 'Paid cash');

    expect(recorded.any((r) =>
        r.method == 'POST' &&
        r.path == '/api/v1/expenses/42/approve' &&
        jsonDecode(r.body)['reason'] == 'Looks good'), isTrue);
    expect(recorded.any((r) =>
        r.method == 'POST' &&
        r.path == '/api/v1/expenses/42/reject' &&
        jsonDecode(r.body)['reason'] == 'No reason provided'), isTrue);
    expect(recorded.any((r) =>
        r.method == 'POST' &&
        r.path == '/api/v1/expenses/42/paid' &&
        jsonDecode(r.body)['reason'] == 'Paid cash'), isTrue);

    // 3. Banquet payment & cancel/refund
    await api.recordBanquetPayment(
      id: '99',
      paymentStage: 'remaining',
      amountPaid: 5000,
      paymentDate: '2027-01-01',
      paymentMethod: 'upi',
      referenceId: 'TXN123',
      notes: 'Final payment',
    );
    expect(recorded.any((r) =>
        r.method == 'POST' &&
        r.path == '/api/v1/banquets/99/payment' &&
        jsonDecode(r.body)['payment_stage'] == 'remaining' &&
        jsonDecode(r.body)['amount_paid'] == 5000 &&
        jsonDecode(r.body)['payment_method'] == 'upi' &&
        jsonDecode(r.body)['reference_id'] == 'TXN123'), isTrue);

    await api.cancelBanquetBooking(
      id: '99',
      cancellationReason: 'Guest requested cancellation',
      cancellationFee: 5000,
      refundAmount: 0,
      refundMode: 'none',
    );
    final cancelNone = recorded.last;
    expect(cancelNone.path, '/api/v1/banquets/99/cancel');
    expect(jsonDecode(cancelNone.body)['cancellation_fee'], 5000);
    expect(jsonDecode(cancelNone.body)['refund_method'], isNull);

    await api.cancelBanquetBooking(
      id: '99',
      cancellationReason: 'Venue unavailable',
      cancellationFee: 0,
      refundAmount: 10000,
      refundMode: 'full',
      refundMethod: 'upi',
    );
    final cancelFull = recorded.last;
    expect(jsonDecode(cancelFull.body)['cancellation_fee'], 0);
    expect(jsonDecode(cancelFull.body)['refund_amount'], 10000);
    expect(jsonDecode(cancelFull.body)['refund_method'], 'upi');

    // 4. Attendance & Salary
    await api.markAttendance(
      staffId: 238,
      attendanceDate: '2027-01-01',
      status: 'present',
      overtimeHours: 1.5,
    );
    expect(recorded.last.path, '/api/v1/attendance/mark');
    expect(jsonDecode(recorded.last.body)['overtimeHours'], 1.5);

    await api.saveSalaryConfig(
      staffId: 238,
      baseSalary: 15000,
      workingDaysPerMonth: 26,
      overtimeRate: 120,
    );
    expect(recorded.any((r) =>
        r.method == 'POST' && r.path == '/api/v1/attendance/salary/config'),
        isTrue);
    expect(
        recorded.any((r) => r.method == 'PUT' && r.path == '/api/v1/staff/238'),
        isTrue);

    final slip = await api.calculateSalary(staffId: 238, yearMonth: '2027-01');
    expect(slip['payable'], 10615);

    await api.giveStaffSalaryAdvance(
      staffId: 238,
      amount: 2000,
      date: '2027-01-01',
      paymentMethod: 'cash',
      note: 'Medical',
      ownerCode: '123456',
    );
    expect(recorded.last.path, '/api/v1/attendance/salary/advances/238');
    expect(jsonDecode(recorded.last.body)['ownerCode'], '123456');
  });

  testWidgets('BillSearchDialog searches and opens OrderSearchResultPage on 360px phone',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final client = MockClient((req) async {
      if (req.url.path == '/api/v1/orders/search/by-number/53') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'order': {
                'order_id': 43261,
                'order_number': '53',
                'status': 'settled',
                'order_type': 'dine-in',
                'table_id': 13646,
                'subtotal': '500.00',
                'tax_amount': '25.00',
                'total': '525.00',
              },
              'items': [
                {'ItemName': 'Sev Tameta', 'Price': '250.00', 'quantity': 2},
              ],
            },
          }),
          200,
        );
      }
      return http.Response(
          jsonEncode({'success': false, 'message': 'Order not found'}), 404);
    });

    final state = AppState(
      enableLiveSync: true,
      api: LiveRestroApi(baseUrl: 'https://pos.liverestro.com', client: client),
    );

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showBillSearchDialog(ctx),
                child: const Text('Open Search'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Search'));
    await tester.pumpAndSettle();
    expect(find.text('Search Bill by Number'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '53');
    await tester.pump();
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();

    expect(find.text('Order #53'), findsWidgets);
    expect(find.text('Sev Tameta'), findsOneWidget);
    expect(find.textContaining('CGST'), findsOneWidget);
    expect(find.textContaining('SGST'), findsOneWidget);
    state.dispose();
  });

  testWidgets('AttendanceSalaryPage, RecipesPage & StockManagementPage render cleanly on 360px phone',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final client = MockClient((req) async {
      final p = req.url.path;
      if (p == '/api/v1/staff') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {
                'UserID': 238,
                'FirstName': 'Meet',
                'LastName': 'Monani',
                'role': 'owner',
                'status': 'active',
                'salary': '20000.00',
              },
            ],
          }),
          200,
        );
      }
      if (p.startsWith('/api/v1/attendance/monthly/')) {
        return http.Response(
          jsonEncode({'success': true, 'staff': []}),
          200,
        );
      }
      if (p == '/api/v1/recipes') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {'id': 7, 'menu_item_id': 7358, 'name': 'Sev Tameta', 'yield': 1},
            ],
          }),
          200,
        );
      }
      if (p == '/api/v1/recipes/7/resolve/detailed') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'recipe_id': 7,
              'ingredient_count': 1,
              'ingredients': {
                '1': {'name': 'Tomato', 'quantity': 200, 'base_unit': 'g'},
              },
            },
          }),
          200,
        );
      }
      if (p == '/api/v1/recipes/7/cost') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'total_cost': 45.5,
              'cost_breakdown': {
                '1': {
                  'name': 'Tomato',
                  'quantity': 200,
                  'unit': 'g',
                  'total_cost': 45.5,
                },
              },
            },
          }),
          200,
        );
      }
      if (p == '/api/v1/stock/dashboard/summary') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'total_items': 12,
              'low_stock_count': 2,
              'critical_stock_count': 1,
              'total_value': 8450,
            },
          }),
          200,
        );
      }
      if (p == '/api/v1/stock/items') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {
                'id': 1,
                'name': 'Tomato',
                'category': 'Vegetables',
                'base_unit': 'kg',
                'quantity_on_hand': 14.5,
              },
            ],
          }),
          200,
        );
      }
      if (p == '/api/v1/stock/grn') {
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              {
                'id': 10,
                'grn_number': 'GRN-101',
                'supplier_name': 'Fresh Farm',
                'total_amount': 1250,
              },
            ],
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'success': true, 'data': {}}), 200);
    });

    final state = AppState(
      enableLiveSync: true,
      api: LiveRestroApi(baseUrl: 'https://pos.liverestro.com', client: client),
    );

    // Attendance & Salary (all 3 tabs)
    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: const MaterialApp(home: AttendanceSalaryPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Meet Monani'), findsOneWidget);
    await tester.tap(find.text('Calendar View'));
    await tester.pumpAndSettle();
    expect(find.text('Select Staff Member'), findsOneWidget);
    await tester.tap(find.text('Salary Slip'));
    await tester.pumpAndSettle();
    expect(find.text('Config'), findsOneWidget);
    expect(find.text('Calc'), findsOneWidget);
    expect(find.text('Advance'), findsOneWidget);

    // Recipes (Tester + Builder)
    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: const MaterialApp(home: RecipesPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resolve & Calculate'));
    await tester.pumpAndSettle();
    expect(find.textContaining('₹45.50'), findsWidgets);
    await tester.tap(find.text('Recipe Builder'));
    await tester.pumpAndSettle();
    expect(find.text('Sev Tameta'), findsOneWidget);

    // Stock Management (3 tabs)
    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: const MaterialApp(home: StockManagementPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('12'), findsOneWidget);
    expect(find.text('₹8450'), findsOneWidget);
    await tester.tap(find.text('Stock Items'));
    await tester.pumpAndSettle();
    expect(find.text('Tomato'), findsOneWidget);
    await tester.tap(find.text('GRN History'));
    await tester.pumpAndSettle();
    expect(find.text('GRN #GRN-101'), findsOneWidget);
    state.dispose();
  });
}

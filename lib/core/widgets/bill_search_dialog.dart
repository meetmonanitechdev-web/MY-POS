import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'app_toast.dart';

/// Opens the `pos.liverestro.com`-matching "Search Bill by Number" modal.
/// Calls `GET /api/v1/orders/search/by-number/{number}` and navigates to
/// [OrderSearchResultPage] when found.
Future<void> showBillSearchDialog(
  BuildContext context, {
  VoidCallback? onBackToTables,
  VoidCallback? onGoToDashboard,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _BillSearchDialog(
      onBackToTables: onBackToTables,
      onGoToDashboard: onGoToDashboard,
    ),
  );
}

class _BillSearchDialog extends StatefulWidget {
  const _BillSearchDialog({
    this.onBackToTables,
    this.onGoToDashboard,
  });

  final VoidCallback? onBackToTables;
  final VoidCallback? onGoToDashboard;

  @override
  State<_BillSearchDialog> createState() => _BillSearchDialogState();
}

class _BillSearchDialogState extends State<_BillSearchDialog> {
  final _ctrl = TextEditingController();
  bool _searching = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) {
      setState(() => _error = 'Please enter a bill/order number');
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    final state = AppStateScope.of(context);
    try {
      final result = await state.searchOrderByNumber(q);
      if (!mounted) return;
      if (result == null) {
        setState(() {
          _searching = false;
          _error = 'Order not found';
        });
        return;
      }
      final order = Map<String, dynamic>.from(result['order'] as Map);
      final items = (result['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final orderNum = '${order['order_number'] ?? q}';
      showAppToast(context, 'Order found: $orderNum');
      final nav = Navigator.of(context);
      nav.pop();
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => OrderSearchResultPage(
            order: order,
            items: items,
            onBackToTables: widget.onBackToTables,
            onGoToDashboard: widget.onGoToDashboard,
          ),
        ),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = AppState.errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSearch = _ctrl.text.trim().isNotEmpty && !_searching;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
      contentPadding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
      title: Row(
        children: [
          const Icon(Icons.search, color: Color(0xFF2563EB), size: 22),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Search Bill by Number',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
          IconButton(
            onPressed: _searching ? null : () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close, size: 20),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Enter the bill/order number to find and review the order',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
            ),
            const SizedBox(height: 14),
            const Text(
              'Bill/Order Number',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _ctrl,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: 'e.g., ORD-123456 or 1234567890',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFB91C1C),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _searching ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF2563EB),
          ),
          onPressed: canSearch ? _submit : null,
          icon: _searching
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.search, size: 17),
          label: Text(_searching ? 'Searching...' : 'Search'),
        ),
      ],
    );
  }
}

/// Detail page matching `pos.liverestro.com/order-search/[orderId]`.
class OrderSearchResultPage extends StatelessWidget {
  const OrderSearchResultPage({
    super.key,
    required this.order,
    required this.items,
    this.onBackToTables,
    this.onGoToDashboard,
  });

  final Map<String, dynamic> order;
  final List<Map<String, dynamic>> items;
  final VoidCallback? onBackToTables;
  final VoidCallback? onGoToDashboard;

  double _num(dynamic v) =>
      v is num ? v.toDouble() : (double.tryParse('${v ?? 0}') ?? 0.0);

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final orderNumber = '${order['order_number'] ?? order['order_id'] ?? ''}';
    final orderId = '${order['order_id'] ?? ''}';
    final statusRaw = '${order['status'] ?? 'open'}'.toLowerCase();
    final statusLabel = statusRaw.isEmpty
        ? 'Open'
        : statusRaw[0].toUpperCase() + statusRaw.substring(1);
    final orderType = '${order['order_type'] ?? 'Dine-In'}';
    final tableName = '${order['table_name'] ?? ''}';
    final tableId = order['table_id'];
    final customerName = '${order['customer_name'] ?? ''}'.trim();
    final customerPhone = '${order['customer_phone'] ?? ''}'.trim();
    final createdAt = '${order['created_at'] ?? ''}';

    final subtotal = _num(order['subtotal']);
    final discount = _num(order['discount_amount']);
    final taxAmount = _num(order['tax_amount']);
    final serviceCharge = _num(order['service_charge']);
    final total = _num(order['total']);
    final cgst = taxAmount / 2;
    final sgst = taxAmount - cgst;
    final totalQty = items.fold<int>(
      0,
      (s, it) => s + ((it['quantity'] as num?)?.toInt() ?? 0),
    );

    final statusColor = switch (statusRaw) {
      'settled' || 'paid' || 'completed' => const Color(0xFF15803D),
      'cancelled' || 'void' => const Color(0xFFDC2626),
      _ => const Color(0xFF2563EB),
    };

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: Text('Order #$orderNumber'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF111827),
        elevation: 0.5,
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Order #$orderNumber',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusColor.withAlpha(26),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Order ID: $orderId${createdAt.isNotEmpty ? ' • $createdAt' : ''}',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
                const Divider(height: 20),
                _MetaLine('Order Type', orderType),
                if (tableName.isNotEmpty || tableId != null)
                  _MetaLine(
                    'Table',
                    tableName.isNotEmpty ? tableName : 'Table #$tableId',
                  ),
                if (customerName.isNotEmpty)
                  _MetaLine('Customer', customerName),
                if (customerPhone.isNotEmpty) _MetaLine('Phone', customerPhone),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Order Items',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No items in this order',
                      style: TextStyle(color: Color(0xFF6B7280)),
                    ),
                  )
                else ...[
                  const Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Text('Item',
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF6B7280))),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text('Price',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF6B7280))),
                      ),
                      Expanded(
                        flex: 1,
                        child: Text('Qty',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF6B7280))),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text('Total',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF6B7280))),
                      ),
                    ],
                  ),
                  const Divider(height: 12),
                  for (final it in items) ...[
                    Builder(
                      builder: (_) {
                        final name =
                            '${it['ItemName'] ?? it['item_name'] ?? it['name'] ?? 'Item'}';
                        final price = _num(it['Price'] ?? it['price']);
                        final qty = (it['quantity'] as num?)?.toInt() ?? 1;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 5,
                                child: Text(name,
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600)),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  state.formatCurrency(price,
                                      respectHide: false),
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                              Expanded(
                                flex: 1,
                                child: Text('$qty',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700)),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  state.formatCurrency(price * qty,
                                      respectHide: false),
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Price Breakdown',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                _MetaLine('Subtotal',
                    state.formatCurrency(subtotal, respectHide: false)),
                if (discount > 0)
                  _MetaLine('Discount',
                      '-${state.formatCurrency(discount, respectHide: false)}'),
                _MetaLine(
                    'CGST (${state.cgstPercent.toStringAsFixed(1)}%)',
                    state.formatCurrency(cgst, respectHide: false)),
                _MetaLine(
                    'SGST (${state.sgstPercent.toStringAsFixed(1)}%)',
                    state.formatCurrency(sgst, respectHide: false)),
                if (serviceCharge > 0)
                  _MetaLine(
                      'Service Charge',
                      state.formatCurrency(serviceCharge,
                          respectHide: false)),
                const Divider(height: 16),
                Row(
                  children: [
                    const Expanded(
                      child: Text('Total Amount',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w800)),
                    ),
                    Text(
                      state.formatCurrency(total, respectHide: false),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.brandPlum,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Total Items: ${items.length}  |  Total Quantity: $totalQty',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    onBackToTables?.call();
                  },
                  icon: const Icon(Icons.table_restaurant_outlined, size: 17),
                  label: const Text('Back to Table View'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.brandPlum,
                  ),
                  onPressed: () {
                    Navigator.of(context).pop();
                    onGoToDashboard?.call();
                  },
                  icon: const Icon(Icons.dashboard_outlined, size: 17),
                  label: const Text('Go to Dashboard'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style:
                    const TextStyle(fontSize: 13, color: Color(0xFF4B5563))),
          ),
          Text(value,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

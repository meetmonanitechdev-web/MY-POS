import 'package:flutter/material.dart';
import '../data/mock_data.dart';
import '../data/rbac_models.dart';
import '../printing/receipt_printer.dart';
import '../share/ebill_sender.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'app_toast.dart';
import 'customer_details_dialog.dart';
import 'edit_bill_sheet.dart';
import 'settle_payment_dialog.dart';

/// Opens a modal bottom sheet displaying complete bill/order details and actions.
void showOrderDetailSheet(BuildContext context, OrderRecord initialOrder) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _OrderDetailSheet(orderId: initialOrder.id, fallback: initialOrder),
  );
}

class _OrderDetailSheet extends StatefulWidget {
  const _OrderDetailSheet({
    required this.orderId,
    required this.fallback,
  });

  final String orderId;
  final OrderRecord fallback;

  @override
  State<_OrderDetailSheet> createState() => _OrderDetailSheetState();
}

class _OrderDetailSheetState extends State<_OrderDetailSheet> {
  int _subTab = 0;
  double? _loadedFor;
  Future<List<Map<String, dynamic>>>? _history;

  /// One event of the order's history in words.
  Widget _historyRow(Map<String, dynamic> e) {
    final d = e['event_details'] is Map ? e['event_details'] as Map : const {};
    final type = '${e['event_type'] ?? ''}';
    final dishes = d['items_sent'] ?? d['items'];
    final amount = doubleOrNull(
        d['total'] ?? d['amount'] ?? d['paid_amount'] ?? d['refund_due']);
    final lines = [
      if (d['kot_number'] != null) 'KOT #${d['kot_number']}',
      if (dishes is List)
        for (final i in dishes.whereType<Map>())
          '${i['quantity'] ?? 1} × ${i['item_name'] ?? i['name'] ?? ''}',
      if ('${d['action'] ?? ''}'.isNotEmpty) '${d['action']}',
      if ('${d['reason'] ?? ''}'.isNotEmpty) 'Reason: ${d['reason']}',
      if (amount != null)
        '₹${amount.toStringAsFixed(2)}${d['payment_method'] == null ? '' : ' • ${d['payment_method']}'}',
      if (d['printer_name'] != null) 'Printer: ${d['printer_name']}',
      if (e['previous_status'] != null && e['new_status'] != null)
        '${e['previous_status']} → ${e['new_status']}',
    ];
    final who = '${e['staff_name'] ?? ''}'.trim();
    final at = '${e['created_at'] ?? ''}'.replaceFirst('T', ' ');
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        switch (type) {
          'order_created' => 'Order created',
          'items_added' => 'Items added',
          'kot_sent' => 'KOT sent to the kitchen',
          'kot_printed' => 'KOT printed',
          'bill_printed' => 'Bill printed',
          'settlement' => 'Order settled',
          _ => type.replaceAll('_', ' '),
        },
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text([
        '${at.length > 16 ? at.substring(0, 16) : at}${who.isEmpty ? '' : ' • $who'}',
        ...lines,
      ].join('\n')),
    );
  }

  OrderRecord _current(AppState state) => state.allOrders.firstWhere(
        (o) => o.id == state.serverIdOf(widget.orderId),
        orElse: () => widget.fallback,
      );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    if (!state.enableLiveSync) return;
    final order = _current(state);
    // The lists come without items; loaded again when the total changed since
    if (_loadedFor == order.total ||
        (_loadedFor != null && order.items.isNotEmpty)) {
      return;
    }
    _loadedFor = order.total;
    state.loadOrder(order.id, tableName: order.tableName).then((_) {},
        onError: (Object e) {
      if (mounted) {
        showAppToast(context, 'Items not loaded: ${AppState.errorText(e)}',
            isError: true);
      }
    });
  }

  /// A due bill needs to say who owes the money.
  Future<void> _hold(AppState state, OrderRecord order) async {
    if (state.enableLiveSync && order.customerName == 'Walk-in Guest') {
      final customer = await showCustomerDetailsDialog(
        context,
        title: 'Hold as due bill',
        subtitle: 'Who will pay later?',
        initialPhone: order.customerPhone ?? '',
      );
      if (customer == null || !mounted) return;
      state.holdOrder(order.id,
          customerName: customer.name, customerPhone: customer.phone);
    } else {
      state.holdOrder(order.id);
    }
    Navigator.of(context).pop();
  }

  String _formatDateTime(DateTime dt) {
    final day = dt.day.toString().padLeft(2, '0');
    final month = dt.month.toString().padLeft(2, '0');
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$day/$month/${dt.year} • ${hour12.toString().padLeft(2, '0')}:$min $period';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final order = _current(state);
    final orderNumber = order.orderId ?? int.tryParse(order.id);
    final mods = [
      ...state.modifiedOrdersSummary.events,
      ...state.cancelledKotSummary.events,
    ]
        .where((e) => e.orderRef == order.id || e.billNumber == order.billNumber)
        .toList();

    final mergedMap = <String, OrderLineItem>{};
    for (final it in order.items) {
      final k = it.variantKey;
      final prev = mergedMap[k];
      mergedMap[k] = prev != null
          ? prev.copyWith(quantity: prev.quantity + it.quantity)
          : it;
    }
    final mergedItems = mergedMap.values.toList();
    final totalItemQty = mergedItems.fold<int>(0, (s, it) => s + it.quantity);

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        builder: (context, scrollController) {
          return Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFD1D5DB),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${order.billNumber} • ${order.tableName}',
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatDateTime(order.createdAt),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (order.isLoyalty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Loyalty',
                          style: TextStyle(
                            color: Color(0xFF15803D),
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryOrange.withAlpha(24),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        order.statusLabel,
                        style: const TextStyle(
                          color: AppTheme.primaryOrange,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Send E-Bill',
                      icon: const Icon(Icons.send_to_mobile_outlined, size: 20),
                      onPressed: () async {
                        final cust = await showCustomerDetailsDialog(
                          context,
                          title: 'Send E-Bill (${order.billNumber})',
                          subtitle:
                              'Enter mobile to send E-Bill & Google Review link',
                          initialName: order.customerName == 'Walk-in Guest'
                              ? ''
                              : order.customerName,
                          initialPhone: order.customerPhone ?? '',
                          showSendChannels: true,
                        );
                        if (cust == null || !context.mounted) return;
                        final msg = EBillSender.formatEBillMessage(
                          order,
                          restaurantName: state.activeRestaurantName,
                          googleReviewUrl: state.googleReviewUrl,
                        );
                        final apiRes = await state.logEBillSent(
                          billId: order.id,
                          phone: cust.phone,
                          customerName: cust.name,
                          message: msg,
                        );
                        if (apiRes['sent_via_api'] == true) {
                          if (context.mounted) {
                            showAppToast(
                              context,
                              'E-Bill PDF sent to ${cust.phone} via WhatsApp API!',
                            );
                          }
                          return;
                        }
                        final pdfPath = (apiRes['pdf_url'] ?? '').toString();
                        final shareMsg = pdfPath.isNotEmpty
                            ? '$msg\n\nDownload Bill PDF:\n${state.apiBaseUrl}$pdfPath'
                            : msg;
                        if (cust.channel == 'sms') {
                          await EBillSender.sendViaSms(
                            phone: cust.phone,
                            message: shareMsg,
                          );
                        } else {
                          await EBillSender.sendViaWhatsApp(
                            phone: cust.phone,
                            message: shareMsg,
                            order: order,
                            restaurantName: state.activeRestaurantName,
                            restaurantTagline: state.restaurantTagline,
                            restaurantAddress: state.restaurantAddress,
                            restaurantPhone: state.restaurantPhone,
                            restaurantGstin: state.restaurantGstin,
                            restaurantFssai: state.restaurantFssai,
                            restaurantFooter: state.restaurantFooter,
                            paymentQrBase64: state.paymentQrBase64,
                            merchantUpiId: state.merchantUpiId,
                            taxPercent: state.taxPercent,
                            cgstPercent: state.cgstPercent,
                            sgstPercent: state.sgstPercent,
                          );
                        }
                        if (context.mounted) {
                          showAppToast(
                            context,
                            apiRes['whatsapp_configured'] == false
                                ? 'PDF created — set WhatsApp API keys on server for auto-send'
                                : 'E-Bill PDF link ready via ${cust.channel == 'sms' ? 'SMS' : 'WhatsApp'}',
                          );
                        }
                      },
                    ),
                    IconButton(
                      tooltip: 'Print Bill',
                      icon: const Icon(Icons.print_outlined, size: 20),
                      onPressed: () => ReceiptPrinter.printBill(
                        context,
                        state,
                        order,
                        openPreviewIfDesktop: true,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('Summary'),
                        selected: _subTab == 0,
                        onSelected: (_) => setState(() => _subTab = 0),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: Text('Items (${mergedItems.length})'),
                        selected: _subTab == 1,
                        onSelected: (_) => setState(() => _subTab = 1),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: Text('Modifications (${mods.length})'),
                        selected: _subTab == 2,
                        onSelected: (_) => setState(() => _subTab = 2),
                      ),
                      // Only the server keeps it, and only for orders that reached it
                      if (state.enableLiveSync &&
                          orderNumber != null &&
                          state.hasPermission(AppPermission.viewAuditLog)) ...[
                        const SizedBox(width: 6),
                        ChoiceChip(
                          label: const Text('History'),
                          selected: _subTab == 3,
                          onSelected: (_) => setState(() {
                            _subTab = 3;
                            _history =
                                state.apiClient.fetchOrderHistory(orderNumber);
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_subTab == 3)
                      FutureBuilder(
                        future: _history,
                        builder: (_, found) => found.hasError
                            ? Text(AppState.errorText(found.error!))
                            : !found.hasData
                                ? const Center(
                                    child: CircularProgressIndicator())
                                : found.data!.isEmpty
                                    ? const Text('No history for this order')
                                    : Column(children: [
                                        for (final e in found.data!)
                                          _historyRow(e),
                                      ]),
                      ),
                    if (_subTab == 0) ...[
                      // Customer & Order Metadata
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.background,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            _MetaRow(
                              label: 'Customer',
                              value: order.customerName,
                            ),
                            if (order.customerPhone != null &&
                                order.customerPhone!.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              _MetaRow(
                                label: 'Phone',
                                value: order.customerPhone!,
                              ),
                            ],
                            const SizedBox(height: 6),
                            _MetaRow(
                              label: 'Order Type',
                              value: order.orderType.label,
                            ),
                            const SizedBox(height: 6),
                            _MetaRow(
                              label: 'Payment',
                              value: order.paymentMethod.label,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (_subTab == 0 || _subTab == 1) ...[
                      Text(
                        'Ordered Items (${mergedItems.length} • $totalItemQty qty)',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 8),
                      if (mergedItems.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${order.itemsCount} items in ${order.orderType.label} order',
                            style: const TextStyle(color: Color(0xFF4B5563)),
                          ),
                        )
                      else ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'ITEM',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF4B5563),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 48,
                                child: Text(
                                  'QTY',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF4B5563),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 78,
                                child: Text(
                                  'PRICE',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF4B5563),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        ...mergedItems.map(
                          (item) => Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if (item.hasNotes)
                                        Text(
                                          item.notesSummary,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: Color(0xFFB45309),
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                SizedBox(
                                  width: 48,
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFEDE0),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '${item.quantity}',
                                        style: const TextStyle(
                                          color: AppTheme.primaryOrange,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 78,
                                  child: Text(
                                    state.formatCurrency(
                                      item.lineTotal,
                                      respectHide: false,
                                    ),
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                    if (_subTab == 2) ...[
                      if (mods.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'No modifications or cancellations logged for this order.',
                            style: TextStyle(color: Color(0xFF6B7280)),
                          ),
                        )
                      else
                        ...mods.map(
                          (m) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.history, size: 18),
                            title:
                                Text('${m.itemName} (${m.oldQty} → ${m.newQty})'),
                            subtitle: Text(m.reason),
                            trailing: Text(
                              '-${state.formatCurrency(m.removedAmount, respectHide: false)}',
                              style: const TextStyle(
                                color: Color(0xFFDC2626),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                    const Divider(height: 24),
                    _AmountRow(
                      label: 'Subtotal',
                      value: state.formatCurrency(
                        order.subtotal,
                        respectHide: false,
                      ),
                    ),
                    if (order.discount > 0) ...[
                      const SizedBox(height: 4),
                      _AmountRow(
                        label: 'Discount',
                        value:
                            '-${state.formatCurrency(order.discount, respectHide: false)}',
                      ),
                    ],
                    const SizedBox(height: 4),
                    Builder(
                      builder: (_) {
                        final totalRate = state.cgstRate + state.sgstRate;
                        final cgst = totalRate > 0
                            ? order.tax * (state.cgstRate / totalRate)
                            : order.tax / 2;
                        final sgst = order.tax - cgst;
                        final cgstPct = state.cgstPercent.toStringAsFixed(1);
                        final sgstPct = state.sgstPercent.toStringAsFixed(1);
                        return Column(
                          children: [
                            _AmountRow(
                              label: 'CGST ($cgstPct%)',
                              value: state.formatCurrency(
                                cgst,
                                respectHide: false,
                              ),
                            ),
                            const SizedBox(height: 4),
                            _AmountRow(
                              label: 'SGST ($sgstPct%)',
                              value: state.formatCurrency(
                                sgst,
                                respectHide: false,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 16),
                    _AmountRow(
                      label: 'Total',
                      value: state.formatCurrency(
                        order.total,
                        respectHide: false,
                      ),
                      emphasize: true,
                    ),
                  ],
                ),
              ),
              if (order.bucket != BillBucket.settled && !order.isCancelled)
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
                  ),
                  child: Row(
                    children: [
                      if (order.bucket == BillBucket.recent) ...[
                        OutlinedButton(
                          onPressed: () => _hold(state, order),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                          ),
                          child: const Text('Hold'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      OutlinedButton.icon(
                        onPressed: () => showEditBillSheet(context, order),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.primaryOrange,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () async {
                            final settled =
                                await showSettlePaymentDialog(context, order);
                            if (settled && context.mounted) {
                              Navigator.of(context).pop();
                            }
                          },
                          child: const Text('Settle Bill'),
                        ),
                      ),
                    ],
                  ),
                )
              else if (order.bucket == BillBucket.settled && !order.isCancelled)
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
                  ),
                  child: Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            ReceiptPrinter.printBill(context, state, order),
                        icon: const Icon(Icons.print_outlined, size: 17),
                        label: const Text('Print'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () async {
                            final refused = await state.refundOrder(order.id);
                            if (context.mounted) {
                              showAppToast(
                                context,
                                refused == null
                                    ? 'Refund issued (${order.billNumber})'
                                    : 'Not refunded: $refused',
                                isError: refused != null,
                              );
                              Navigator.of(context).pop();
                            }
                          },
                          icon: const Icon(Icons.currency_rupee, size: 17),
                          label: const Text('Issue Refund'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(color: Color(0xFF6B7280), fontSize: 13),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: emphasize ? 16 : 13,
      fontWeight: emphasize ? FontWeight.bold : FontWeight.w500,
      color: emphasize ? const Color(0xFF111827) : const Color(0xFF4B5563),
    );

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: style),
        Text(value, style: style),
      ],
    );
  }
}

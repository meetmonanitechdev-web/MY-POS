import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/printing/receipt_printer.dart';
import '../../core/data/rbac_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/edit_bill_sheet.dart';
import '../../core/widgets/order_detail_sheet.dart';
import '../../core/widgets/settle_payment_dialog.dart';

/// Bills operational screen with 3 inner tabs: Recent, Settled, Hold.
class BillsScreen extends StatefulWidget {
  const BillsScreen({
    super.key,
    this.initialTabIndex = 0,
  });

  final int initialTabIndex;

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex,
    );
  }

  @override
  void didUpdateWidget(covariant BillsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTabIndex != widget.initialTabIndex) {
      _tabController.animateTo(widget.initialTabIndex);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final allOrders = state.allOrders;

    return Column(
      children: [
        Container(
          color: Colors.white,
          child: TabBar(
            controller: _tabController,
            indicatorColor: AppTheme.primaryOrange,
            labelColor: AppTheme.primaryOrange,
            unselectedLabelColor: const Color(0xFF6B7280),
            tabs: const [
              Tab(text: 'Recent'),
              Tab(text: 'Settled'),
              Tab(text: 'Hold'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _RecentBillsTab(
                orders: (allOrders
                        .where(
                          (o) =>
                              o.bucket != BillBucket.hold && !o.isCancelled,
                        )
                        .toList()
                      ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
                    .take(20)
                    .toList(),
              ),
              _SettledBillsTab(
                orders: allOrders
                    .where(
                      (o) => o.bucket == BillBucket.settled && !o.isCancelled,
                    )
                    .toList()
                  ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
              ),
              _HoldBillsTab(
                orders: allOrders
                    .where(
                      (o) => o.bucket == BillBucket.hold && !o.isCancelled,
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BillsList extends StatelessWidget {
  const _BillsList({
    required this.orders,
    required this.emptyMessage,
    this.isRecentTab = false,
  });

  final List<OrderRecord> orders;
  final String emptyMessage;
  final bool isRecentTab;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);

    if (orders.isEmpty) {
      return Center(
        child: Text(
          emptyMessage,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: const Color(0xFF6B7280),
              ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: orders.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final order = orders[index];
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showOrderDetailSheet(context, order),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${order.billNumber} • ${order.tableName}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (order.isLoyalty) ...[
                        const SizedBox(width: 6),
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
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF15803D),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),
                      Builder(
                        builder: (context) {
                          final badgeText = isRecentTab &&
                                  order.bucket == BillBucket.settled &&
                                  !order.isComplimentary
                              ? 'Paid'
                              : order.statusLabel;
                          final isGreen = badgeText == 'Paid' ||
                              badgeText == 'Settled';
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isGreen
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              badgeText,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: isGreen
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFFB45309),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${order.customerName} • ${order.orderType.label} • ${order.itemsCount} ${order.itemsCount == 1 ? 'item' : 'items'}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF4B5563),
                    ),
                  ),
                  if (order.splitPayments.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEDE9FE),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.call_split,
                              size: 14, color: Color(0xFF5B21B6)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              order.splitSummary,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF5B21B6),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${order.paymentMethod.label}  •  ${state.formatCurrency(order.total, respectHide: false)}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      if (order.bucket != BillBucket.settled &&
                          !order.isCancelled) ...[
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          onPressed: () => showEditBillSheet(context, order),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                          ),
                          icon: const Icon(Icons.edit_outlined, size: 15),
                          label: const Text('Edit'),
                        ),
                        const SizedBox(width: 6),
                        FilledButton.tonal(
                          onPressed: () =>
                              showSettlePaymentDialog(context, order),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          child: const Text('Settle'),
                        ),
                      ],
                    ],
                  ),
                  if (order.bucket == BillBucket.settled &&
                      !order.isCancelled) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (state.enableLiveSync &&
                            order.orderId != null &&
                            state.hasPermission(AppPermission.createOrder))
                          OutlinedButton.icon(
                            onPressed: () => _repeat(context, state, order),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                            ),
                            icon: const Icon(Icons.repeat, size: 14),
                            label: const Text('Repeat'),
                          ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            (PaymentMethodType, String)? picked;
                            final chosen = await showDialog<
                                (PaymentMethodType, String)>(
                              context: context,
                              builder: (dCtx) => StatefulBuilder(
                                builder: (dCtx, setD) {
                                  const opts = [
                                    (PaymentMethodType.cash, 'Cash', Icons.payments_outlined),
                                    (PaymentMethodType.upi, 'UPI', Icons.qr_code_scanner),
                                    (PaymentMethodType.card, 'Card', Icons.credit_card),
                                    (PaymentMethodType.online, 'Wallet', Icons.account_balance_wallet_outlined),
                                    (PaymentMethodType.due, 'Credit', Icons.assignment_outlined),
                                    (PaymentMethodType.online, 'Complimentary', Icons.card_giftcard),
                                  ];
                                  final current = opts.firstWhere(
                                    (o) => order.isComplimentary
                                        ? o.$2 == 'Complimentary'
                                        : o.$1 == order.paymentMethod,
                                  );
                                  final selected =
                                      picked ?? (current.$1, current.$2);
                                  return AlertDialog(
                                    insetPadding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 24),
                                    title: const Text('Update Payment Method'),
                                    content: SizedBox(
                                      width: 360,
                                      child: LayoutBuilder(
                                        builder: (ctx, box) {
                                          final tileW =
                                              ((box.maxWidth - 16) / 3)
                                                  .clamp(76.0, 120.0);
                                          return Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Container(
                                                width: double.infinity,
                                                padding:
                                                    const EdgeInsets.all(10),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFFEFF6FF),
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(order.billNumber,
                                                        style: const TextStyle(
                                                            fontWeight:
                                                                FontWeight
                                                                    .w800)),
                                                    Text(
                                                        '${order.customerName} • ₹${order.total.toStringAsFixed(2)}',
                                                        style: const TextStyle(
                                                            fontSize: 12,
                                                            color: Color(
                                                                0xFF4B5563))),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(height: 10),
                                              Text(
                                                'Current: ${order.paymentMethod.label}',
                                                style: const TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight:
                                                        FontWeight.w700),
                                              ),
                                              const SizedBox(height: 10),
                                              Wrap(
                                                spacing: 8,
                                                runSpacing: 8,
                                                children: opts.map((opt) {
                                                  final (m, label, icon) = opt;
                                                  final sel =
                                                      selected.$2 == label;
                                                  return InkWell(
                                                    onTap: () => setD(
                                                        () => picked = (m, label)),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            10),
                                                    child: Container(
                                                      width: tileW,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          vertical: 10),
                                                      decoration: BoxDecoration(
                                                        color: sel
                                                            ? const Color(
                                                                0xFFF3E8FF)
                                                            : Colors.white,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(10),
                                                        border: Border.all(
                                                          color: sel
                                                              ? AppTheme
                                                                  .brandPlum
                                                              : const Color(
                                                                  0xFFE5E7EB),
                                                          width: sel ? 1.8 : 1,
                                                        ),
                                                      ),
                                                      child: Column(
                                                        children: [
                                                          Icon(icon, size: 18),
                                                          const SizedBox(
                                                              height: 4),
                                                          Text(label,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: const TextStyle(
                                                                  fontSize:
                                                                      11.5,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600)),
                                                        ],
                                                      ),
                                                    ),
                                                  );
                                                }).toList(),
                                              ),
                                              const SizedBox(height: 8),
                                              const Center(
                                                child: Text(
                                                  'Payment method will be updated immediately',
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      color: Color(0xFF6B7280)),
                                                ),
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.of(dCtx).pop(),
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: AppTheme.brandPlum,
                                        ),
                                        onPressed: () =>
                                            Navigator.of(dCtx).pop(selected),
                                        child: const Text('Update'),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            );
                            if (chosen != null && context.mounted) {
                              final (method, label) = chosen;
                              final refused =
                                  await state.updateSettledPaymentMethod(
                                order.id,
                                method,
                                serverCode: switch (label) {
                                  'Wallet' => 'wallet',
                                  'Complimentary' => 'complimentary',
                                  _ => method.name,
                                },
                              );
                              if (context.mounted) {
                                showAppToast(
                                  context,
                                  refused == null
                                      ? 'Payment updated to $label'
                                      : 'Not updated: $refused',
                                  isError: refused != null,
                                );
                              }
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                          ),
                          icon: const Icon(Icons.payments_outlined, size: 14),
                          label: const Text('Payment'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            String mode =
                                order.typedDiscount > 0 ? 'flat' : 'none';
                            final ctrl = TextEditingController(
                              text: order.typedDiscount > 0
                                  ? order.typedDiscount.toStringAsFixed(0)
                                  : '',
                            );
                            final result = await showDialog<double>(
                              context: context,
                              builder: (dCtx) => StatefulBuilder(
                                builder: (dCtx, setD) => AlertDialog(
                                  title: Text(
                                      'Update Discount (${order.billNumber})'),
                                  content: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Subtotal: ₹${order.subtotal.toStringAsFixed(2)}  •  Current: ₹${order.discount.toStringAsFixed(2)}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF6B7280),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      SegmentedButton<String>(
                                        showSelectedIcon: false,
                                        segments: const [
                                          ButtonSegment(
                                              value: 'percent',
                                              label: Text('%')),
                                          ButtonSegment(
                                              value: 'flat', label: Text('₹')),
                                          ButtonSegment(
                                              value: 'none',
                                              label: Text('None')),
                                        ],
                                        selected: {mode},
                                        onSelectionChanged: (s) =>
                                            setD(() => mode = s.first),
                                      ),
                                      if (mode != 'none') ...[
                                        const SizedBox(height: 10),
                                        TextField(
                                          controller: ctrl,
                                          autofocus: true,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          decoration: InputDecoration(
                                            labelText: mode == 'percent'
                                                ? 'Discount (%)'
                                                : 'Discount Amount (₹)',
                                            border: const OutlineInputBorder(),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.of(dCtx).pop(),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () {
                                        if (mode == 'none') {
                                          Navigator.of(dCtx).pop(0.0);
                                          return;
                                        }
                                        final val =
                                            double.tryParse(ctrl.text.trim()) ??
                                                0.0;
                                        final discAmt = mode == 'percent'
                                            ? order.subtotal *
                                                (val.clamp(0.0, 100.0) / 100.0)
                                            : val.clamp(0.0, order.subtotal);
                                        Navigator.of(dCtx).pop(discAmt);
                                      },
                                      child: const Text('Update'),
                                    ),
                                  ],
                                ),
                              ),
                            );
                            if (result != null && context.mounted) {
                              final refused = await state.updateSettledDiscount(
                                  order.id, result);
                              if (context.mounted) {
                                showAppToast(
                                  context,
                                  refused == null
                                      ? 'Discount updated'
                                      : 'Not updated: $refused',
                                  isError: refused != null,
                                );
                              }
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                          ),
                          icon: const Icon(Icons.sell_outlined, size: 14),
                          label: const Text('Discount'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              ReceiptPrinter.printBill(context, state, order),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                          ),
                          icon: const Icon(Icons.print_outlined, size: 14),
                          label: const Text('Print'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RecentBillsTab extends StatefulWidget {
  const _RecentBillsTab({required this.orders});

  final List<OrderRecord> orders;

  @override
  State<_RecentBillsTab> createState() => _RecentBillsTabState();
}

class _RecentBillsTabState extends State<_RecentBillsTab> {
  OrderType? _typeFilter;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final filtered = _typeFilter == null
        ? widget.orders
        : widget.orders.where((o) => o.orderType == _typeFilter).toList();

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('All'),
                        selected: _typeFilter == null,
                        onSelected: (_) => setState(() => _typeFilter = null),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Dine-in'),
                        selected: _typeFilter == OrderType.dineIn,
                        onSelected: (_) =>
                            setState(() => _typeFilter = OrderType.dineIn),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Pickup'),
                        selected: _typeFilter == OrderType.pickup,
                        onSelected: (_) =>
                            setState(() => _typeFilter = OrderType.pickup),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Delivery'),
                        selected: _typeFilter == OrderType.delivery,
                        onSelected: (_) =>
                            setState(() => _typeFilter = OrderType.delivery),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Refresh Recent Bills',
                icon: const Icon(Icons.refresh, size: 20),
                onPressed: state.refreshData,
              ),
            ],
          ),
        ),
        Expanded(
          child: _BillsList(
            orders: filtered,
            emptyMessage: 'No recent bills right now.',
            isRecentTab: true,
          ),
        ),
      ],
    );
  }
}

class _HoldBillsTab extends StatelessWidget {
  const _HoldBillsTab({required this.orders});

  final List<OrderRecord> orders;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final heldCarts = state.heldCartOrders;
    if (orders.isEmpty && heldCarts.isEmpty) {
      return const Center(
        child: Text(
          'No bills on hold.',
          style: TextStyle(color: Color(0xFF6B7280)),
        ),
      );
    }
    if (heldCarts.isEmpty) {
      return _BillsList(
        orders: orders,
        emptyMessage: 'No bills on hold.',
      );
    }
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (heldCarts.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'HELD CART ORDERS',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF6B7280),
              ),
            ),
          ),
          ...heldCarts.map(
            (h) => Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFFEF3C7),
                  child: Icon(Icons.pause_circle_outline,
                      color: Color(0xFFB45309)),
                ),
                title: Text(
                  '${h.tableName} • ${h.heldBy.isNotEmpty ? h.heldBy : '${h.guestCount} guest(s)'}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(h.items.isEmpty
                    ? '${h.totalQty} item(s)'
                    : '${h.items.length} item(s) • ₹${h.items.fold<double>(0.0, (s, i) => s + i.lineTotal).toStringAsFixed(2)}'),
                trailing: IconButton(
                  tooltip: 'Discard Held Order',
                  icon: const Icon(Icons.delete_outline,
                      color: Color(0xFFDC2626)),
                  onPressed: () => state.discardHeldCartOrder(h.id),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (orders.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'DUE / HELD BILLS',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF6B7280),
              ),
            ),
          ),
          ...orders.map(
            (order) => Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                onTap: () => showOrderDetailSheet(context, order),
                title: Text('${order.billNumber} • ${order.tableName}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    '${order.customerName} • ₹${order.total.toStringAsFixed(2)}'),
                trailing: FilledButton.tonal(
                  onPressed: () => showSettlePaymentDialog(context, order),
                  child: const Text('Settle'),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SettledBillsTab extends StatefulWidget {
  const _SettledBillsTab({required this.orders});

  final List<OrderRecord> orders;

  @override
  State<_SettledBillsTab> createState() => _SettledBillsTabState();
}

class _SettledBillsTabState extends State<_SettledBillsTab> {
  String _search = '';
  String _datePreset = 'All';
  OrderType? _typeFilter;
  PaymentMethodType? _paymentFilter;
  bool _showFilters = false;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final q = _search.trim().toLowerCase();

    final filtered = widget.orders.where((o) {
      if (_typeFilter != null && o.orderType != _typeFilter) return false;
      if (_paymentFilter != null && o.paymentMethod != _paymentFilter) {
        return false;
      }
      final d = DateTime(o.createdAt.year, o.createdAt.month, o.createdAt.day);
      if (_datePreset == 'Today' && d != today) return false;
      if (_datePreset == 'This Week' && today.difference(d).inDays > 7) {
        return false;
      }
      if (_datePreset == 'This Month' &&
          (o.createdAt.year != now.year || o.createdAt.month != now.month)) {
        return false;
      }
      if (_datePreset == 'Last 30 Days' && today.difference(d).inDays > 30) {
        return false;
      }
      if (q.isNotEmpty) {
        final match = o.billNumber.toLowerCase().contains(q) ||
            o.customerName.toLowerCase().contains(q) ||
            (o.customerPhone ?? '').toLowerCase().contains(q) ||
            o.tableName.toLowerCase().contains(q) ||
            o.total.toStringAsFixed(0).contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: 'Search bill no., customer, phone, table...',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () =>
                        setState(() => _showFilters = !_showFilters),
                    icon: const Icon(Icons.tune, size: 16),
                    label: const Text('Filters'),
                  ),
                ],
              ),
              if (_showFilters) ...[
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final p in const [
                        'All',
                        'Today',
                        'This Week',
                        'This Month',
                        'Last 30 Days',
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(p),
                            selected: _datePreset == p,
                            onSelected: (_) =>
                                setState(() => _datePreset = p),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<OrderType?>(
                        initialValue: _typeFilter,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Order Type',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('All Types'),
                          ),
                          ...OrderType.values.map(
                            (t) => DropdownMenuItem(
                              value: t,
                              child: Text(t.label),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => _typeFilter = v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<PaymentMethodType?>(
                        initialValue: _paymentFilter,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Payment',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('All Methods'),
                          ),
                          ...PaymentMethodType.values.map(
                            (p) => DropdownMenuItem(
                              value: p,
                              child: Text(p.label),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => _paymentFilter = v),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _BillsList(
            orders: filtered,
            emptyMessage: 'No settled bills yet.',
          ),
        ),
      ],
    );
  }
}

/// Makes the same order again, on the same table. It goes to the kitchen from the order screen.
Future<void> _repeat(
    BuildContext context, AppState state, OrderRecord order) async {
  final table = state.tables.where((t) => t.id == order.tableId).firstOrNull;
  if (table != null && (table.activeOrderId ?? '').isNotEmpty) {
    showAppToast(context,
        '${table.name} has an open order. Settle it first, then repeat this one.',
        isError: true);
    return;
  }
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Repeat order?'),
      content: Text('A new order with the same dishes is made'
          '${table == null ? '' : ' on ${table.name}'}. '
          'Open it to send it to the kitchen.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Repeat')),
      ],
    ),
  );
  if (yes != true) return;
  final refused = await state.repeatOrder(order);
  if (context.mounted) {
    showAppToast(context, refused ?? 'New order made',
        isError: refused != null);
  }
}

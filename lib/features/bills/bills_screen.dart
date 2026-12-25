import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/printing/receipt_printer.dart';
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
                              o.bucket == BillBucket.recent && !o.isCancelled,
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
                    .toList(),
              ),
              _BillsList(
                orders: allOrders
                    .where(
                      (o) => o.bucket == BillBucket.hold && !o.isCancelled,
                    )
                    .toList(),
                emptyMessage: 'No bills on hold.',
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
  });

  final List<OrderRecord> orders;
  final String emptyMessage;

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
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.background,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          order.statusLabel,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${order.customerName} • ${order.orderType.label} • ${order.itemsCount} items',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF4B5563),
                    ),
                  ),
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
                        OutlinedButton.icon(
                          onPressed: () async {
                            final chosen = await showDialog<PaymentMethodType>(
                              context: context,
                              builder: (dCtx) => SimpleDialog(
                                title: Text('Update Payment (${order.billNumber})'),
                                children: PaymentMethodType.values
                                    .map(
                                      (m) => SimpleDialogOption(
                                        onPressed: () =>
                                            Navigator.of(dCtx).pop(m),
                                        child: Text(m.label),
                                      ),
                                    )
                                    .toList(),
                              ),
                            );
                            if (chosen != null && context.mounted) {
                              await state.updateSettledPaymentMethod(
                                order.id,
                                chosen,
                              );
                              if (context.mounted) {
                                showAppToast(
                                  context,
                                  'Payment updated to ${chosen.label}',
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
                            final ctrl = TextEditingController(
                              text: order.discount > 0
                                  ? order.discount.toStringAsFixed(0)
                                  : '',
                            );
                            final newDisc = await showDialog<double>(
                              context: context,
                              builder: (dCtx) => AlertDialog(
                                title: Text('Discount (${order.billNumber})'),
                                content: TextField(
                                  controller: ctrl,
                                  autofocus: true,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  decoration: const InputDecoration(
                                    labelText: 'Discount Amount (₹)',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.of(dCtx).pop(),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.of(dCtx).pop(
                                      double.tryParse(ctrl.text.trim()) ?? 0,
                                    ),
                                    child: const Text('Apply'),
                                  ),
                                ],
                              ),
                            );
                            if (newDisc != null && context.mounted) {
                              await state.updateBillItems(
                                order.id,
                                order.items,
                                discountAmount: newDisc,
                              );
                              if (context.mounted) {
                                showAppToast(context, 'Discount updated');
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
    final filtered = _typeFilter == null
        ? widget.orders
        : widget.orders.where((o) => o.orderType == _typeFilter).toList();

    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
        Expanded(
          child: _BillsList(
            orders: filtered,
            emptyMessage: 'No bills for today yet.',
          ),
        ),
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

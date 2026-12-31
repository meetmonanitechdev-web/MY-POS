import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/csv_downloader.dart';
import '../../core/widgets/app_toast.dart';

/// Full POS Report Page matching Web POS Reports (SS3-SS5):
/// - `< Previous`, `Date: DD-MM-YYYY`, `Next >`, `Today` / `Current`
/// - Green `CSV` download button, Red `Print` button, Blue `Export` button
/// - Strictly scoped to Daily / Weekly / Monthly / specialized report type
/// - 10 Sales Metric cards + Hourly Bar Chart + Payment Donut Chart + Order Type Bar Chart + Breakdown tables
class ReportDetailPage extends StatefulWidget {
  const ReportDetailPage({
    super.key,
    required this.reportId,
    required this.title,
    this.initialDate,
  });

  final String reportId;
  final String title;
  final DateTime? initialDate;

  @override
  State<ReportDetailPage> createState() => _ReportDetailPageState();
}

class _ReportDetailPageState extends State<ReportDetailPage> {
  late DateTime _anchorDate;

  @override
  void initState() {
    super.initState();
    final now = widget.initialDate ?? DateTime.now();
    _anchorDate = DateTime(now.year, now.month, now.day);
  }

  String _isoDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _dmyDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

  (DateTime, DateTime) get _dateRange {
    switch (widget.reportId) {
      case 'weekly':
        final end = DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day, 23, 59, 59);
        final start = DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day)
            .subtract(const Duration(days: 6));
        return (start, end);
      case 'monthly':
        final start = DateTime(_anchorDate.year, _anchorDate.month, 1);
        final nextMonth = DateTime(_anchorDate.year, _anchorDate.month + 1, 1);
        final end = nextMonth.subtract(const Duration(seconds: 1));
        return (start, end);
      case 'advanced':
        final end = DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day, 23, 59, 59);
        final start = DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day)
            .subtract(const Duration(days: 29));
        return (start, end);
      default:
        // Daily & item/payment/hourly/audit reports default to the selected day
        final start = DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day);
        final end = DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day, 23, 59, 59);
        return (start, end);
    }
  }

  void _stepPeriod(int dir) {
    setState(() {
      switch (widget.reportId) {
        case 'weekly':
          _anchorDate = _anchorDate.add(Duration(days: 7 * dir));
        case 'monthly':
          _anchorDate = DateTime(_anchorDate.year, _anchorDate.month + dir, 1);
        case 'advanced':
          _anchorDate = _anchorDate.add(Duration(days: 30 * dir));
        default:
          _anchorDate = _anchorDate.add(Duration(days: dir));
      }
    });
  }

  void _resetToToday() {
    final now = DateTime.now();
    setState(() => _anchorDate = DateTime(now.year, now.month, now.day));
  }

  String _buildCsv(
    List<OrderRecord> valid,
    Map<PaymentMethodType, ({int count, double amount})> payMap,
    Map<OrderType, ({int count, double amount})> typeMap,
  ) {
    final buf = StringBuffer();
    final (start, end) = _dateRange;
    buf.writeln('Report,"${widget.title}"');
    buf.writeln('Period,"${_isoDate(start)} to ${_isoDate(end)}"');
    buf.writeln('');
    buf.writeln('Metric,Value');
    buf.writeln('Total Revenue,${valid.fold<double>(0, (s, o) => s + o.total).toStringAsFixed(2)}');
    buf.writeln('Total Orders,${valid.length}');
    buf.writeln('Total Discount,${valid.fold<double>(0, (s, o) => s + o.discount).toStringAsFixed(2)}');
    buf.writeln('Total Tax,${valid.fold<double>(0, (s, o) => s + o.tax).toStringAsFixed(2)}');
    buf.writeln('');
    buf.writeln('Payment Method,Count,Amount');
    for (final m in PaymentMethodType.values) {
      final b = payMap[m]!;
      buf.writeln('${m.label},${b.count},${b.amount.toStringAsFixed(2)}');
    }
    buf.writeln('');
    buf.writeln('Order Type,Orders,Revenue');
    for (final t in OrderType.values) {
      final b = typeMap[t]!;
      buf.writeln('${t.label},${b.count},${b.amount.toStringAsFixed(2)}');
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final (start, end) = _dateRange;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final canGoNext = !_anchorDate.isAtSameMomentAs(today) &&
        _anchorDate.isBefore(today);

    final orders = state.reportOrders(start, end);
    final valid = state.reportSales(start, end);

    final totalRev = valid.fold<double>(0, (s, o) => s + o.total);
    final totalDisc = valid.fold<double>(0, (s, o) => s + o.discount);
    final totalTax = valid.fold<double>(0, (s, o) => s + o.tax);
    final compOrders = orders.where((o) => o.isComplimentary).toList();
    final cancOrders = orders.where((o) => o.isCancelled).toList();
    final dueOrders = orders
        .where((o) =>
            !o.isCancelled &&
            !o.isComplimentary &&
            (state.enableLiveSync
                ? o.bucket == BillBucket.hold
                : o.paymentMethod == PaymentMethodType.due))
        .toList();

    final payMap = <PaymentMethodType, ({int count, double amount})>{
      for (final m in PaymentMethodType.values)
        m: (
          count: valid.where((o) => o.paidBy.containsKey(m)).length,
          amount: valid.fold<double>(0, (s, o) => s + (o.paidBy[m] ?? 0)),
        ),
    };
    final typeMap = <OrderType, ({int count, double amount})>{
      for (final t in OrderType.values)
        t: (
          count: valid.where((o) => o.orderType == t).length,
          amount: valid
              .where((o) => o.orderType == t)
              .fold<double>(0, (s, o) => s + o.total),
        ),
    };

    final hourlyMap = <int, ({int orders, double revenue})>{};
    for (final o in valid) {
      final h = o.createdAt.hour;
      final cur = hourlyMap[h] ?? (orders: 0, revenue: 0.0);
      hourlyMap[h] = (orders: cur.orders + 1, revenue: cur.revenue + o.total);
    }

    final itemTotals = <String, ({int qty, double revenue})>{};
    for (final o in valid) {
      for (final it in o.items) {
        final cur = itemTotals[it.name] ?? (qty: 0, revenue: 0.0);
        itemTotals[it.name] = (
          qty: cur.qty + it.quantity,
          revenue: cur.revenue + it.lineTotal,
        );
      }
    }
    final topItems = itemTotals.entries.toList()
      ..sort((a, b) => b.value.revenue.compareTo(a.value.revenue));

    final modEvents = state.modifiedOrdersSummary.events
        .where((e) => !e.createdAt.isBefore(start) && !e.createdAt.isAfter(end))
        .toList();
    final canEvents = state.cancelledKotSummary.events
        .where((e) => !e.createdAt.isBefore(start) && !e.createdAt.isAfter(end))
        .toList();

    final headingDate = widget.reportId == 'daily'
        ? _isoDate(_anchorDate)
        : (widget.reportId == 'monthly'
            ? '${_anchorDate.year}-${_anchorDate.month.toString().padLeft(2, '0')}'
            : '${_isoDate(start)} to ${_isoDate(end)}');

    final csvData = _buildCsv(valid, payMap, typeMap);
    final csvFilename =
        '${widget.reportId}_report_${_isoDate(_anchorDate)}.csv';

    final metricCards = [
      (
        'Total Revenue',
        state.formatCurrency(totalRev, respectHide: false),
        'Latest metrics',
        const Color(0xFFECFDF5),
        const Color(0xFF16A34A),
      ),
      (
        'Total Orders',
        '${valid.length}',
        'Latest metrics',
        const Color(0xFFEFF6FF),
        const Color(0xFF2563EB),
      ),
      (
        'Dine-In',
        state.formatCurrency(typeMap[OrderType.dineIn]!.amount, respectHide: false),
        '${typeMap[OrderType.dineIn]!.count} orders',
        const Color(0xFFF5F3FF),
        const Color(0xFF7C3AED),
      ),
      (
        'Pickup',
        state.formatCurrency(typeMap[OrderType.pickup]!.amount, respectHide: false),
        '${typeMap[OrderType.pickup]!.count} orders',
        const Color(0xFFECFEFF),
        const Color(0xFF0D9488),
      ),
      (
        'Delivery',
        state.formatCurrency(typeMap[OrderType.delivery]!.amount, respectHide: false),
        '${typeMap[OrderType.delivery]!.count} orders',
        const Color(0xFFECFDF5),
        const Color(0xFF059669),
      ),
      (
        'Total Discount',
        state.formatCurrency(totalDisc, respectHide: false),
        'Latest metrics',
        const Color(0xFFFDF2F8),
        const Color(0xFFDB2777),
      ),
      (
        'Complimentary Orders',
        '${compOrders.length}',
        '${state.formatCurrency(compOrders.fold<double>(0, (s, o) => s + o.subtotal), respectHide: false)} waived',
        const Color(0xFFFEF2F2),
        const Color(0xFFDC2626),
      ),
      (
        'Cancelled Orders',
        '${cancOrders.length}',
        state.formatCurrency(cancOrders.fold<double>(0, (s, o) => s + o.subtotal), respectHide: false),
        const Color(0xFFF8FAFC),
        const Color(0xFF475569),
      ),
      (
        'Due Orders',
        state.formatCurrency(dueOrders.fold<double>(0, (s, o) => s + o.total), respectHide: false),
        '${dueOrders.length} orders',
        const Color(0xFFFFFBEB),
        const Color(0xFFD97706),
      ),
      (
        'Total Tax',
        state.formatCurrency(totalTax, respectHide: false),
        'Latest metrics',
        const Color(0xFFEEF2FF),
        const Color(0xFF4338CA),
      ),
    ];

    final genTime =
        '${now.month}/${now.day}/${now.year}, ${now.hour > 12 ? now.hour - 12 : (now.hour == 0 ? 12 : now.hour)}:${now.minute.toString().padLeft(2, '0')} ${now.hour >= 12 ? 'PM' : 'AM'}';

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Top Controls Bar: < Previous | Date | Next > on single line, plus Today & CSV
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: () => _stepPeriod(-1),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.chevron_left, size: 17),
                          SizedBox(width: 2),
                          Text('Previous', style: TextStyle(fontSize: 12.5)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _anchorDate,
                            firstDate: DateTime(2020),
                            lastDate: today,
                          );
                          if (picked != null) {
                            setState(() => _anchorDate = picked);
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFD1D5DB)),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _dmyDate(_anchorDate),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 14,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: canGoNext ? () => _stepPeriod(1) : null,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Next', style: TextStyle(fontSize: 12.5)),
                          SizedBox(width: 2),
                          Icon(Icons.chevron_right, size: 17),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    FilledButton(
                      onPressed: _resetToToday,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                      ),
                      child: Text(
                        widget.reportId == 'monthly'
                            ? 'This Month'
                            : (widget.reportId == 'weekly'
                                ? 'This Week'
                                : 'Today'),
                      ),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: () async {
                        final msg = await downloadCsvFile(
                          filename: csvFilename,
                          csvContent: csvData,
                        );
                        if (context.mounted) showAppToast(context, msg);
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                      ),
                      icon: const Icon(Icons.table_chart_outlined, size: 16),
                      label: const Text('CSV'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Column(
              children: [
                Text(
                  '${widget.title} - $headingDate',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Generated on $genTime',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 10 Pastel Sales Metric Cards (SS3)
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 1000
                  ? 5
                  : (constraints.maxWidth >= 600 ? 3 : 2);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  mainAxisExtent: 98,
                ),
                itemCount: metricCards.length,
                itemBuilder: (_, idx) {
                  final (label, val, sub, bg, fg) = metricCards[idx];
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border(left: BorderSide(color: fg, width: 3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF374151),
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            val,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: fg,
                            ),
                          ),
                        ),
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
          const SizedBox(height: 16),

          // Specialized table if Item-wise / Audit / Staff report
          if (widget.reportId == 'items') ...[
            _BreakdownTableCard(
              title: 'Item-wise Sales Breakdown',
              headers: const ['Item', 'Qty', 'Revenue'],
              rows: topItems.isEmpty
                  ? const [
                      ['No items sold in this period', '0', '₹0.00'],
                    ]
                  : topItems
                      .take(30)
                      .map(
                        (e) => [
                          e.key,
                          '${e.value.qty}',
                          state.formatCurrency(e.value.revenue, respectHide: false),
                        ],
                      )
                      .toList(),
            ),
            const SizedBox(height: 14),
          ],
          if (widget.reportId == 'mod_items' || widget.reportId == 'mod_orders') ...[
            _BreakdownTableCard(
              title: 'Post-Bill Modifications',
              headers: const ['Bill', 'Item', 'Reason'],
              rows: modEvents.isEmpty
                  ? const [
                      ['No modifications', '—', '0'],
                    ]
                  : modEvents
                      .map((e) => [e.billNumber, e.itemName, e.reason])
                      .toList(),
            ),
            const SizedBox(height: 14),
          ],
          if (widget.reportId == 'staff' && state.enableLiveSync) ...[
            _BreakdownTableCard(
              title: 'Staff Performance',
              headers: const ['Staff', 'Orders', 'Revenue'],
              rows: [
                for (final s in state.reportStaff(start, end))
                  [
                    '${s['name'] ?? ''}',
                    '${s['orders_created'] ?? 0}',
                    state.formatCurrency(
                      doubleOrNull(s['total_revenue']) ?? 0,
                      respectHide: false,
                    ),
                  ],
              ],
            ),
            const SizedBox(height: 14),
          ],
          if (widget.reportId == 'cancelled_kot') ...[
            _BreakdownTableCard(
              title: 'Cancelled KOT Items',
              headers: const ['Table', 'Item', 'Removed'],
              rows: canEvents.isEmpty
                  ? const [
                      ['No cancelled KOTs', '—', '₹0.00'],
                    ]
                  : canEvents
                      .map(
                        (e) => [
                          e.tableName,
                          '${e.itemName} (${e.oldQty}->${e.newQty})',
                          '-₹${e.removedAmount.toStringAsFixed(2)}',
                        ],
                      )
                      .toList(),
            ),
            const SizedBox(height: 14),
          ],

          // Hourly Revenue Distribution Bar Chart (SS4)
          _ChartSectionCard(
            title: 'Hourly Revenue Distribution',
            child: _SimpleBarChart(
              bars: (hourlyMap.entries.toList()
                    ..sort((a, b) => a.key.compareTo(b.key)))
                  .map(
                    (e) => (
                      label: '${e.key.toString().padLeft(2, '0')}:00',
                      value: e.value.revenue,
                    ),
                  )
                  .toList(),
              barColor: const Color(0xFF2563EB),
            ),
          ),
          const SizedBox(height: 14),

          // Payment Methods Donut Chart (SS4-5)
          _ChartSectionCard(
            title: 'Payment Methods',
            child: _PaymentDonutChart(payMap: payMap),
          ),
          const SizedBox(height: 14),

          // Order Type Distribution Bar Chart (SS5)
          _ChartSectionCard(
            title: 'Order Type Distribution',
            child: _SimpleBarChart(
              bars: OrderType.values
                  .where((t) => typeMap[t]!.amount > 0 || typeMap[t]!.count > 0)
                  .map(
                    (t) => (
                      label: t.label.toUpperCase(),
                      value: typeMap[t]!.amount,
                    ),
                  )
                  .toList(),
              barColor: const Color(0xFF8B5CF6),
            ),
          ),
          const SizedBox(height: 14),

          // Payment Methods Breakdown Table (SS5)
          _BreakdownTableCard(
            title: 'Payment Methods Breakdown',
            headers: const ['Payment Method', 'Count', 'Amount'],
            rows: PaymentMethodType.values
                .where((m) => payMap[m]!.count > 0 || payMap[m]!.amount > 0)
                .map(
                  (m) => [
                    m.label.toUpperCase(),
                    '${payMap[m]!.count}',
                    state.formatCurrency(payMap[m]!.amount, respectHide: false),
                  ],
                )
                .toList(),
          ),
          const SizedBox(height: 14),

          // Order Type Breakdown Table (SS5)
          _BreakdownTableCard(
            title: 'Order Type Breakdown',
            headers: const ['Order Type', 'Orders', 'Revenue'],
            rows: OrderType.values
                .where((t) => typeMap[t]!.count > 0 || typeMap[t]!.amount > 0)
                .map(
                  (t) => [
                    t.label.toUpperCase(),
                    '${typeMap[t]!.count}',
                    state.formatCurrency(typeMap[t]!.amount, respectHide: false),
                  ],
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}

class _ChartSectionCard extends StatelessWidget {
  const _ChartSectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _SimpleBarChart extends StatelessWidget {
  const _SimpleBarChart({required this.bars, required this.barColor});

  final List<({String label, double value})> bars;
  final Color barColor;

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) {
      return const SizedBox(
        height: 90,
        child: Center(
          child: Text(
            'No data for this period',
            style: TextStyle(color: Color(0xFF6B7280)),
          ),
        ),
      );
    }
    final maxVal = bars.fold<double>(1, (m, b) => math.max(m, b.value));
    return SizedBox(
      height: 155,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: bars.map((b) {
          final frac = (b.value / maxVal).clamp(0.05, 1.0);
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    '₹${b.value.toStringAsFixed(0)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF374151),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Flexible(
                    child: FractionallySizedBox(
                      heightFactor: frac,
                      child: Container(
                        width: 44,
                        decoration: BoxDecoration(
                          color: barColor,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    b.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF4B5563),
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _PaymentDonutChart extends StatelessWidget {
  const _PaymentDonutChart({required this.payMap});

  final Map<PaymentMethodType, ({int count, double amount})> payMap;

  @override
  Widget build(BuildContext context) {
    final entries = payMap.entries
        .where((e) => e.value.amount > 0)
        .toList();
    if (entries.isEmpty) {
      return const SizedBox(
        height: 90,
        child: Center(
          child: Text(
            'No payments recorded in this period',
            style: TextStyle(color: Color(0xFF6B7280)),
          ),
        ),
      );
    }
    const colors = [
      Color(0xFF2563EB),
      Color(0xFF16A34A),
      Color(0xFF8B5CF6),
      Color(0xFFF59E0B),
      Color(0xFFEF4444),
    ];
    final total = entries.fold<double>(0, (s, e) => s + e.value.amount);
    return Wrap(
      spacing: 20,
      runSpacing: 12,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 130,
          height: 130,
          child: CustomPaint(
            painter: _DonutPainter(
              slices: [
                for (var i = 0; i < entries.length; i++)
                  (
                    fraction: entries[i].value.amount / total,
                    color: colors[i % colors.length],
                  ),
              ],
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < entries.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: colors[i % colors.length],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${entries[i].key.label.toUpperCase()}: ₹${entries[i].value.amount.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({required this.slices});

  final List<({double fraction, Color color})> slices;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 14;
    var startAngle = -math.pi / 2;
    for (final s in slices) {
      final sweep = s.fraction * 2 * math.pi;
      final paint = Paint()
        ..color = s.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 26;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweep,
        false,
        paint,
      );
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => true;
}

class _BreakdownTableCard extends StatelessWidget {
  const _BreakdownTableCard({
    required this.title,
    required this.headers,
    required this.rows,
  });

  final String title;
  final List<String> headers;
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 4,
                child: Text(
                  headers[0],
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF4B5563),
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  headers[1],
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF4B5563),
                  ),
                ),
              ),
              Expanded(
                flex: 3,
                child: Text(
                  headers[2],
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF4B5563),
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 14),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'No records in this period',
                style: TextStyle(color: Color(0xFF6B7280)),
              ),
            )
          else
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: Text(
                        r[0],
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        r[1],
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        r[2],
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

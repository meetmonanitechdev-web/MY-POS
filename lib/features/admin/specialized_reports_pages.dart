import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/data/rbac_models.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/csv_downloader.dart';
import '../../core/widgets/app_toast.dart';
import 'stock_forms.dart';

part 'cashier_closing_page.dart';
part 'server_reports.dart';

String _dmy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// SS 2-3: Item-wise Sales Report
class ItemWiseSalesReportPage extends StatefulWidget {
  const ItemWiseSalesReportPage({super.key});

  @override
  State<ItemWiseSalesReportPage> createState() =>
      _ItemWiseSalesReportPageState();
}

class _ItemWiseSalesReportPageState extends State<ItemWiseSalesReportPage> {
  late DateTime _fromDate;
  late DateTime _toDate;
  OrderType? _orderType;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _fromDate = DateTime(now.year, now.month, now.day);
    _toDate = DateTime(now.year, now.month, now.day);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final start = DateTime(_fromDate.year, _fromDate.month, _fromDate.day);
    final end = DateTime(_toDate.year, _toDate.month, _toDate.day, 23, 59, 59);
    final orders = state
        .reportSales(start, end)
        .where((o) => _orderType == null || o.orderType == _orderType)
        .toList();

    final map = <String, ({int qty, int orders, double revenue})>{};
    for (final o in orders) {
      final seenInOrder = <String>{};
      for (final it in o.items) {
        final cur = map[it.name] ?? (qty: 0, orders: 0, revenue: 0.0);
        final incOrder = seenInOrder.add(it.name) ? 1 : 0;
        map[it.name] = (
          qty: cur.qty + it.quantity,
          orders: cur.orders + incOrder,
          revenue: cur.revenue + it.lineTotal,
        );
      }
    }
    final items = map.entries.toList()
      ..sort((a, b) => b.value.revenue.compareTo(a.value.revenue));
    final totalQty = items.fold<int>(0, (s, e) => s + e.value.qty);
    final totalRev = items.fold<double>(0, (s, e) => s + e.value.revenue);
    final avgPrice = totalQty > 0 ? totalRev / totalQty : 0.0;

    final csvBuf = StringBuffer()
      ..writeln('Item Name,Qty Sold,Orders,Revenue,Avg Price/Unit,% Contribution');
    for (final e in items) {
      final avg = e.value.qty > 0 ? e.value.revenue / e.value.qty : 0.0;
      final pct = totalRev > 0 ? (e.value.revenue / totalRev) * 100 : 0.0;
      csvBuf.writeln(
        '"${e.key}",${e.value.qty},${e.value.orders},${e.value.revenue.toStringAsFixed(2)},${avg.toStringAsFixed(2)},${pct.toStringAsFixed(2)}%',
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Item-wise Sales Report'),
        actions: [
          FilledButton.icon(
            onPressed: () async {
              final msg = await downloadCsvFile(
                filename: 'item_wise_sales_${_iso(_fromDate)}_${_iso(_toDate)}.csv',
                csvContent: csvBuf.toString(),
              );
              if (context.mounted) showAppToast(context, msg);
            },
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
            icon: const Icon(Icons.table_chart_outlined, size: 16),
            label: const Text('CSV'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _ReportCardShell(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _DateBox(
                  label: 'From',
                  date: _fromDate,
                  onPick: (d) => setState(() => _fromDate = d),
                ),
                _DateBox(
                  label: 'To',
                  date: _toDate,
                  onPick: (d) => setState(() => _toDate = d),
                ),
                SizedBox(
                  width: 135,
                  child: DropdownButtonFormField<OrderType?>(
                    initialValue: _orderType,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Type',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('All Types')),
                      ...OrderType.values.map(
                        (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                      ),
                    ],
                    onChanged: (v) => setState(() => _orderType = v),
                  ),
                ),
                ActionChip(
                  label: const Text('Today'),
                  backgroundColor: const Color(0xFFDBEAFE),
                  onPressed: () {
                    final now = DateTime.now();
                    setState(() {
                      _fromDate = DateTime(now.year, now.month, now.day);
                      _toDate = DateTime(now.year, now.month, now.day);
                    });
                  },
                ),
                ActionChip(
                  label: const Text('7 Days'),
                  backgroundColor: const Color(0xFFDCFCE7),
                  onPressed: () {
                    final now = DateTime.now();
                    final today = DateTime(now.year, now.month, now.day);
                    setState(() {
                      _fromDate = today.subtract(const Duration(days: 6));
                      _toDate = today;
                    });
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(
              'Item-wise Sales Report (${_iso(_fromDate)} to ${_iso(_toDate)})',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 14),
          _KpiGrid(cards: [
            ('Unique Items', '${items.length}', 'Distinct dishes', const Color(0xFFEFF6FF), const Color(0xFF1D4ED8)),
            ('Total Quantity', '$totalQty', 'Units sold', const Color(0xFFF0FDF4), const Color(0xFF15803D)),
            ('Total Revenue', '₹${totalRev.toStringAsFixed(2)}', 'Item sales', const Color(0xFFF5F3FF), const Color(0xFF7C3AED)),
            ('Avg Price/Unit', '₹${avgPrice.toStringAsFixed(2)}', 'Weighted avg', const Color(0xFFFFFBEB), const Color(0xFFD97706)),
          ]),
          const SizedBox(height: 14),
          _ReportCardShell(
            title: 'Top Items by Revenue',
            child: _SimpleBarViz(
              bars: items
                  .take(6)
                  .map((e) => (label: e.key, value: e.value.revenue))
                  .toList(),
              color: const Color(0xFF8B5CF6),
            ),
          ),
          const SizedBox(height: 14),
          _ReportCardShell(
            title: 'Revenue Contribution %',
            child: _SimpleDonutViz(
              slices: items
                  .take(6)
                  .map((e) => (label: e.key, value: e.value.revenue))
                  .toList(),
            ),
          ),
          const SizedBox(height: 14),
          _ReportCardShell(
            title: 'Item-wise Sales Details',
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Item Name')),
                  DataColumn(label: Text('Qty Sold'), numeric: true),
                  DataColumn(label: Text('Orders'), numeric: true),
                  DataColumn(label: Text('Revenue'), numeric: true),
                  DataColumn(label: Text('Avg Price/Unit'), numeric: true),
                  DataColumn(label: Text('% Contribution'), numeric: true),
                ],
                rows: items.map((e) {
                  final avg = e.value.qty > 0 ? e.value.revenue / e.value.qty : 0.0;
                  final pct = totalRev > 0 ? (e.value.revenue / totalRev) * 100 : 0.0;
                  return DataRow(cells: [
                    DataCell(Text(e.key)),
                    DataCell(Text('${e.value.qty}')),
                    DataCell(Text('${e.value.orders}')),
                    DataCell(Text('₹${e.value.revenue.toStringAsFixed(2)}')),
                    DataCell(Text('₹${avg.toStringAsFixed(2)}')),
                    DataCell(Text('${pct.toStringAsFixed(2)}%')),
                  ]);
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// SS 4-5: Payment Method Breakdown
class PaymentBreakdownReportPage extends StatefulWidget {
  const PaymentBreakdownReportPage({super.key});

  @override
  State<PaymentBreakdownReportPage> createState() =>
      _PaymentBreakdownReportPageState();
}

class _PaymentBreakdownReportPageState
    extends State<PaymentBreakdownReportPage> {
  String _mode = 'Daily';
  late DateTime _anchorDate;
  late DateTime _customFrom;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _anchorDate = DateTime(now.year, now.month, now.day);
    _customFrom = _anchorDate.subtract(const Duration(days: 6));
  }

  (DateTime, DateTime) get _range {
    final end = DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day, 23, 59, 59);
    return switch (_mode) {
      'Weekly' => (_anchorDate.subtract(const Duration(days: 6)), end),
      'Monthly' => (DateTime(_anchorDate.year, _anchorDate.month, 1), end),
      'Custom' => (DateTime(_customFrom.year, _customFrom.month, _customFrom.day), end),
      _ => (DateTime(_anchorDate.year, _anchorDate.month, _anchorDate.day), end),
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final (start, end) = _range;
    final valid = state.reportSales(start, end);

    final map = <PaymentMethodType, ({int count, double amount})>{
      for (final m in PaymentMethodType.values)
        m: (
          count: valid.where((o) => o.paidBy.containsKey(m)).length,
          amount: valid.fold<double>(0, (s, o) => s + (o.paidBy[m] ?? 0)),
        ),
    };
    final activeMethods = PaymentMethodType.values
        .where((m) => map[m]!.count > 0 || map[m]!.amount > 0)
        .toList();
    final totalAmt = valid.fold<double>(0, (s, o) => s + o.total);
    final totalTxns = valid.length;
    final avgTxn = totalTxns > 0 ? totalAmt / totalTxns : 0.0;
    final topMethod = activeMethods.isEmpty
        ? 'NONE'
        : (activeMethods.toList()..sort((a, b) => map[b]!.amount.compareTo(map[a]!.amount)))
            .first
            .label
            .toUpperCase();

    final csvBuf = StringBuffer()..writeln('Method,Count,Amount,% of Total,Avg per Txn');
    for (final m in activeMethods) {
      final b = map[m]!;
      final pct = totalAmt > 0 ? (b.amount / totalAmt) * 100 : 0.0;
      final avg = b.count > 0 ? b.amount / b.count : 0.0;
      csvBuf.writeln(
        '${m.label.toUpperCase()},${b.count},${b.amount.toStringAsFixed(2)},${pct.toStringAsFixed(1)}%,${avg.toStringAsFixed(2)}',
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Payment Method Breakdown'),
        actions: [
          FilledButton.icon(
            onPressed: () async {
              final msg = await downloadCsvFile(
                filename: 'payment_breakdown_${_iso(_anchorDate)}.csv',
                csvContent: csvBuf.toString(),
              );
              if (context.mounted) showAppToast(context, msg);
            },
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
            icon: const Icon(Icons.table_chart_outlined, size: 16),
            label: const Text('CSV'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _ReportCardShell(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Report Mode', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ['Daily', 'Weekly', 'Monthly', 'Custom'].map((m) {
                    final sel = _mode == m;
                    return ChoiceChip(
                      label: Text(m),
                      selected: sel,
                      selectedColor: const Color(0xFF2563EB),
                      labelStyle: TextStyle(
                        color: sel ? Colors.white : const Color(0xFF374151),
                        fontWeight: FontWeight.w700,
                      ),
                      onSelected: (_) => setState(() => _mode = m),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (_mode == 'Custom') ...[
                      _DateBox(
                        label: 'From',
                        date: _customFrom,
                        onPick: (d) => setState(() => _customFrom = d),
                      ),
                      const SizedBox(width: 8),
                    ] else
                      IconButton(
                        icon: const Icon(Icons.chevron_left),
                        onPressed: () => setState(
                          () => _anchorDate = _anchorDate.subtract(const Duration(days: 1)),
                        ),
                      ),
                    Expanded(
                      child: _DateBox(
                        label: _mode == 'Custom' ? 'To' : 'Select Date',
                        date: _anchorDate,
                        onPick: (d) => setState(() => _anchorDate = d),
                      ),
                    ),
                    if (_mode != 'Custom')
                      IconButton(
                        icon: const Icon(Icons.chevron_right),
                        onPressed: () => setState(
                          () => _anchorDate = _anchorDate.add(const Duration(days: 1)),
                        ),
                      ),
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () {
                        final now = DateTime.now();
                        setState(() => _anchorDate = DateTime(now.year, now.month, now.day));
                      },
                      child: const Text('Today'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _KpiGrid(cards: [
            ('Total Amount', '₹${totalAmt.toStringAsFixed(0)}', 'Revenue collected', const Color(0xFFF0FDF4), const Color(0xFF15803D)),
            ('Transaction Count', totalTxns.toString().padLeft(2, '0'), 'Total transactions', const Color(0xFFEFF6FF), const Color(0xFF1D4ED8)),
            ('Avg per Transaction', '₹${avgTxn.toStringAsFixed(0)}', 'Average value', const Color(0xFFF5F3FF), const Color(0xFF7C3AED)),
            ('Payment Methods', '${activeMethods.length}', 'Unique methods', const Color(0xFFFFFBEB), const Color(0xFFD97706)),
          ]),
          const SizedBox(height: 14),
          _ReportCardShell(
            title: 'Payment Method Distribution',
            child: _SimpleDonutViz(
              slices: activeMethods
                  .map((m) => (label: m.label.toUpperCase(), value: map[m]!.amount))
                  .toList(),
            ),
          ),
          const SizedBox(height: 14),
          _ReportCardShell(
            title: 'Payment Methods Detailed Breakdown',
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Method')),
                  DataColumn(label: Text('Count'), numeric: true),
                  DataColumn(label: Text('Amount'), numeric: true),
                  DataColumn(label: Text('% of Total'), numeric: true),
                  DataColumn(label: Text('Avg per Txn'), numeric: true),
                ],
                rows: [
                  ...activeMethods.map((m) {
                    final b = map[m]!;
                    final pct = totalAmt > 0 ? (b.amount / totalAmt) * 100 : 0.0;
                    final avg = b.count > 0 ? b.amount / b.count : 0.0;
                    return DataRow(cells: [
                      DataCell(Text(m.label.toUpperCase())),
                      DataCell(Text('${b.count}')),
                      DataCell(Text('₹${b.amount.toStringAsFixed(0)}')),
                      DataCell(Text('${pct.toStringAsFixed(1)}%')),
                      DataCell(Text('₹${avg.toStringAsFixed(0)}')),
                    ]);
                  }),
                  DataRow(cells: [
                    const DataCell(Text('TOTAL', style: TextStyle(fontWeight: FontWeight.w800))),
                    DataCell(Text(totalTxns.toString().padLeft(2, '0'), style: const TextStyle(fontWeight: FontWeight.w800))),
                    DataCell(Text('₹${totalAmt.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w800))),
                    const DataCell(Text('100%', style: TextStyle(fontWeight: FontWeight.w800))),
                    DataCell(Text('₹${avgTxn.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.w800))),
                  ]),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _InsightBox(
            title: '💡 Payment Method Insights',
            bg: const Color(0xFFEFF6FF),
            border: const Color(0xFFBFDBFE),
            fg: const Color(0xFF1E3A8A),
            bullets: [
              'Top payment method: $topMethod',
              'Unique payment methods: ${activeMethods.length}',
              'Average transaction value: ₹${avgTxn.toStringAsFixed(0)}',
            ],
          ),
          const SizedBox(height: 10),
          const _InsightBox(
            title: '🎯 Recommendations',
            bg: const Color(0xFFFFFBEB),
            border: const Color(0xFFFDE68A),
            fg: const Color(0xFF78350F),
            bullets: [
              'Monitor payment method distribution for growth trends',
              'Ensure all payment gateways are functioning optimally',
              'Use this data for daily financial reconciliation',
            ],
          ),
        ],
      ),
    );
  }
}

/// SS 6-9: Hourly Distribution Report
class HourlyDistributionReportPage extends StatefulWidget {
  const HourlyDistributionReportPage({super.key});

  @override
  State<HourlyDistributionReportPage> createState() =>
      _HourlyDistributionReportPageState();
}

class _HourlyDistributionReportPageState
    extends State<HourlyDistributionReportPage> {
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
  }

  String _hourLabel(int h) {
    final p = h >= 12 ? 'PM' : 'AM';
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '${h12.toString().padLeft(2, '0')}:00 $p';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final start = DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    final end = DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day, 23, 59, 59);
    final valid = state.reportSales(start, end);

    final hourly = <int, ({int orders, int items, double revenue})>{};
    for (final o in valid) {
      final h = o.createdAt.hour;
      final cur = hourly[h] ?? (orders: 0, items: 0, revenue: 0.0);
      hourly[h] = (
        orders: cur.orders + 1,
        items: cur.items + o.itemsCount,
        revenue: cur.revenue + o.total,
      );
    }
    final sortedHours = hourly.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final totalRev = valid.fold<double>(0, (s, o) => s + o.total);
    final totalItems = valid.fold<int>(0, (s, o) => s + o.itemsCount);
    final peakEntry = sortedHours.isEmpty
        ? null
        : (sortedHours.toList()..sort((a, b) => b.value.revenue.compareTo(a.value.revenue))).first;
    final peakLabel = peakEntry != null ? _hourLabel(peakEntry.key) : '—';
    final activeHours = sortedHours.length;
    final avgOrdersHr = activeHours > 0 ? valid.length / activeHours : 0.0;

    final csvBuf = StringBuffer()..writeln('Time,Orders,Items Sold,Revenue,Avg Order Value,Status');
    for (final e in sortedHours) {
      final avg = e.value.orders > 0 ? e.value.revenue / e.value.orders : 0.0;
      final isPeak = peakEntry != null && e.key == peakEntry.key;
      csvBuf.writeln(
        '${_hourLabel(e.key)},${e.value.orders},${e.value.items},${e.value.revenue.toStringAsFixed(2)},${avg.toStringAsFixed(2)},${isPeak ? 'Peak' : 'Normal'}',
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hourly Distribution Report'),
        actions: [
          FilledButton.icon(
            onPressed: () async {
              final msg = await downloadCsvFile(
                filename: 'hourly_report_${_iso(_selectedDate)}.csv',
                csvContent: csvBuf.toString(),
              );
              if (context.mounted) showAppToast(context, msg);
            },
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
            icon: const Icon(Icons.table_chart_outlined, size: 16),
            label: const Text('CSV'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _ReportCardShell(
            child: _DateBox(
              label: 'Select Date',
              date: _selectedDate,
              onPick: (d) => setState(() => _selectedDate = d),
            ),
          ),
          const SizedBox(height: 14),
          _KpiGrid(cards: [
            ('Total Revenue', '₹${totalRev.toStringAsFixed(0)}', 'For the day', const Color(0xFFF0FDF4), const Color(0xFF15803D)),
            ('Total Orders', '${valid.length}', 'Orders created', const Color(0xFFEFF6FF), const Color(0xFF1D4ED8)),
            ('Items Sold', totalItems.toString().padLeft(2, '0'), 'Total quantity', const Color(0xFFF5F3FF), const Color(0xFF7C3AED)),
            ('Peak Hour', peakLabel, 'Highest sales', const Color(0xFFFFFBEB), const Color(0xFFD97706)),
          ]),
          const SizedBox(height: 14),
          _ReportCardShell(
            title: 'Hourly Sales Distribution',
            child: _SimpleBarViz(
              bars: sortedHours
                  .map((e) => (label: '${e.key.toString().padLeft(2, '0')}:00', value: e.value.revenue))
                  .toList(),
              color: const Color(0xFF2563EB),
            ),
          ),
          const SizedBox(height: 14),
          _ReportCardShell(
            title: 'Hourly Breakdown',
            child: sortedHours.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: Text('No orders on this date')),
                  )
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Time')),
                        DataColumn(label: Text('Orders'), numeric: true),
                        DataColumn(label: Text('Items Sold'), numeric: true),
                        DataColumn(label: Text('Revenue'), numeric: true),
                        DataColumn(label: Text('Avg Order Value'), numeric: true),
                        DataColumn(label: Text('Status')),
                      ],
                      rows: sortedHours.map((e) {
                        final avg = e.value.orders > 0 ? e.value.revenue / e.value.orders : 0.0;
                        final isPeak = peakEntry != null && e.key == peakEntry.key;
                        return DataRow(cells: [
                          DataCell(Text('${_hourLabel(e.key)}${isPeak ? ' 🔥' : ''}')),
                          DataCell(Text('${e.value.orders}')),
                          DataCell(Text('${e.value.items}')),
                          DataCell(Text('₹${e.value.revenue.toStringAsFixed(0)}')),
                          DataCell(Text('₹${avg.toStringAsFixed(0)}')),
                          DataCell(
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isPeak ? const Color(0xFFFFEDD5) : const Color(0xFFF3F4F6),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                isPeak ? 'Peak' : 'Normal',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: isPeak ? const Color(0xFFC2410C) : const Color(0xFF4B5563),
                                ),
                              ),
                            ),
                          ),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
          const SizedBox(height: 14),
          _ReportCardShell(
            title: '📈 Operating Hours Analysis',
            child: _KpiGrid(cards: [
              ('Active Hours', '$activeHours', 'Hours with orders', const Color(0xFFEFF6FF), const Color(0xFF1D4ED8)),
              ('Avg Orders per Hour', avgOrdersHr.toStringAsFixed(1), 'Across active hours', const Color(0xFFF0FDF4), const Color(0xFF15803D)),
              ('Busiest Period', peakLabel, 'Peak operating hour', const Color(0xFFF5F3FF), const Color(0xFF7C3AED)),
            ]),
          ),
          const SizedBox(height: 14),
          _InsightBox(
            title: '💡 Peak Hours Insight',
            bg: const Color(0xFFEFF6FF),
            border: const Color(0xFFBFDBFE),
            fg: const Color(0xFF1E3A8A),
            bullets: [
              'Peak operating hour: $peakLabel',
              'Active hours today: $activeHours hours',
              'Average orders per hour: ${avgOrdersHr.toStringAsFixed(1)}',
            ],
          ),
          const SizedBox(height: 10),
          const _InsightBox(
            title: '🎯 Staffing Recommendations',
            bg: const Color(0xFFFFFBEB),
            border: const Color(0xFFFDE68A),
            fg: const Color(0xFF78350F),
            bullets: [
              'Increase staff during peak hours for faster service',
              'Schedule maintenance and cleaning during low-traffic hours',
              'Prepare ingredients ahead of peak hours',
            ],
          ),
        ],
      ),
    );
  }
}

/// SS 10-11: Item Modifications Report
class ItemModificationsReportPage extends StatefulWidget {
  const ItemModificationsReportPage({super.key});

  @override
  State<ItemModificationsReportPage> createState() =>
      _ItemModificationsReportPageState();
}

class _ItemModificationsReportPageState
    extends State<ItemModificationsReportPage> {
  int _tab = 0; // 0 Overview, 1 By Staff, 2 By Order
  late DateTime _fromDate;
  late DateTime _toDate;
  String _typeFilter = 'All Types';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _toDate = DateTime(now.year, now.month, now.day);
    _fromDate = _toDate.subtract(const Duration(days: 7));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final start = DateTime(_fromDate.year, _fromDate.month, _fromDate.day);
    final end = DateTime(_toDate.year, _toDate.month, _toDate.day, 23, 59, 59);
    // A change after both the KOT and the bill is in both lists
    final seen = <String>{};
    final allEvents = [
      ...state.reportChanges(start, end, cancelledKot: false),
      ...state.reportChanges(start, end, cancelledKot: true),
    ].where((e) {
      if (!seen.add('${e.orderRef}|${e.itemName}|${e.createdAt}|'
          '${e.oldQty}|${e.newQty}')) {
        return false;
      }
      if (_typeFilter == 'Deleted' && e.newQty > 0) return false;
      if (_typeFilter == 'Modified' && e.newQty <= 0) return false;
      return true;
    }).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Item Modifications Report')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              ChoiceChip(
                label: const Text('Overview'),
                selected: _tab == 0,
                onSelected: (_) => setState(() => _tab = 0),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('By Staff'),
                selected: _tab == 1,
                onSelected: (_) => setState(() => _tab = 1),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('By Order'),
                selected: _tab == 2,
                onSelected: (_) => setState(() => _tab = 2),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _ReportCardShell(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _DateBox(
                      label: 'From',
                      date: _fromDate,
                      onPick: (d) => setState(() => _fromDate = d),
                    ),
                    _DateBox(
                      label: 'To',
                      date: _toDate,
                      onPick: (d) => setState(() => _toDate = d),
                    ),
                    SizedBox(
                      width: 140,
                      child: DropdownButtonFormField<String>(
                        initialValue: _typeFilter,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Type',
                          border: OutlineInputBorder(),
                        ),
                        items: const ['All Types', 'Deleted', 'Modified']
                            .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _typeFilter = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () => state.syncFromApi(),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                  ),
                  child: const Text('Refresh'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _ReportCardShell(
            title: _tab == 0
                ? 'Modification Events (${allEvents.length})'
                : (_tab == 1 ? 'Modifications by Staff' : 'Modifications by Order'),
            child: allEvents.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: Text('No item modifications in this period')),
                  )
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Type')),
                        DataColumn(label: Text('Item')),
                        DataColumn(label: Text('Change')),
                        DataColumn(label: Text('Reason')),
                      ],
                      rows: allEvents.map((e) {
                        final isDeleted = e.newQty == 0;
                        final diff = (e.oldQty - e.newQty).abs();
                        return DataRow(cells: [
                          DataCell(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isDeleted ? Icons.close : Icons.edit_outlined,
                                  size: 16,
                                  color: isDeleted
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFFD97706),
                                ),
                                const SizedBox(width: 4),
                                Text(isDeleted ? 'Deleted' : 'Modified'),
                              ],
                            ),
                          ),
                          DataCell(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(e.itemName, style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(
                                  'Order #${e.billNumber}',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
                                ),
                              ],
                            ),
                          ),
                          DataCell(
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                e.newQty < e.oldQty ? '$diff removed' : '$diff updated',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFB91C1C),
                                ),
                              ),
                            ),
                          ),
                          DataCell(Text(e.reason)),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// SS 12: Modified Orders & Cancelled KOT Report Page
class AuditSummaryReportPage extends StatefulWidget {
  const AuditSummaryReportPage({super.key, required this.isCancelledKot});

  final bool isCancelledKot;

  @override
  State<AuditSummaryReportPage> createState() => _AuditSummaryReportPageState();
}

class _AuditSummaryReportPageState extends State<AuditSummaryReportPage> {
  late DateTime _fromDate;
  late DateTime _toDate;
  String _changeType = 'All changes';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _toDate = DateTime(now.year, now.month, now.day);
    _fromDate = _toDate.subtract(const Duration(days: 9));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final start = DateTime(_fromDate.year, _fromDate.month, _fromDate.day);
    final end = DateTime(_toDate.year, _toDate.month, _toDate.day, 23, 59, 59);
    final events = state
        .reportChanges(start, end, cancelledKot: widget.isCancelledKot)
        .where((e) => switch (_changeType) {
              'Removed' => e.newQty <= 0,
              'Decreased' => e.newQty > 0 && e.newQty < e.oldQty,
              _ => true,
            })
        .toList();

    final orderRefs = events.map((e) => e.orderRef).toSet().length;
    // An item that was added has a removed amount below zero
    final removedAmt = events.fold<double>(
        0, (s, e) => s + (e.removedAmount > 0 ? e.removedAmount : 0));
    final addedAmt = events.fold<double>(
        0, (s, e) => s - (e.removedAmount < 0 ? e.removedAmount : 0));

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isCancelledKot ? 'Cancelled KOT' : 'Modified Orders'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _ReportCardShell(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _DateBox(
                  label: 'From',
                  date: _fromDate,
                  onPick: (d) => setState(() => _fromDate = d),
                ),
                _DateBox(
                  label: 'To',
                  date: _toDate,
                  onPick: (d) => setState(() => _toDate = d),
                ),
                SizedBox(
                  width: 150,
                  child: DropdownButtonFormField<String>(
                    initialValue: _changeType,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Change type',
                      border: OutlineInputBorder(),
                    ),
                    items: const ['All changes', 'Removed', 'Decreased']
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _changeType = v);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _KpiGrid(cards: [
            (
              widget.isCancelledKot ? 'Cancelled KOTs' : 'Modified Orders',
              '$orderRefs',
              'Orders affected',
              const Color(0xFFFFF7ED),
              const Color(0xFFD97706),
            ),
            ('Total Changes', '${events.length}', 'Line changes', const Color(0xFFF8FAFC), const Color(0xFF334155)),
            ('Amount Removed', '-₹${removedAmt.toStringAsFixed(2)}', 'Items removed', const Color(0xFFFEF2F2), const Color(0xFFDC2626)),
            ('Amount Added', '+₹${addedAmt.toStringAsFixed(2)}', 'Items added', const Color(0xFFF0FDF4), const Color(0xFF16A34A)),
          ]),
          const SizedBox(height: 14),
          _ReportCardShell(
            title: 'Audit Records',
            child: events.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: Text('No records in selected date range')),
                  )
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('ORDER / BILL')),
                        DataColumn(label: Text('TABLE')),
                        DataColumn(label: Text('ITEM')),
                        DataColumn(label: Text('CHANGED BY')),
                        DataColumn(label: Text('VALUE CHANGE'), numeric: true),
                      ],
                      rows: events.map((e) {
                        return DataRow(cells: [
                          DataCell(Text(e.billNumber)),
                          DataCell(Text(e.tableName)),
                          DataCell(Text('${e.itemName} (${e.oldQty}->${e.newQty})')),
                          DataCell(Text(state.enableLiveSync
                              ? e.changedBy
                              : state.currentUserName)),
                          DataCell(
                            Text(
                              '${e.removedAmount < 0 ? '+' : '-'}₹${e.removedAmount.abs().toStringAsFixed(2)}',
                              style: TextStyle(
                                color: e.removedAmount < 0
                                    ? const Color(0xFF16A34A)
                                    : const Color(0xFFDC2626),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// SS 15: Order Types Report Page
class OrderTypesReportPage extends StatefulWidget {
  const OrderTypesReportPage({super.key});

  @override
  State<OrderTypesReportPage> createState() => _OrderTypesReportPageState();
}

class _OrderTypesReportPageState extends State<OrderTypesReportPage> {
  late DateTime _fromDate;
  late DateTime _toDate;

  /// From the server, with the orders of Zomato and Swiggy. Null while loading and in the demo.
  Map<String, dynamic>? _report;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _toDate = DateTime(now.year, now.month, now.day);
    _fromDate = _toDate.subtract(const Duration(days: 7));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppStateScope.of(context);
    if (!state.enableLiveSync) return;
    final (from, to) = (_fromDate, _toDate);
    setState(() {
      _report = null;
      _error = null;
    });
    try {
      final answer = await state.apiClient.fetchServerReport(
        'reports/order-types',
        outletId: state.selectedOutletId,
        query: {'startDate': _iso(from), 'endDate': _iso(to)},
      );
      if (!mounted || from != _fromDate || to != _toDate) return;
      setState(() => _report = answer['data'] as Map<String, dynamic>);
    } on Exception catch (e) {
      if (mounted) setState(() => _error = AppState.errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final start = DateTime(_fromDate.year, _fromDate.month, _fromDate.day);
    final end = DateTime(_toDate.year, _toDate.month, _toDate.day, 23, 59, 59);
    final valid = state.reportSales(start, end);

    final counted = state.enableLiveSync
        ? [
            for (final r in (_report?['orderTypes'] as List? ?? const [])
                .whereType<Map>())
              (
                type: '${r['type']}',
                count: intOrNull(r['count']) ?? 0,
                rev: doubleOrNull(r['revenue']) ?? 0,
              ),
          ]
        : [
            for (final t in OrderType.values)
              (
                type: t.label,
                count: valid.where((o) => o.orderType == t).length,
                rev: valid
                    .where((o) => o.orderType == t)
                    .fold<double>(0, (s, o) => s + o.total),
              ),
          ];
    final totalOrders = counted.fold<int>(0, (s, t) => s + t.count);
    final totalRev = counted.fold<double>(0, (s, t) => s + t.rev);
    final typeStats = [
      for (final t in counted)
        (
          type: t.type,
          count: t.count,
          rev: t.rev,
          pct: totalOrders > 0 ? t.count / totalOrders * 100 : 0.0,
          avg: t.count > 0 ? t.rev / t.count : 0.0,
        ),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Order Types')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _ReportCardShell(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _DateBox(
                      label: 'From',
                      date: _fromDate,
                      onPick: (d) {
                        _fromDate = d;
                        if (_toDate.isBefore(d)) _toDate = d;
                        setState(() {});
                        _load();
                      },
                    ),
                    _DateBox(
                      label: 'To',
                      date: _toDate,
                      onPick: (d) {
                        _toDate = d;
                        if (_fromDate.isAfter(d)) _fromDate = d;
                        setState(() {});
                        _load();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _load,
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
                  icon: const Icon(Icons.search, size: 17),
                  label: const Text('Refresh'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _KpiGrid(cards: [
            ('Total Orders', '$totalOrders', 'All channels', const Color(0xFFEFF6FF), const Color(0xFF1D4ED8)),
            ('Total Revenue', '₹${totalRev.toStringAsFixed(0)}', 'Combined sales', const Color(0xFFF0FDF4), const Color(0xFF15803D)),
          ]),
          const SizedBox(height: 14),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C)))
          else if (state.enableLiveSync && _report == null)
            const Center(child: CircularProgressIndicator())
          else if (typeStats.isEmpty)
            const Center(child: Text('No orders in this period')),
          for (final s in typeStats)
            InkWell(
              onTap: !state.enableLiveSync
                  ? null
                  : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ServerReportPage(
                            report: orderTypeOrders(s.type),
                            from: _fromDate,
                            to: _toDate,
                          ),
                        ),
                      ),
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF93C5FD)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          s.type,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E3A8A),
                          ),
                        ),
                        Text(
                          '${s.pct.toStringAsFixed(0)}%',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1D4ED8),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Orders: ${s.count}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'Revenue: ₹${s.rev.toStringAsFixed(0)}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: (s.pct / 100).clamp(0.0, 1.0),
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
          _ReportCardShell(
            title: 'Channel Comparison',
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Type')),
                  DataColumn(label: Text('Orders'), numeric: true),
                  DataColumn(label: Text('Revenue'), numeric: true),
                  DataColumn(label: Text('Avg Value'), numeric: true),
                ],
                rows: typeStats.map((s) {
                  return DataRow(cells: [
                    DataCell(Text(s.type)),
                    DataCell(Text('${s.count}')),
                    DataCell(Text('₹${s.rev.toStringAsFixed(0)}')),
                    DataCell(Text('₹${s.avg.toStringAsFixed(0)}')),
                  ]);
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Shared Helpers for Specialized Reports

class _ReportCardShell extends StatelessWidget {
  const _ReportCardShell({this.title, required this.child});

  final String? title;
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
          if (title != null) ...[
            Text(title!, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
          ],
          child,
        ],
      ),
    );
  }
}

class _DateBox extends StatelessWidget {
  const _DateBox({required this.label, required this.date, required this.onPick});

  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(2020),
          lastDate: DateTime(2030),
        );
        if (picked != null) onPick(picked);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
          suffixIcon: const Icon(Icons.calendar_today_outlined, size: 15),
        ),
        child: Text(_dmy(date), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.cards});

  final List<(String, String, String, Color, Color)> cards;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final cols = constraints.maxWidth >= 900
            ? math.min(cards.length, 4)
            : (constraints.maxWidth >= 540 ? 2 : 2);
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            mainAxisExtent: 96,
          ),
          itemCount: cards.length,
          itemBuilder: (_, idx) {
            final (t, v, sub, bg, fg) = cards[idx];
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: fg.withAlpha(55)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg))),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _SimpleBarViz extends StatelessWidget {
  const _SimpleBarViz({required this.bars, required this.color});

  final List<({String label, double value})> bars;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) {
      return const SizedBox(
        height: 80,
        child: Center(child: Text('No data for this period')),
      );
    }
    final maxVal = bars.fold<double>(1, (m, b) => math.max(m, b.value));
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: bars.map((b) {
          final frac = (b.value / maxVal).clamp(0.06, 1.0);
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text('₹${b.value.toStringAsFixed(0)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Flexible(
                    child: FractionallySizedBox(
                      heightFactor: frac,
                      child: Container(
                        width: 38,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(b.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5)),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _SimpleDonutViz extends StatelessWidget {
  const _SimpleDonutViz({required this.slices});

  final List<({String label, double value})> slices;

  @override
  Widget build(BuildContext context) {
    final valid = slices.where((s) => s.value > 0).toList();
    if (valid.isEmpty) {
      return const SizedBox(height: 80, child: Center(child: Text('No data for this period')));
    }
    const palette = [
      Color(0xFF2563EB),
      Color(0xFF8B5CF6),
      Color(0xFFEC4899),
      Color(0xFFF59E0B),
      Color(0xFF16A34A),
      Color(0xFF06B6D4),
    ];
    final total = valid.fold<double>(0, (s, e) => s + e.value);
    return Wrap(
      spacing: 18,
      runSpacing: 12,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 120,
          height: 120,
          child: CustomPaint(
            painter: _DonutSlicePainter(
              slices: [
                for (var i = 0; i < valid.length; i++)
                  (fraction: valid[i].value / total, color: palette[i % palette.length]),
              ],
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < valid.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 10, height: 10, color: palette[i % palette.length]),
                    const SizedBox(width: 6),
                    Text(
                      '${valid[i].label}: ${((valid[i].value / total) * 100).toStringAsFixed(1)}%',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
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

class _DonutSlicePainter extends CustomPainter {
  const _DonutSlicePainter({required this.slices});

  final List<({double fraction, Color color})> slices;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 12;
    var start = -math.pi / 2;
    for (final s in slices) {
      final sweep = s.fraction * 2 * math.pi;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        false,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 22,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutSlicePainter oldDelegate) => true;
}

class _InsightBox extends StatelessWidget {
  const _InsightBox({
    required this.title,
    required this.bg,
    required this.border,
    required this.fg,
    required this.bullets,
  });

  final String title;
  final Color bg;
  final Color border;
  final Color fg;
  final List<String> bullets;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: fg)),
          const SizedBox(height: 6),
          for (final b in bullets)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text('• $b', style: TextStyle(fontSize: 12, color: fg)),
            ),
        ],
      ),
    );
  }
}

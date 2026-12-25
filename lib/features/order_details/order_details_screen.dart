import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/order_detail_sheet.dart';

/// Dedicated Order Details Report screen accessible from the Sidebar Drawer.
class OrderDetailsScreen extends StatefulWidget {
  const OrderDetailsScreen({super.key});

  @override
  State<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends State<OrderDetailsScreen> {
  late DateTime _fromDate;
  late DateTime _toDate;
  String _selectedTable = 'All Tables';
  String _selectedStatus = 'All Status';

  late DateTime _appliedFrom;
  late DateTime _appliedTo;
  String _appliedTable = 'All Tables';
  String _appliedStatus = 'All Status';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _fromDate = DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: 7));
    _toDate = DateTime(now.year, now.month, now.day);
    _appliedFrom = _fromDate;
    _appliedTo = _toDate;
  }

  String _formatDate(DateTime d) {
    final day = d.day.toString().padLeft(2, '0');
    final month = d.month.toString().padLeft(2, '0');
    return '$day/$month/${d.year}';
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial = isFrom ? _fromDate : _toDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _fromDate = picked;
      } else {
        _toDate = picked;
      }
    });
  }

  void _applySearch() {
    setState(() {
      _appliedFrom = _fromDate;
      _appliedTo = _toDate;
      _appliedTable = _selectedTable;
      _appliedStatus = _selectedStatus;
    });
  }

  void _resetFilters() {
    final now = DateTime.now();
    setState(() {
      _fromDate = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 7));
      _toDate = DateTime(now.year, now.month, now.day);
      _selectedTable = 'All Tables';
      _selectedStatus = 'All Status';
      _appliedFrom = _fromDate;
      _appliedTo = _toDate;
      _appliedTable = _selectedTable;
      _appliedStatus = _selectedStatus;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final allOrders = state.allOrders;

    final tableOptions = <String>{
      'All Tables',
      ...allOrders.map((o) => o.tableName),
    }.toList();
    final statusOptions = <String>{
      'All Status',
      ...allOrders.map((o) => o.statusLabel),
    }.toList();

    final filtered = allOrders.where((order) {
      final d = DateTime(
        order.createdAt.year,
        order.createdAt.month,
        order.createdAt.day,
      );
      if (d.isBefore(_appliedFrom) || d.isAfter(_appliedTo)) {
        return false;
      }
      if (_appliedTable != 'All Tables' && order.tableName != _appliedTable) {
        return false;
      }
      if (_appliedStatus != 'All Status' &&
          order.statusLabel != _appliedStatus) {
        return false;
      }
      return true;
    }).toList();

    final totalItemsCount =
        filtered.fold<int>(0, (sum, o) => sum + o.itemsCount);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Order Details'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _DateField(
                            label: 'From Date',
                            value: _formatDate(_fromDate),
                            onTap: () => _pickDate(isFrom: true),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _DateField(
                            label: 'To Date',
                            value: _formatDate(_toDate),
                            onTap: () => _pickDate(isFrom: false),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey('table-$_selectedTable'),
                            isExpanded: true,
                            initialValue: tableOptions.contains(_selectedTable)
                                ? _selectedTable
                                : 'All Tables',
                            decoration: const InputDecoration(
                              labelText: 'Table',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: tableOptions
                                .map(
                                  (t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(t),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _selectedTable = v);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey('status-$_selectedStatus'),
                            isExpanded: true,
                            initialValue: statusOptions.contains(_selectedStatus)
                                ? _selectedStatus
                                : 'All Status',
                            decoration: const InputDecoration(
                              labelText: 'Status',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: statusOptions
                                .map(
                                  (s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(s),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _selectedStatus = v);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.primaryOrange,
                            ),
                            onPressed: _applySearch,
                            icon: const Icon(Icons.search, size: 18),
                            label: const Text('Search'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                          onPressed: _resetFilters,
                          child: const Text('Reset'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Summary Strip
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Wrap(
                spacing: 14,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Orders: ${filtered.length}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Period: ${_formatDate(_appliedFrom)} - ${_formatDate(_appliedTo)}',
                    style: const TextStyle(color: Color(0xFF4B5563)),
                  ),
                  Text(
                    'Items: $totalItemsCount',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  OutlinedButton.icon(
                    onPressed: filtered.isEmpty
                        ? null
                        : () {
                            final buf = StringBuffer(
                              'Bill,Date,Table,Customer,Items,Total,Status\n',
                            );
                            for (final o in filtered) {
                              buf.writeln(
                                '${o.billNumber},${_formatDate(o.createdAt)},${o.tableName},${o.customerName},${o.itemsCount},${o.total.toStringAsFixed(2)},${o.statusLabel}',
                              );
                            }
                            Clipboard.setData(ClipboardData(text: buf.toString()));
                            showAppToast(
                              context,
                              'Exported ${filtered.length} order(s) CSV to clipboard',
                            );
                          },
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                    icon: const Icon(Icons.download_outlined, size: 15),
                    label: const Text('Export'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (filtered.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 40,
                  ),
                  child: Center(
                    child: Column(
                      children: [
                        const Icon(
                          Icons.search_off,
                          size: 40,
                          color: Color(0xFF9CA3AF),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No orders found for the selected criteria',
                          textAlign: TextAlign.center,
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    color: const Color(0xFF4B5563),
                                  ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final order = filtered[index];
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      onTap: () => showOrderDetailSheet(context, order),
                      title: Text(
                        '${order.billNumber} • ${order.tableName}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        '${order.customerName} • ${order.statusLabel} • ${order.itemsCount} items • ${_formatDate(order.createdAt)}',
                      ),
                      trailing: Text(
                        state.formatCurrency(order.total, respectHide: false),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
          suffixIcon: const Icon(Icons.calendar_today, size: 16),
        ),
        child: Text(
          value,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13),
        ),
      ),
    );
  }
}

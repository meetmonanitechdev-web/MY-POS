import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/data/rbac_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import 'grn_page.dart';
import 'stock_forms.dart';
import 'stock_item_page.dart';

/// Stock Management dashboard matching `pos.liverestro.com/management/stock`.
/// Uses exact GET endpoints:
/// - /api/v1/stock/dashboard/summary
/// - /api/v1/stock/items
/// - /api/v1/stock/grn
/// - /api/v1/stock/alerts/expiry
/// - /api/v1/stock/adjust
class StockManagementPage extends StatefulWidget {
  const StockManagementPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<StockManagementPage> createState() => _StockManagementPageState();
}

class _StockManagementPageState extends State<StockManagementPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _summary = const {};
  List<Map<String, dynamic>> _items = const [];
  List<Map<String, dynamic>> _grns = const [];
  List<Map<String, dynamic>> _expiring = const [];
  List<Map<String, dynamic>> _adjustments = const [];
  String _search = '';

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  double _num(dynamic v) =>
      v is num ? v.toDouble() : (double.tryParse('${v ?? 0}') ?? 0.0);

  bool get _canChange {
    final state = AppStateScope.of(context);
    return state.enableLiveSync &&
        state.hasPermission(AppPermission.manageInventory);
  }

  Future<void> _newItem() async {
    if (await showNewStockItem(context)) await _load();
  }

  Future<void> _newGrn() async {
    await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => GrnFormPage(items: _items)));
    // a bill read from a photo adds its new items even when the note is not saved
    if (mounted) await _load();
  }

  Future<void> _openGrn(Map<String, dynamic> grn) async {
    final id = intOrNull(grn['id']);
    if (id == null) return;
    if (await showGrnDetails(context, id: id, items: _items)) await _load();
  }

  Future<void> _openItem(Map<String, dynamic> item) async {
    await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => StockItemPage(item: item)));
    // the stock can be corrected there
    if (mounted && _canChange) await _load();
  }

  Future<void> _load() async {
    final state = AppStateScope.of(context);
    if (!state.enableLiveSync) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        state.apiClient.fetchStockSummary(),
        state.apiClient.fetchStockItems(),
        state.apiClient
            .fetchStockGrnHistory()
            .catchError((_) => const <Map<String, dynamic>>[]),
        state.apiClient
            .fetchExpiringStock()
            .catchError((_) => const <Map<String, dynamic>>[]),
        state.apiClient
            .fetchStockAdjustments()
            .catchError((_) => const <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = results[0] as Map<String, dynamic>;
        _items = results[1] as List<Map<String, dynamic>>;
        _grns = results[2] as List<Map<String, dynamic>>;
        _expiring = results[3] as List<Map<String, dynamic>>;
        _adjustments = results[4] as List<Map<String, dynamic>>;
        _loading = false;
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AppState.errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = Column(
      children: [
        Material(
          color: Colors.white,
          child: TabBar(
            controller: _tabs,
            labelColor: AppTheme.brandPlum,
            unselectedLabelColor: const Color(0xFF6B7280),
            indicatorColor: AppTheme.brandPlum,
            tabs: const [
              Tab(icon: Icon(Icons.inventory_2_outlined, size: 18), text: 'Inventory Health'),
              Tab(icon: Icon(Icons.list_alt_outlined, size: 18), text: 'Stock Items'),
              Tab(icon: Icon(Icons.receipt_long_outlined, size: 18), text: 'GRN History'),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Color(0xFFB91C1C))),
                            const SizedBox(height: 12),
                            FilledButton(onPressed: _load, child: const Text('Retry')),
                          ],
                        ),
                      ),
                    )
                  : TabBarView(
                      controller: _tabs,
                      children: [
                        _buildHealthTab(),
                        _buildItemsTab(),
                        _buildGrnTab(),
                      ],
                    ),
        ),
      ],
    );

    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('Stock Management'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF111827),
        elevation: 0.5,
        actions: [
          IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: body,
    );
  }

  Widget _buildHealthTab() {
    final totalItems = _summary['total_items'] ?? 0;
    final lowCount = _summary['low_stock_count'] ?? 0;
    final critCount = _summary['critical_stock_count'] ?? 0;
    final totalVal = _num(_summary['total_value']);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _kpi('Total Items', '$totalItems', const Color(0xFF2563EB)),
            _kpi('Low Stock', '$lowCount', const Color(0xFFD97706)),
            _kpi('Critical', '$critCount', const Color(0xFFDC2626)),
            _kpi('Stock Value', '₹${totalVal.toStringAsFixed(0)}', const Color(0xFF16A34A)),
          ],
        ),
        const SizedBox(height: 16),
        if (_items.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: const Center(
              child: Text(
                'No stock items configured for this outlet yet.',
                style: TextStyle(color: Color(0xFF6B7280)),
              ),
            ),
          ),
        _list('Running low', [
          for (final it in _items)
            if (it['status'] == 'low' || it['status'] == 'critical')
              _line(
                '${it['name']}',
                '${plainNumber(it['quantity_on_hand'])} ${it['base_unit']}',
                'Low below ${plainNumber(it['reorder_level'])} ${it['base_unit']}',
                color: it['status'] == 'critical'
                    ? const Color(0xFFDC2626)
                    : const Color(0xFFD97706),
                onTap: () => _openItem(it),
              ),
        ]),
        _list('Expires within 7 days', [
          for (final b in _expiring)
            _line(
              '${b['name']}',
              switch (intOrNull(b['days_until_expiry']) ?? 0) {
                < 0 => 'Expired',
                0 => 'Today',
                1 => 'Tomorrow',
                final days => 'In $days days',
              },
              '${plainNumber(b['quantity_remaining'])} left • Batch ${b['batch_number'] ?? '-'}',
              color: const Color(0xFFDC2626),
            ),
        ]),
        _list('Last corrections', [
          for (final a in _adjustments.take(10))
            _line(
              '${a['item_name']}',
              '${(doubleOrNull(a['quantity_adjusted']) ?? 0) > 0 ? '+' : ''}${plainNumber(a['quantity_adjusted'])} ${a['base_unit'] ?? ''}',
              [
                adjustReason(a['reason']),
                '${a['created_at']}'.split(RegExp('[T ]')).first,
                if ('${a['description'] ?? ''}'.isNotEmpty)
                  '${a['description']}',
              ].join(' • '),
            ),
        ]),
      ],
    );
  }

  /// A titled card; nothing when there are no rows.
  Widget _list(String title, List<Widget> rows) => rows.isEmpty
      ? const SizedBox.shrink()
      : Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              ...rows,
            ],
          ),
        );

  Widget _line(String title, String value, String note,
          {Color? color, VoidCallback? onTap}) =>
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(note,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF6B7280))),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(value,
                  style: TextStyle(fontWeight: FontWeight.w800, color: color)),
            ],
          ),
        ),
      );

  Widget _kpi(String label, String value, Color color) {
    return Container(
      width: 155,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
          const SizedBox(height: 4),
          Text(value,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }

  Widget _addButton(String label, VoidCallback onPressed) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
            onPressed: onPressed,
            icon: const Icon(Icons.add, size: 17),
            label: Text(label),
          ),
        ),
      );

  Widget _buildItemsTab() {
    final found = _items
        .where((it) => '${it['name']}'.toLowerCase().contains(_search))
        .toList();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_canChange) _addButton('New Stock Item', _newItem),
        TextField(
          decoration: const InputDecoration(
            hintText: 'Search stock items...',
            prefixIcon: Icon(Icons.search),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
        ),
        const SizedBox(height: 12),
        if (found.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No stock items found.')),
          )
        else
          for (final it in found)
            InkWell(
              onTap: () => _openItem(it),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${it['name'] ?? it['item_name'] ?? 'Item'}',
                              style: const TextStyle(fontWeight: FontWeight.w800)),
                          Text(
                            '${it['category'] ?? 'General'} • Unit: ${it['base_unit'] ?? it['unit'] ?? ''}',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${_num(it['quantity_on_hand'] ?? it['current_stock']).toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildGrnTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_canChange) _addButton('Goods Received', _newGrn),
        if (_grns.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No GRN purchase records yet.')),
          )
        else
          for (final g in _grns)
            InkWell(
              onTap: () => _openGrn(g),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('GRN #${g['invoice_number'] ?? g['id'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                      '${g['supplier'] ?? ''} • ${'${g['invoice_date'] ?? ''}'.split('T').first} • ${g['items_count'] ?? 0} item(s) • ₹${_num(g['total_amount']).toStringAsFixed(2)}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

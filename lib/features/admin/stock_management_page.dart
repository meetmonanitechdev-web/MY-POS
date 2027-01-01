import 'package:flutter/material.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';

/// Stock Management dashboard matching `pos.liverestro.com/management/stock`.
/// Uses exact GET endpoints:
/// - /api/v1/stock/dashboard/summary
/// - /api/v1/stock/items
/// - /api/v1/stock/grn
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
        state.apiClient.fetchStockItems(search: _search.isEmpty ? null : _search),
        state.apiClient
            .fetchStockGrnHistory()
            .catchError((_) => const <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = results[0] as Map<String, dynamic>;
        _items = results[1] as List<Map<String, dynamic>>;
        _grns = results[2] as List<Map<String, dynamic>>;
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
      ],
    );
  }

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

  Widget _buildItemsTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        TextField(
          decoration: const InputDecoration(
            hintText: 'Search stock items...',
            prefixIcon: Icon(Icons.search),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onSubmitted: (v) {
            setState(() => _search = v.trim());
            _load();
          },
        ),
        const SizedBox(height: 12),
        if (_items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No stock items found.')),
          )
        else
          for (final it in _items)
            Container(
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
      ],
    );
  }

  Widget _buildGrnTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_grns.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No GRN purchase records yet.')),
          )
        else
          for (final g in _grns)
            Container(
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
                  Text('GRN #${g['grn_number'] ?? g['id'] ?? ''}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(
                    '${g['supplier_name'] ?? g['vendor'] ?? ''} • ₹${_num(g['total_amount']).toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

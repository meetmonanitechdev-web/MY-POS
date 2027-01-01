import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/data/rbac_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/date_range_button.dart';
import 'stock_forms.dart';

/// Everything about one stock item: how much there is, how long it lasts, where it went and what it cost.
class StockItemPage extends StatefulWidget {
  const StockItemPage({super.key, required this.item});
  final Map<String, dynamic> item;

  @override
  State<StockItemPage> createState() => _StockItemPageState();
}

class _StockItemPageState extends State<StockItemPage> {
  late Map<String, dynamic> _item = widget.item;
  Map<String, dynamic>? _forecast;
  Map<String, dynamic>? _usage;
  List<Map<String, dynamic>>? _recipes;
  List<Map<String, dynamic>>? _purchases;
  bool _loading = true;
  late DateTimeRange _range;

  int get _id => intOrNull(widget.item['id']) ?? 0;
  String get _unit => '${_item['base_unit'] ?? ''}';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _range = DateTimeRange(
        start: today.subtract(const Duration(days: 6)), end: today);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// A part that cannot be loaded stays empty and says so; the others are still shown.
  Future<void> _load() async {
    final api = AppStateScope.of(context).apiClient;
    Future<void> part(Future<void> Function() load) async {
      try {
        await load();
      } on Exception {
        return;
      }
    }

    await Future.wait([
      part(() async => _item = {..._item, ...await api.fetchStockItem(_id)}),
      part(() async => _forecast = await api.fetchStockForecast(_id)),
      part(() async => _recipes = await api.fetchStockRecipes(_id)),
      part(() async => _purchases = await api.fetchStockPurchases(_id)),
      part(_fetchUsage),
    ]);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _fetchUsage() async => _usage = await AppStateScope.of(context)
      .apiClient
      .fetchStockUsage(_id, isoDay(_range.start), isoDay(_range.end));

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: Text('${_item['name'] ?? 'Stock item'}'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF111827),
        elevation: 0.5,
        actions: [
          if (state.hasPermission(AppPermission.manageInventory))
            TextButton.icon(
              onPressed: _loading
                  ? null
                  : () async {
                      if (await showAdjustStock(context, _item)) await _load();
                    },
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Adjust'),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                _stock(),
                _lasts(),
                _used(),
                _section('Used in recipes', _recipes, 'No recipe uses it', (r) {
                  return _row(
                    '${r['menu_item_name']}',
                    '${plainNumber(r['quantity_per_portion'])} ${r['unit']}',
                    'Ordered ${r['daily_orders'] ?? 0} times today',
                  );
                }),
                _section('Last purchases', _purchases, 'Nothing bought yet',
                    (p) {
                  return _row(
                    '${p['received_date']}'.split(RegExp('[T ]')).first,
                    '₹${(doubleOrNull(p['total_value']) ?? 0).toStringAsFixed(2)}',
                    '${plainNumber(p['quantity'])} ${p['purchase_unit']} × ₹${(doubleOrNull(p['unit_cost']) ?? 0).toStringAsFixed(2)}',
                  );
                }),
                if (_item['batches'] is List)
                  _section(
                    'Batches',
                    (_item['batches'] as List)
                        .whereType<Map<String, dynamic>>()
                        .toList(),
                    'No batches in stock',
                    (b) => _row(
                      'Batch ${b['batch_number'] ?? '-'}',
                      '${plainNumber(b['quantity_remaining'])} $_unit',
                      b['expiry_date'] == null
                          ? 'No expiry date'
                          : 'Expires ${'${b['expiry_date']}'.split(RegExp('[T ]')).first}',
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _stock() {
    String money(Object? v) => '₹${(doubleOrNull(v) ?? 0).toStringAsFixed(2)}';
    final onHand = doubleOrNull(_item['quantity_on_hand']) ?? 0;
    final cost = doubleOrNull(_item['average_cost']) ?? 0;
    return _card('In stock', [
      _row('On hand', '${plainNumber(onHand)} $_unit'),
      _row('Low below', '${plainNumber(_item['reorder_level'])} $_unit'),
      _row('Fill up to', '${plainNumber(_item['par_level'])} $_unit'),
      _row('Average cost', '${money(cost)} for one $_unit'),
      _row('Value', money(onHand * cost)),
      if ('${_item['supplier'] ?? ''}'.isNotEmpty)
        _row('Supplier', '${_item['supplier']}'),
      if ('${_item['storage_location'] ?? ''}'.isNotEmpty)
        _row('Kept at', '${_item['storage_location']}'),
    ]);
  }

  Widget _lasts() {
    final f = _forecast;
    if (f == null) return _card('How long it lasts', [_failed]);
    final average = doubleOrNull(f['daily_average']) ?? 0;
    if (average <= 0) {
      return _card('How long it lasts',
          [const Text('Nothing was used in the last 7 days.')]);
    }
    return _card('How long it lasts', [
      _row('Used a day', '${plainNumber(average)} $_unit',
          'Average of the last 7 days'),
      _row('Enough for', '${plainNumber(f['days_remaining'])} days'),
      _row('Good amount to order',
          '${plainNumber(f['recommended_order_qty'])} $_unit'),
    ]);
  }

  Widget _used() {
    final u = _usage;
    List<Map> rows(String key) => u?[key] is List
        ? (u![key] as List).whereType<Map>().toList()
        : const [];
    final changes = rows('changes');
    final total = intOrNull(u?['changes_total']) ?? changes.length;
    return _card('Where it went', [
      Align(
        alignment: Alignment.centerLeft,
        child: DateRangeButton(
          range: _range,
          onPick: (r) async {
            final before = _range;
            _range = r;
            final ok = await savedOrToast(context, _fetchUsage);
            if (!ok) _range = before;
            if (mounted) setState(() {});
          },
        ),
      ),
      if (u == null)
        _failed
      else ...[
        _row('Used in all', '${plainNumber(u['total_used'])} $_unit'),
        for (final d in rows('dishes'))
          _row('${d['dish']}', '${plainNumber(d['used'])} $_unit',
              '${plainNumber(d['portions'])} portions in ${d['orders']} orders'),
        if ((doubleOrNull(u['other_used']) ?? 0) != 0)
          _row('Other', '${plainNumber(u['other_used'])} $_unit'),
        if (changes.isNotEmpty) ...[
          const Divider(height: 18),
          Text(
              total > changes.length
                  ? 'Last ${changes.length} of $total changes'
                  : 'All changes',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final c in changes) _change(c),
        ],
      ],
    ]);
  }

  Widget _change(Map c) {
    final n = doubleOrNull(c['quantity']) ?? 0;
    final order = '${c['order_number'] ?? ''}';
    return _row(
      switch ('${c['type']}') {
        'sale_deduction' => order.isEmpty ? 'Used by bill' : 'Used by KOT',
        'void_return' => 'Cancelled, put back',
        'purchase' => 'Received',
        'adjustment' => 'Correction',
        'wastage' => 'Wastage',
        'transfer_in' => 'Came from another outlet',
        'transfer_out' => 'Sent to another outlet',
        'stocktake_correction' => 'Counted again',
        final other => other,
      },
      '${n > 0 ? '+' : ''}${plainNumber(n)} $_unit',
      [
        '${c['created_at']}'.replaceFirst('T', ' ').split('.').first,
        if (order.isNotEmpty) 'Order $order',
        if ('${c['table_number'] ?? ''}'.isNotEmpty)
          'Table ${c['table_number']}',
        if ('${c['reason'] ?? ''}'.isNotEmpty) adjustReason(c['reason']),
        if ('${c['details'] ?? ''}'.isNotEmpty) '${c['details']}',
        if ('${c['user_name'] ?? ''}'.trim().isNotEmpty) '${c['user_name']}',
      ].join(' • '),
    );
  }

  static const _failed = Text('Could not be loaded. Open the item again.',
      style: TextStyle(color: Color(0xFFB91C1C)));

  Widget _section(String title, List<Map<String, dynamic>>? rows, String empty,
          Widget Function(Map<String, dynamic>) row) =>
      _card(title, [
        if (rows == null)
          _failed
        else if (rows.isEmpty)
          Text(empty, style: const TextStyle(color: Color(0xFF6B7280)))
        else
          for (final r in rows) row(r),
      ]);

  Widget _card(String title, List<Widget> children) => Container(
        width: double.infinity,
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
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.brandPlum)),
            const SizedBox(height: 6),
            ...children,
          ],
        ),
      );

  Widget _row(String label, String value, [String note = '']) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label),
                  if (note.isNotEmpty)
                    Text(note,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF6B7280))),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
}

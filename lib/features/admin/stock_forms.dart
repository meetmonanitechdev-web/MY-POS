import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';

/// The units the server knows, the same as on the website.
const stockUnits = [
  'kg', 'g', 'mg', 'L', 'ml', 'cup', 'tbsp', 'tsp', 'piece', 'dozen', //
  'pack', 'box', 'bag', 'bundle', 'carton', 'bottle', 'jar', 'can', 'tube',
];

/// The units an item can be counted in: what measures the same as its own unit, and the unit it is bought in.
/// For any other unit the server counts one for one (1 box = 1 kg), so those are not offered.
List<String> unitsFor(Map<String, dynamic>? item) {
  if (item == null) return stockUnits;
  String plain(Object? unit) => switch ('${unit ?? ''}'.trim().toLowerCase()) {
        'gm' || 'gms' || 'gram' || 'grams' => 'g',
        'kgs' || 'kilogram' || 'kilograms' => 'kg',
        'ltr' || 'liter' || 'litre' || 'liters' || 'litres' => 'l',
        'milliliter' || 'millilitre' => 'ml',
        'pieces' || 'pcs' || 'pc' || 'nos' => 'piece',
        final name => name,
      };
  final base = '${item['base_unit'] ?? ''}';
  final bought = '${item['purchase_unit'] ?? ''}';
  final same = const [
    {'kg', 'g', 'mg'},
    {'l', 'ml', 'cup', 'tbsp', 'tsp'},
    {'piece', 'dozen'},
  ].where((units) => units.contains(plain(base))).expand((units) => units);
  return {
    if (base.isNotEmpty) base,
    if (bought.isNotEmpty) bought,
    ...stockUnits.where((u) =>
        same.contains(plain(u)) &&
        plain(u) != plain(base) &&
        plain(u) != plain(bought)),
  }.toList();
}

/// 2.5 and not 2.500, 2 and not 2.0.
String plainNumber(Object? v) {
  final text = (doubleOrNull(v) ?? 0).toStringAsFixed(3);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

InputDecoration stockField(String label, {String? hint}) => InputDecoration(
      labelText: label,
      hintText: hint,
      border: const OutlineInputBorder(),
      isDense: true,
    );

const _decimal = TextInputType.numberWithOptions(decimal: true);

/// Adds a stock item. True when it was saved.
Future<bool> showNewStockItem(BuildContext context) async {
  final name = TextEditingController();
  final category = TextEditingController(text: 'General');
  final factor = TextEditingController();
  final reorder = TextEditingController(text: '10');
  final par = TextEditingController(text: '20');
  final supplier = TextEditingController();
  final shelfLife = TextEditingController();
  var base = 'kg';
  var bought = 'kg';
  var perishable = false;
  var busy = false;
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
      // 1 bag = 25 kg: only for a unit that does not measure the same
      final needsFactor = bought != base &&
          !unitsFor({'base_unit': base}).contains(bought);
      Future<void> save() async {
        final perUnit = doubleOrNull(factor.text.trim()) ?? 0;
        if (name.text.trim().isEmpty) {
          showAppToast(ctx, 'Enter a name', isError: true);
          return;
        }
        if (needsFactor && perUnit <= 0) {
          showAppToast(ctx, 'How many $base are in one $bought?',
              isError: true);
          return;
        }
        setD(() => busy = true);
        final ok = await savedOrToast(
          ctx,
          () => AppStateScope.of(context).apiClient.createStockItem({
            'name': name.text.trim(),
            'category': category.text.trim(),
            'base_unit': base,
            'purchase_unit': bought,
            'purchase_to_base_factor': needsFactor ? perUnit : 1,
            'reorder_level': doubleOrNull(reorder.text.trim()),
            'par_level': doubleOrNull(par.text.trim()),
            'supplier': supplier.text.trim(),
            'is_perishable': perishable,
            'shelf_life_days':
                perishable ? intOrNull(shelfLife.text.trim()) : null,
          }),
        );
        if (!ctx.mounted) return;
        if (ok) return Navigator.pop(ctx, true);
        setD(() => busy = false);
      }

      Widget units(String label, String value, ValueChanged<String> use) =>
          DropdownButtonFormField<String>(
            initialValue: value,
            isExpanded: true,
            decoration: stockField(label),
            items: [
              for (final u in stockUnits)
                DropdownMenuItem(value: u, child: Text(u)),
            ],
            onChanged: (v) => setD(() => use(v!)),
          );

      return AlertDialog(
        title: const Text('New Stock Item',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 10,
              children: [
                const SizedBox(),
                TextField(
                    controller: name,
                    decoration: stockField('Name *', hint: 'Tomato')),
                TextField(
                    controller: category, decoration: stockField('Category')),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                        child: units('Kept in *', base, (v) => base = v)),
                    Expanded(
                        child: units('Bought in', bought, (v) => bought = v)),
                  ],
                ),
                if (needsFactor)
                  TextField(
                    controller: factor,
                    keyboardType: _decimal,
                    decoration: stockField('$base in one $bought *'),
                  ),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: reorder,
                        keyboardType: _decimal,
                        decoration: stockField('Low below ($base)'),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: par,
                        keyboardType: _decimal,
                        decoration: stockField('Fill up to ($base)'),
                      ),
                    ),
                  ],
                ),
                TextField(
                    controller: supplier, decoration: stockField('Supplier')),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Spoils (has an expiry date)'),
                  value: perishable,
                  onChanged: (v) => setD(() => perishable = v),
                ),
                if (perishable)
                  TextField(
                    controller: shelfLife,
                    keyboardType: TextInputType.number,
                    decoration: stockField('Keeps for (days)'),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
            onPressed: busy ? null : save,
            child: const Text('Save'),
          ),
        ],
      );
    }),
  );
  return saved ?? false;
}

const _lossReasons = {
  'spoilage': 'Spoiled or expired',
  'breakage': 'Broken or dropped',
  'theft': 'Missing or stolen',
  'free_meal': 'Free meal',
  'sample': 'Sample or test',
};
const _gainReasons = {
  'inventory_correction': 'Found or counted again',
  'other': 'Other',
};

String adjustReason(Object? reason) =>
    _lossReasons['$reason'] ?? _gainReasons['$reason'] ?? '$reason';

/// Takes stock away, or adds it, with a reason. True when it was saved.
Future<bool> showAdjustStock(
    BuildContext context, Map<String, dynamic> item) async {
  final quantity = TextEditingController();
  final cost = TextEditingController(
      text: (doubleOrNull(item['average_cost']) ?? 0).toStringAsFixed(2));
  final note = TextEditingController();
  final unit = '${item['base_unit'] ?? ''}';
  var loss = true;
  var reason = 'spoilage';
  var busy = false;
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
      final reasons = loss ? _lossReasons : _gainReasons;
      Future<void> save() async {
        final n = doubleOrNull(quantity.text.trim()) ?? 0;
        if (n <= 0) {
          showAppToast(ctx, 'Enter how much', isError: true);
          return;
        }
        setD(() => busy = true);
        final ok = await savedOrToast(
          ctx,
          () => AppStateScope.of(context).apiClient.adjustStock(
                itemId: intOrNull(item['id']) ?? 0,
                reason: reason,
                quantity: loss ? -n : n,
                unitCost: doubleOrNull(cost.text.trim()) ?? 0,
                description: note.text.trim(),
              ),
        );
        if (!ctx.mounted) return;
        if (ok) return Navigator.pop(ctx, true);
        setD(() => busy = false);
      }

      return AlertDialog(
        title: Text('Adjust ${item['name']}',
            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (isLoss, label) in const [
                      (true, 'Stock lost'),
                      (false, 'Stock added'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: loss == isLoss,
                        onSelected: (_) => setD(() {
                          loss = isLoss;
                          reason = (isLoss ? _lossReasons : _gainReasons)
                              .keys
                              .first;
                        }),
                      ),
                  ],
                ),
                Text('In stock now: ${plainNumber(item['quantity_on_hand'])} $unit',
                    style:
                        const TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
                DropdownButtonFormField<String>(
                  key: ValueKey(loss),
                  initialValue: reason,
                  decoration: stockField('Reason *'),
                  items: [
                    for (final r in reasons.entries)
                      DropdownMenuItem(value: r.key, child: Text(r.value)),
                  ],
                  onChanged: (v) => reason = v!,
                ),
                TextField(
                  controller: quantity,
                  keyboardType: _decimal,
                  decoration: stockField(
                      loss ? 'Take away ($unit) *' : 'Add ($unit) *'),
                ),
                TextField(
                  controller: cost,
                  keyboardType: _decimal,
                  decoration: stockField('Cost of one $unit (₹)'),
                ),
                TextField(controller: note, decoration: stockField('Note')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
            onPressed: busy ? null : save,
            child: const Text('Save'),
          ),
        ],
      );
    }),
  );
  return saved ?? false;
}

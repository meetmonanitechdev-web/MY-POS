import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/data/rbac_models.dart';
import '../../core/printing/qr_image_picker.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/date_range_button.dart';
import 'stock_forms.dart';

/// One row of goods received.
class _Line {
  _Line([Map<String, dynamic>? from])
      : item = from?['stock_item_id'] == null
            ? null
            : {
                'id': from!['stock_item_id'],
                'name': from['name'],
                'base_unit': from['base_unit'],
                'purchase_unit': from['purchase_unit'],
              },
        name = TextEditingController(text: '${from?['name'] ?? ''}'),
        quantity = TextEditingController(
            text: from == null ? '' : plainNumber(from['quantity_received'])),
        cost = TextEditingController(
            text: from == null
                ? ''
                : (doubleOrNull(from['unit_cost']) ?? 0).toStringAsFixed(2)),
        batch = TextEditingController(text: '${from?['batch_number'] ?? ''}'),
        unit = from?['purchase_unit'] as String?,
        expiry = '${from?['expiry_date'] ?? ''}'.split(RegExp('[T ]')).first;

  /// The known stock item; null when [name] is new.
  Map<String, dynamic>? item;
  final TextEditingController name, quantity, cost, batch;
  final focus = FocusNode();
  String? unit;
  String expiry;

  double get total =>
      (doubleOrNull(quantity.text.trim()) ?? 0) *
      (doubleOrNull(cost.text.trim()) ?? 0);

  void dispose() {
    for (final c in [name, quantity, cost, batch]) {
      c.dispose();
    }
    focus.dispose();
  }
}

/// Goods received from a supplier: a new note, or [grn] to change it. Pops true when it was saved.
class GrnFormPage extends StatefulWidget {
  const GrnFormPage({super.key, required this.items, this.grn});

  /// The stock items to choose from.
  final List<Map<String, dynamic>> items;
  final Map<String, dynamic>? grn;

  @override
  State<GrnFormPage> createState() => _GrnFormPageState();
}

class _GrnFormPageState extends State<GrnFormPage> {
  late final _supplier =
      TextEditingController(text: '${widget.grn?['supplier'] ?? ''}');
  late final _notes =
      TextEditingController(text: '${widget.grn?['notes'] ?? ''}');
  final _reason = TextEditingController();
  late String _date =
      '${widget.grn?['received_date'] ?? isoDay(DateTime.now())}'
          .split(RegExp('[T ]'))
          .first;
  late List<_Line> _lines = [
    if (widget.grn?['lineItems'] is List)
      for (final l in (widget.grn!['lineItems'] as List).whereType<Map>())
        _Line(Map<String, dynamic>.from(l)),
    if (widget.grn == null) _Line(),
  ];

  /// What is running now, shown instead of the save button.
  String? _busy;

  @override
  void dispose() {
    for (final c in [_supplier, _notes, _reason]) {
      c.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<String?> _pickDay(String current) async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(current) ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 10),
    );
    return day == null ? null : isoDay(day);
  }

  void _use(_Line line, Map<String, dynamic>? item) {
    line.item = item;
    final units = unitsFor(item);
    if (item != null && !units.contains(line.unit)) {
      final usual = item['grn_purchase_unit'] ?? item['purchase_unit'];
      line.unit = units.contains(usual) ? '$usual' : units.firstOrNull;
    }
  }

  /// A typed name that is already in stock is that item.
  Map<String, dynamic>? _known(String name) => widget.items
      .where((i) =>
          '${i['name']}'.trim().toLowerCase() == name.trim().toLowerCase())
      .firstOrNull;

  Future<void> _readPhoto() async {
    final api = AppStateScope.of(context).apiClient;
    final photo = await pickPhotoBase64();
    if (photo == null || photo.isEmpty || !mounted) return;
    setState(() => _busy = 'Reading the bill, this can take a minute…');
    Map<String, dynamic>? bill;
    await savedOrToast(
        context, () async => bill = await api.readBillPhoto(base64Decode(photo)));
    if (!mounted) return;
    final found = bill?['items'];
    final rows = found is List ? found.whereType<Map>().toList() : const <Map>[];
    setState(() {
      _busy = null;
      if (rows.isEmpty) return;
      if (_supplier.text.trim().isEmpty) _supplier.text = '${bill!['supplier'] ?? ''}';
      if (DateTime.tryParse('${bill!['invoice_date']}') != null) {
        _date = '${bill!['invoice_date']}';
      }
      for (final l in _lines) {
        l.dispose();
      }
      _lines = [
        for (final r in rows)
          _Line({
            'name': r['stock_item_name'] ?? r['extracted_name'],
            'quantity_received': r['quantity'],
            'purchase_unit': r['unit'],
            'unit_cost': r['unit_price'],
          }),
      ];
      for (final l in _lines) {
        _use(l, _known(l.name.text));
      }
    });
    if (bill != null) {
      showAppToast(
        context,
        rows.isEmpty
            ? 'No items found on this photo'
            : 'Check every line before you save: ${rows.length} items read, about ${(doubleOrNull(bill!['confidence']) ?? 0).round()}% sure',
        isError: rows.isEmpty,
      );
    }
  }

  Future<void> _save() async {
    String? problem;
    if (_supplier.text.trim().isEmpty) problem = 'Enter the supplier';
    if (_lines.isEmpty) problem ??= 'Add at least one item';
    for (final (i, l) in _lines.indexed) {
      if (l.name.text.trim().isEmpty) {
        problem ??= 'Line ${i + 1}: enter the item';
      } else if ((doubleOrNull(l.quantity.text.trim()) ?? 0) <= 0) {
        problem ??= '${l.name.text}: enter the quantity';
      } else if (l.unit == null) {
        problem ??= '${l.name.text}: choose the unit';
      } else if ((doubleOrNull(l.cost.text.trim()) ?? -1) < 0) {
        problem ??= '${l.name.text}: enter the price';
      }
    }
    final id = intOrNull(widget.grn?['id']);
    if (id != null && _reason.text.trim().isEmpty) {
      problem ??= 'Say why you change it';
    }
    if (problem != null) {
      showAppToast(context, problem, isError: true);
      return;
    }
    setState(() => _busy = 'Saving…');
    final api = AppStateScope.of(context).apiClient;
    final ok = await savedOrToast(
      context,
      () => api.saveGrn({
        'supplier': _supplier.text.trim(),
        'received_date': _date,
        'notes': _notes.text.trim(),
        if (id != null) 'edit_reason': _reason.text.trim(),
        'line_items': [
          for (final l in _lines)
            {
              if (l.item != null)
                'stock_item_id': l.item!['id']
              else
                'item_name': l.name.text.trim(),
              'quantity_received': doubleOrNull(l.quantity.text.trim()),
              'quantity_in_purchase_unit': doubleOrNull(l.quantity.text.trim()),
              'purchase_unit': l.unit,
              'unit_cost': doubleOrNull(l.cost.text.trim()),
              if (l.batch.text.trim().isNotEmpty)
                'batch_number': l.batch.text.trim(),
              if (l.expiry.isNotEmpty) 'expiry_date': l.expiry,
            },
        ],
      }, id: id),
    );
    if (!mounted) return;
    if (ok) {
      showAppToast(context, 'Saved, the stock is updated');
      return Navigator.pop(context, true);
    }
    setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final total = _lines.fold(0.0, (sum, l) => sum + l.total);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.grn == null ? 'Goods Received' : 'Change GRN',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        actions: [
          if (widget.grn == null)
            TextButton.icon(
              onPressed: _busy == null ? _readPhoto : null,
              icon: const Icon(Icons.photo_camera_outlined, size: 18),
              label: const Text('From photo'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          TextField(
              controller: _supplier, decoration: stockField('Supplier *')),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () async {
                final day = await _pickDay(_date);
                if (day != null) setState(() => _date = day);
              },
              icon: const Icon(Icons.event_outlined, size: 17),
              label: Text('Received on $_date'),
            ),
          ),
          const SizedBox(height: 10),
          for (final (i, l) in _lines.indexed) _lineCard(i, l),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _lines.add(_Line())),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add Item'),
            ),
          ),
          const SizedBox(height: 6),
          TextField(controller: _notes, decoration: stockField('Notes')),
          if (widget.grn != null) ...[
            const SizedBox(height: 10),
            TextField(
                controller: _reason,
                decoration: stockField('Why do you change it? *')),
          ],
          const SizedBox(height: 12),
          Text('Total ₹${total.toStringAsFixed(2)}',
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: AppTheme.brandPlum,
                padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: _busy == null ? _save : null,
            child: Text(_busy ?? 'Save and Update Stock'),
          ),
        ],
      ),
    );
  }

  Widget _lineCard(int i, _Line l) {
    final units = {...unitsFor(l.item), if (l.unit != null) l.unit!}.toList();
    return Container(
      key: ObjectKey(l),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(
                child: RawAutocomplete<Map<String, dynamic>>(
                  textEditingController: l.name,
                  focusNode: l.focus,
                  displayStringForOption: (o) => '${o['name']}',
                  optionsBuilder: (v) {
                    final q = v.text.trim().toLowerCase();
                    return q.isEmpty
                        ? const []
                        : widget.items.where(
                            (o) => '${o['name']}'.toLowerCase().contains(q));
                  },
                  onSelected: (o) => setState(() => _use(l, o)),
                  fieldViewBuilder: (_, controller, focus, submit) => TextField(
                    controller: controller,
                    focusNode: focus,
                    onChanged: (v) => setState(() => _use(l, _known(v))),
                    decoration: stockField('Item *').copyWith(
                      helperText: l.item == null && l.name.text.trim().isNotEmpty
                          ? 'New: it is added to your stock items'
                          : null,
                    ),
                  ),
                  optionsViewBuilder: (_, pick, options) => Align(
                    alignment: Alignment.topLeft,
                    child: Material(
                      elevation: 4,
                      child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(maxHeight: 220, maxWidth: 320),
                        child: ListView(
                          padding: EdgeInsets.zero,
                          shrinkWrap: true,
                          children: [
                            for (final o in options)
                              ListTile(
                                dense: true,
                                title: Text('${o['name']}'),
                                subtitle: Text(
                                    '${plainNumber(o['quantity_on_hand'])} ${o['base_unit']} in stock'),
                                onTap: () => pick(o),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Remove line ${i + 1}',
                onPressed: () => setState(() => _lines.removeAt(i)),
                icon: const Icon(Icons.delete_outline,
                    color: Color(0xFFDC2626), size: 20),
              ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                  controller: l.quantity,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: stockField('Quantity *'),
                ),
              ),
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('${l.unit} ${units.length}'),
                  initialValue: l.unit,
                  isExpanded: true,
                  decoration: stockField('Unit *'),
                  items: [
                    for (final u in units)
                      DropdownMenuItem(value: u, child: Text(u)),
                  ],
                  onChanged: (v) => setState(() => l.unit = v),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: l.cost,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: stockField('₹ for one *'),
                ),
              ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                    controller: l.batch, decoration: stockField('Batch')),
              ),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final day = await _pickDay(l.expiry);
                    if (day != null) setState(() => l.expiry = day);
                  },
                  child: Text(l.expiry.isEmpty ? 'Expiry date' : l.expiry,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
              Text('₹${l.total.toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shows a GRN with its items and changes. True when it was changed or deleted.
Future<bool> showGrnDetails(
  BuildContext context, {
  required int id,
  required List<Map<String, dynamic>> items,
}) async {
  final state = AppStateScope.of(context);
  Map<String, dynamic>? grn;
  var changes = const <Map<String, dynamic>>[];
  await savedOrToast(context, () async {
    final found = await Future.wait([
      state.apiClient.fetchGrn(id).then((g) => [g]),
      state.apiClient
          .fetchGrnChanges(id)
          .catchError((_) => const <Map<String, dynamic>>[]),
    ]);
    grn = found[0].first;
    changes = found[1];
  });
  final note = grn;
  if (note == null || !context.mounted) return false;
  final lines = note['lineItems'] is List
      ? (note['lineItems'] as List).whereType<Map>().toList()
      : const <Map>[];
  final canChange = state.hasPermission(AppPermission.manageInventory);

  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${note['grn_number'] ?? 'GRN'}',
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  '${note['supplier']} • ${'${note['received_date']}'.split(RegExp('[T ]')).first}'),
              if ('${note['notes'] ?? ''}'.isNotEmpty) Text('${note['notes']}'),
              const Divider(),
              for (final l in lines)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${l['name']}'),
                  subtitle: Text([
                    '${plainNumber(l['quantity_received'])} ${l['purchase_unit']} × ₹${(doubleOrNull(l['unit_cost']) ?? 0).toStringAsFixed(2)}',
                    if ('${l['batch_number'] ?? ''}'.isNotEmpty)
                      'Batch ${l['batch_number']}',
                    if ('${l['expiry_date'] ?? ''}'.isNotEmpty)
                      'Expires ${'${l['expiry_date']}'.split(RegExp('[T ]')).first}',
                  ].join(' • ')),
                  trailing: Text(
                      '₹${((doubleOrNull(l['quantity_received']) ?? 0) * (doubleOrNull(l['unit_cost']) ?? 0)).toStringAsFixed(2)}'),
                ),
              const Divider(),
              Text(
                  'Total ₹${(doubleOrNull(note['total_cost']) ?? 0).toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              for (final c in changes)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${c['action'] == 'delete' ? 'Deleted' : 'Changed'} ${'${c['created_at']}'.replaceFirst('T', ' ').split('.').first}: ${c['change_reason'] ?? ''}',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF6B7280)),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (canChange) ...[
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child:
                const Text('Delete', style: TextStyle(color: Color(0xFFDC2626))),
          ),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'edit'),
              child: const Text('Edit')),
        ],
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ],
    ),
  );
  if (action == null || !context.mounted) return false;
  if (action == 'edit') {
    return await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => GrnFormPage(items: items, grn: note),
        )) ??
        false;
  }

  final reason = TextEditingController();
  final sure = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete this GRN?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          const Text('Its goods are taken out of the stock again.'),
          TextField(controller: reason, decoration: stockField('Reason')),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          style:
              FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete GRN'),
        ),
      ],
    ),
  );
  if (sure != true || !context.mounted) return false;
  return savedOrToast(
      context, () => state.apiClient.deleteGrn(id, reason.text.trim()));
}

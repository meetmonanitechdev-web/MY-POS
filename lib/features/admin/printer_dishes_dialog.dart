import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/app_toast.dart';

/// Which dishes print their KOT on a printer: all of them, or only the ones ticked here.
Future<void> showPrinterDishes(
  BuildContext context, {
  required String printerId,
  required String name,
  required String mode,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) =>
          _PrinterDishesDialog(printerId: printerId, name: name, mode: mode),
    );

class _PrinterDishesDialog extends StatefulWidget {
  const _PrinterDishesDialog({
    required this.printerId,
    required this.name,
    required this.mode,
  });
  final String printerId;
  final String name;
  final String mode;

  @override
  State<_PrinterDishesDialog> createState() => _PrinterDishesDialogState();
}

class _PrinterDishesDialogState extends State<_PrinterDishesDialog> {
  late String _mode = widget.mode;
  Map<String, dynamic>? _data;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_mode == 'category-wise') _load();
    });
  }

  /// One change at a time: every answer is the whole new state.
  Future<void> _run(Future<void> Function(AppState state) work) async {
    if (_busy) return;
    setState(() => _busy = true);
    await savedOrToast(context, () => work(AppStateScope.of(context)));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _load() => _run((state) async {
        _data = await state.apiClient.fetchPrinterDishes(widget.printerId);
      });

  Future<void> _setMode(String mode) => _run((state) async {
        await state.setPrinterModeLive(widget.printerId, mode);
        _mode = mode;
        if (mode == 'category-wise') {
          _data = await state.apiClient.fetchPrinterDishes(widget.printerId);
        }
      });

  Future<void> _choose(Map category, bool selected, {Map? dish}) async {
    final moving = [
      for (final d in _rows(category['items']))
        if (dish == null && d['selected'] != true && d['other_printer'] != null)
          '${d['name']} (${d['other_printer']})',
    ];
    if (selected && moving.isNotEmpty) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Move to this printer?'),
          content: SingleChildScrollView(
              child: Text(
                  'These dishes print on another printer now:\n${moving.join('\n')}')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Move')),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    await _run((state) async {
      _data = await state.apiClient.choosePrinterDishes(
        widget.printerId,
        categoryId: intOrNull(category['id']) ?? 0,
        itemId: dish == null ? null : intOrNull(dish['id']),
        selected: selected,
      );
    });
  }

  static List<Map> _rows(Object? v) =>
      v is List ? v.whereType<Map>().toList() : const [];

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final unselected = data?['unselected'];
    return AlertDialog(
      title: Text('Dishes on ${widget.name}',
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final (value, label) in const [
                    ('complete', 'Every dish'),
                    ('category-wise', 'Chosen dishes only'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _mode == value,
                      onSelected: _busy || _mode == value
                          ? null
                          : (_) => _setMode(value),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _mode == 'complete'
                    ? 'Every dish of every KOT prints on this printer.'
                    : 'Tick the dishes whose KOT prints here. A dish can be on one printer only. Dishes ticked nowhere print only on the main printer.',
                style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
              ),
              if (_busy) const LinearProgressIndicator(minHeight: 2),
              if (_mode != 'complete' && data != null) ...[
                if (data['has_main_printer'] == false &&
                    unselected is List &&
                    unselected.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'There is no main KOT printer, so these may not print: ${unselected.take(8).join(', ')}${unselected.length > 8 ? ' and ${unselected.length - 8} more' : ''}.',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFFB45309)),
                    ),
                  ),
                for (final c in _rows(data['categories'])) _category(c),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close')),
      ],
    );
  }

  Widget _category(Map c) {
    final dishes = _rows(c['items']);
    final chosen = dishes.where((d) => d['selected'] == true).length;
    final all =
        c['whole'] == true || (chosen > 0 && chosen == dishes.length);
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('${c['name']}',
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
      subtitle: Text('$chosen of ${dishes.length} chosen',
          style: const TextStyle(fontSize: 11.5)),
      leading: Checkbox(
        tristate: true,
        value: all ? true : (chosen > 0 ? null : false),
        onChanged: _busy ? null : (_) => _choose(c, !all),
      ),
      children: [
        for (final d in dishes)
          CheckboxListTile(
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: d['selected'] == true,
            title: Text('${d['name']}'),
            subtitle: d['other_printer'] == null
                ? null
                : Text('prints on ${d['other_printer']}'),
            onChanged: _busy ? null : (v) => _choose(c, v == true, dish: d),
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/app_toast.dart';

/// Changes the order of the categories, or of the dishes of one. True when something was saved.
Future<bool> showMenuOrder(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => const _MenuOrderDialog(),
    ) ??
    false;

class _MenuOrderDialog extends StatefulWidget {
  const _MenuOrderDialog();

  @override
  State<_MenuOrderDialog> createState() => _MenuOrderDialogState();
}

class _MenuOrderDialogState extends State<_MenuOrderDialog> {
  List<Map<String, dynamic>> _categories = const [];
  List<Map<String, dynamic>> _dishes = const [];

  /// The category whose dishes are shown; null shows the categories.
  int? _category;
  List<Map<String, dynamic>> _shown = [];
  bool _moved = false;
  bool _savedAny = false;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final loaded = await savedOrToast(context, () async {
      final order = await AppStateScope.of(context).apiClient.fetchMenuOrder();
      _categories = order.categories;
      _dishes = order.dishes;
    });
    if (!mounted) return;
    if (!loaded) return Navigator.pop(context, _savedAny);
    _show(_category);
  }

  void _show(int? category) => setState(() {
        _busy = false;
        _moved = false;
        _category = category;
        _shown = category == null
            ? [..._categories]
            : _dishes
                .where((d) => intOrNull(d['category_id']) == category)
                .toList();
      });

  Future<void> _save() async {
    setState(() => _busy = true);
    final state = AppStateScope.of(context);
    final ok = await savedOrToast(
      context,
      () => state.apiClient
          .saveMenuOrder(_shown, areCategories: _category == null),
    );
    _savedAny = true; // also after an error: the first ones may be saved
    if (!mounted) return;
    if (ok) showAppToast(context, 'Order saved');
    await _load();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Change order',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 420,
          height: 440,
          child: Column(
            children: [
              DropdownButtonFormField<int?>(
                key: ValueKey(_category),
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Show',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem(
                      value: null, child: Text('The categories')),
                  for (final c in _categories)
                    DropdownMenuItem(
                      value: intOrNull(c['id']),
                      child: Text('Dishes of ${c['category_name']}',
                          overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _busy || _moved ? null : _show,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _busy
                    ? const Center(child: CircularProgressIndicator())
                    : _shown.isEmpty
                        ? const Center(child: Text('Nothing here yet'))
                        : ReorderableListView.builder(
                            itemCount: _shown.length,
                            onReorderItem: (from, to) => setState(() {
                              _shown.insert(to, _shown.removeAt(from));
                              _moved = true;
                            }),
                            itemBuilder: (_, i) => ListTile(
                              key: ValueKey(_shown[i]['id']),
                              dense: true,
                              leading: Text('${i + 1}'),
                              title: Text(
                                  '${_shown[i]['category_name'] != null && _category == null ? _shown[i]['category_name'] : _shown[i]['item_name']}'),
                            ),
                          ),
              ),
              const Text('Hold a row and drag it to its place.',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context, _savedAny),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: _busy || !_moved ? null : _save,
            child: const Text('Save Order'),
          ),
        ],
      );
}

import 'package:flutter/material.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';

/// Dedicated full-page Combo Meals manager & creator in the LiveRestro theme.
class CombosPage extends StatefulWidget {
  const CombosPage({super.key});

  @override
  State<CombosPage> createState() => _CombosPageState();
}

class _CombosPageState extends State<CombosPage> {
  final _nameCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final Set<int> _selectedIds = {};
  List<MenuItemOption> _allItems = const [];
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final items = await AppStateScope.of(context).fetchAllMenuItemsAdmin();
    if (!mounted) return;
    setState(() {
      _allItems = items;
      _loading = false;
    });
  }

  Future<void> _createCombo() async {
    final name = _nameCtrl.text.trim();
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    if (name.isEmpty || price <= 0) {
      showAppToast(context, 'Enter valid combo name and price', isError: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final state = AppStateScope.of(context);
      final source = _allItems.isNotEmpty ? _allItems : state.menuItems;
      final picked = source.where((m) => _selectedIds.contains(m.id)).toList();
      final desc = picked.isEmpty
          ? 'Combo Meal'
          : 'Combo: ${picked.map((e) => e.name).join(' + ')}';
      await state.createLiveCombo(
        name: name,
        price: price,
        description: desc,
        itemIds: picked.map((e) => e.id).toList(),
        isVeg: picked.isEmpty ? true : picked.every((e) => e.isVeg),
      );
      _nameCtrl.clear();
      _priceCtrl.clear();
      _selectedIds.clear();
      await _load();
      if (mounted) {
        showAppToast(context, 'Combo "$name" created');
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'Failed to create combo: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final source = _allItems.isNotEmpty ? _allItems : state.menuItems;
    final existingCombos = source
        .where((m) =>
            m.category.toLowerCase() == 'combos' ||
            m.itemCode.startsWith('CMB'))
        .toList();
    final regularItems = source
        .where((m) =>
            m.category.toLowerCase() != 'combos' &&
            !m.itemCode.startsWith('CMB'))
        .toList();

    final q = _searchCtrl.text.trim().toLowerCase();
    final filteredChoices = regularItems
        .where((m) =>
            q.isEmpty ||
            m.name.toLowerCase().contains(q) ||
            m.category.toLowerCase().contains(q))
        .toList();

    final pickedItems =
        regularItems.where((m) => _selectedIds.contains(m.id)).toList();
    final regTotal = pickedItems.fold<double>(0.0, (s, m) => s + m.price);
    final comboPrice = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    final savings =
        (regTotal > comboPrice && comboPrice > 0) ? regTotal - comboPrice : 0.0;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Combo Meals'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: Color(0xFFE5E7EB)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.fastfood_outlined,
                                size: 20, color: Color(0xFF7C3AED)),
                            SizedBox(width: 8),
                            Text(
                              'Create New Combo',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Combo Name *',
                            hintText: 'e.g., Family Pizza Combo',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _priceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Combo Price (₹) *',
                            helperText: regTotal > 0
                                ? 'Regular items total: ₹${regTotal.toStringAsFixed(0)}${savings > 0 ? ' • Customer saves ₹${savings.toStringAsFixed(0)}' : ''}'
                                : 'Select items below to bundle',
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            hintText: 'Search items to include...',
                            prefixIcon: Icon(Icons.search, size: 18),
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 230),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: filteredChoices.length,
                            itemBuilder: (_, idx) {
                              final m = filteredChoices[idx];
                              final checked = _selectedIds.contains(m.id);
                              return CheckboxListTile(
                                dense: true,
                                value: checked,
                                activeColor: const Color(0xFF7C3AED),
                                title: Text(m.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                subtitle: Text(
                                    '${m.category} • ₹${m.price.toStringAsFixed(0)}'),
                                onChanged: (v) => setState(() {
                                  if (v == true) {
                                    _selectedIds.add(m.id);
                                  } else {
                                    _selectedIds.remove(m.id);
                                  }
                                }),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF7C3AED),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                            ),
                            onPressed: _saving ? null : _createCombo,
                            icon: const Icon(Icons.add_circle_outline),
                            label: Text(_saving
                                ? 'Creating...'
                                : 'Create Combo (${_selectedIds.length} items)'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'EXISTING COMBOS (${existingCombos.length})',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 8),
                if (existingCombos.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(
                        child: Text(
                          'No combos created yet.',
                          style: TextStyle(color: Color(0xFF6B7280)),
                        ),
                      ),
                    ),
                  )
                else
                  ...existingCombos.map(
                    (c) => Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEDE9FE),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.fastfood,
                              color: Color(0xFF7C3AED)),
                        ),
                        title: Text(c.name,
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(
                          '₹${c.price.toStringAsFixed(0)}${c.description.isNotEmpty ? ' • ${c.description}' : ''}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch(
                              value: c.isAvailable,
                              onChanged: (v) async {
                                await state.updateMenuItemAdmin(
                                  id: c.id,
                                  isAvailable: v,
                                );
                                if (c.itemCode.startsWith('CMB') ||
                                    c.category.toLowerCase() == 'combos') {
                                  await state
                                      .updateLiveCombo(
                                        comboId: '${c.id}',
                                        body: {'is_available': v ? 1 : 0},
                                      )
                                      .catchError((_) {});
                                }
                                await _load();
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: Color(0xFFDC2626)),
                              onPressed: () async {
                                await state.deleteMenuItemAdmin(c.id);
                                if (c.itemCode.startsWith('CMB') ||
                                    c.category.toLowerCase() == 'combos') {
                                  await state
                                      .deleteLiveCombo('${c.id}')
                                      .catchError((_) {});
                                }
                                await _load();
                                if (context.mounted) {
                                  showAppToast(
                                      context, 'Deleted combo ${c.name}');
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/state/app_state.dart';
import '../../core/storage/prefs_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';

/// Bulk Sizes dialog matching LiveRestro Web POS screenshots:
/// - Tab 1: Add sizes (3-step wizard: Sizes -> Items -> Prices + Save size set)
/// - Tab 2: Edit sizes (size chips with item counts + rename/delete)
/// - Tab 3: Merge into sizes (combine separate items into variants of one base item)
Future<bool> showBulkSizesDialog(
  BuildContext context,
  AppState appState,
) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (_) => _BulkSizesDialog(appState: appState),
  );
  return res == true;
}

class _BulkSizesDialog extends StatefulWidget {
  const _BulkSizesDialog({required this.appState});
  final AppState appState;

  @override
  State<_BulkSizesDialog> createState() => _BulkSizesDialogState();
}

class _BulkSizesDialogState extends State<_BulkSizesDialog>
    with SingleTickerProviderStateMixin {
  static const _sizeSetsKey = 'bulk_size_sets_json';
  late final TabController _tabs;

  // Tab 1: Add sizes wizard state
  int _addStep = 1; // 1: Sizes, 2: Items, 3: Prices
  final List<TextEditingController> _sizeCtrls = [];
  final TextEditingController _setNameCtrl = TextEditingController();
  final Map<String, List<String>> _savedSets = {};
  final Set<int> _pickedItemIds = {};
  final TextEditingController _itemSearchCtrl = TextEditingController();
  final Map<int, TextEditingController> _priceCtrls = {};
  bool _applying = false;

  // Tab 2: Edit sizes state
  String? _selectedEditSize;
  final TextEditingController _renameSizeCtrl = TextEditingController();

  // Tab 3: Merge into sizes state
  final Set<int> _mergeItemIds = {};
  final TextEditingController _mergeBaseNameCtrl = TextEditingController();
  final Map<int, TextEditingController> _mergeLabelCtrls = {};

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    for (final s in ['Regular', 'Medium', 'Large']) {
      _sizeCtrls.add(TextEditingController(text: s));
    }
    _loadSavedSets();
  }

  Future<void> _loadSavedSets() async {
    final raw = await PrefsStorage.getString(_sizeSetsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        decoded.forEach((k, v) {
          if (v is List) {
            _savedSets[k] = v.map((e) => e.toString()).toList();
          }
        });
      });
    } catch (_) {}
  }

  Future<void> _saveCurrentSet() async {
    final setName = _setNameCtrl.text.trim();
    final sizes = _activeSizes();
    if (setName.isEmpty) {
      showAppToast(context, 'Enter a size set name', isError: true);
      return;
    }
    if (sizes.isEmpty) {
      showAppToast(context, 'Add at least one size', isError: true);
      return;
    }
    setState(() {
      _savedSets[setName] = sizes;
      _setNameCtrl.clear();
    });
    await PrefsStorage.setString(_sizeSetsKey, jsonEncode(_savedSets));
    if (mounted) showAppToast(context, 'Saved size set "$setName"');
  }

  void _applySavedSet(List<String> sizes) {
    for (final c in _sizeCtrls) {
      c.dispose();
    }
    _sizeCtrls
      ..clear()
      ..addAll(sizes.map((s) => TextEditingController(text: s)));
    setState(() {});
  }

  List<String> _activeSizes() => _sizeCtrls
      .map((c) => c.text.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  void _syncPriceControllers() {
    for (var i = 0; i < _sizeCtrls.length; i++) {
      _priceCtrls.putIfAbsent(i, () => TextEditingController(text: '0'));
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    for (final c in _sizeCtrls) {
      c.dispose();
    }
    _setNameCtrl.dispose();
    _itemSearchCtrl.dispose();
    for (final c in _priceCtrls.values) {
      c.dispose();
    }
    _renameSizeCtrl.dispose();
    _mergeBaseNameCtrl.dispose();
    for (final c in _mergeLabelCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Bulk Sizes',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
            ),
            // Tabs
            Container(
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
              ),
              alignment: Alignment.centerLeft,
              child: TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelColor: AppTheme.brandPlum,
                unselectedLabelColor: const Color(0xFF4B5563),
                labelStyle: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 13.5),
                indicatorColor: AppTheme.brandPlum,
                indicatorWeight: 2.5,
                tabs: const [
                  Tab(text: 'Add sizes'),
                  Tab(text: 'Edit sizes'),
                  Tab(text: 'Merge into sizes'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  _buildAddSizesTab(),
                  _buildEditSizesTab(),
                  _buildMergeTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- TAB 1: Add sizes (3-step wizard) ----------------
  Widget _buildAddSizesTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          child: Row(
            children: [
              _stepPill(1, 'Sizes'),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.chevron_right,
                    size: 16, color: Color(0xFF9CA3AF)),
              ),
              _stepPill(2, 'Items'),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.chevron_right,
                    size: 16, color: Color(0xFF9CA3AF)),
              ),
              _stepPill(3, 'Prices'),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: switch (_addStep) {
              1 => _buildAddStep1Sizes(),
              2 => _buildAddStep2Items(),
              _ => _buildAddStep3Prices(),
            },
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Row(
            children: [
              if (_addStep > 1)
                OutlinedButton(
                  onPressed: _applying
                      ? null
                      : () => setState(() => _addStep -= 1),
                  child: const Text('Back'),
                ),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.brandPlum,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: _applying ? null : _onAddStepNext,
                child: Text(
                  switch (_addStep) {
                    1 => 'Next: pick items',
                    2 => 'Next: set prices',
                    _ => _applying ? 'Applying...' : 'Apply Sizes',
                  },
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _stepPill(int num, String label) {
    final active = _addStep == num;
    final done = _addStep > num;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        if (num < _addStep) setState(() => _addStep = num);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active
                  ? AppTheme.brandPlum
                  : (done ? const Color(0xFF16A34A) : const Color(0xFFE5E7EB)),
            ),
            child: Text(
              done ? '✓' : '$num',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: (active || done)
                    ? Colors.white
                    : const Color(0xFF4B5563),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w800 : FontWeight.w500,
              color:
                  active ? const Color(0xFF111827) : const Color(0xFF6B7280),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddStep1Sizes() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Sizes (in the order the POS shows them)',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF111827),
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < _sizeCtrls.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _sizeCtrls[i],
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                      hintText: 'Size name',
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Move up',
                  visualDensity: VisualDensity.compact,
                  onPressed: i == 0
                      ? null
                      : () => setState(() {
                            final tmp = _sizeCtrls[i - 1];
                            _sizeCtrls[i - 1] = _sizeCtrls[i];
                            _sizeCtrls[i] = tmp;
                          }),
                  icon: const Icon(Icons.arrow_upward, size: 17),
                ),
                IconButton(
                  tooltip: 'Move down',
                  visualDensity: VisualDensity.compact,
                  onPressed: i == _sizeCtrls.length - 1
                      ? null
                      : () => setState(() {
                            final tmp = _sizeCtrls[i + 1];
                            _sizeCtrls[i + 1] = _sizeCtrls[i];
                            _sizeCtrls[i] = tmp;
                          }),
                  icon: const Icon(Icons.arrow_downward, size: 17),
                ),
                IconButton(
                  tooltip: 'Remove size',
                  visualDensity: VisualDensity.compact,
                  onPressed: _sizeCtrls.length <= 1
                      ? null
                      : () => setState(() {
                            _sizeCtrls.removeAt(i).dispose();
                          }),
                  icon: const Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ],
            ),
          ),
        TextButton.icon(
          onPressed: () =>
              setState(() => _sizeCtrls.add(TextEditingController())),
          icon: const Icon(Icons.add, size: 17, color: AppTheme.brandPlum),
          label: const Text(
            'Add a size',
            style: TextStyle(
              color: AppTheme.brandPlum,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _setNameCtrl,
                decoration: const InputDecoration(
                  hintText: 'Size set name, e.g. Pizza sizes',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _saveCurrentSet,
              icon: const Icon(Icons.save_outlined, size: 16),
              label: const Text('Save size set'),
            ),
          ],
        ),
        if (_savedSets.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text(
            'Saved size sets',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _savedSets.entries.map((e) {
              return ActionChip(
                label: Text('${e.key} (${e.value.join(", ")})',
                    style: const TextStyle(fontSize: 11.5)),
                onPressed: () => _applySavedSet(e.value),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildAddStep2Items() {
    final q = _itemSearchCtrl.text.trim().toLowerCase();
    final items = widget.appState.menuItems.where((m) {
      if (q.isEmpty) return true;
      return m.name.toLowerCase().contains(q) ||
          m.category.toLowerCase().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _itemSearchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Search menu items...',
                  prefixIcon: Icon(Icons.search, size: 18),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => setState(() {
                for (final m in items) {
                  _pickedItemIds.add(m.id);
                }
              }),
              child: const Text('All'),
            ),
            TextButton(
              onPressed: () => setState(() => _pickedItemIds.clear()),
              child: const Text('Clear'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No menu items found')),
          )
        else
          ...items.map((m) {
            final checked = _pickedItemIds.contains(m.id);
            return CheckboxListTile(
              dense: true,
              value: checked,
              activeColor: AppTheme.brandPlum,
              title: Text(m.name,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                '${m.category} • ₹${m.price.toStringAsFixed(0)}',
                style: const TextStyle(fontSize: 12),
              ),
              onChanged: (v) => setState(() {
                if (v == true) {
                  _pickedItemIds.add(m.id);
                } else {
                  _pickedItemIds.remove(m.id);
                }
              }),
            );
          }),
      ],
    );
  }

  Widget _buildAddStep3Prices() {
    _syncPriceControllers();
    final sizes = _activeSizes();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Set default price for each size (applying to ${_pickedItemIds.length} items):',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < sizes.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              controller: _priceCtrls[i],
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: '${sizes[i]} Price (₹)',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _onAddStepNext() async {
    if (_addStep == 1) {
      if (_activeSizes().isEmpty) {
        showAppToast(context, 'Add at least one size', isError: true);
        return;
      }
      setState(() => _addStep = 2);
      return;
    }
    if (_addStep == 2) {
      if (_pickedItemIds.isEmpty) {
        showAppToast(context, 'Select at least one menu item', isError: true);
        return;
      }
      _syncPriceControllers();
      setState(() => _addStep = 3);
      return;
    }
    final sizes = _activeSizes();
    final variants = <MenuVariantOption>[
      for (var i = 0; i < sizes.length; i++)
        MenuVariantOption(
          id: sizes[i].toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_'),
          name: sizes[i],
          price: double.tryParse(_priceCtrls[i]?.text.trim() ?? '') ?? 0.0,
        ),
    ];
    setState(() => _applying = true);
    try {
      await widget.appState.bulkAssignSizesAdmin(
        itemIds: _pickedItemIds.toList(),
        variants: variants,
      );
      if (mounted) {
        showAppToast(
            context, 'Assigned ${variants.length} sizes to ${_pickedItemIds.length} items');
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  // ---------------- TAB 2: Edit sizes (matches SS 2) ----------------
  Widget _buildEditSizesTab() {
    final counts = <String, int>{};
    for (final m in widget.appState.menuItems) {
      for (final v in m.variants) {
        final key = v.name.trim();
        if (key.isNotEmpty) {
          counts[key] = (counts[key] ?? 0) + 1;
        }
      }
    }
    final entries = counts.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Size',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 10),
          if (entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'No sizes found on any menu item yet. Use "Add sizes" to assign sizes.',
                style: TextStyle(color: Color(0xFF6B7280)),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: entries.map((e) {
                final sel = _selectedEditSize == e.key;
                return ChoiceChip(
                  label: Text('${e.key} (${e.value})'),
                  selected: sel,
                  selectedColor: AppTheme.brandPlum.withAlpha(32),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                      color: sel
                          ? AppTheme.brandPlum
                          : const Color(0xFFD1D5DB),
                    ),
                  ),
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    _selectedEditSize = e.key;
                    _renameSizeCtrl.text = e.key;
                  }),
                );
              }).toList(),
            ),
          if (_selectedEditSize != null) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF8FB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Edit "$_selectedEditSize"',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _renameSizeCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Rename size to',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.brandPlum,
                        ),
                        onPressed: () =>
                            _renameSizeAcrossItems(_selectedEditSize!),
                        child: const Text('Rename'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () =>
                          _deleteSizeAcrossItems(_selectedEditSize!),
                      icon: const Icon(Icons.delete_outline,
                          color: Color(0xFFDC2626), size: 17),
                      label: const Text(
                        'Remove this size from all items',
                        style: TextStyle(color: Color(0xFFDC2626)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _renameSizeAcrossItems(String oldName) async {
    final newName = _renameSizeCtrl.text.trim();
    if (newName.isEmpty || newName == oldName) return;
    var updatedCount = 0;
    for (final m in widget.appState.menuItems) {
      if (!m.variants.any((v) => v.name.trim() == oldName)) continue;
      final nextVariants = m.variants
          .map((v) => v.name.trim() == oldName
              ? MenuVariantOption(id: v.id, name: newName, price: v.price)
              : v)
          .toList();
      await widget.appState.updateMenuItemAdmin(
        id: m.id,
        name: m.name,
        price: m.price,
        category: m.category,
        isVeg: m.isVeg,
        variants: nextVariants,
      );
      updatedCount++;
    }
    if (mounted) {
      showAppToast(
          context, 'Renamed "$oldName" → "$newName" ($updatedCount items)');
      setState(() => _selectedEditSize = newName);
    }
  }

  Future<void> _deleteSizeAcrossItems(String sizeName) async {
    var updatedCount = 0;
    for (final m in widget.appState.menuItems) {
      if (!m.variants.any((v) => v.name.trim() == sizeName)) continue;
      final nextVariants =
          m.variants.where((v) => v.name.trim() != sizeName).toList();
      await widget.appState.updateMenuItemAdmin(
        id: m.id,
        name: m.name,
        price: m.price,
        category: m.category,
        isVeg: m.isVeg,
        variants: nextVariants,
      );
      updatedCount++;
    }
    if (mounted) {
      showAppToast(
          context, 'Removed "$sizeName" from $updatedCount items');
      setState(() => _selectedEditSize = null);
    }
  }

  // ---------------- TAB 3: Merge into sizes ----------------
  Widget _buildMergeTab() {
    final items = widget.appState.menuItems;
    final selected = items.where((m) => _mergeItemIds.contains(m.id)).toList();

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Combine 2 or more separate items into sizes of one item.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _mergeBaseNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Merged base item name',
                    hintText: 'e.g., Roti',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                ...items.map((m) {
                  final sel = _mergeItemIds.contains(m.id);
                  if (sel) {
                    _mergeLabelCtrls.putIfAbsent(
                        m.id, () => TextEditingController(text: m.name));
                  }
                  return Column(
                    children: [
                      CheckboxListTile(
                        dense: true,
                        value: sel,
                        activeColor: AppTheme.brandPlum,
                        title: Text(m.name,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('₹${m.price.toStringAsFixed(0)}'),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            _mergeItemIds.add(m.id);
                            if (_mergeBaseNameCtrl.text.trim().isEmpty) {
                              _mergeBaseNameCtrl.text = m.name;
                            }
                          } else {
                            _mergeItemIds.remove(m.id);
                          }
                        }),
                      ),
                      if (sel)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(48, 0, 12, 8),
                          child: TextField(
                            controller: _mergeLabelCtrls[m.id],
                            decoration: InputDecoration(
                              labelText: 'Size label for ${m.name}',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                    ],
                  );
                }),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Row(
            children: [
              Text('${selected.length} selected',
                  style: const TextStyle(
                      fontSize: 12.5, color: Color(0xFF6B7280))),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.brandPlum,
                ),
                onPressed: selected.length < 2
                    ? null
                    : () => _performMerge(selected),
                child: const Text('Merge into sizes'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _performMerge(List<MenuItemOption> selected) async {
    final baseName = _mergeBaseNameCtrl.text.trim();
    if (baseName.isEmpty) {
      showAppToast(context, 'Enter a base item name', isError: true);
      return;
    }
    final primary = selected.first;
    final variants = selected.map((m) {
      final lbl = (_mergeLabelCtrls[m.id]?.text ?? '').trim();
      final finalLbl = lbl.isEmpty ? m.name : lbl;
      return MenuVariantOption(
        id: finalLbl.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_'),
        name: finalLbl,
        price: m.price,
      );
    }).toList();

    await widget.appState.updateMenuItemAdmin(
      id: primary.id,
      name: baseName,
      price: primary.price,
      category: primary.category,
      isVeg: primary.isVeg,
      variants: variants,
    );
    for (final other in selected.skip(1)) {
      await widget.appState.deleteMenuItemAdmin(other.id);
    }
    if (mounted) {
      showAppToast(
          context, 'Merged ${selected.length} items into "$baseName"');
      Navigator.of(context).pop(true);
    }
  }
}

import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/app_toast.dart';
import 'combos_page.dart';

class _MenuPalette {
  static const Color ink = Color(0xFF111827);
  static const Color inkMuted = Color(0xFF6B7280);
  static const Color border = Color(0xFFE5E7EB);
  static const Color red = Color(0xFFDC2626);
}

/// Full Menu Management view matching LiveRestro Web POS (Menu Items,
/// Add-ons, Variants, Bulk Sizes, Categories, Import, and Grid/List views).
/// Embedded directly inside AppShell so the fixed AppBar and bottom tabs stay visible.
class MenuManagementScreen extends StatefulWidget {
  const MenuManagementScreen({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  State<MenuManagementScreen> createState() => _MenuManagementScreenState();
}

class _MenuManagementScreenState extends State<MenuManagementScreen> {
  int _activeTab = 0; // 0 = Menu Items, 1 = Add-ons
  bool _isGridView = true;
  String _searchQuery = '';
  String _addonSearchQuery = '';
  String _selectedCategory = 'All Categories';
  List<MenuItemOption> _allItems = const [];
  List<MenuAddonOption> _addons = const [];
  bool _loadingAddons = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadItems();
      _loadAddons();
    });
  }

  Future<void> _loadItems() async {
    if (!mounted) return;
    final list = await AppStateScope.of(context).fetchAllMenuItemsAdmin();
    if (mounted) {
      setState(() => _allItems = list);
    }
  }

  Future<void> _loadAddons() async {
    if (!mounted) return;
    setState(() => _loadingAddons = true);
    try {
      final list = await AppStateScope.of(context).fetchMenuAddonsAdmin();
      if (mounted) {
        setState(() => _addons = list);
      }
    } catch (_) {
      // Offline/unconnected fallback keeps empty list safely.
    } finally {
      if (mounted) setState(() => _loadingAddons = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final items = _allItems.isNotEmpty ? _allItems : appState.menuItems;
    final categories = <String>{
      'All Categories',
      ...items.map((e) => e.category.isEmpty ? 'Menu' : e.category),
    }.toList();
    if (!categories.contains(_selectedCategory)) {
      _selectedCategory = 'All Categories';
    }

    final filteredItems = items.where((item) {
      final catOk = _selectedCategory == 'All Categories' ||
          item.category == _selectedCategory;
      final q = _searchQuery.trim().toLowerCase();
      final qOk = q.isEmpty ||
          item.name.toLowerCase().contains(q) ||
          item.description.toLowerCase().contains(q) ||
          item.itemCode.toLowerCase().contains(q);
      return catOk && qOk;
    }).toList();

    final filteredAddons = _addons.where((a) {
      final q = _addonSearchQuery.trim().toLowerCase();
      return q.isEmpty || a.name.toLowerCase().contains(q);
    }).toList();

    return ColoredBox(
      color: const Color(0xFFF6F7FB),
      child: Column(
        children: [
          _buildTabBar(context, appState, categories),
          Expanded(
            child: _activeTab == 0
                ? _buildMenuItemsTab(
                    context, appState, categories, filteredItems)
                : _buildAddonsTab(context, appState, filteredAddons),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(
    BuildContext context,
    AppState appState,
    List<String> categories,
  ) {
    final realCategories =
        categories.where((c) => c != 'All Categories').toList();
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: _MenuPalette.border)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (widget.onBack != null) ...[
                IconButton(
                  tooltip: 'Back to Admin',
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onBack,
                ),
                const SizedBox(width: 4),
              ],
              _TabPill(
                icon: Icons.article_outlined,
                label: 'Menu Items',
                selected: _activeTab == 0,
                activeColor: _MenuPalette.ink,
                onTap: () => setState(() => _activeTab = 0),
              ),
              const SizedBox(width: 16),
              _TabPill(
                icon: Icons.card_giftcard_outlined,
                label: 'Add-ons',
                selected: _activeTab == 1,
                activeColor: const Color(0xFFEA580C),
                onTap: () {
                  setState(() => _activeTab = 1);
                  _loadAddons();
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _HeaderActionButton(
                  label: '+ Add Item',
                  color: const Color(0xFF0D7377),
                  onTap: () => _openItemModal(
                    context,
                    appState,
                    categories: realCategories,
                  ),
                ),
                const SizedBox(width: 8),
                _HeaderActionButton(
                  label: 'Combos',
                  color: const Color(0xFF7C3AED),
                  onTap: () async {
                    await Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const CombosPage(),
                      ),
                    );
                    if (mounted) await _loadItems();
                  },
                ),
                const SizedBox(width: 8),
                _HeaderActionButton(
                  label: 'Bulk Sizes',
                  color: const Color(0xFF6B3460),
                  onTap: () => _openBulkSizesModal(context, appState),
                ),
                const SizedBox(width: 8),
                _HeaderActionButton(
                  label: 'Categories',
                  color: const Color(0xFFB45309),
                  onTap: () => _openCategoriesModal(
                      context, appState, realCategories),
                ),
                const SizedBox(width: 8),
                _HeaderActionButton(
                  label: 'Import',
                  color: const Color(0xFFC2410C),
                  onTap: () => _openImportModal(context, appState),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuItemsTab(
    BuildContext context,
    AppState appState,
    List<String> categories,
    List<MenuItemOption> filteredItems,
  ) {
    final realCategories =
        categories.where((c) => c != 'All Categories').toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            children: [
              TextField(
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  hintText: 'Search items by name or description...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: _MenuPalette.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: _MenuPalette.border),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 420;
                  final dropdown = SizedBox(
                    width: compact ? constraints.maxWidth : 210,
                    child: DropdownButtonFormField<String>(
                      initialValue: _selectedCategory,
                      isExpanded: true,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide:
                              const BorderSide(color: _MenuPalette.border),
                        ),
                      ),
                      items: categories
                          .map((c) => DropdownMenuItem(
                                value: c,
                                child: Text(c,
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _selectedCategory = v);
                        }
                      },
                    ),
                  );

                  final toggle = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ViewToggleButton(
                        icon: Icons.grid_view_rounded,
                        label: 'Grid',
                        selected: _isGridView,
                        onTap: () => setState(() => _isGridView = true),
                      ),
                      const SizedBox(width: 6),
                      _ViewToggleButton(
                        icon: Icons.view_list_rounded,
                        label: 'List',
                        selected: !_isGridView,
                        onTap: () => setState(() => _isGridView = false),
                      ),
                    ],
                  );

                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        dropdown,
                        const SizedBox(height: 8),
                        Align(alignment: Alignment.centerRight, child: toggle),
                      ],
                    );
                  }
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [dropdown, toggle],
                  );
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: filteredItems.isEmpty
              ? const Center(
                  child: Text(
                    'No menu items match your filter',
                    style: TextStyle(color: _MenuPalette.inkMuted),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    if (!_isGridView) {
                      return ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        itemCount: filteredItems.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: 10),
                        itemBuilder: (_, idx) => _MenuListRow(
                          item: filteredItems[idx],
                          onToggleFavorite: () => _toggleFavorite(
                              appState, filteredItems[idx]),
                          onToggleAvailable: () => _toggleAvailable(
                              appState, filteredItems[idx]),
                          onVariants: () => _openVariantsModal(
                              context, appState, filteredItems[idx]),
                          onAddons: () => _openItemAddonsModal(
                              context, appState, filteredItems[idx]),
                          onEdit: () => _openItemModal(
                            context,
                            appState,
                            existing: filteredItems[idx],
                            categories: realCategories,
                          ),
                          onDelete: () =>
                              _confirmDeleteItem(context, appState, filteredItems[idx]),
                        ),
                      );
                    }

                    final w = constraints.maxWidth;
                    final cols = w >= 1120
                        ? 5
                        : w >= 860
                            ? 4
                            : w >= 620
                                ? 3
                                : w >= 360
                                    ? 2
                                    : 1;
                    return GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      gridDelegate:
                          SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        mainAxisExtent: 294,
                      ),
                      itemCount: filteredItems.length,
                      itemBuilder: (_, idx) => _MenuGridCard(
                        item: filteredItems[idx],
                        onToggleFavorite: () =>
                            _toggleFavorite(appState, filteredItems[idx]),
                        onToggleAvailable: () =>
                            _toggleAvailable(appState, filteredItems[idx]),
                        onVariants: () => _openVariantsModal(
                            context, appState, filteredItems[idx]),
                        onAddons: () => _openItemAddonsModal(
                            context, appState, filteredItems[idx]),
                        onEdit: () => _openItemModal(
                          context,
                          appState,
                          existing: filteredItems[idx],
                          categories: realCategories,
                        ),
                        onDelete: () => _confirmDeleteItem(
                            context, appState, filteredItems[idx]),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildAddonsTab(
    BuildContext context,
    AppState appState,
    List<MenuAddonOption> filteredAddons,
  ) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _addonSearchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Search add-ons...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _MenuPalette.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEA580C),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () => _openAddonEditModal(context, appState),
                child: const Text('Add New',
                    style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _loadingAddons
                ? const Center(child: CircularProgressIndicator())
                : filteredAddons.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: const [
                            Icon(Icons.card_giftcard_outlined,
                                size: 42, color: _MenuPalette.inkMuted),
                            SizedBox(height: 8),
                            Text('No add-ons yet',
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: _MenuPalette.ink)),
                            SizedBox(height: 4),
                            Text('Click "Add New" to create an add-on',
                                style: TextStyle(color: _MenuPalette.inkMuted)),
                          ],
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final w = constraints.maxWidth;
                          final cols = w >= 900 ? 3 : w >= 560 ? 2 : 1;
                          return GridView.builder(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: cols,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              mainAxisExtent: 126,
                            ),
                            itemCount: filteredAddons.length,
                            itemBuilder: (_, idx) {
                              final addon = filteredAddons[idx];
                              return Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border:
                                      Border.all(color: _MenuPalette.border),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      addon.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                        color: _MenuPalette.ink,
                                      ),
                                    ),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          '₹${addon.price.toStringAsFixed(2)}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15,
                                            color: Color(0xFFEA580C),
                                          ),
                                        ),
                                        Text(
                                          'Cost: ₹${addon.cost.toStringAsFixed(2)}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: _MenuPalette.inkMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: _SoftActionBtn(
                                            icon: Icons.edit_outlined,
                                            label: 'Edit',
                                            bg: const Color(0xFFDBEAFE),
                                            fg: const Color(0xFF1D4ED8),
                                            onTap: () => _openAddonEditModal(
                                              context,
                                              appState,
                                              existing: addon,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: _SoftActionBtn(
                                            icon: Icons.delete_outline,
                                            label: 'Delete',
                                            bg: const Color(0xFFFEE2E2),
                                            fg: const Color(0xFFDC2626),
                                            onTap: () async {
                                              await appState
                                                  .deleteMenuAddonAdmin(
                                                      addon.id);
                                              await _loadAddons();
                                              if (context.mounted) {
                                                showAppToast(context,
                                                    'Add-on deleted');
                                              }
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleFavorite(AppState appState, MenuItemOption item) async {
    await appState.updateMenuItemAdmin(
      id: item.id,
      isFavorite: !item.isFavorite,
    );
    await _loadItems();
  }

  Future<void> _toggleAvailable(AppState appState, MenuItemOption item) async {
    await appState.updateMenuItemAdmin(
      id: item.id,
      isAvailable: !item.isAvailable,
    );
    await _loadItems();
  }

  Future<void> _confirmDeleteItem(
    BuildContext context,
    AppState appState,
    MenuItemOption item,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Menu Item'),
        content: Text('Delete "${item.name}" from the menu?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _MenuPalette.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await appState.deleteMenuItemAdmin(item.id);
      await _loadItems();
      if (context.mounted) {
        showAppToast(context, 'Deleted ${item.name}');
      }
    }
  }

  Future<void> _openAddonEditModal(
    BuildContext context,
    AppState appState, {
    MenuAddonOption? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final priceCtrl = TextEditingController(
        text: existing != null ? existing.price.toStringAsFixed(2) : '');
    final costCtrl = TextEditingController(
        text: existing != null ? existing.cost.toStringAsFixed(2) : '0.00');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add New Add-on' : 'Edit Add-on'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Add-on Name *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Price (₹) *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: costCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Cost (₹)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEA580C)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save Add-on'),
          ),
        ],
      ),
    );
    if (saved == true && nameCtrl.text.trim().isNotEmpty) {
      await appState.upsertMenuAddonAdmin(
        id: existing?.id,
        name: nameCtrl.text.trim(),
        price: double.tryParse(priceCtrl.text.trim()) ?? 0.0,
        cost: double.tryParse(costCtrl.text.trim()) ?? 0.0,
      );
      await _loadAddons();
      if (context.mounted) {
        showAppToast(context, 'Add-on saved');
      }
    }
  }

  Future<void> _openVariantsModal(
    BuildContext context,
    AppState appState,
    MenuItemOption item,
  ) async {
    var variants = List<MenuVariantOption>.from(item.variants);
    bool showForm = false;
    int? editingIndex;
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final costCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Dialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 14),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Color(0xFF6B3460), Color(0xFF9D7399)],
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Manage Variants',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.white),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: showForm
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                editingIndex == null
                                    ? 'Add Variant'
                                    : 'Edit Variant',
                                style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: nameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Variant Name *',
                                  hintText: 'e.g., Plain, Masala, Paper',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: priceCtrl,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Price (₹) *',
                                        hintText: '0.00',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: costCtrl,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Cost (₹)',
                                        hintText: '0.00 (optional)',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF7B4A73),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 13),
                                      ),
                                      onPressed: () async {
                                        final vName = nameCtrl.text.trim();
                                        final vPrice = double.tryParse(
                                                priceCtrl.text.trim()) ??
                                            0.0;
                                        final vCost = double.tryParse(
                                                costCtrl.text.trim()) ??
                                            0.0;
                                        if (vName.isEmpty) return;
                                        final next = MenuVariantOption(
                                          id: editingIndex != null
                                              ? variants[editingIndex!].id
                                              : 'var_${DateTime.now().millisecondsSinceEpoch}',
                                          name: vName,
                                          price: vPrice,
                                          cost: vCost,
                                        );
                                        setModalState(() {
                                          if (editingIndex != null) {
                                            variants[editingIndex!] = next;
                                          } else {
                                            variants.add(next);
                                          }
                                          showForm = false;
                                          editingIndex = null;
                                        });
                                        await appState.updateMenuItemAdmin(
                                          id: item.id,
                                          variants: variants,
                                        );
                                      },
                                      child: Text(editingIndex == null
                                          ? 'Save Variant'
                                          : 'Update Variant'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 13),
                                      ),
                                      onPressed: () => setModalState(() {
                                        showForm = false;
                                        editingIndex = null;
                                      }),
                                      child: const Text('Cancel'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (variants.isEmpty)
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 18),
                                  child: Column(
                                    children: const [
                                      Text('No variants',
                                          style: TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w600,
                                              color: _MenuPalette.inkMuted)),
                                      SizedBox(height: 6),
                                      Text('No variants yet',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600)),
                                      SizedBox(height: 4),
                                      Text(
                                        'Add variants to create menu item options',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: _MenuPalette.inkMuted),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxHeight: 240),
                                  child: ListView.separated(
                                    shrinkWrap: true,
                                    itemCount: variants.length,
                                    separatorBuilder: (_, __) =>
                                        const Divider(height: 1),
                                    itemBuilder: (_, idx) {
                                      final v = variants[idx];
                                      return ListTile(
                                        dense: true,
                                        title: Text(v.name,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        subtitle: Text(
                                            '₹${v.price.toStringAsFixed(2)}  •  Cost: ₹${v.cost.toStringAsFixed(2)}'),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              icon: const Icon(
                                                  Icons.edit_outlined,
                                                  size: 18),
                                              onPressed: () {
                                                nameCtrl.text = v.name;
                                                priceCtrl.text =
                                                    v.price.toStringAsFixed(2);
                                                costCtrl.text =
                                                    v.cost.toStringAsFixed(2);
                                                setModalState(() {
                                                  editingIndex = idx;
                                                  showForm = true;
                                                });
                                              },
                                            ),
                                            IconButton(
                                              icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 18,
                                                  color: _MenuPalette.red),
                                              onPressed: () async {
                                                setModalState(() =>
                                                    variants.removeAt(idx));
                                                await appState
                                                    .updateMenuItemAdmin(
                                                  id: item.id,
                                                  variants: variants,
                                                );
                                              },
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              const SizedBox(height: 14),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF7B4A73),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 13),
                                  ),
                                  onPressed: () {
                                    nameCtrl.clear();
                                    priceCtrl.clear();
                                    costCtrl.clear();
                                    setModalState(() {
                                      editingIndex = null;
                                      showForm = true;
                                    });
                                  },
                                  child: const Text('Add Variant',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700)),
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openItemAddonsModal(
    BuildContext context,
    AppState appState,
    MenuItemOption item,
  ) async {
    await _loadAddons();
    if (!context.mounted) return;
    final selected = Set<String>.from(item.addonIds);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  color: const Color(0xFFEA580C),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Add-ons for: ${item.name}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Select which add-ons should be available for this item',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: _addons.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Text(
                            'No global add-ons available. Create add-ons in the Add-ons tab first.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: _MenuPalette.inkMuted),
                          ),
                        )
                      : ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 260),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: _addons.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final a = _addons[idx];
                              final checked = selected.contains(a.id);
                              return InkWell(
                                onTap: () => setModalState(() {
                                  if (checked) {
                                    selected.remove(a.id);
                                  } else {
                                    selected.add(a.id);
                                  }
                                }),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: checked
                                        ? const Color(0xFFFFF7ED)
                                        : Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                    border:
                                        Border.all(color: _MenuPalette.border),
                                  ),
                                  child: Row(
                                    children: [
                                      Checkbox(
                                        value: checked,
                                        activeColor: const Color(0xFFEA580C),
                                        onChanged: (v) => setModalState(() {
                                          if (v == true) {
                                            selected.add(a.id);
                                          } else {
                                            selected.remove(a.id);
                                          }
                                        }),
                                      ),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(a.name,
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.w700)),
                                            Text(
                                              '+₹${a.price.toStringAsFixed(2)}',
                                              style: const TextStyle(
                                                color: Color(0xFFEA580C),
                                                fontWeight: FontWeight.w700,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFEA580C),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        icon: const Icon(Icons.check, size: 16),
                        label: const Text('Save Add-ons'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved == true) {
      await appState.updateMenuItemAdmin(
        id: item.id,
        addonIds: selected.toList(),
      );
      await _loadItems();
      if (context.mounted) {
        showAppToast(context, 'Add-ons updated for ${item.name}');
      }
    }
  }

  Future<void> _openItemModal(
    BuildContext context,
    AppState appState, {
    MenuItemOption? existing,
    required List<String> categories,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(
        text: existing?.itemCode.isNotEmpty == true
            ? existing!.itemCode
            : (existing != null ? 'M${existing.id}' : ''));
    final costCtrl = TextEditingController(
        text: existing != null
            ? existing.costPrice.toStringAsFixed(2)
            : '0.00');
    final priceCtrl = TextEditingController(
        text: existing != null ? existing.price.toStringAsFixed(2) : '');
    final prepCtrl = TextEditingController(
        text: existing != null ? '${existing.prepTime}' : '15');
    final orderCtrl = TextEditingController(
        text: existing != null ? '${existing.displayOrder}' : '0');
    final descCtrl = TextEditingController(text: existing?.description ?? '');

    final catList = <String>{
      ...categories,
      if (existing != null && existing.category.isNotEmpty) existing.category,
      'Gujarati',
      'Italian',
      'Fast Food',
    }.toList();
    String selectedCat =
        existing?.category.isNotEmpty == true ? existing!.category : catList.first;
    String foodType = existing?.foodType ?? 'veg';
    bool isFavorite = existing?.isFavorite ?? false;
    String pricingMode = existing?.pricingMode ?? 'fixed';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final cost = double.tryParse(costCtrl.text.trim()) ?? 0.0;
          final selling = double.tryParse(priceCtrl.text.trim()) ?? 0.0;
          final margin = cost > 0
              ? ((selling - cost) / cost) * 100.0
              : (selling > 0 ? 100.0 : 0.0);

          return Dialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
                    child: Row(
                      children: [
                        Icon(
                          existing == null ? Icons.add_box_outlined : Icons.edit,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            existing == null
                                ? 'Add Menu Item'
                                : 'Edit Menu Item',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx, false),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: nameCtrl,
                            maxLength: 100,
                            decoration: const InputDecoration(
                              labelText: 'Item Name *',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: codeCtrl,
                            maxLength: 20,
                            decoration: const InputDecoration(
                              labelText: 'Item Code *',
                              helperText: 'Unique code for quick search',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            initialValue: selectedCat,
                            decoration: const InputDecoration(
                              labelText: 'Category *',
                              border: OutlineInputBorder(),
                            ),
                            items: catList
                                .map((c) => DropdownMenuItem(
                                    value: c, child: Text(c)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setModalState(() => selectedCat = v);
                              }
                            },
                          ),
                          const SizedBox(height: 14),
                          const Text('Type',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          Wrap(
                            spacing: 12,
                            children: [
                              _RadioChip(
                                label: 'Vegetarian',
                                selected: foodType == 'veg',
                                onTap: () =>
                                    setModalState(() => foodType = 'veg'),
                              ),
                              _RadioChip(
                                label: 'Non-Vegetarian',
                                selected: foodType == 'non_veg',
                                onTap: () =>
                                    setModalState(() => foodType = 'non_veg'),
                              ),
                              _RadioChip(
                                label: 'Eggs',
                                selected: foodType == 'eggs',
                                onTap: () =>
                                    setModalState(() => foodType = 'eggs'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Container(
                            decoration: BoxDecoration(
                              border: Border.all(color: _MenuPalette.border),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: CheckboxListTile(
                              value: isFavorite,
                              onChanged: (v) => setModalState(
                                  () => isFavorite = v ?? false),
                              title: const Text('☆ Mark as Favorite',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: const Text(
                                  'Highlight this item as a popular/favorite dish',
                                  style: TextStyle(fontSize: 12)),
                              controlAffinity:
                                  ListTileControlAffinity.leading,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text('Pricing Mode',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          Wrap(
                            spacing: 12,
                            children: [
                              _RadioChip(
                                label: '\$ Fixed Price',
                                selected: pricingMode == 'fixed',
                                onTap: () =>
                                    setModalState(() => pricingMode = 'fixed'),
                              ),
                              _RadioChip(
                                label: 'Weight-Based',
                                selected: pricingMode == 'weight',
                                onTap: () => setModalState(
                                    () => pricingMode = 'weight'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: costCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                    decimal: true),
                            onChanged: (_) => setModalState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Cost Price (₹) *',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: priceCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                    decimal: true),
                            onChanged: (_) => setModalState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Selling Price (₹) *',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '\$ Profit Margin: ${margin.toStringAsFixed(1)}%',
                            style: const TextStyle(
                              color: Color(0xFF047857),
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: prepCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Preparation Time (mins)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: orderCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Display Order',
                              helperText:
                                  'Item position in menu (0 = first, 1 = second, etc.)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: descCtrl,
                            maxLines: 3,
                            maxLength: 500,
                            decoration: const InputDecoration(
                              labelText: 'Description',
                              hintText:
                                  'Item description - ingredients, taste profile, etc. (optional)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF582C51),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(
                              existing == null ? 'Save Item' : 'Update Item'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    final sellingPrice = double.tryParse(priceCtrl.text.trim()) ?? 0.0;
    if (sellingPrice <= 0) {
      if (context.mounted) {
        showAppToast(context, 'Enter a valid selling price', isError: true);
      }
      return;
    }
    final costPrice = double.tryParse(costCtrl.text.trim()) ?? 0.0;
    final prepTime = int.tryParse(prepCtrl.text.trim()) ?? 15;
    final displayOrder = int.tryParse(orderCtrl.text.trim()) ?? 0;
    final isVeg = foodType == 'veg';

    if (existing == null) {
      await appState.createMenuItemAdmin(
        name: nameCtrl.text.trim(),
        price: sellingPrice,
        category: selectedCat,
        isVeg: isVeg,
        costPrice: costPrice,
        prepTime: prepTime,
        itemCode: codeCtrl.text.trim(),
        foodType: foodType,
        pricingMode: pricingMode,
        description: descCtrl.text.trim(),
        isFavorite: isFavorite,
        displayOrder: displayOrder,
      );
      await _loadItems();
      if (context.mounted) showAppToast(context, 'Menu item created');
    } else {
      await appState.updateMenuItemAdmin(
        id: existing.id,
        name: nameCtrl.text.trim(),
        price: sellingPrice,
        category: selectedCat,
        isVeg: isVeg,
        costPrice: costPrice,
        prepTime: prepTime,
        itemCode: codeCtrl.text.trim(),
        foodType: foodType,
        pricingMode: pricingMode,
        description: descCtrl.text.trim(),
        isFavorite: isFavorite,
        displayOrder: displayOrder,
      );
      await _loadItems();
      if (context.mounted) showAppToast(context, 'Menu item updated');
    }
  }

  Future<void> _openCategoriesModal(
    BuildContext context,
    AppState appState,
    List<String> categories,
  ) async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Manage Categories'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      decoration: const InputDecoration(
                        labelText: 'New Category Name',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFB45309)),
                    onPressed: () async {
                      if (ctrl.text.trim().isEmpty) return;
                      await appState
                          .createMenuCategoryAdmin(ctrl.text.trim());
                      if (ctx.mounted) Navigator.pop(ctx);
                      await _loadItems();
                      if (context.mounted) {
                        showAppToast(context, 'Category added');
                      }
                    },
                    child: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView(
                  shrinkWrap: true,
                  children: categories
                      .map((c) => ListTile(
                            dense: true,
                            leading: const Icon(Icons.folder_outlined,
                                size: 18),
                            title: Text(c),
                          ))
                      .toList(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openBulkSizesModal(
    BuildContext context,
    AppState appState,
  ) async {
    final selectedIds = <int>{};
    final halfCtrl = TextEditingController(text: '120');
    final fullCtrl = TextEditingController(text: '220');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Bulk Assign Sizes / Variants'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: halfCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Half Price (₹)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: fullCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Full Price (₹)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: ListView(
                      shrinkWrap: true,
                      children: appState.menuItems.map((m) {
                        return CheckboxListTile(
                          dense: true,
                          value: selectedIds.contains(m.id),
                          title: Text(m.name),
                          onChanged: (v) => setModalState(() {
                            if (v == true) {
                              selectedIds.add(m.id);
                            } else {
                              selectedIds.remove(m.id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6B3460)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply Sizes'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && selectedIds.isNotEmpty) {
      final variants = [
        MenuVariantOption(
          id: 'half',
          name: 'Half',
          price: double.tryParse(halfCtrl.text.trim()) ?? 0.0,
        ),
        MenuVariantOption(
          id: 'full',
          name: 'Full',
          price: double.tryParse(fullCtrl.text.trim()) ?? 0.0,
        ),
      ];
      await appState.bulkAssignSizesAdmin(
        itemIds: selectedIds.toList(),
        variants: variants,
      );
      await _loadItems();
      if (context.mounted) {
        showAppToast(
            context, 'Assigned sizes to ${selectedIds.length} items');
      }
    }
  }

  Future<void> _openImportModal(
    BuildContext context,
    AppState appState,
  ) async {
    final jsonCtrl = TextEditingController(
      text:
          '[{"name":"Masala Papad","price":45,"cost_price":12,"category":"Starters","is_veg":true}]',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Menu Items (JSON)'),
        content: SizedBox(
          width: 440,
          child: TextField(
            controller: jsonCtrl,
            maxLines: 6,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              helperText: 'Paste a JSON array of {name, price, cost_price, category, is_veg}',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFC2410C)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        final decoded = jsonDecode(jsonCtrl.text.trim());
        if (decoded is List) {
          final items = decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          final count = await appState.importMenuItemsAdmin(items);
          await _loadItems();
          if (context.mounted) {
            showAppToast(context, 'Imported $count items');
          }
        }
      } catch (_) {
        if (context.mounted) {
          showAppToast(context, 'Invalid JSON format', isError: true);
        }
      }
    }
  }
}

class _HeaderActionButton extends StatelessWidget {
  const _HeaderActionButton({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: onTap,
      child: Text(label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? activeColor : _MenuPalette.inkMuted;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? activeColor : Colors.transparent,
              width: 2.5,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: fg),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ViewToggleButton extends StatelessWidget {
  const _ViewToggleButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF582C51) : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? const Color(0xFF582C51) : _MenuPalette.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 16, color: selected ? Colors.white : _MenuPalette.ink),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : _MenuPalette.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuGridCard extends StatelessWidget {
  const _MenuGridCard({
    required this.item,
    required this.onToggleFavorite,
    required this.onToggleAvailable,
    required this.onVariants,
    required this.onAddons,
    required this.onEdit,
    required this.onDelete,
  });

  final MenuItemOption item;
  final VoidCallback onToggleFavorite;
  final VoidCallback onToggleAvailable;
  final VoidCallback onVariants;
  final VoidCallback onAddons;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _MenuPalette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 82,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: item.isFavorite
                    ? const [Color(0xFFFF6B35), Color(0xFFF59E0B)]
                    : const [Color(0xFFFEF3C7), Color(0xFFFDE68A)],
              ),
            ),
            child: Stack(
              children: [
                Center(
                  child: item.isFavorite
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Text(
                              'Food',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        )
                      : const Icon(
                          Icons.restaurant_menu_rounded,
                          size: 32,
                          color: Color(0xFFF59E0B),
                        ),
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MiniBadge(
                        icon: item.isFavorite ? Icons.star : Icons.star_border,
                        color: const Color(0xFFB45309),
                        bg: const Color(0xFFFEF3C7),
                      ),
                      const SizedBox(width: 4),
                      _MiniBadge(
                        icon: item.isAvailable
                            ? Icons.check_circle_outline
                            : Icons.cancel_outlined,
                        color: item.isAvailable
                            ? const Color(0xFF047857)
                            : _MenuPalette.red,
                        bg: const Color(0xFFD1FAE5),
                      ),
                      const SizedBox(width: 4),
                      _MiniBadge(
                        icon: Icons.eco_outlined,
                        color: item.isVeg
                            ? const Color(0xFF15803D)
                            : _MenuPalette.red,
                        bg: const Color(0xFFDCFCE7),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                      color: _MenuPalette.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '₹${item.price.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: Color(0xFF582C51),
                        ),
                      ),
                      Text(
                        '₹${item.costPrice.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: _MenuPalette.inkMuted,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Margin: ${item.marginPercent.toStringAsFixed(2)}%',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF047857),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.access_time,
                              size: 12, color: _MenuPalette.inkMuted),
                          const SizedBox(width: 2),
                          Text(
                            '${item.prepTime}m',
                            style: const TextStyle(
                              fontSize: 11,
                              color: _MenuPalette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    height: 30,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4A2545),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6)),
                      ),
                      onPressed: onVariants,
                      icon: const Icon(Icons.alt_route_rounded, size: 13),
                      label: Text(
                        item.variants.isEmpty
                            ? 'Variants'
                            : 'Variants (${item.variants.length})',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    height: 30,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEA580C),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6)),
                      ),
                      onPressed: onAddons,
                      child: Text(
                        item.addonIds.isEmpty
                            ? '+ Add-ons'
                            : '+ Add-ons (${item.addonIds.length})',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _IconPillBtn(
                          icon: item.isFavorite
                              ? Icons.star
                              : Icons.star_border,
                          bg: const Color(0xFFFEF3C7),
                          fg: const Color(0xFF92400E),
                          onTap: onToggleFavorite,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _IconPillBtn(
                          icon: item.isAvailable
                              ? Icons.highlight_off
                              : Icons.check_circle_outline,
                          bg: const Color(0xFFFEF9C3),
                          fg: const Color(0xFF854D0E),
                          onTap: onToggleAvailable,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _IconPillBtn(
                          icon: Icons.edit_outlined,
                          bg: const Color(0xFF582C51),
                          fg: Colors.white,
                          onTap: onEdit,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _IconPillBtn(
                          icon: Icons.delete_outline,
                          bg: const Color(0xFFDC2626),
                          fg: Colors.white,
                          onTap: onDelete,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuListRow extends StatelessWidget {
  const _MenuListRow({
    required this.item,
    required this.onToggleFavorite,
    required this.onToggleAvailable,
    required this.onVariants,
    required this.onAddons,
    required this.onEdit,
    required this.onDelete,
  });

  final MenuItemOption item;
  final VoidCallback onToggleFavorite;
  final VoidCallback onToggleAvailable;
  final VoidCallback onVariants;
  final VoidCallback onAddons;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _MenuPalette.border),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.circle,
                size: 12,
                color: item.isVeg ? const Color(0xFF15803D) : _MenuPalette.red,
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                  Text(
                    '${item.category} • Margin: ${item.marginPercent.toStringAsFixed(1)}% • ${item.prepTime}m',
                    style: const TextStyle(
                        fontSize: 12, color: _MenuPalette.inkMuted),
                  ),
                ],
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '₹${item.price.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: Color(0xFF582C51),
                ),
              ),
              TextButton(onPressed: onVariants, child: const Text('Variants')),
              TextButton(onPressed: onAddons, child: const Text('+ Add-ons')),
              IconButton(
                icon: Icon(item.isFavorite ? Icons.star : Icons.star_border,
                    color: const Color(0xFFB45309)),
                onPressed: onToggleFavorite,
              ),
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                onPressed: onEdit,
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, color: _MenuPalette.red),
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({
    required this.icon,
    required this.color,
    required this.bg,
  });

  final IconData icon;
  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Icon(icon, size: 13, color: color),
    );
  }
}

class _IconPillBtn extends StatelessWidget {
  const _IconPillBtn({
    required this.icon,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  final IconData icon;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 26,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, size: 14, color: fg),
      ),
    );
  }
}

class _SoftActionBtn extends StatelessWidget {
  const _SoftActionBtn({
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RadioChip extends StatelessWidget {
  const _RadioChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 18,
              color: selected ? const Color(0xFF2563EB) : _MenuPalette.inkMuted,
            ),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    fontWeight:
                        selected ? FontWeight.w700 : FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

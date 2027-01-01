import 'package:flutter/material.dart';
import '../../core/data/rbac_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import 'recipe_editor_page.dart';

/// Recipes page matching `pos.liverestro.com/management/recipes`:
/// - Tab 1: Recipe Tester (`/recipes/{id}/resolve/detailed` + `/recipes/{id}/cost`)
/// - Tab 2: Recipe Builder (`GET/POST/PUT/DELETE /api/v1/recipes` + `/lines`)
class RecipesPage extends StatefulWidget {
  const RecipesPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<RecipesPage> createState() => _RecipesPageState();
}

class _RecipesPageState extends State<RecipesPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _recipes = const [];
  List<Map<String, dynamic>> _stockItems = const [];

  // Tester state
  dynamic _selectedRecipeId;
  final _qtyCtrl = TextEditingController(text: '1');
  bool _resolving = false;
  Map<String, dynamic>? _resolved;
  Map<String, dynamic>? _costData;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _tabs.dispose();
    _qtyCtrl.dispose();
    super.dispose();
  }

  double _num(dynamic v) =>
      v is num ? v.toDouble() : (double.tryParse('${v ?? 0}') ?? 0.0);

  String _recipeLabel(Map<String, dynamic> r, AppState state) {
    final menuId = r['menu_item_id'];
    final menuMatch = state.menuItems.where((m) => m.id == menuId);
    final name = '${r['name'] ?? r['item_name'] ?? (menuMatch.isNotEmpty ? menuMatch.first.name : 'Recipe #${r['id']}')}';
    return name;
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
        state.apiClient.fetchRecipes(),
        state.apiClient
            .fetchStockItems()
            .catchError((_) => const <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      final list = results[0];
      setState(() {
        _recipes = list;
        _stockItems = results[1];
        if (_selectedRecipeId == null && list.isNotEmpty) {
          _selectedRecipeId = list.first['id'];
        }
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

  Future<void> _openEditor(dynamic recipeId, String title) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => RecipeEditorPage(
          recipeId: recipeId, title: title, stockItems: _stockItems),
    ));
    if (!mounted) return;
    // what was worked out before the change is old now
    _resolved = null;
    _costData = null;
    await _load();
  }

  Future<void> _runTester() async {
    if (_selectedRecipeId == null) {
      showAppToast(context, 'Select a recipe first', isError: true);
      return;
    }
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 1;
    setState(() => _resolving = true);
    try {
      final api = AppStateScope.of(context).apiClient;
      final results = await Future.wait([
        api.resolveRecipeDetailed(recipeId: _selectedRecipeId, quantity: qty),
        api
            .calculateRecipeCost(recipeId: _selectedRecipeId, quantity: qty)
            .catchError((_) => const <String, dynamic>{}),
      ]);
      if (!mounted) return;
      setState(() {
        _resolved = results[0];
        _costData = results[1];
        _resolving = false;
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _resolving = false);
      showAppToast(context, AppState.errorText(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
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
              Tab(icon: Icon(Icons.science_outlined, size: 18), text: 'Recipe Tester'),
              Tab(icon: Icon(Icons.build_outlined, size: 18), text: 'Recipe Builder'),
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
                        _buildTesterTab(state),
                        _buildBuilderTab(state),
                      ],
                    ),
        ),
      ],
    );

    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('Recipe Management'),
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

  Widget _buildTesterTab(AppState state) {
    final ingredients = _resolved?['ingredients'] is Map
        ? Map<String, dynamic>.from(_resolved!['ingredients'] as Map)
        : const <String, dynamic>{};
    final breakdown = _costData?['cost_breakdown'] is Map
        ? Map<String, dynamic>.from(_costData!['cost_breakdown'] as Map)
        : const <String, dynamic>{};
    final totalCost = _num(_costData?['total_cost']);
    final reqQty = double.tryParse(_qtyCtrl.text.trim()) ?? 1;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Recipe Resolver & Costing Calculator',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              if (_recipes.isEmpty)
                const Text('No recipes created yet. Create one in Recipe Builder.',
                    style: TextStyle(color: Color(0xFF6B7280)))
              else
                DropdownButtonFormField<dynamic>(
                  initialValue: _selectedRecipeId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Select Recipe *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final r in _recipes)
                      DropdownMenuItem(
                        value: r['id'],
                        child: Text(_recipeLabel(r, state)),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _selectedRecipeId = v;
                    _resolved = null;
                    _costData = null;
                  }),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: _qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Quantity (Portions)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
                onPressed: (_resolving || _recipes.isEmpty) ? null : _runTester,
                icon: _resolving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.play_arrow, size: 18),
                label: Text(_resolving ? 'Resolving...' : 'Resolve & Calculate'),
              ),
            ],
          ),
        ),
        if (_resolved != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Cost Breakdown',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    Text('Total Cost: ₹${totalCost.toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.brandPlum)),
                    Text('Per Portion: ₹${(reqQty > 0 ? totalCost / reqQty : 0).toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('Ingredients: ${_resolved!['ingredient_count'] ?? ingredients.length}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
                if (breakdown.isNotEmpty) ...[
                  const Divider(height: 18),
                  for (final entry in breakdown.values)
                    if (entry is Map)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(child: Text('${entry['name'] ?? ''}')),
                            Text('${entry['quantity']} ${entry['unit']}'),
                            const SizedBox(width: 10),
                            Text('₹${_num(entry['total_cost']).toStringAsFixed(2)}',
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBuilderTab(AppState state) {
    final canChange = state.enableLiveSync &&
        state.hasPermission(AppPermission.manageInventory);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('My Recipes',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            if (canChange)
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
                onPressed: () => _openCreateRecipeDialog(state),
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Create Recipe'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_recipes.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text('No recipes yet. Tap "Create Recipe" to add one.'),
            ),
          )
        else
          for (final r in _recipes)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_recipeLabel(r, state),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    'Menu Item ID: ${r['menu_item_id']} • Yield: ${r['yield'] ?? 1} portion(s)',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (canChange)
                        OutlinedButton.icon(
                          onPressed: () =>
                              _openEditor(r['id'], _recipeLabel(r, state)),
                          icon: const Icon(Icons.edit_outlined, size: 15),
                          label: const Text('Edit'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(() => _selectedRecipeId = r['id']);
                          _tabs.animateTo(0);
                          _runTester();
                        },
                        icon: const Icon(Icons.science_outlined, size: 15),
                        label: const Text('Test'),
                      ),
                      if (canChange)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Delete Recipe?'),
                                content: const Text('Are you sure you want to delete this recipe?'),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(ctx, false),
                                      child: const Text('Cancel')),
                                  FilledButton(
                                      style: FilledButton.styleFrom(
                                          backgroundColor: const Color(0xFFDC2626)),
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Delete')),
                                ],
                              ),
                          );
                          if (ok == true && mounted) {
                            final deleted = await savedOrToast(context,
                                () => state.apiClient.deleteRecipe(r['id']));
                            if (!deleted || !mounted) return;
                            if (_selectedRecipeId == r['id']) {
                              _selectedRecipeId = null;
                              _resolved = null;
                            }
                            await _load();
                          }
                        },
                        icon: const Icon(Icons.delete_outline, size: 15),
                        label: const Text('Delete'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Future<void> _openCreateRecipeDialog(AppState state) async {
    final usedMenuIds = _recipes.map((r) => r['menu_item_id']).toSet();
    final availableMenu =
        state.menuItems.where((m) => !usedMenuIds.contains(m.id)).toList();
    if (availableMenu.isEmpty) {
      showAppToast(context, 'All menu items already have recipes.', isError: true);
      return;
    }
    var menuId = availableMenu.first.id;
    final yieldCtrl = TextEditingController(text: '1');
    final notesCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Create New Recipe'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: menuId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Menu Item *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final m in availableMenu)
                    DropdownMenuItem(value: m.id, child: Text(m.name)),
                ],
                onChanged: (v) {
                  if (v != null) setModalState(() => menuId = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: yieldCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Recipe Yield (Portions) *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Preparation Notes',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_stockItems.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${_stockItems.length} stock item(s) available for recipe lines.',
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Create Recipe'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      try {
        final created = await state.apiClient.createRecipe(
          menuItemId: menuId,
          yieldAmount: double.tryParse(yieldCtrl.text.trim()) ?? 1,
          prepNotes: notesCtrl.text.trim(),
        );
        if (!mounted) return;
        showAppToast(context, 'Recipe created, now add its ingredients');
        await _openEditor(created['recipe_id'],
            availableMenu.firstWhere((m) => m.id == menuId).name);
      } on Exception catch (e) {
        if (!mounted) return;
        showAppToast(context, AppState.errorText(e), isError: true);
      }
    }
    yieldCtrl.dispose();
    notesCtrl.dispose();
  }
}

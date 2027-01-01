import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import 'stock_forms.dart';

/// The ingredients, portions and food cost of one dish. Every ingredient is saved as it is entered.
class RecipeEditorPage extends StatefulWidget {
  const RecipeEditorPage({
    super.key,
    required this.recipeId,
    required this.title,
    required this.stockItems,
  });

  final dynamic recipeId;
  final String title;
  final List<Map<String, dynamic>> stockItems;

  @override
  State<RecipeEditorPage> createState() => _RecipeEditorPageState();
}

class _RecipeEditorPageState extends State<RecipeEditorPage> {
  final _yield = TextEditingController();
  final _notes = TextEditingController();
  List<Map<String, dynamic>> _lines = const [];
  Map<String, dynamic>? _cost;
  String? _costProblem;
  String? _error;
  bool _loading = true;
  bool _saving = false;
  int _menuItemId = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _yield.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final api = AppStateScope.of(context).apiClient;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final recipe = await api.fetchRecipeById(widget.recipeId);
      _yield.text = plainNumber(recipe['yield'] ?? 1);
      _notes.text = '${recipe['prep_notes'] ?? ''}';
      _menuItemId = intOrNull(recipe['menu_item_id']) ?? 0;
      await _loadLines();
    } on Exception catch (e) {
      _error = AppState.errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadLines() async {
    final state = AppStateScope.of(context);
    _lines = await state.apiClient.fetchRecipeLines(widget.recipeId);
    _cost = null;
    _costProblem = null;
    final price = state.menuItems
        .where((m) => m.id == _menuItemId)
        .firstOrNull
        ?.price;
    if (_lines.isNotEmpty) {
      try {
        _cost = await state.apiClient
            .fetchFoodCost(_menuItemId, (price ?? 0).toDouble());
      } on Exception catch (e) {
        _costProblem = AppState.errorText(e);
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _saveRecipe() async {
    final portions = doubleOrNull(_yield.text.trim()) ?? 0;
    if (portions <= 0) {
      showAppToast(context, 'Enter how many portions it makes', isError: true);
      return;
    }
    setState(() => _saving = true);
    final ok = await savedOrToast(context, () async {
      await AppStateScope.of(context).apiClient.updateRecipe(
            id: widget.recipeId,
            yieldAmount: portions,
            prepNotes: _notes.text.trim(),
          );
      await _loadLines();
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) showAppToast(context, 'Recipe saved');
  }

  /// Adds an ingredient, or changes [line].
  Future<void> _editLine([Map<String, dynamic>? line]) async {
    final api = AppStateScope.of(context).apiClient;
    final used = _lines.map((l) => intOrNull(l['stock_item_id'])).toSet();
    final free = widget.stockItems
        .where((i) => !used.contains(intOrNull(i['id'])))
        .toList();
    if (line == null && free.isEmpty) {
      showAppToast(
          context, 'Every stock item is in this recipe. Add one under Stock.',
          isError: true);
      return;
    }
    Map<String, dynamic>? item = line == null
        ? null
        : widget.stockItems
            .where((i) => intOrNull(i['id']) == intOrNull(line['stock_item_id']))
            .firstOrNull;
    final quantity = TextEditingController(
        text: line == null ? '' : plainNumber(line['quantity']));
    var unit = line?['unit'] as String?;
    var optional = intOrNull(line?['is_optional']) == 1 ||
        line?['is_optional'] == true;
    var busy = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        Future<void> save() async {
          final n = doubleOrNull(quantity.text.trim()) ?? 0;
          final problem = line == null && item == null
              ? 'Choose an ingredient'
              : n <= 0
                  ? 'Enter how much'
                  : unit == null
                      ? 'Choose the unit'
                      : null;
          if (problem != null) {
            showAppToast(ctx, problem, isError: true);
            return;
          }
          setD(() => busy = true);
          final ok = await savedOrToast(
            ctx,
            () => line == null
                ? api.addRecipeLine(
                    recipeId: widget.recipeId,
                    stockItemId: intOrNull(item!['id']) ?? 0,
                    quantity: n,
                    unit: unit!,
                    isOptional: optional,
                  )
                : api.updateRecipeLine(
                    recipeId: widget.recipeId,
                    lineId: line['id'],
                    quantity: n,
                    unit: unit!,
                    isOptional: optional,
                  ),
          );
          if (!ctx.mounted) return;
          if (ok) return Navigator.pop(ctx, true);
          setD(() => busy = false);
        }

        return AlertDialog(
          title: Text(
              line == null ? 'Add Ingredient' : '${line['item_name'] ?? 'Ingredient'}',
              style:
                  const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  const SizedBox(),
                  if (line == null)
                    LayoutBuilder(
                      builder: (_, box) => DropdownMenu<Map<String, dynamic>>(
                        width: box.maxWidth,
                        menuHeight: 260,
                        enableFilter: true,
                        requestFocusOnTap: true,
                        label: const Text('Stock item *'),
                        dropdownMenuEntries: [
                          for (final i in free)
                            DropdownMenuEntry(value: i, label: '${i['name']}'),
                        ],
                        onSelected: (i) => setD(() {
                          item = i;
                          unit = i == null ? null : '${i['base_unit']}';
                        }),
                      ),
                    ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: quantity,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: stockField('Quantity *'),
                        ),
                      ),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(item?['id']),
                          initialValue: unit,
                          isExpanded: true,
                          decoration: stockField('Unit *'),
                          items: [
                            for (final u in {...unitsFor(item), ?unit})
                              DropdownMenuItem(value: u, child: Text(u)),
                          ],
                          onChanged: (v) => unit = v,
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('Optional ingredient'),
                    value: optional,
                    onChanged: (v) => setD(() => optional = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              style:
                  FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
              onPressed: busy ? null : save,
              child: const Text('Save'),
            ),
          ],
        );
      }),
    );
    if (saved == true && mounted) await savedOrToast(context, _loadLines);
  }

  Future<void> _deleteLine(Map<String, dynamic> line) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${line['item_name'] ?? 'this ingredient'}?'),
        content: const Text('The dish no longer takes it from the stock.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await savedOrToast(context, () async {
      await AppStateScope.of(context)
          .apiClient
          .deleteRecipeLine(widget.recipeId, line['id']);
      await _loadLines();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF4F6FA),
        appBar: AppBar(
          title: Text(widget.title),
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xFF111827),
          elevation: 0.5,
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xFFB91C1C))),
                        const SizedBox(height: 12),
                        FilledButton(
                            onPressed: _load, child: const Text('Retry')),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      _card([
                        Row(
                          children: [
                            const Expanded(
                              child: Text('Ingredients',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800)),
                            ),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  backgroundColor: AppTheme.brandPlum),
                              onPressed: _editLine,
                              icon: const Icon(Icons.add, size: 17),
                              label: const Text('Add'),
                            ),
                          ],
                        ),
                        if (_lines.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                                'No ingredients yet. Without them the dish takes nothing from the stock.'),
                          ),
                        for (final l in _lines)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(
                                '${l['item_name'] ?? 'Recipe #${l['sub_recipe_id']}'}'),
                            subtitle: Text(
                                '${plainNumber(l['quantity'])} ${l['unit']}${intOrNull(l['is_optional']) == 1 || l['is_optional'] == true ? ' • optional' : ''}'),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Change ${l['item_name']}',
                                  onPressed: () => _editLine(l),
                                  icon:
                                      const Icon(Icons.edit_outlined, size: 19),
                                ),
                                IconButton(
                                  tooltip: 'Remove ${l['item_name']}',
                                  onPressed: () => _deleteLine(l),
                                  icon: const Icon(Icons.delete_outline,
                                      size: 19, color: Color(0xFFDC2626)),
                                ),
                              ],
                            ),
                          ),
                        if (_costProblem != null)
                          Text('Food cost not known: $_costProblem',
                              style: const TextStyle(color: Color(0xFFB91C1C))),
                        if (_cost != null) _foodCost(_cost!),
                      ]),
                      _card([
                        TextField(
                          controller: _yield,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: stockField('Makes (portions) *'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _notes,
                          maxLines: 3,
                          decoration: stockField('Preparation Notes'),
                        ),
                        const SizedBox(height: 10),
                        FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.brandPlum),
                          onPressed: _saving ? null : _saveRecipe,
                          child: const Text('Save Portions and Notes'),
                        ),
                      ]),
                    ],
                  ),
      );

  Widget _foodCost(Map<String, dynamic> c) {
    final price = doubleOrNull(c['sale_price']) ?? 0;
    final cost = doubleOrNull(c['recipe_cost']) ?? 0;
    final percent = doubleOrNull(c['food_cost_percent']) ?? 0;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        price <= 0
            ? 'One portion costs ₹${cost.toStringAsFixed(2)}'
            : 'One portion costs ₹${cost.toStringAsFixed(2)}, ${percent.toStringAsFixed(1)}% of its price ₹${price.toStringAsFixed(2)}. ₹${(price - cost).toStringAsFixed(2)} is left.',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _card(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
}

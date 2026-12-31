import 'package:flutter/material.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';

/// Proper full-page Add / Edit Menu Item form in the LiveRestro theme.
/// Replaces the old dialog while keeping MenuManagementScreen layout untouched.
class AddMenuItemPage extends StatefulWidget {
  const AddMenuItemPage({
    super.key,
    required this.appState,
    required this.categories,
    this.existing,
  });

  final AppState appState;
  final List<String> categories;
  final MenuItemOption? existing;

  @override
  State<AddMenuItemPage> createState() => _AddMenuItemPageState();
}

class _AddMenuItemPageState extends State<AddMenuItemPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _codeCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _prepCtrl;
  late final TextEditingController _orderCtrl;
  late final TextEditingController _descCtrl;

  late final List<String> _catList;
  late String _selectedCat;
  late String _foodType;
  late bool _isFavorite;
  late String _pricingMode;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _nameCtrl = TextEditingController(text: ex?.name ?? '');
    _codeCtrl = TextEditingController(
      text: ex?.itemCode.isNotEmpty == true
          ? ex!.itemCode
          : (ex != null ? 'M${ex.id}' : ''),
    );
    _costCtrl = TextEditingController(
      text: ex != null ? ex.costPrice.toStringAsFixed(2) : '0.00',
    );
    _priceCtrl = TextEditingController(
      text: ex != null ? ex.price.toStringAsFixed(2) : '',
    );
    _prepCtrl = TextEditingController(
      text: ex != null ? '${ex.prepTime}' : '15',
    );
    _orderCtrl = TextEditingController(
      text: ex != null ? '${ex.displayOrder}' : '0',
    );
    _descCtrl = TextEditingController(text: ex?.description ?? '');

    _catList = <String>{
      ...widget.categories.where((c) => c.trim().isNotEmpty),
      if (ex != null && ex.category.isNotEmpty) ex.category,
      'Gujarati',
      'Italian',
      'Fast Food',
    }.toList();
    _selectedCat =
        ex?.category.isNotEmpty == true ? ex!.category : _catList.first;
    _foodType = ex?.foodType ?? 'veg';
    _isFavorite = ex?.isFavorite ?? false;
    _pricingMode = ex?.pricingMode ?? 'fixed';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _costCtrl.dispose();
    _priceCtrl.dispose();
    _prepCtrl.dispose();
    _orderCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showAppToast(context, 'Enter item name', isError: true);
      return;
    }
    final sellingPrice = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    if (sellingPrice <= 0) {
      showAppToast(context, 'Enter a valid selling price', isError: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final costPrice = double.tryParse(_costCtrl.text.trim()) ?? 0.0;
      final prepTime = int.tryParse(_prepCtrl.text.trim()) ?? 15;
      final displayOrder = int.tryParse(_orderCtrl.text.trim()) ?? 0;
      final isVeg = _foodType == 'veg';
      final ex = widget.existing;
      if (ex == null) {
        await widget.appState.createMenuItemAdmin(
          name: name,
          price: sellingPrice,
          category: _selectedCat,
          isVeg: isVeg,
          costPrice: costPrice,
          prepTime: prepTime,
          itemCode: _codeCtrl.text.trim(),
          foodType: _foodType,
          pricingMode: _pricingMode,
          description: _descCtrl.text.trim(),
          isFavorite: _isFavorite,
          displayOrder: displayOrder,
        );
        if (mounted) showAppToast(context, 'Menu item created');
      } else {
        await widget.appState.updateMenuItemAdmin(
          id: ex.id,
          name: name,
          price: sellingPrice,
          category: _selectedCat,
          isVeg: isVeg,
          costPrice: costPrice,
          prepTime: prepTime,
          itemCode: _codeCtrl.text.trim(),
          foodType: _foodType,
          pricingMode: _pricingMode,
          description: _descCtrl.text.trim(),
          isFavorite: _isFavorite,
          displayOrder: displayOrder,
        );
        if (mounted) showAppToast(context, 'Menu item updated');
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        showAppToast(
          context,
          'Failed to save item: ${AppState.errorText(e)}',
          isError: true,
          duration: const Duration(milliseconds: 4500),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _sectionCard({required String title, required List<Widget> children}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _choiceChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    Color activeColor = AppTheme.brandPlum,
  }) {
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : const Color(0xFF374151),
        ),
      ),
      selected: selected,
      selectedColor: activeColor,
      backgroundColor: const Color(0xFFF3F4F6),
      showCheckmark: false,
      onSelected: (_) => onTap(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cost = double.tryParse(_costCtrl.text.trim()) ?? 0.0;
    final selling = double.tryParse(_priceCtrl.text.trim()) ?? 0.0;
    final margin = cost > 0
        ? ((selling - cost) / cost) * 100.0
        : (selling > 0 ? 100.0 : 0.0);

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Row(
          children: [
            Icon(
              _isEdit ? Icons.edit_outlined : Icons.add_box_outlined,
              size: 20,
              color: AppTheme.brandPlum,
            ),
            const SizedBox(width: 8),
            Text(
              _isEdit ? 'Edit Menu Item' : 'Add Menu Item',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          _sectionCard(
            title: 'Basic Details',
            children: [
              TextField(
                controller: _nameCtrl,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Item Name *',
                  hintText: 'e.g., Paneer Tikka',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _codeCtrl,
                      maxLength: 20,
                      decoration: const InputDecoration(
                        labelText: 'Item Code',
                        hintText: 'e.g., PT01',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _selectedCat,
                      decoration: const InputDecoration(
                        labelText: 'Category *',
                        border: OutlineInputBorder(),
                      ),
                      items: _catList
                          .map((c) => DropdownMenuItem(
                                value: c,
                                child: Text(c, overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedCat = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _descCtrl,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  hintText: 'Ingredients, taste profile, etc. (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          _sectionCard(
            title: 'Food Type & Highlight',
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _choiceChip(
                    label: 'Vegetarian',
                    selected: _foodType == 'veg',
                    activeColor: const Color(0xFF16A34A),
                    onTap: () => setState(() => _foodType = 'veg'),
                  ),
                  _choiceChip(
                    label: 'Non-Vegetarian',
                    selected: _foodType == 'non_veg',
                    activeColor: const Color(0xFFDC2626),
                    onTap: () => setState(() => _foodType = 'non_veg'),
                  ),
                  _choiceChip(
                    label: 'Eggs',
                    selected: _foodType == 'eggs',
                    activeColor: const Color(0xFFD97706),
                    onTap: () => setState(() => _foodType = 'eggs'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF8FB),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: CheckboxListTile(
                  value: _isFavorite,
                  activeColor: AppTheme.brandPlum,
                  onChanged: (v) => setState(() => _isFavorite = v ?? false),
                  title: const Text(
                    'Mark as Favorite',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Highlight this item as a popular/favorite dish',
                    style: TextStyle(fontSize: 12),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ),
            ],
          ),
          _sectionCard(
            title: 'Pricing & Preparation',
            children: [
              Wrap(
                spacing: 8,
                children: [
                  _choiceChip(
                    label: 'Fixed Price',
                    selected: _pricingMode == 'fixed',
                    onTap: () => setState(() => _pricingMode = 'fixed'),
                  ),
                  _choiceChip(
                    label: 'Weight-Based',
                    selected: _pricingMode == 'weight',
                    onTap: () => setState(() => _pricingMode = 'weight'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _costCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Cost Price (₹)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _priceCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Selling Price (₹) *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF3),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF86EFAC)),
                ),
                child: Text(
                  'Profit Margin: ${margin.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    color: Color(0xFF15803D),
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _prepCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Prep Time (mins)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _orderCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Display Order',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed:
                      _saving ? null : () => Navigator.of(context).pop(false),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.brandPlum,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check, size: 18),
                  label: Text(
                    _isEdit ? 'Update Item' : 'Save Item',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

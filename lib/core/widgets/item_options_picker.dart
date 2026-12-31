import 'package:flutter/material.dart';
import '../api/live_restro_api.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'app_toast.dart';

typedef SelectedItemOptions = ({
  String name,
  double price,
  List<String> modifications,
  int? variantId,
  List<Map<String, dynamic>> addons,
});

/// Prompts the user to pick a Variant and/or Add-ons when [item] has
/// configured options in Menu Management. Returns null if cancelled.
Future<SelectedItemOptions?> showItemOptionsPicker(
  BuildContext context,
  MenuItemOption item,
) async {
  final state = AppStateScope.of(context);
  var itemAddons = item.addons;
  try {
    itemAddons = await state.addonsOf(item);
  } on Exception catch (e) {
    if (context.mounted) {
      showAppToast(context, 'Add-ons not loaded: ${AppState.errorText(e)}',
          isError: true);
    }
  }

  if (item.variants.isEmpty && itemAddons.isEmpty) {
    return (
      name: item.name,
      price: item.price,
      modifications: const <String>[],
      variantId: null,
      addons: const <Map<String, dynamic>>[],
    );
  }
  if (!context.mounted) return null;

  MenuVariantOption? selectedVariant =
      item.variants.isNotEmpty ? item.variants.first : null;
  final selectedAddonIds = <String>{};

  return showDialog<SelectedItemOptions>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final basePrice = selectedVariant?.price ?? item.price;
        final addonsTotal = itemAddons
            .where((a) => selectedAddonIds.contains(a.id))
            .fold<double>(0.0, (s, a) => s + a.price);
        final finalPrice = basePrice + addonsTotal;

        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Row(
            children: [
              Icon(
                Icons.circle,
                size: 12,
                color: item.isVeg ? Colors.green : Colors.red,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.variants.isNotEmpty) ...[
                    const Text(
                      'Select Variant',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: item.variants.map((v) {
                        final selected = selectedVariant?.id == v.id &&
                            selectedVariant?.name == v.name;
                        return ChoiceChip(
                          label: Text(
                              '${v.name} • ₹${v.price.toStringAsFixed(0)}'),
                          selected: selected,
                          selectedColor: AppTheme.brandPlum,
                          labelStyle: TextStyle(
                            color: selected ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.w700,
                          ),
                          onSelected: (_) =>
                              setDialogState(() => selectedVariant = v),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (itemAddons.isNotEmpty) ...[
                    const Text(
                      'Add-ons',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    ...itemAddons.map((a) {
                      final checked = selectedAddonIds.contains(a.id);
                      return CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: checked,
                        activeColor: AppTheme.primaryOrange,
                        title: Text(a.name,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        secondary: Text(
                          '+₹${a.price.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFEA580C),
                          ),
                        ),
                        onChanged: (v) => setDialogState(() {
                          if (v == true) {
                            selectedAddonIds.add(a.id);
                          } else {
                            selectedAddonIds.remove(a.id);
                          }
                        }),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.brandPlum,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final chosen = itemAddons
                    .where((a) => selectedAddonIds.contains(a.id))
                    .toList();
                final mods = chosen
                    .map((a) => '${a.name} (+₹${a.price.toStringAsFixed(0)})')
                    .toList();
                final finalName = selectedVariant != null
                    ? '${item.name} (${selectedVariant!.name})'
                    : item.name;
                Navigator.pop(
                  ctx,
                  (
                    name: finalName,
                    price: finalPrice,
                    modifications: mods,
                    variantId: int.tryParse(selectedVariant?.id ?? ''),
                    addons: [
                      for (final a in chosen)
                        {
                          'addon_id': int.tryParse(a.id),
                          'addon_name': a.name,
                          'addon_price': a.price,
                        },
                    ],
                  ),
                );
              },
              child: Text('Add • ₹${finalPrice.toStringAsFixed(0)}'),
            ),
          ],
        );
      },
    ),
  );
}

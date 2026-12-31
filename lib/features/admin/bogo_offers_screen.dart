import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';

/// Admin/Settings screen to configure BOGO offers and which menu items each applies to.
class BogoOffersScreen extends StatelessWidget {
  const BogoOffersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final offers = state.bogoOffers;
    final menuById = {for (final m in state.menuItems) m.id: m};

    return Scaffold(
      appBar: AppBar(
        title: const Text('BOGO Offers'),
        actions: [
          FilledButton.icon(
            onPressed: () => _openOfferEditor(context, state),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add Offer'),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryOrange,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: offers.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.card_giftcard_outlined,
                      size: 56,
                      color: Color(0xFF9CA3AF),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No BOGO Offers Configured',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Create a BOGO offer and choose the exact menu items it applies to.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _openOfferEditor(context, state),
                      icon: const Icon(Icons.add),
                      label: const Text('Create BOGO Offer'),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: offers.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final rule = offers[index];
                final names = rule.itemIds
                    .map((id) => menuById[id]?.name)
                    .whereType<String>()
                    .toList();
                final itemsText = names.isEmpty
                    ? '${rule.itemIds.length} item(s)'
                    : names.length <= 3
                        ? names.join(', ')
                        : '${names.take(3).join(', ')} +${names.length - 3} more';

                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                rule.name,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Switch(
                              value: rule.enabled,
                              onChanged: (v) => state.upsertBogoOffer(
                                rule.copyWith(enabled: v),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${rule.subtitlePrefix} • ${rule.itemIds.length} item(s)',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF4B5563),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Items: $itemsText',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: () async {
                                final ok = await state.deleteBogoOffer(rule.id);
                                if (ok && context.mounted) {
                                  showAppToast(context, 'Offer deleted');
                                }
                              },
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 17,
                                color: Color(0xFFDC2626),
                              ),
                              label: const Text(
                                'Delete',
                                style: TextStyle(color: Color(0xFFDC2626)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _openOfferEditor(context, state, existing: rule),
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              label: const Text('Edit Items'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Future<void> _openOfferEditor(
    BuildContext context,
    AppState state, {
    BogoOfferRule? existing,
  }) async {
    final nameCtrl = TextEditingController(
      text: existing?.name ?? 'Buy 1 Get 1',
    );
    var buyQty = existing?.buyQty ?? 1;
    var getQty = existing?.getQty ?? 1;
    final selectedIds = Set<int>.from(existing?.itemIds ?? const <int>[]);
    var search = '';
    var autoName = existing == null;

    final saved = await showDialog<BogoOfferRule>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setDialogState) {
          final menu = state.menuItems.where((m) {
            if (search.trim().isEmpty) return true;
            final q = search.toLowerCase();
            return m.name.toLowerCase().contains(q) ||
                m.category.toLowerCase().contains(q);
          }).toList();

          return AlertDialog(
            backgroundColor: Colors.white,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            title: Text(existing == null ? 'New BOGO Offer' : 'Edit BOGO Offer'),
            content: SizedBox(
              width: (MediaQuery.sizeOf(dCtx).width * 0.88).clamp(280.0, 460.0),
              height: (MediaQuery.sizeOf(dCtx).height * 0.68).clamp(260.0, 480.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: nameCtrl,
                    onChanged: (_) => autoName = false,
                    decoration: const InputDecoration(
                      labelText: 'Offer Title',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _QtyStepperBox(
                          label: 'Buy Qty',
                          value: buyQty,
                          onChanged: (v) => setDialogState(() {
                            buyQty = v;
                            if (autoName) {
                              nameCtrl.text = 'Buy $buyQty Get $getQty';
                            }
                          }),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _QtyStepperBox(
                          label: 'Get Free Qty',
                          value: getQty,
                          onChanged: (v) => setDialogState(() {
                            getQty = v;
                            if (autoName) {
                              nameCtrl.text = 'Buy $buyQty Get $getQty';
                            }
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Applicable Items (${selectedIds.length} selected)',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setDialogState(() {
                          selectedIds.addAll(state.menuItems.map((m) => m.id));
                        }),
                        child: const Text('All'),
                      ),
                      TextButton(
                        onPressed: () => setDialogState(selectedIds.clear),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                  TextField(
                    onChanged: (v) => setDialogState(() => search = v),
                    decoration: const InputDecoration(
                      hintText: 'Search menu items...',
                      prefixIcon: Icon(Icons.search, size: 18),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: ListView.builder(
                      itemCount: menu.length,
                      itemBuilder: (_, idx) {
                        final item = menu[idx];
                        final checked = selectedIds.contains(item.id);
                        return CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: checked,
                          title: Text(
                            item.name,
                            style: const TextStyle(fontSize: 13.5),
                          ),
                          subtitle: Text(
                            '${item.category} • ₹${item.price.toStringAsFixed(0)}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onChanged: (v) => setDialogState(() {
                            if (v == true) {
                              selectedIds.add(item.id);
                            } else {
                              selectedIds.remove(item.id);
                            }
                          }),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (selectedIds.isEmpty) {
                    showAppToast(
                      dCtx,
                      'Select at least 1 menu item for this BOGO offer',
                      isError: true,
                    );
                    return;
                  }
                  final title = nameCtrl.text.trim().isEmpty
                      ? 'Buy $buyQty Get $getQty'
                      : nameCtrl.text.trim();
                  Navigator.of(dCtx).pop(
                    BogoOfferRule(
                      id: existing?.id ??
                          'bogo_${DateTime.now().millisecondsSinceEpoch}',
                      name: title,
                      buyQty: buyQty,
                      getQty: getQty,
                      itemIds: selectedIds.toList(),
                      enabled: existing?.enabled ?? true,
                    ),
                  );
                },
                child: const Text('Save Offer'),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();

    if (saved != null) {
      final ok = await state.upsertBogoOffer(saved);
      if (ok && context.mounted) {
        showAppToast(context, '${saved.name} saved (${saved.itemIds.length} items)');
      }
    }
  }
}

class _QtyStepperBox extends StatelessWidget {
  const _QtyStepperBox({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFD1D5DB)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF6B7280),
                  ),
                ),
                Text(
                  '$value',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: value > 1 ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove_circle_outline, size: 18),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: value < 20 ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add_circle_outline, size: 18),
          ),
        ],
      ),
    );
  }
}

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../features/orders/decrease_item_dialog.dart';
import '../api/live_restro_api.dart';
import '../data/mock_data.dart';
import '../printing/receipt_printer.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'app_toast.dart';
import 'item_options_picker.dart';

/// Opens a bottom sheet allowing staff to add or modify items on an existing bill.
Future<bool> showEditBillSheet(BuildContext context, OrderRecord order) async {
  final state = AppStateScope.of(context);
  if (state.enableLiveSync) {
    // The lists come without items, and another screen may have changed the order
    try {
      order =
          await state.loadOrder(order.id, tableName: order.tableName) ?? order;
    } on Exception catch (e) {
      if (context.mounted) {
        showAppToast(context, 'Bill not loaded: ${AppState.errorText(e)}',
            isError: true);
      }
      return false;
    }
    if (!context.mounted) return false;
  }
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetCtx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom),
      child: _EditBillSheet(order: order),
    ),
  );
  return result == true;
}

class _EditBillSheet extends StatefulWidget {
  const _EditBillSheet({required this.order});

  final OrderRecord order;

  @override
  State<_EditBillSheet> createState() => _EditBillSheetState();
}

class _EditBillSheetState extends State<_EditBillSheet> {
  late final Map<String, OrderLineItem> _cart;
  final Map<String, OrderLineItem> _addedCart = {};
  late final Map<String, int> _originalQty;
  final List<OrderAuditEvent> _pendingAuditEvents = [];
  String _search = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _cart = {};
    _originalQty = {};
    for (final item in widget.order.items) {
      final key = item.variantKey;
      final existing = _cart[key];
      if (existing != null) {
        _cart[key] = existing.copyWith(
          quantity: existing.quantity + item.quantity,
        );
      } else {
        _cart[key] = item;
      }
      _originalQty[key] = (_originalQty[key] ?? 0) + item.quantity;
    }
  }

  Future<void> _changeQty(
    String variantKey,
    String name,
    double price,
    int delta, {
    int? itemId,
  }) async {
    final cur = _cart[variantKey];
    final oldQty = cur?.quantity ?? 0;
    final nextQty = oldQty + delta;

    // Prompt for decrease reason when lowering an already-sent/billed item quantity.
    final orig = _originalQty[variantKey] ?? 0;
    if (delta < 0 && oldQty > 0 && nextQty < orig) {
      final reason = await showDecreaseItemDialog(
        context,
        itemName: name,
        oldQty: oldQty,
        newQty: nextQty < 0 ? 0 : nextQty,
        unitPrice: price,
      );
      if (reason == null || !mounted) return;
      _originalQty[variantKey] = nextQty < 0 ? 0 : nextQty;
      _pendingAuditEvents.add(
        OrderAuditEvent(
          orderRef: widget.order.id,
          billNumber: widget.order.billNumber,
          tableName: widget.order.tableName,
          eventType: widget.order.isKotSent ? 'kot_cancelled' : 'modified_order',
          itemName: name,
          oldQty: oldQty,
          newQty: nextQty < 0 ? 0 : nextQty,
          unitPrice: price,
          removedAmount: (oldQty - (nextQty < 0 ? 0 : nextQty)) * price,
          reason: reason,
          createdAt: DateTime.now(),
        ),
      );
    }

    setState(() {
      if (nextQty <= 0) {
        _cart.remove(variantKey);
      } else if (cur != null) {
        _cart[variantKey] = cur.copyWith(quantity: nextQty);
      } else {
        _cart[variantKey] = OrderLineItem(
          itemId: itemId,
          name: name,
          quantity: nextQty,
          unitPrice: price,
        );
      }
    });
  }

  void _changeAddedQty(
    String variantKey,
    String name,
    double price,
    int delta, {
    int? itemId,
    List<String> modifications = const [],
    int? variantId,
    List<Map<String, dynamic>> addons = const [],
  }) {
    final cur = _addedCart[variantKey];
    final nextQty = (cur?.quantity ?? 0) + delta;
    setState(() {
      if (nextQty <= 0) {
        _addedCart.remove(variantKey);
      } else if (cur != null) {
        _addedCart[variantKey] = cur.copyWith(quantity: nextQty);
      } else {
        _addedCart[variantKey] = OrderLineItem(
          itemId: itemId,
          name: name,
          quantity: nextQty,
          unitPrice: price,
          modifications: modifications,
          variantId: variantId,
          addons: addons,
        );
      }
    });
  }

  Future<void> _addMenuItemWithOptions(MenuItemOption m) async {
    if (m.variants.isEmpty && m.addonIds.isEmpty && m.addons.isEmpty) {
      final plainKey = OrderLineItem.plainKey(m.name);
      _changeAddedQty(plainKey, m.name, m.price, 1, itemId: m.id);
      return;
    }
    final picked = await showItemOptionsPicker(context, m);
    if (picked == null || !mounted) return;
    final candidate = OrderLineItem(
      itemId: m.id,
      name: picked.name,
      quantity: 1,
      unitPrice: picked.price,
      modifications: picked.modifications,
    );
    _changeAddedQty(
      candidate.variantKey,
      candidate.name,
      candidate.unitPrice,
      1,
      itemId: m.id,
      modifications: picked.modifications,
      variantId: picked.variantId,
      addons: picked.addons,
    );
  }

  List<OrderLineItem> _mergedItems() {
    final merged = Map<String, OrderLineItem>.from(_cart);
    for (final entry in _addedCart.entries) {
      final prev = merged[entry.key];
      if (prev != null) {
        merged[entry.key] = prev.copyWith(
          quantity: prev.quantity + entry.value.quantity,
        );
      } else {
        merged[entry.key] = entry.value;
      }
    }
    return merged.values.toList();
  }

  List<OrderLineItem> _addedKotItems() {
    final map = <String, OrderLineItem>{};
    for (final entry in _cart.entries) {
      final orig = _originalQty[entry.key] ?? 0;
      final extra = entry.value.quantity - orig;
      if (extra > 0) {
        map[entry.key] = entry.value.copyWith(quantity: extra);
      }
    }
    for (final entry in _addedCart.entries) {
      if (entry.value.quantity <= 0) continue;
      final prev = map[entry.key];
      map[entry.key] = prev != null
          ? prev.copyWith(quantity: prev.quantity + entry.value.quantity)
          : entry.value;
    }
    return map.values.toList();
  }

  /// The lines of the bill that stay, each with its own row on the server, and below them the new ones.
  List<OrderLineItem> _itemsToSave(List<OrderLineItem> newItems) {
    final left = {
      for (final e in _cart.entries)
        e.key: math.min(e.value.quantity, _originalQty[e.key] ?? 0),
    };
    final kept = <OrderLineItem>[];
    for (final item in widget.order.items) {
      final quantity = math.min(item.quantity, left[item.variantKey] ?? 0);
      if (quantity <= 0) continue;
      left[item.variantKey] = left[item.variantKey]! - quantity;
      kept.add(item.copyWith(quantity: quantity));
    }
    return [...kept, ...newItems];
  }

  Future<void> _saveAndPrintKot() async {
    if (_mergedItems().isEmpty) return;
    setState(() => _saving = true);
    final state = AppStateScope.of(context);
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final kotItems = [for (final i in _addedKotItems()) i.asNewLine()];
    final refused = await state.updateBillItems(
      widget.order.id,
      _itemsToSave(kotItems),
      previousItems: widget.order.items,
      kotItems: kotItems,
      action: kotItems.isNotEmpty ? 'kot_print' : null,
      discountAmount: widget.order.typedDiscount,
      promotionDiscount: widget.order.promotionDiscount,
      isComplimentary: widget.order.isComplimentary,
      isLoyalty: widget.order.isLoyalty,
      auditEvents: _pendingAuditEvents,
    );
    if (refused != null) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    if (!mounted) return;
    final nav = Navigator.of(context);
    final hostCtx = nav.context;
    nav.pop(true);
    if (kotItems.isNotEmpty && hostCtx.mounted) {
      final updated = state.allOrders.firstWhere(
        (o) => o.id == widget.order.id,
        orElse: () => widget.order,
      );
      final kotNum = updated.kotBatches.isNotEmpty
          ? updated.kotBatches.last.kotNumber
          : updated.displayKot;
      await ReceiptPrinter.printKot(
        hostCtx,
        state,
        order: updated,
        kotNumber: kotNum,
        kotItems: kotItems,
      );
    }
    showAppToastWithOverlay(
      overlay,
      kotItems.isNotEmpty
          ? 'KOT printed & added to ${widget.order.billNumber}'
          : 'Updated items on ${widget.order.billNumber}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final menu = state.menuItems.where((m) {
      if (_search.trim().isEmpty) return true;
      final q = _search.toLowerCase();
      return m.name.toLowerCase().contains(q) ||
          m.category.toLowerCase().contains(q);
    }).toList();

    final currentItems = _mergedItems();
    final totalQty = currentItems.fold<int>(0, (s, i) => s + i.quantity);
    final subtotal = currentItems.fold<double>(0, (s, i) => s + i.lineTotal);
    final double updatedTotal = widget.order.isComplimentary
        ? 0.0
        : state.taxRules
            .amounts(
              state.taxRules.baseOf(subtotal),
              discount: widget.order.discount,
            )
            .total;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      builder: (context, scrollController) {
        return Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD1D5DB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Edit Bill • ${widget.order.billNumber}',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${widget.order.tableName} • ${widget.order.customerName}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Current Bill Items',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$totalQty items',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6B7280),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (currentItems.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF9FAFB),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE5E7EB)),
                      ),
                      child: const Text(
                        'No items remaining. Add items from the menu below.',
                        style: TextStyle(color: Color(0xFF6B7280), fontSize: 13),
                      ),
                    )
                  else
                    ...currentItems.map(
                      (item) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  Text(
                                    '${state.formatCurrency(item.unitPrice, respectHide: false)} each',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF6B7280),
                                    ),
                                  ),
                                  if (item.hasNotes)
                                    Text(
                                      item.notesSummary,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF6F3E63),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            _QtyStepper(
                              quantity: item.quantity,
                              onDecrement: () => _changeQty(
                                item.variantKey,
                                item.name,
                                item.unitPrice,
                                -1,
                                itemId: item.itemId,
                              ),
                              onIncrement: () => _changeQty(
                                item.variantKey,
                                item.name,
                                item.unitPrice,
                                1,
                                itemId: item.itemId,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              state.formatCurrency(
                                item.lineTotal,
                                respectHide: false,
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text(
                    'Add More Items',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: InputDecoration(
                      hintText: 'Search menu item or category...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onChanged: (v) => setState(() => _search = v),
                  ),
                  const SizedBox(height: 10),
                  ...menu.map((m) {
                    final plainKey = OrderLineItem.plainKey(m.name);
                    final addedQty = _addedCart[plainKey]?.quantity ?? 0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: addedQty > 0
                              ? AppTheme.brandPlum.withValues(alpha: 0.45)
                              : const Color(0xFFE5E7EB),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.circle,
                            size: 10,
                            color: m.isVeg ? Colors.green : Colors.red,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  '${m.category} • ${state.formatCurrency(m.price, respectHide: false)}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF6B7280),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (addedQty > 0)
                            _QtyStepper(
                              quantity: addedQty,
                              onDecrement: () => _changeAddedQty(
                                plainKey,
                                m.name,
                                m.price,
                                -1,
                                itemId: m.id,
                              ),
                              onIncrement: () => _changeAddedQty(
                                plainKey,
                                m.name,
                                m.price,
                                1,
                                itemId: m.id,
                              ),
                            )
                          else
                            FilledButton.tonalIcon(
                              onPressed: () => _addMenuItemWithOptions(m),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('Add'),
                            ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'New Total ($totalQty items)',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF6B7280),
                            ),
                          ),
                          Text(
                            state.formatCurrency(
                              updatedTotal,
                              respectHide: false,
                            ),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.brandPlum,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                      ),
                      onPressed:
                          currentItems.isEmpty || _saving ? null : _saveAndPrintKot,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.print_outlined, size: 18),
                      label: const Text('KOT Print'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _QtyStepper extends StatelessWidget {
  const _QtyStepper({
    required this.quantity,
    required this.onDecrement,
    required this.onIncrement,
  });

  final int quantity;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD1D5DB)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onDecrement,
            child: const Padding(
              padding: EdgeInsets.all(6),
              child: Icon(Icons.remove, size: 15),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '$quantity',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
          InkWell(
            onTap: onIncrement,
            child: const Padding(
              padding: EdgeInsets.all(6),
              child: Icon(Icons.add, size: 15),
            ),
          ),
        ],
      ),
    );
  }
}

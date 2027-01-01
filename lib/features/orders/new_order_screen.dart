import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/data/mock_data.dart';
import '../../core/printing/receipt_printer.dart';
import '../../core/share/ebill_sender.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/customer_details_dialog.dart';
import '../../core/widgets/item_options_picker.dart';
import '../../core/widgets/order_detail_sheet.dart';
import '../../core/widgets/settle_payment_dialog.dart';
import 'decrease_item_dialog.dart';
import 'bogo_offer_dialog.dart';
import 'held_orders_dialogs.dart';
import 'modify_item_dialog.dart';
import 'pos_cart_panel.dart';
import 'pos_menu_grid.dart';
import 'table_actions_modals.dart';
import 'table_view_section.dart';

/// LiveRestro POS Order Entry coordinator connecting Table View, Menu Grid, and Cart Panel.
class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({super.key, this.onRegisterBackHandler});

  final void Function(bool Function()? handler)? onRegisterBackHandler;

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  bool _inOrderWorkspace = false;
  OrderType _orderType = OrderType.dineIn;
  TableOption? _selectedTable;
  String? _editingOrderId;
  String? _editingBillNumber;

  String _selectedCategory = 'All Items';
  String _searchQuery = '';
  final Set<int> _favoriteIds = {};
  final List<KotBatch> _kotBatches = [];
  final List<OrderLineItem> _newItems = [];

  /// The order as it was loaded into the cart; what is missing from the cart later was removed here.
  List<OrderLineItem> _loadedItems = const [];
  bool _lockKotBatches = false;
  bool _savedAlready = false;
  String _savedSignature = '';

  int _guestCount = 1;
  bool _showInlineCustomer = false;
  bool _isPartPayment = false;
  List<SplitBillEntry> _splitEntries = const [];
  bool _hasDiscount = false;
  bool _discountIsPercent = false;
  double _discountAmount = 0;
  bool _isComplimentary = false;
  bool _hasLoyalty = false;

  /// The BOGO offers on the cart, and those the order has on the server.
  List<String> _bogoIds = const [];
  List<String> _savedBogoIds = const [];
  double _savedBogoDiscount = 0;
  PaymentMethodType _directPaymentMethod = PaymentMethodType.cash;
  bool _submitting = false;
  bool _openingTable = false;
  HeldCartOrder? _activeResumedHeld;

  final TextEditingController _customerNameCtrl = TextEditingController();
  final TextEditingController _customerPhoneCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.onRegisterBackHandler?.call(_handleSystemBack);
  }

  @override
  void didUpdateWidget(covariant NewOrderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onRegisterBackHandler != widget.onRegisterBackHandler) {
      oldWidget.onRegisterBackHandler?.call(null);
      widget.onRegisterBackHandler?.call(_handleSystemBack);
    }
  }

  @override
  void dispose() {
    widget.onRegisterBackHandler?.call(null);
    _customerNameCtrl.dispose();
    _customerPhoneCtrl.dispose();
    super.dispose();
  }

  bool _handleSystemBack() {
    if (_inOrderWorkspace) {
      _backToTableView();
      return true;
    }
    return false;
  }

  List<TableOption> _effectiveTables(AppState state) => state.enableLiveSync
      ? state.tables
      : (state.tables.isNotEmpty ? state.tables : AppState.fallbackTables);

  String _normTableKey(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  List<OrderLineItem> get _allCartItems => [
        for (final batch in _kotBatches) ...batch.items,
        ..._newItems,
      ];

  OrderRecord? _resolveActiveOrderForTable(AppState state, TableOption table) {
    if (table.activeOrderId != null) {
      for (final o in state.allOrders) {
        if (o.id == table.activeOrderId &&
            o.bucket != BillBucket.settled &&
            !o.isCancelled) {
          return o;
        }
      }
      for (final o in state.allOrders) {
        if (o.id == table.activeOrderId) return o;
      }
    }
    final tFull = _normTableKey(table.name);
    final tShort = _normTableKey(table.shortName);
    final tCombined = _normTableKey('${table.zone} ${table.shortName}');
    final candidates = state.allOrders.where((o) {
      if (o.bucket == BillBucket.settled ||
          o.isCancelled ||
          o.orderType != OrderType.dineIn) {
        return false;
      }
      // Two zones can both have a "Table 1"
      if ((o.tableId ?? 0) > 0 && table.id > 0) return o.tableId == table.id;
      final oKey = _normTableKey(o.tableName);
      if (oKey.isEmpty) return false;
      return oKey == tFull ||
          oKey == tShort ||
          oKey == tCombined ||
          (tShort.isNotEmpty && oKey.endsWith(' $tShort') && table.zone.isNotEmpty && oKey.contains(_normTableKey(table.zone)));
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (candidates.isNotEmpty) {
      return candidates.first;
    }
    return null;
  }

  HeldCartOrder? _findHeldOrderForTable(AppState state, TableOption table) {
    for (final h in state.heldCartOrders) {
      if (table.id > 0 && h.tableId > 0
          ? h.tableId == table.id
          : h.tableName.toLowerCase() == table.name.toLowerCase()) {
        return h;
      }
    }
    return null;
  }

  /// The running order of a table with its items, from the server when there is one. `ok` is false when it could not
  /// be loaded; the reason is on the screen then.
  Future<({bool ok, OrderRecord? order})> _loadTableOrder(
    AppState state,
    TableOption table,
  ) async {
    final known = _resolveActiveOrderForTable(state, table);
    if (!state.enableLiveSync ||
        (known == null && !table.isOccupied) ||
        (known != null && known.id.startsWith('LOCAL-'))) {
      return (ok: true, order: known);
    }
    String? problem;
    try {
      if (state.isApiConnected) {
        var order = await state.fetchLiveTableOrder(table);
        if (order == null && known != null) {
          order =
              await state.loadOrder(known.id, tableName: table.name) ?? known;
        }
        final closed = order != null &&
            (order.bucket == BillBucket.settled || order.isCancelled);
        return (ok: true, order: closed ? null : order);
      }
      if (known != null && known.items.isNotEmpty) {
        return (ok: true, order: known);
      }
      problem = 'No connection to the server';
    } on Exception catch (e) {
      problem = AppState.errorText(e);
    }
    if (mounted) {
      showAppToast(context, 'Order of ${table.shortName} not loaded: $problem',
          isError: true, duration: const Duration(seconds: 4));
    }
    return (ok: false, order: null);
  }

  /// Puts an order in the cart, or empties the cart for a new one.
  void _fillCart(OrderRecord? order, {bool isPrinted = false}) {
    _editingOrderId = order?.id;
    _editingBillNumber = order?.billNumber;
    _hasDiscount = (order?.typedDiscount ?? 0) > 0;
    _discountAmount = order?.typedDiscount ?? 0;
    _discountIsPercent = false;
    _isComplimentary = order?.isComplimentary ?? false;
    _hasLoyalty = order?.isLoyalty ?? false;
    _bogoIds = [for (final id in order?.promotionIds ?? const []) '$id'];
    _savedBogoIds = _bogoIds;
    _savedBogoDiscount = order?.promotionDiscount ?? 0;
    _splitEntries = const [];
    _guestCount = 1;
    _lockKotBatches = isPrinted;
    _savedAlready = false;
    _savedSignature = '';
    _fillItems(order, isPrinted: isPrinted);
    _customerNameCtrl.text =
        order != null && order.customerName != 'Walk-in Guest'
            ? order.customerName
            : '';
    _customerPhoneCtrl.text = order?.customerPhone ?? '';
  }

  /// The tickets that are in the kitchen, and below them what is not sent yet.
  void _fillItems(
    OrderRecord? order, {
    bool isPrinted = false,
    List<OrderLineItem> unsent = const [],
  }) {
    _loadedItems = order?.items ?? const [];
    _kotBatches.clear();
    _newItems.clear();
    if (order != null) {
      final sentRows = {
        for (final b in order.kotBatches)
          for (final i in b.items)
            if (i.orderItemId != null) i.orderItemId,
      };
      if (order.kotBatches.isNotEmpty) {
        for (final b in order.kotBatches) {
          _kotBatches.add(
            KotBatch(
              kotNumber: b.kotNumber,
              createdAt: b.createdAt,
              status: b.status,
              items: List<OrderLineItem>.from(b.items),
            ),
          );
        }
        if (sentRows.isNotEmpty) {
          _newItems.addAll(
              order.items.where((i) => !sentRows.contains(i.orderItemId)));
        } else {
          // Compute any un-KOTted draft items saved on the bill after the last KOT.
          final kotCounts = <String, int>{};
          for (final b in order.kotBatches) {
            for (final it in b.items) {
              kotCounts[it.variantKey] =
                  (kotCounts[it.variantKey] ?? 0) + it.quantity;
            }
          }
          for (final it in order.items) {
            final sent = kotCounts[it.variantKey] ?? 0;
            if (it.quantity > sent) {
              _newItems.add(it.copyWith(quantity: it.quantity - sent));
              kotCounts[it.variantKey] = 0;
            } else if (sent > 0) {
              kotCounts[it.variantKey] = sent - it.quantity;
            }
          }
        }
      } else if (order.items.isNotEmpty && (order.isKotSent || isPrinted)) {
        _kotBatches.add(
          KotBatch(
            kotNumber: order.kotNumber.isEmpty ? 'KOT #1' : order.kotNumber,
            createdAt: order.createdAt,
            items: List<OrderLineItem>.from(order.items),
          ),
        );
      } else {
        _newItems.addAll(order.items);
      }
    }
    _newItems.addAll(unsent);
  }

  /// After a change was sent: shows the order as the server has it now, and keeps the lines it does not have.
  void _reloadCart(AppState state) {
    if (!state.enableLiveSync || !state.isApiConnected || !mounted) return;
    final id = state.serverIdOf(_editingOrderId ?? '');
    final order = state.allOrders.where((o) => o.id == id).firstOrNull;
    if (order == null ||
        order.items.isEmpty ||
        order.items.any((i) => i.orderItemId == null)) {
      return;
    }
    final before = {for (final i in _loadedItems) i.orderItemId};
    final unsent = _newItems.where((i) => i.orderItemId == null).toList();
    for (final saved
        in order.items.where((i) => !before.contains(i.orderItemId))) {
      final at = unsent.indexWhere((u) =>
          u.itemId == saved.itemId &&
          u.variantId == saved.variantId &&
          u.quantity == saved.quantity);
      if (at >= 0) unsent.removeAt(at);
    }
    setState(() {
      _editingOrderId = id;
      _fillItems(order, isPrinted: _lockKotBatches, unsent: unsent);
    });
  }

  Future<void> _resumeHeldCartOrder(AppState state, HeldCartOrder held) async {
    final tables = _effectiveTables(state);
    if (tables.isEmpty) {
      if (mounted) showAppToast(context, 'Add a table first to resume held order');
      return;
    }
    final matchedTable = tables.firstWhere(
      (t) => held.tableId > 0 && t.id == held.tableId,
      orElse: () => tables.firstWhere(
        (t) => t.name.toLowerCase() == held.tableName.toLowerCase(),
        orElse: () => tables.first,
      ),
    );
    if (!mounted) return;
    final loaded = await _loadTableOrder(state, matchedTable);
    if (!loaded.ok || !mounted) return;
    try {
      held = await state.loadHeldCart(held);
    } on Exception catch (e) {
      if (mounted) {
        showAppToast(
            context, 'Held items not loaded: ${AppState.errorText(e)}',
            isError: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _activeResumedHeld = held;
      _inOrderWorkspace = true;
      _orderType = OrderType.dineIn;
      _selectedTable = matchedTable;
      _fillCart(loaded.order,
          isPrinted: matchedTable.status == 'bill_requested');
      _newItems.addAll(held.items);
      if (loaded.order == null) {
        _guestCount = held.guestCount < 1 ? 1 : held.guestCount;
      }
    });
  }

  Future<void> _viewTableOrder(AppState state, TableOption table) async {
    final loaded = await _loadTableOrder(state, table);
    if (!loaded.ok || !mounted) return;
    final existing = loaded.order;
    if (existing != null) {
      showOrderDetailSheet(context, existing);
    } else {
      await _openTable(state, table);
    }
  }

  Future<void> _printTableBill(AppState state, TableOption table) async {
    final loaded = await _loadTableOrder(state, table);
    if (!loaded.ok || !mounted) return;
    final existing = loaded.order;
    if (existing == null) {
      showAppToast(context, 'No active order found on ${table.shortName}');
      return;
    }
    final resolvedOrder = existing;
    if (table.status != 'bill_requested') {
      final refused = await state.updateBillItems(
        resolvedOrder.id,
        resolvedOrder.items,
        discountAmount: resolvedOrder.typedDiscount,
        promotionDiscount: resolvedOrder.promotionDiscount,
        isComplimentary: resolvedOrder.isComplimentary,
        isLoyalty: resolvedOrder.isLoyalty,
        action: 'save_print',
      );
      if (refused != null) return;
    }
    if (!mounted) return;
    final freshest = state.allOrders.firstWhere(
      (o) => o.id == resolvedOrder.id,
      orElse: () => resolvedOrder,
    );
    final printed = await ReceiptPrinter.printBill(context, state, freshest);
    if (!mounted) return;
    if (printed) {
      showAppToast(context, 'Bill saved & printed (${freshest.billNumber})');
    }
  }

  Future<void> _settleTableBill(AppState state, TableOption table) async {
    final loaded = await _loadTableOrder(state, table);
    if (!loaded.ok || !mounted) return;
    final existing = loaded.order;
    if (existing == null) {
      await _openTable(state, table);
      return;
    }
    await showSettlePaymentDialog(context, existing);
  }

  Future<void> _openTable(AppState state, TableOption table) async {
    if (_openingTable) return;
    _openingTable = true;
    try {
      final loaded = await _loadTableOrder(state, table);
      if (!loaded.ok || !mounted) return;
      final existing = loaded.order;

      if (existing == null && !table.isOccupied) {
        final held = _findHeldOrderForTable(state, table);
        if (held != null) {
          final decision = await showHeldItemsFoundDialog(
            context,
            held: held,
            tables: _effectiveTables(state),
          );
          if (!mounted || decision == null) return;
          final (action, targetTable) = decision;
          if (action == 'discard') {
            await state.discardHeldCartOrder(held.id);
          } else if (action == 'merge') {
            await _resumeHeldCartOrder(state, held);
            return;
          } else if (action == 'move' && targetTable != null) {
            await state.moveHeldCartOrder(held.id, targetTable);
            if (mounted) {
              showAppToast(
                context,
                'Held order moved to ${targetTable.shortName}',
              );
            }
            return;
          }
        }
      }

      final isPrintedTable = table.status == 'bill_requested';

      setState(() {
        _inOrderWorkspace = true;
        _orderType = OrderType.dineIn;
        _selectedTable = table;
        _fillCart(existing, isPrinted: isPrintedTable);
        _savedAlready = table.status == 'saved' ||
            table.status == 'unsent_kot' ||
            isPrintedTable;
        _savedSignature = _savedAlready ? _cartSignature() : '';
      });
    } finally {
      _openingTable = false;
    }
  }

  void _openDirectOrder(OrderType type) {
    setState(() {
      _inOrderWorkspace = true;
      _orderType = type;
      _selectedTable = null;
      _fillCart(null);
    });
  }

  void _backToTableView() {
    setState(() {
      if (_activeResumedHeld != null) {
        // Keep the held order intact in Hold Orders if user backs out without submitting/removing all items.
        _newItems.clear();
        _activeResumedHeld = null;
      }
      _inOrderWorkspace = false;
    });
  }

  /// Newly added items always go into [_newItems] so sent KOT batches remain intact.
  Future<void> _addMenuItem(MenuItemOption item) async {
    if (item.variants.isEmpty &&
        item.addonIds.isEmpty &&
        item.addons.isEmpty) {
      setState(() {
        final plainKey = OrderLineItem.plainKey(item.name);
        final idx = _newItems.indexWhere((c) => c.variantKey == plainKey);
        if (idx >= 0) {
          _newItems[idx] =
              _newItems[idx].copyWith(quantity: _newItems[idx].quantity + 1);
        } else {
          _newItems.add(
            OrderLineItem(
              itemId: item.id,
              name: item.name,
              quantity: 1,
              unitPrice: item.price,
            ),
          );
        }
      });
      return;
    }

    final picked = await showItemOptionsPicker(context, item);
    if (picked == null || !mounted) return;
    setState(() {
      final candidate = OrderLineItem(
        itemId: item.id,
        name: picked.name,
        quantity: 1,
        unitPrice: picked.price,
        modifications: picked.modifications,
        variantId: picked.variantId,
        addons: picked.addons,
      );
      final idx =
          _newItems.indexWhere((c) => c.variantKey == candidate.variantKey);
      if (idx >= 0) {
        _newItems[idx] =
            _newItems[idx].copyWith(quantity: _newItems[idx].quantity + 1);
      } else {
        _newItems.add(candidate);
      }
    });
  }

  Future<void> _decrementMenuItem(MenuItemOption item) async {
    final plainKey = OrderLineItem.plainKey(item.name);
    var newIdx = _newItems.indexWhere((c) => c.variantKey == plainKey);
    if (newIdx < 0) {
      newIdx = _newItems.lastIndexWhere((c) => c.name == item.name);
    }
    if (newIdx >= 0) {
      _updateNewItemQty(newIdx, -1);
      return;
    }

    if (_lockKotBatches) {
      showAppToast(context, 'Previously billed item cannot be modified');
      return;
    }
    for (var b = _kotBatches.length - 1; b >= 0; b--) {
      final idx = _kotBatches[b].items.lastIndexWhere((c) => c.name == item.name);
      if (idx >= 0) {
        await _decreaseKotBatchItem(b, idx);
        return;
      }
    }
  }

  void _whenCartIsEmpty() {
    if (_allCartItems.isNotEmpty) return;
    final state = AppStateScope.of(context);
    if (_activeResumedHeld != null) {
      final heldId = _activeResumedHeld!.id;
      _activeResumedHeld = null;
      state.discardHeldCartOrder(heldId);
    }
    final orderId = _editingOrderId;
    if (orderId != null && state.enableLiveSync) {
      // An empty cart cannot be saved, so the order would keep its items on the server
      final removed = _loadedItems;
      setState(() {
        _editingOrderId = null;
        _editingBillNumber = null;
        _loadedItems = const [];
      });
      state.updateBillItems(orderId, const [], previousItems: removed);
    }
  }

  void _updateNewItemQty(
    int index,
    int delta, {
    VoidCallback? onLocalStateChanged,
  }) {
    if (index < 0 || index >= _newItems.length) return;
    setState(() {
      final next = _newItems[index].quantity + delta;
      if (next <= 0) {
        _newItems.removeAt(index);
      } else {
        _newItems[index] = _newItems[index].copyWith(quantity: next);
      }
    });
    _whenCartIsEmpty();
    onLocalStateChanged?.call();
  }

  void _removeNewItem(int index, {VoidCallback? onLocalStateChanged}) {
    if (index < 0 || index >= _newItems.length) return;
    setState(() => _newItems.removeAt(index));
    _whenCartIsEmpty();
    onLocalStateChanged?.call();
  }

  Future<void> _modifyNewItem(int index) async {
    if (index < 0 || index >= _newItems.length) return;
    final updated = await showModifyItemDialog(context, _newItems[index]);
    if (updated != null && mounted) {
      setState(() => _newItems[index] = updated);
    }
  }

  Future<void> _decreaseKotBatchItem(
    int batchIndex,
    int itemIndex, {
    bool removeAll = false,
    VoidCallback? onLocalStateChanged,
  }) async {
    if (_lockKotBatches) {
      showAppToast(context, 'Previously billed item cannot be modified');
      return;
    }
    if (batchIndex < 0 || batchIndex >= _kotBatches.length) return;
    final batch = _kotBatches[batchIndex];
    if (itemIndex < 0 || itemIndex >= batch.items.length) return;

    final item = batch.items[itemIndex];
    final nextQty = removeAll ? 0 : item.quantity - 1;
    final reason = await showDecreaseItemDialog(
      context,
      itemName: item.name,
      oldQty: item.quantity,
      newQty: nextQty,
      unitPrice: item.unitPrice,
    );
    if (reason == null || !mounted) return;

    final state = AppStateScope.of(context);
    final tableName = _orderType == OrderType.dineIn
        ? (_selectedTable?.name ?? 'Counter')
        : _orderType.label;
    final orderRef = _editingOrderId ?? tableName;
    final billNum = _editingBillNumber ?? tableName;

    final ev = OrderAuditEvent(
      orderRef: orderRef,
      billNumber: billNum,
      tableName: tableName,
      eventType: 'kot_cancelled',
      itemName: item.name,
      oldQty: item.quantity,
      newQty: nextQty,
      unitPrice: item.unitPrice,
      removedAmount: (item.quantity - nextQty) * item.unitPrice,
      reason: reason,
      createdAt: DateTime.now(),
    );

    setState(() {
      final updatedItems = List<OrderLineItem>.from(batch.items);
      if (nextQty <= 0) {
        updatedItems.removeAt(itemIndex);
      } else {
        updatedItems[itemIndex] = item.copyWith(quantity: nextQty);
      }
      if (updatedItems.isEmpty) {
        _kotBatches.removeAt(batchIndex);
      } else {
        _kotBatches[batchIndex] = KotBatch(
          kotNumber: batch.kotNumber,
          createdAt: batch.createdAt,
          status: batch.status,
          items: updatedItems,
        );
      }
    });
    onLocalStateChanged?.call();

    final remainingAll = _allCartItems;
    String? refused;
    if (_editingOrderId != null &&
        (remainingAll.isNotEmpty || state.enableLiveSync)) {
      refused = await state.updateBillItems(
        _editingOrderId!,
        remainingAll,
        previousItems: _loadedItems,
        discountAmount: _typedDiscount,
        promotionIds: _offersToSave,
        promotionDiscount: _offerDiscount,
        isComplimentary: _isComplimentary,
        isLoyalty: _hasLoyalty,
        auditEvents: [ev],
      );
      if (refused == null && mounted) {
        _savedBogoIds = _bogoByName ? _bogoIds : const [];
        _savedBogoDiscount = _offerDiscount;
      }
    } else {
      await state.recordAuditEvents(
        orderRef: orderRef,
        billNumber: billNum,
        tableName: tableName,
        events: [ev],
      );
    }
    if (!mounted) return;
    if (refused == null && remainingAll.isEmpty) {
      // The order is closed with its last item: the next item starts a new one
      setState(() {
        _editingOrderId = null;
        _editingBillNumber = null;
        _loadedItems = const [];
      });
    } else {
      _reloadCart(state);
    }
    onLocalStateChanged?.call();
    if (refused == null) {
      showAppToast(context, '${item.name} reduced ($reason)');
    }
  }

  String _cartSignature() {
    final itemSigs = _allCartItems
        .map((i) => '${i.variantKey}:${i.quantity}')
        .join('|');
    return '$itemSigs#d=$_effectiveDiscount#c=$_isComplimentary#l=$_hasLoyalty';
  }

  bool get _canSaveBill {
    if (_allCartItems.isEmpty) return false;
    if (!_savedAlready) return true;
    return _cartSignature() != _savedSignature;
  }

  /// Without GST, also where the menu prices have it in them: discounts come off this, as on the bill.
  double get _subtotal => AppStateScope.of(context).taxRules.baseOf(
      _allCartItems.fold<double>(0, (s, i) => s + i.lineTotal));

  double get _bogoDiscount {
    if (_bogoIds.isEmpty) return 0.0;
    final state = AppStateScope.of(context);
    final rules = state.bogoOffers.where((r) =>
        _bogoIds.contains(r.id) &&
        (_savedBogoIds.contains(r.id) || (r.enabled && r.runningNow)));
    if (rules.length < _bogoIds.length) {
      // An offer this login cannot load: what the server gave for it
      return listEquals(_bogoIds, _savedBogoIds) ? _savedBogoDiscount : 0.0;
    }
    // shortcut: two offers on the same dish both count here; the bill on the server has the exact amount
    final off = rules.fold<double>(
        0, (s, r) => s + state.bogoFor(r, _allCartItems).discount);
    return state.taxRules.baseOf(off).clamp(0.0, _subtotal);
  }

  /// The server keeps an offer by its name, but only without another discount; with one they go in as one discount.
  bool get _bogoByName =>
      _bogoDiscount > 0 &&
      _manualDiscount <= 0 &&
      !_isComplimentary &&
      _bogoIds.every((id) => int.tryParse(id) != null);

  double get _typedDiscount => _bogoByName ? 0.0 : _effectiveDiscount;

  double get _offerDiscount => _bogoByName ? _bogoDiscount : 0.0;

  /// The offers to save, or null when they are on the order already.
  List<int>? get _offersToSave {
    final ids = _bogoByName ? _bogoIds : const <String>[];
    return listEquals(ids, _savedBogoIds)
        ? null
        : [for (final id in ids) int.parse(id)];
  }

  /// Subtotal remaining after BOGO (BOGO always applies to original item prices).
  double get _afterBogoSubtotal =>
      (_subtotal - _bogoDiscount).clamp(0.0, _subtotal);

  /// Manual discount (flat ₹ or %) applied to the post-BOGO subtotal
  /// (which equals original price when BOGO is not active).
  double get _manualDiscount {
    if (!_hasDiscount) return 0.0;
    final base = _afterBogoSubtotal;
    if (base <= 0) return 0.0;
    if (_discountIsPercent) {
      return base * (_discountAmount.clamp(0.0, 100.0) / 100.0);
    }
    return _discountAmount.clamp(0.0, base);
  }

  double get _effectiveDiscount =>
      (_bogoDiscount + _manualDiscount).clamp(0.0, _subtotal);

  Future<void> _promptCustomerLookup({VoidCallback? onAfter}) async {
    final res = await showCustomerDetailsDialog(
      context,
      title: 'Customer Details',
      subtitle: 'Search by 3-digit mobile or add new customer',
      initialName: _customerNameCtrl.text.trim(),
      initialPhone: _customerPhoneCtrl.text.trim(),
      showSendChannels: false,
      submitLabel: 'Save',
    );
    if (res != null && mounted) {
      setState(() {
        _customerNameCtrl.text = res.name;
        _customerPhoneCtrl.text = res.phone;
      });
      onAfter?.call();
    }
  }

  double _taxFor(AppState state) => _isComplimentary
      ? 0.0
      : state.taxRules.amounts(_subtotal, discount: _effectiveDiscount).tax;

  double _totalFor(AppState state) => _isComplimentary
      ? 0.0
      : state.taxRules.amounts(_subtotal, discount: _effectiveDiscount).total;

  int get _itemsCount =>
      _allCartItems.fold<int>(0, (s, i) => s + i.quantity);

  Future<void> _promptLoyalty({VoidCallback? onAfter}) async {
    if (_hasLoyalty) {
      setState(() => _hasLoyalty = false);
      onAfter?.call();
      return;
    }
    final res = await showLoyaltyDialog(
      context,
      initialName: _customerNameCtrl.text.trim(),
      initialPhone: _customerPhoneCtrl.text.trim(),
    );
    if (res != null && mounted) {
      setState(() {
        _hasLoyalty = true;
        if (res.name.isNotEmpty) _customerNameCtrl.text = res.name;
        if (res.phone.isNotEmpty) _customerPhoneCtrl.text = res.phone;
        if (res.applyReward && !_hasDiscount && _afterBogoSubtotal > 0) {
          _hasDiscount = true;
          _discountIsPercent = false;
          _discountAmount =
              double.parse((_afterBogoSubtotal * 0.05).toStringAsFixed(2));
        }
      });
      onAfter?.call();
    }
  }

  Future<void> _promptMergeTables(AppState state, {TableOption? initialSource}) async {
    final effective = _effectiveTables(state);
    final target = initialSource ?? _selectedTable;
    if (target == null) {
      showAppToast(context, 'Open an active table to merge into', isError: true);
      return;
    }
    final picked = await showMergeTablesModal(
      context,
      targetTable: target,
      allTables: effective,
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    try {
      await state.mergeTablesAdmin(
        picked.map((t) => t.id).toList(),
        target.id,
      );
      if (mounted) {
        await _openTable(state, target);
        if (mounted) {
          showAppToast(
            context,
            'Merged ${picked.map((t) => t.shortName).join(', ')} into ${target.shortName}',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'Merge failed: ${AppState.errorText(e)}', isError: true);
      }
    }
  }

  Future<void> _promptShiftTable(AppState state) async {
    final current = _selectedTable;
    if (current == null) return;
    if (_kotBatches.isEmpty && _editingOrderId == null) {
      showAppToast(context, 'Save order or send KOT first');
      return;
    }
    final target = await showShiftTableModal(
      context,
      currentTable: current,
      allTables: _effectiveTables(state),
    );
    if (target == null || !mounted) return;
    try {
      await state.shiftTableAdmin(current.id, target.id);
      if (mounted) {
        setState(() => _selectedTable = target);
        showAppToast(
            context, 'Shifted ${current.shortName} to ${target.shortName}');
      }
    } catch (e) {
      if (mounted) {
        showAppToast(context, 'Shift failed: ${AppState.errorText(e)}', isError: true);
      }
    }
  }

  Future<void> _promptAddTable(AppState state) async {
    final existingZones = _effectiveTables(state).map((t) => t.zone).toSet();
    final zones = <String>{
      'AC HALL',
      'DINING HALL',
      'ROOF TOP',
      ...existingZones,
    }.toList();

    final res = await showAddTableDialog(context, zones);
    if (res != null && mounted) {
      try {
        final t = await state.addTable(
          zone: res.zone,
          tableName: res.name,
          capacity: res.capacity,
        );
        if (mounted) {
          showAppToast(context, 'Added ${t.name} (QR generated)');
        }
      } on Exception catch (e) {
        if (mounted) {
          showAppToast(context, 'Table not added: ${AppState.errorText(e)}',
              isError: true);
        }
      }
    }
  }

  Future<void> _submitOrder(
    String action, {
    VoidCallback? onCloseSheet,
    VoidCallback? onLocalStateChanged,
  }) async {
    final itemsSnapshot = _allCartItems;
    if (itemsSnapshot.isEmpty || _submitting) return;
    if ((action == 'kot' || action == 'kot_print') && _newItems.isEmpty) {
      return;
    }

    String? ebillChannel;
    if (action == 'ebill') {
      final cust = await showCustomerDetailsDialog(
        context,
        title: 'Send E-Bill',
        subtitle: 'Select existing customer or enter mobile for WhatsApp/SMS',
        initialName: _customerNameCtrl.text.trim(),
        initialPhone: _customerPhoneCtrl.text.trim(),
        showSendChannels: true,
      );
      if (cust == null || !mounted) return;
      _customerNameCtrl.text = cust.name;
      _customerPhoneCtrl.text = cust.phone;
      ebillChannel = cust.channel ?? 'whatsapp';
    }

    setState(() => _submitting = true);
    onLocalStateChanged?.call();

    final state = AppStateScope.of(context);
    final newKotSnapshot = List<OrderLineItem>.from(_newItems);
    final nextKotLabel = 'KOT #${_kotBatches.length + 1}';
    final effTables = _effectiveTables(state);
    final tableName = _orderType == OrderType.dineIn
        ? (_selectedTable?.name ??
            (effTables.isNotEmpty ? effTables.first.name : 'Table 1'))
        : _orderType.label;
    final tableId = _orderType == OrderType.dineIn ? _selectedTable?.id : null;
    final enteredName = _customerNameCtrl.text.trim();
    final enteredPhone = _customerPhoneCtrl.text.trim();
    final phoneDigits = enteredPhone.replaceAll(RegExp(r'\D'), '');
    final phoneRequired = _showInlineCustomer ||
        _orderType == OrderType.delivery ||
        (_orderType == OrderType.pickup && state.customerDetailsPickup);
    if (action != 'hold' && action != 'kot' && action != 'kot_print') {
      if (phoneRequired && phoneDigits.length != 10) {
        if (mounted) {
          setState(() => _submitting = false);
          showAppToast(
            context,
            phoneDigits.isEmpty
                ? 'Customer mobile number is required (10 digits).'
                : 'Customer mobile number must be exactly 10 digits.',
            isError: true,
          );
        }
        return;
      }
      if (phoneRequired && !RegExp(r'^[6-9]').hasMatch(phoneDigits)) {
        if (mounted) {
          setState(() => _submitting = false);
          showAppToast(
            context,
            'Mobile number must start with 6, 7, 8, or 9.',
            isError: true,
          );
        }
        return;
      }
      if (phoneDigits.isNotEmpty && phoneDigits.length != 10) {
        if (mounted) {
          setState(() => _submitting = false);
          showAppToast(
            context,
            'Customer mobile number must be exactly 10 digits.',
            isError: true,
          );
        }
        return;
      }
      if (phoneDigits.isNotEmpty && !RegExp(r'^[6-9]').hasMatch(phoneDigits)) {
        if (mounted) {
          setState(() => _submitting = false);
          showAppToast(
            context,
            'Mobile number must start with 6, 7, 8, or 9.',
            isError: true,
          );
        }
        return;
      }
    }
    final custName = enteredName.isNotEmpty
        ? enteredName
        : (_hasLoyalty ? 'Loyalty Member' : 'Walk-in Guest');

    // The cart stays as it is, so nothing has to be typed again
    void notSaved(Object e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      onLocalStateChanged?.call();
      showAppToast(context, AppState.errorText(e),
          isError: true, duration: const Duration(seconds: 4));
    }

    // Lines the server does not have yet
    final newLines =
        _newItems.where((i) => i.orderItemId == null).toList();

    if (action == 'hold') {
      if (state.enableLiveSync && newLines.isEmpty) {
        notSaved(const ApiException(400,
            'These items are already saved on the table. Only new items can be put on hold.'));
        return;
      }
      try {
        await state.holdCartOrder(
          tableId: tableId,
          tableName: tableName,
          guestCount: _guestCount,
          items: state.enableLiveSync
              ? newLines
              : (_newItems.isNotEmpty ? _newItems : itemsSnapshot),
        );
      } on Exception catch (e) {
        notSaved(e);
        return;
      }
      if (_activeResumedHeld != null) {
        await state.resumeHeldCartOrder(_activeResumedHeld!.id);
        _activeResumedHeld = null;
      }
      if (!mounted) return;
      onCloseSheet?.call();
      setState(() {
        _submitting = false;
        _kotBatches.clear();
        _newItems.clear();
        _lockKotBatches = false;
        _savedAlready = false;
        _savedSignature = '';
        _editingOrderId = null;
        _editingBillNumber = null;
        _inOrderWorkspace = false;
        _hasDiscount = false;
        _discountIsPercent = false;
        _discountAmount = 0;
        _isComplimentary = false;
        _hasLoyalty = false;
        _bogoIds = const [];
        _savedBogoIds = const [];
      });
      await showHeldOrdersDialog(
        context,
        onResume: (h) => _resumeHeldCartOrder(state, h),
      );
      return;
    }

    OrderRecord? resultingOrder;

    if (_editingOrderId != null) {
      final isSavedOrPrinted = _selectedTable?.status == 'saved' ||
          _selectedTable?.status == 'unsent_kot' ||
          _selectedTable?.status == 'bill_requested';
      final modEvents = isSavedOrPrinted &&
              (action == 'save' || action == 'save_print' || action == 'ebill')
          ? [
              OrderAuditEvent(
                orderRef: _editingOrderId!,
                billNumber: _editingBillNumber ?? _editingOrderId!,
                tableName: tableName,
                eventType: 'modified_order',
                itemName: '${itemsSnapshot.length} line item(s)',
                oldQty: itemsSnapshot.fold<int>(0, (s, i) => s + i.quantity),
                newQty: itemsSnapshot.fold<int>(0, (s, i) => s + i.quantity),
                unitPrice: 0,
                removedAmount: 0,
                reason: 'Bill updated ($action)',
                createdAt: DateTime.now(),
              ),
            ]
          : const <OrderAuditEvent>[];

      final refused = await state.updateBillItems(
        _editingOrderId!,
        itemsSnapshot,
        previousItems: _loadedItems,
        kotItems: state.enableLiveSync
            ? newLines
            : ((action == 'kot' || action == 'kot_print')
                ? newKotSnapshot
                : const []),
        customerName: enteredName.isNotEmpty ? enteredName : null,
        customerPhone: enteredPhone.isNotEmpty ? enteredPhone : null,
        discountAmount: _typedDiscount,
        promotionIds: _offersToSave,
        promotionDiscount: _offerDiscount,
        isComplimentary: _isComplimentary,
        isLoyalty: _hasLoyalty,
        action: action,
        auditEvents: modEvents,
        splitPayments: _splitEntries
            .map((e) => {'amount': e.amount, 'method': e.method})
            .toList(),
      );
      if (refused != null) {
        if (!mounted) return;
        setState(() => _submitting = false);
        _reloadCart(state);
        onLocalStateChanged?.call();
        return;
      }
      final savedId = state.serverIdOf(_editingOrderId ?? '');
      for (final o in state.allOrders) {
        if (o.id == savedId) {
          resultingOrder = o;
          break;
        }
      }
    } else {
      try {
        resultingOrder = await state.placeOrder(
          tableName: tableName,
          tableId: tableId,
          customerName: custName,
          customerPhone: enteredPhone.isNotEmpty ? enteredPhone : null,
          orderType: _orderType,
          items: itemsSnapshot,
          discountAmount: _typedDiscount,
          promotionIds: _offersToSave,
          promotionDiscount: _offerDiscount,
          isComplimentary: _isComplimentary,
          isLoyalty: _hasLoyalty,
          guestCount: _guestCount,
          action: action,
          paymentMethod:
              _orderType != OrderType.dineIn ? _directPaymentMethod : null,
          splitPayments: _splitEntries
              .map((e) => {'amount': e.amount, 'method': e.method})
              .toList(),
        );
      } on Exception catch (e) {
        notSaved(e);
        return;
      }
    }

    if (!mounted) return;

    if (_activeResumedHeld != null) {
      final heldId = _activeResumedHeld!.id;
      _activeResumedHeld = null;
      await state.resumeHeldCartOrder(heldId);
    }

    final newKotQty = newKotSnapshot.fold<int>(0, (s, i) => s + i.quantity);
    final actionLabel = switch (action) {
      'save' => 'Bill saved',
      'save_print' => 'Bill saved & printed',
      'ebill' => 'E-Bill generated',
      'kot' => 'KOT sent for $newKotQty new item(s)',
      'kot_print' => 'KOT printed for $newKotQty new item(s)',
      'hold' => 'Order placed on Hold',
      _ => 'Order saved',
    };

    onCloseSheet?.call();
    setState(() {
      _submitting = false;
      _kotBatches.clear();
      _newItems.clear();
      _lockKotBatches = false;
      _savedAlready = false;
      _savedSignature = '';
      _editingOrderId = null;
      _editingBillNumber = null;
      _inOrderWorkspace = false;
      _hasDiscount = false;
      _discountIsPercent = false;
      _discountAmount = 0;
      _isComplimentary = false;
      _hasLoyalty = false;
      _bogoIds = const [];
      _savedBogoIds = const [];
      _splitEntries = const [];
    });

    bool printed = true;
    if (action == 'kot_print' && resultingOrder != null) {
      printed = await ReceiptPrinter.printKot(
        context,
        state,
        order: resultingOrder,
        kotNumber: nextKotLabel,
        kotItems: newKotSnapshot,
      );
    } else if (action == 'save_print' && resultingOrder != null) {
      printed = await ReceiptPrinter.printBill(context, state, resultingOrder);
    } else if (action == 'ebill' && resultingOrder != null) {
      final phone = _customerPhoneCtrl.text.trim();
      final msg = EBillSender.formatEBillMessage(
        resultingOrder,
        restaurantName: state.activeRestaurantName,
        googleReviewUrl: state.googleReviewUrl,
      );
      final apiRes = await state.logEBillSent(
        billId: resultingOrder.id,
        phone: phone,
        customerName: resultingOrder.customerName,
        message: msg,
      );
      final sentViaApi = apiRes['sent_via_api'] == true;
      if (sentViaApi) {
        if (!mounted) return;
        showAppToast(context, 'E-Bill PDF sent to $phone via WhatsApp API!');
        return;
      }
      final pdfPath = (apiRes['pdf_url'] ?? '').toString();
      final fullPdfUrl =
          pdfPath.isNotEmpty ? '${state.apiBaseUrl}$pdfPath' : '';
      final shareMsg = fullPdfUrl.isNotEmpty
          ? '$msg\n\nDownload Bill PDF:\n$fullPdfUrl'
          : msg;
      if (ebillChannel == 'sms') {
        await EBillSender.sendViaSms(phone: phone, message: shareMsg);
      } else {
        await EBillSender.sendViaWhatsApp(
          phone: phone,
          message: shareMsg,
          order: resultingOrder,
          restaurantName: state.activeRestaurantName,
          restaurantTagline: state.restaurantTagline,
          restaurantAddress: state.restaurantAddress,
          restaurantPhone: state.restaurantPhone,
          restaurantGstin: state.restaurantGstin,
          restaurantFssai: state.restaurantFssai,
          restaurantFooter: state.restaurantFooter,
          paymentQrBase64: state.paymentQrBase64,
          merchantUpiId: state.merchantUpiId,
          taxPercent: state.taxPercent,
          cgstPercent: state.cgstPercent,
          sgstPercent: state.sgstPercent,
        );
      }
      if (!mounted) return;
      final channelName = ebillChannel == 'sms' ? 'SMS' : 'WhatsApp';
      final reason = (apiRes['message'] ?? '').toString();
      final hint = apiRes['whatsapp_configured'] == false
          ? 'PDF created — set WhatsApp API keys on server for auto-send'
          : (state.enableLiveSync && reason.isNotEmpty
              ? 'Opened via $channelName. Not sent by the server: $reason'
              : 'E-Bill PDF link opened via $channelName');
      showAppToast(context, hint);
      return;
    }

    if (!mounted) return;
    if (printed) {
      showAppToast(
        context,
        '$actionLabel (${resultingOrder?.billNumber ?? tableName})',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    if (!_inOrderWorkspace) {
      return TableViewSection(
        tables: _effectiveTables(state),
        onRefresh: state.refreshData,
        onOpenDirectOrder: _openDirectOrder,
        onAddTable: () => _promptAddTable(state),
        onOpenTable: (table) => _openTable(state, table),
        onViewTable: (table) => _viewTableOrder(state, table),
        onPrintTable: (table) => _printTableBill(state, table),
        onSettleTable: (table) => _settleTableBill(state, table),
        onOpenHeldOrders: () => showHeldOrdersDialog(
          context,
          onResume: (h) => _resumeHeldCartOrder(state, h),
        ),
        heldCount: state.heldCartOrders.length,
      );
    }
    return _buildPosWorkspace(context, state);
  }

  Widget _buildPosWorkspace(BuildContext context, AppState state) {
    final allMenu = state.menuItems;
    final categories = <String>[
      'All Items',
      'Favorites',
      ...allMenu.map((m) => m.category).toSet(),
    ];

    final filteredMenu = allMenu.where((m) {
      if (_selectedCategory == 'Favorites' && !_favoriteIds.contains(m.id)) {
        return false;
      }
      if (_selectedCategory != 'All Items' &&
          _selectedCategory != 'Favorites' &&
          m.category != _selectedCategory) {
        return false;
      }
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        return m.name.toLowerCase().contains(q) ||
            m.category.toLowerCase().contains(q) ||
            m.itemCode.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final allItems = _allCartItems;
    final lockedByDish = <String, int>{};
    if (_lockKotBatches) {
      for (final batch in _kotBatches) {
        for (final item in batch.items) {
          final key = item.name.toLowerCase();
          lockedByDish[key] = (lockedByDish[key] ?? 0) + item.quantity;
        }
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 700;
        if (isWide) {
          final railWidth = constraints.maxWidth >= 1024 ? 175.0 : 132.0;
          final cartWidth = constraints.maxWidth >= 1024
              ? 360.0
              : (constraints.maxWidth * 0.36).clamp(270.0, 340.0);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildDesktopCategoryRail(categories, width: railWidth),
              Expanded(
                child: PosMenuGrid(
                  filteredMenu: filteredMenu,
                  cart: allItems,
                  favoriteIds: _favoriteIds,
                  isWide: true,
                  lockedDishCounts: lockedByDish,
                  onSearchChanged: (v) => setState(() => _searchQuery = v),
                  onToggleFavorite: _toggleFavorite,
                  onIncrementItem: _addMenuItem,
                  onDecrementItem: _decrementMenuItem,
                ),
              ),
              Container(
                width: cartWidth,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(left: BorderSide(color: Color(0xFFE5E7EB))),
                ),
                child: _buildCartWidget(state, isModalSheet: false),
              ),
            ],
          );
        }

        final categoryStrip = SizedBox(
          height: 54,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final cat = categories[idx];
              final selected = _selectedCategory == cat;
              return ChoiceChip(
                label: Text(cat),
                labelPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                selected: selected,
                selectedColor: AppTheme.brandPlum,
                labelStyle: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : const Color(0xFF374151),
                ),
                onSelected: (_) => setState(() => _selectedCategory = cat),
              );
            },
          ),
        );

        final menuGridWidget = PosMenuGrid(
          filteredMenu: filteredMenu,
          cart: allItems,
          favoriteIds: _favoriteIds,
          isWide: false,
          lockedDishCounts: lockedByDish,
          onSearchChanged: (v) => setState(() => _searchQuery = v),
          onToggleFavorite: _toggleFavorite,
          onIncrementItem: _addMenuItem,
          onDecrementItem: _decrementMenuItem,
        );

        if (constraints.maxHeight < 340) {
          return Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      if (_selectedTable == null)
                        PosOrderTypeTabs(
                          orderType: _orderType,
                          onChanged: (t) => _onOrderTypeChanged(state, t),
                          compact: true,
                        ),
                      _buildMobileTableStrip(state),
                      categoryStrip,
                      SizedBox(height: 260, child: menuGridWidget),
                    ],
                  ),
                ),
              ),
              _buildMobileCartBar(context, state),
            ],
          );
        }

        return Column(
          children: [
            if (_selectedTable == null)
              PosOrderTypeTabs(
                orderType: _orderType,
                onChanged: (t) => _onOrderTypeChanged(state, t),
                compact: true,
              ),
            _buildMobileTableStrip(state),
            categoryStrip,
            Expanded(child: menuGridWidget),
            _buildMobileCartBar(context, state),
          ],
        );
      },
    );
  }

  void _toggleFavorite(int itemId) {
    setState(() {
      if (!_favoriteIds.remove(itemId)) {
        _favoriteIds.add(itemId);
      }
    });
  }

  void _onOrderTypeChanged(AppState state, OrderType type) {
    setState(() {
      _orderType = type;
      if (type == OrderType.dineIn) {
        final effTables = _effectiveTables(state);
        if (effTables.isNotEmpty) {
          _selectedTable ??= effTables.first;
        }
      } else {
        _selectedTable = null;
        _editingOrderId = null;
        _editingBillNumber = null;
        _lockKotBatches = false;
        _kotBatches.clear();
        _newItems.clear();
        _savedAlready = false;
        _savedSignature = '';
      }
    });
  }

  Widget _buildDesktopCategoryRail(
    List<String> categories, {
    double width = 175,
  }) {
    return Material(
      color: Colors.white,
      child: Container(
        width: width,
        decoration: const BoxDecoration(
          border: Border(right: BorderSide(color: Color(0xFFE5E7EB))),
        ),
        child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: OutlinedButton.icon(
              onPressed: _backToTableView,
              icon: const Icon(Icons.arrow_back, size: 15),
              label: const Text('Tables'),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: categories.length,
              itemBuilder: (_, idx) {
                final cat = categories[idx];
                final selected = _selectedCategory == cat;
                return ListTile(
                  selected: selected,
                  selectedTileColor: AppTheme.brandPlum,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 2,
                  ),
                  leading: cat == 'All Items'
                      ? Icon(
                          Icons.receipt_long_outlined,
                          size: 18,
                          color: selected ? Colors.white : const Color(0xFF4B5563),
                        )
                      : (cat == 'Favorites'
                          ? Icon(
                              Icons.star_border_rounded,
                              size: 19,
                              color: selected
                                  ? Colors.white
                                  : const Color(0xFF4B5563),
                            )
                          : null),
                  title: Text(
                    cat,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected ? Colors.white : const Color(0xFF1F2937),
                    ),
                  ),
                  onTap: () => setState(() => _selectedCategory = cat),
                );
              },
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildMobileTableStrip(AppState state) {
    final showPickupCustomer =
        _orderType == OrderType.pickup && state.customerDetailsPickup;
    final tableTitle = _orderType == OrderType.dineIn
        ? (_selectedTable?.name ?? 'Select Table')
        : _orderType.label;

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        children: [
          Row(
            children: [
              TextButton.icon(
                onPressed: _backToTableView,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('Tables'),
              ),
              Expanded(
                child: Text(
                  tableTitle,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          if (showPickupCustomer) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _customerNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Customer Name',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _customerPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(10),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Phone Number *',
                      counterText: '',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMobileCartBar(BuildContext context, AppState state) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
        boxShadow: [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 10,
            offset: Offset(0, -2),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => _openMobileCartSheet(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$_itemsCount items • Cart',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF6B7280),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    state.formatCurrency(_totalFor(state), respectHide: false),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF15803D),
                    ),
                  ),
                ],
              ),
            ),
          ),
          FilledButton.icon(
            onPressed: () => _openMobileCartSheet(context),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.brandPlum,
              foregroundColor: Colors.white,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            icon: const Icon(Icons.shopping_cart_outlined, size: 17),
            label: const Text('Cart'),
          ),
        ],
      ),
    );
  }

  Future<void> _openMobileCartSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom),
        child: StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final state = AppStateScope.of(sheetCtx);
            return FractionallySizedBox(
              heightFactor: 0.88,
              child: _buildCartWidget(
                state,
                isModalSheet: true,
                onCloseSheet: () => Navigator.of(sheetCtx).pop(),
                onLocalStateChanged: () {
                  if (sheetCtx.mounted) {
                    setSheetState(() {});
                  }
                },
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildCartWidget(
    AppState state, {
    required bool isModalSheet,
    VoidCallback? onCloseSheet,
    VoidCallback? onLocalStateChanged,
  }) {
    void refreshBoth(VoidCallback fn) {
      setState(fn);
      onLocalStateChanged?.call();
    }

    return PosCartPanel(
      isModalSheet: isModalSheet,
      showOrderTypeTabs: _selectedTable == null,
      orderType: _orderType,
      selectedTable: _selectedTable,
      guestCount: _guestCount,
      onGuestCountChanged: (n) =>
          refreshBoth(() => _guestCount = n < 1 ? 1 : n),
      editingOrderId: _editingOrderId,
      kotBatches: _kotBatches,
      lockKotBatches: _lockKotBatches,
      newItems: _newItems,
      hasDiscount: _hasDiscount,
      effectiveDiscount: _effectiveDiscount,
      bogoDiscount: _bogoDiscount,
      manualDiscount: _manualDiscount,
      isComplimentary: _isComplimentary,
      hasLoyalty: _hasLoyalty,
      canSendKot: _newItems.isNotEmpty,
      canSaveBill: _canSaveBill,
      subtotal: _subtotal,
      tax: _taxFor(state),
      total: _totalFor(state),
      submitting: _submitting,
      customerNameCtrl: _customerNameCtrl,
      customerPhoneCtrl: _customerPhoneCtrl,
      onOrderTypeChanged: (t) => refreshBoth(() => _onOrderTypeChanged(state, t)),
      onBackToTables: _backToTableView,
      onUpdateNewItemQty: (idx, delta) => _updateNewItemQty(
        idx,
        delta,
        onLocalStateChanged: onLocalStateChanged,
      ),
      onRemoveNewItem: (idx) => _removeNewItem(
        idx,
        onLocalStateChanged: onLocalStateChanged,
      ),
      onModifyNewItem: (idx) async {
        await _modifyNewItem(idx);
        onLocalStateChanged?.call();
      },
      onDecreaseKotItem: (batchIdx, itemIdx, {bool removeAll = false}) =>
          _decreaseKotBatchItem(
        batchIdx,
        itemIdx,
        removeAll: removeAll,
        onLocalStateChanged: onLocalStateChanged,
      ),
      onPromptDiscount: () => refreshBoth(() {
        if (_hasDiscount) {
          _hasDiscount = false;
          _discountAmount = 0;
        } else {
          _hasDiscount = true;
        }
      }),
      onToggleComplimentary: (v) => refreshBoth(() => _isComplimentary = v),
      onPromptLoyalty: () => _promptLoyalty(onAfter: onLocalStateChanged),
      directPaymentMethod: _directPaymentMethod,
      onDirectPaymentChanged: (m) =>
          refreshBoth(() => _directPaymentMethod = m),
      discountIsPercent: _discountIsPercent,
      discountInput: _discountAmount,
      onToggleDiscountMode: (isPct) => refreshBoth(() {
        _discountIsPercent = isPct;
        _discountAmount = 0;
      }),
      onDiscountValueChanged: (val) => refreshBoth(() {
        _discountAmount = val;
      }),
      hasBogo: _bogoDiscount > 0,
      onToggleBogo: (_) async {
        final chosen = await showBogoOfferDialog(
          context,
          cart: _allCartItems,
          selectedOfferIds: _bogoIds,
        );
        if (!mounted || chosen == null) return;
        refreshBoth(() => _bogoIds = chosen.isEmpty ? const [] : [chosen]);
      },
      onOpenCustomerLookup: () =>
          _promptCustomerLookup(onAfter: onLocalStateChanged),
      showInlineCustomer: _showInlineCustomer,
      onToggleInlineCustomer: () {
        if (_showInlineCustomer) {
          final digits = _customerPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
          if (digits.length != 10) {
            showAppToast(
              context,
              digits.isEmpty
                  ? 'Mobile number is required (10 digits).'
                  : 'Mobile number must be exactly 10 digits.',
              isError: true,
            );
            return;
          }
          if (!RegExp(r'^[6-9]').hasMatch(digits)) {
            showAppToast(
              context,
              'Mobile number must start with 6, 7, 8, or 9.',
              isError: true,
            );
            return;
          }
        }
        refreshBoth(() => _showInlineCustomer = !_showInlineCustomer);
      },
      onOpenPeopleModal: () async {
        final val =
            await showPeopleOnTableModal(context, initialCount: _guestCount);
        if (val != null && mounted) {
          refreshBoth(() => _guestCount = val);
        }
      },
      onShiftTable: (_selectedTable != null)
          ? () => _promptShiftTable(state)
          : null,
      onMergeTable: (_selectedTable != null &&
              (_kotBatches.isNotEmpty || _editingOrderId != null))
          ? () {
              if (isModalSheet) Navigator.of(context).pop();
              _promptMergeTables(state, initialSource: _selectedTable);
            }
          : null,
      onSplitBill: _allCartItems.isNotEmpty
          ? () async {
              final splits = await showSplitBillModal(
                context,
                totalAmount: _totalFor(state),
              );
              if (splits != null && mounted) {
                setState(() => _splitEntries = splits);
                await _submitOrder(
                  'save_print',
                  onCloseSheet: onCloseSheet,
                  onLocalStateChanged: onLocalStateChanged,
                );
              }
            }
          : null,
      splitSummary: _splitEntries.isEmpty
          ? ''
          : 'Split into ${_splitEntries.length} bills: ${_splitEntries.map((e) => '₹${e.amount.toStringAsFixed(0)} (${e.method})').join(' • ')}',
      isPartPayment: _isPartPayment,
      onTogglePartPayment: (v) => refreshBoth(() => _isPartPayment = v),
      onSubmitAction: (action) => _submitOrder(
        action,
        onCloseSheet: onCloseSheet,
        onLocalStateChanged: onLocalStateChanged,
      ),
      onCloseSheet: onCloseSheet,
    );
  }
}

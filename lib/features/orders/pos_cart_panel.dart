import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';

/// POS Cart & Billing panel supporting Dine-In, Pick Up, Delivery, Discount, Complimentary & Loyalty.
class PosCartPanel extends StatelessWidget {
  const PosCartPanel({
    super.key,
    required this.isModalSheet,
    this.showOrderTypeTabs = true,
    required this.orderType,
    required this.selectedTable,
    this.guestCount = 1,
    this.onGuestCountChanged,
    required this.editingOrderId,
    this.kotBatches = const [],
    this.lockKotBatches = false,
    required this.newItems,
    required this.hasDiscount,
    required this.effectiveDiscount,
    this.bogoDiscount = 0,
    this.manualDiscount = 0,
    required this.isComplimentary,
    required this.hasLoyalty,
    required this.canSendKot,
    required this.canSaveBill,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.submitting,
    required this.customerNameCtrl,
    required this.customerPhoneCtrl,
    required this.onOrderTypeChanged,
    required this.onBackToTables,
    required this.onUpdateNewItemQty,
    required this.onRemoveNewItem,
    required this.onModifyNewItem,
    required this.onDecreaseKotItem,
    required this.onPromptDiscount,
    required this.onToggleComplimentary,
    required this.onPromptLoyalty,
    required this.onSubmitAction,
    this.directPaymentMethod = PaymentMethodType.cash,
    this.onDirectPaymentChanged,
    this.discountIsPercent = false,
    this.discountInput = 0,
    this.onToggleDiscountMode,
    this.onDiscountValueChanged,
    this.hasBogo = false,
    this.onToggleBogo,
    this.onOpenCustomerLookup,
    this.onMergeTable,
    this.onShiftTable,
    this.onOpenPeopleModal,
    this.showInlineCustomer = false,
    this.onToggleInlineCustomer,
    this.onSplitBill,
    this.splitSummary = '',
    this.isPartPayment = false,
    this.onTogglePartPayment,
    this.onCloseSheet,
  });

  final bool isModalSheet;
  final bool showOrderTypeTabs;
  final OrderType orderType;
  final TableOption? selectedTable;
  final int guestCount;
  final ValueChanged<int>? onGuestCountChanged;
  final String? editingOrderId;
  final List<KotBatch> kotBatches;
  final bool lockKotBatches;
  final List<OrderLineItem> newItems;
  final bool hasDiscount;
  final double effectiveDiscount;
  final double bogoDiscount;
  final double manualDiscount;
  final bool isComplimentary;
  final bool hasLoyalty;
  final bool canSendKot;
  final bool canSaveBill;
  final double subtotal;
  final double tax;
  final double total;
  final bool submitting;
  final TextEditingController customerNameCtrl;
  final TextEditingController customerPhoneCtrl;
  final ValueChanged<OrderType> onOrderTypeChanged;
  final VoidCallback onBackToTables;
  final void Function(int index, int delta) onUpdateNewItemQty;
  final ValueChanged<int> onRemoveNewItem;
  final ValueChanged<int> onModifyNewItem;
  final void Function(int batchIndex, int itemIndex, {bool removeAll})
      onDecreaseKotItem;
  final VoidCallback onPromptDiscount;
  final ValueChanged<bool> onToggleComplimentary;
  final VoidCallback onPromptLoyalty;
  final ValueChanged<String> onSubmitAction;
  final PaymentMethodType directPaymentMethod;
  final ValueChanged<PaymentMethodType>? onDirectPaymentChanged;
  final bool discountIsPercent;
  final double discountInput;
  final ValueChanged<bool>? onToggleDiscountMode;
  final ValueChanged<double>? onDiscountValueChanged;
  final bool hasBogo;
  final ValueChanged<bool>? onToggleBogo;
  final VoidCallback? onOpenCustomerLookup;
  final VoidCallback? onMergeTable;
  final VoidCallback? onShiftTable;
  final VoidCallback? onOpenPeopleModal;
  final bool showInlineCustomer;
  final VoidCallback? onToggleInlineCustomer;
  final VoidCallback? onSplitBill;
  final String splitSummary;
  final bool isPartPayment;
  final ValueChanged<bool>? onTogglePartPayment;
  final VoidCallback? onCloseSheet;

  String _formatKotClock(DateTime dt) {
    final h24 = dt.hour;
    final period = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    final mm = dt.minute.toString().padLeft(2, '0');
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year} $h12:$mm $period';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final isDirectOrder =
        orderType == OrderType.delivery || orderType == OrderType.pickup;
    final hasAnyItems =
        newItems.isNotEmpty || kotBatches.any((b) => b.items.isNotEmpty);
    final canSubmit = hasAnyItems && !submitting;
    final canDineInActions = canSubmit && !isDirectOrder;
    final canKotActions =
        newItems.isNotEmpty && !isDirectOrder && !submitting && canSendKot;
    final canSaveAction = canSubmit && !isDirectOrder && canSaveBill;
    final canEbillAction = canSubmit &&
        !isComplimentary &&
        (!isDirectOrder ? !hasDiscount : true);
    final canHoldAction = canDineInActions && !hasDiscount;

    final tableLabel = orderType == OrderType.dineIn
        ? (selectedTable?.name ?? 'Table 1')
        : orderType.label;

    return Column(
      children: [
        if (!isModalSheet && showOrderTypeTabs)
          PosOrderTypeTabs(
            orderType: orderType,
            onChanged: onOrderTypeChanged,
            compact: false,
          ),
        // Context header (Table / Guest Count / Merge / Customer / Close)
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.table_restaurant_outlined,
                    size: 18,
                    color: Color(0xFF4B5563),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: orderType == OrderType.dineIn ? onShiftTable : null,
                      borderRadius: BorderRadius.circular(6),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              tableLabel,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                          if (orderType == OrderType.dineIn &&
                              onShiftTable != null) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.swap_horiz,
                                size: 15, color: AppTheme.brandPlum),
                          ],
                          if (editingOrderId != null) ...[
                            const SizedBox(width: 6),
                            const Text(
                              '• Editing',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.primaryOrange,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (isModalSheet)
                    IconButton(
                      tooltip: 'Close Cart',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: onCloseSheet,
                    )
                  else
                    IconButton(
                      tooltip: 'Back to Table View',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: const Icon(Icons.grid_view_outlined, size: 19),
                      onPressed: onBackToTables,
                    ),
                ],
              ),
              if (orderType == OrderType.dineIn) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (onGuestCountChanged != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFD1D5DB)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.people_outline,
                                size: 16, color: Color(0xFF374151)),
                            const SizedBox(width: 2),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: guestCount > 1
                                  ? () => onGuestCountChanged!(guestCount - 1)
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.remove_circle_outline,
                                  size: 19,
                                  color: guestCount > 1
                                      ? const Color(0xFF111827)
                                      : const Color(0xFF9CA3AF),
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: onOpenPeopleModal,
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 5),
                                child: Text(
                                  '$guestCount',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => onGuestCountChanged!(guestCount + 1),
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: Icon(Icons.add_circle_outline,
                                    size: 19, color: Color(0xFF111827)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (onMergeTable != null)
                      InkWell(
                        onTap: onMergeTable,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEDE9FE),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Merge',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF5B21B6),
                            ),
                          ),
                        ),
                      ),
                    if (onToggleInlineCustomer != null)
                      InkWell(
                        onTap: onToggleInlineCustomer,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: showInlineCustomer
                                ? const Color(0xFFF3E8FF)
                                : const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                showInlineCustomer
                                    ? Icons.person
                                    : Icons.person_outline,
                                size: 15,
                                color: showInlineCustomer
                                    ? AppTheme.brandPlum
                                    : const Color(0xFF374151),
                              ),
                              const SizedBox(width: 4),
                              const Text(
                                'Customer',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (onOpenCustomerLookup != null)
                      InkWell(
                        onTap: onOpenCustomerLookup,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.person_search_outlined,
                              size: 16, color: Color(0xFF374151)),
                        ),
                      ),
                  ],
                ),
                if (isPartPayment) ...[
                  const SizedBox(height: 8),
                  _InlinePartPaymentCard(totalBill: total),
                ],
                if (splitSummary.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE9FE),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      splitSummary,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF5B21B6),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),

        // Inline Dine-In Customer Strip OR Pickup/Delivery Customer fields
        if (orderType == OrderType.dineIn && showInlineCustomer)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: customerNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Customer name',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: customerPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(10),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Mobile number *',
                      counterText: '',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                if (onToggleInlineCustomer != null) ...[
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: onToggleInlineCustomer,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.brandPlum,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 38),
                    ),
                    child: const Text('Save', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ],
            ),
          )
        else if (orderType != OrderType.dineIn &&
            (state.customerDetailsPickup || orderType == OrderType.delivery))
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: customerNameCtrl,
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
                    controller: customerPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(10),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Phone *',
                      counterText: '',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Cart Column Headers
        if (hasAnyItems && kotBatches.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: const Color(0xFFF9FAFB),
            child: const Row(
              children: [
                Expanded(
                  child: Text(
                    'ITEMS',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                ),
                SizedBox(
                  width: 96,
                  child: Center(
                    child: Text(
                      'QTY',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 68,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'PRICE',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Cart Items List: KOT #1, KOT #2... + New Items
        Expanded(
          child: !hasAnyItems
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.receipt_long_outlined,
                        size: 36,
                        color: Color(0xFF9CA3AF),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Order Summary Empty',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF4B5563),
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Tap menu items to add them here',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF9CA3AF),
                        ),
                      ),
                    ],
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  children: [
                    for (var bIdx = 0; bIdx < kotBatches.length; bIdx++) ...[
                      _buildKotBatchBlock(
                        context,
                        state,
                        bIdx,
                        kotBatches[bIdx],
                      ),
                      const SizedBox(height: 6),
                    ],
                    if (newItems.isNotEmpty) ...[
                      if (kotBatches.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          color: const Color(0xFFFFF7ED),
                          child: const Row(
                            children: [
                              Text(
                                'New Items',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  color: AppTheme.primaryOrange,
                                ),
                              ),
                              Spacer(),
                              Text(
                                'Pending KOT',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF9A3412),
                                ),
                              ),
                            ],
                          ),
                        ),
                      for (var idx = 0; idx < newItems.length; idx++) ...[
                        _buildNewItemRow(context, state, idx, newItems[idx]),
                        if (idx < newItems.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ],
                ),
        ),

        // Options Strip + Totals + 6 POS Action Buttons
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.50,
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
              Row(
                children: [
                  Expanded(
                    child: _MiniOptionCheck(
                      label: hasDiscount && manualDiscount > 0
                          ? 'Disc (-${state.formatCurrency(manualDiscount, respectHide: false)})'
                          : 'Discount',
                      icon: Icons.sell_outlined,
                      value: hasDiscount,
                      onTap: onPromptDiscount,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _MiniOptionCheck(
                      label: 'Complimentary',
                      icon: Icons.card_giftcard_outlined,
                      value: isComplimentary,
                      onTap: () => onToggleComplimentary(!isComplimentary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _MiniOptionCheck(
                      label: 'Loyalty',
                      icon: Icons.loyalty_outlined,
                      value: hasLoyalty && orderType != OrderType.pickup,
                      onTap: orderType == OrderType.pickup
                          ? null
                          : onPromptLoyalty,
                    ),
                  ),
                  if (orderType == OrderType.dineIn &&
                      onToggleBogo != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        onTap: () => onToggleBogo!(!hasBogo),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          height: 38,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: hasBogo
                                ? const Color(0xFF16A34A)
                                : const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: hasBogo
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFFEF4444),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                hasBogo
                                    ? Icons.check_circle_outline
                                    : Icons.card_giftcard,
                                size: 17,
                                color: hasBogo
                                    ? Colors.white
                                    : const Color(0xFFB91C1C),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  hasBogo && bogoDiscount > 0
                                      ? 'BOGO -₹${bogoDiscount.toStringAsFixed(0)}'
                                      : 'BOGO',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: hasBogo
                                        ? Colors.white
                                        : const Color(0xFFB91C1C),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (hasAnyItems &&
                      !isComplimentary &&
                      total > 1 &&
                      orderType == OrderType.dineIn &&
                      onSplitBill != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        onTap: onSplitBill,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          height: 38,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEDE9FE),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF8B5CF6)),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.call_split,
                                  size: 16, color: Color(0xFF5B21B6)),
                              SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Split Bill',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF5B21B6),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (hasDiscount && onToggleDiscountMode != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: WidgetStateProperty.all(
                          const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                      segments: const [
                        ButtonSegment(value: false, label: Text('₹')),
                        ButtonSegment(value: true, label: Text('%')),
                      ],
                      selected: {discountIsPercent},
                      onSelectionChanged: (s) =>
                          onToggleDiscountMode!(s.first),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: _InlineDiscountField(
                          isPercent: discountIsPercent,
                          value: discountInput,
                          onChanged: (v) =>
                              onDiscountValueChanged?.call(v),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (isDirectOrder && onDirectPaymentChanged != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'SELECT PAYMENT METHOD',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: Colors.grey.shade700,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ...PaymentMethodType.values.map((m) {
                      final selected = !isPartPayment && m == directPaymentMethod;
                      return ChoiceChip(
                        label: Text(
                          m == PaymentMethodType.upi
                              ? 'UPI'
                              : (m == PaymentMethodType.online
                                  ? 'Other'
                                  : m.label),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? Colors.white
                                : const Color(0xFF374151),
                          ),
                        ),
                        selected: selected,
                        selectedColor: AppTheme.brandPlum,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) {
                          onTogglePartPayment?.call(false);
                          onDirectPaymentChanged!(m);
                        },
                      );
                    }),
                    if (onTogglePartPayment != null)
                      ChoiceChip(
                        label: Text(
                          'Part',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isPartPayment
                                ? Colors.white
                                : const Color(0xFF374151),
                          ),
                        ),
                        selected: isPartPayment,
                        selectedColor: AppTheme.brandPlum,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => onTogglePartPayment!(true),
                      ),
                  ],
                ),
                if (isPartPayment) ...[
                  const SizedBox(height: 8),
                  _InlinePartPaymentCard(totalBill: total),
                ],
                if (splitSummary.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE9FE),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      splitSummary,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF5B21B6),
                      ),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 8),
              _ExpandableTotalBreakdown(
                subtotal: subtotal,
                discount: effectiveDiscount,
                bogoDiscount: bogoDiscount,
                manualDiscount: manualDiscount,
                tax: tax,
                total: total,
                taxPercent: state.taxPercent,
                isComplimentary: isComplimentary,
                formatCurrency: (v) =>
                    state.formatCurrency(v, respectHide: false),
              ),
              const SizedBox(height: 10),
              if (!hasAnyItems)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Center(
                    child: Text(
                      'Add items to enable actions',
                      style: TextStyle(
                        color: Color(0xFF6B7280),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                )
              else if (isDirectOrder)
                Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.save_outlined,
                            label: 'Save',
                            color: AppTheme.brandPlum,
                            onTap: null,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.print_outlined,
                            label: 'Save & Print',
                            color: AppTheme.brandPlum,
                            onTap: canSubmit
                                ? () => onSubmitAction('save_print')
                                : null,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.receipt_outlined,
                            label: 'EBill',
                            color: AppTheme.brandPlum,
                            onTap: canEbillAction
                                ? () => onSubmitAction('ebill')
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Row(
                      children: [
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.restaurant_outlined,
                            label: 'KOT',
                            color: AppTheme.primaryOrange,
                            onTap: null,
                          ),
                        ),
                        SizedBox(width: 6),
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.local_printshop_outlined,
                            label: 'KOT Print',
                            color: Color(0xFFEF4444),
                            onTap: null,
                          ),
                        ),
                        SizedBox(width: 6),
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.pause_circle_outline,
                            label: 'Hold',
                            color: Color(0xFF4B5563),
                            onTap: null,
                          ),
                        ),
                      ],
                    ),
                  ],
                )
              else
                Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.save_outlined,
                            label: 'Save',
                            color: AppTheme.brandPlum,
                            onTap: canSaveAction
                                ? () => onSubmitAction('save')
                                : null,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.print_outlined,
                            label: 'Save & Print',
                            color: AppTheme.brandPlum,
                            onTap: canSubmit
                                ? () => onSubmitAction('save_print')
                                : null,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.receipt_outlined,
                            label: 'EBill',
                            color: AppTheme.brandPlum,
                            onTap: canEbillAction
                                ? () => onSubmitAction('ebill')
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.restaurant_outlined,
                            label: 'KOT',
                            color: AppTheme.primaryOrange,
                            onTap: canKotActions
                                ? () => onSubmitAction('kot')
                                : null,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.local_printshop_outlined,
                            label: 'KOT Print',
                            color: const Color(0xFFEF4444),
                            onTap: canKotActions
                                ? () => onSubmitAction('kot_print')
                                : null,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: PosActionBtn(
                            icon: Icons.pause_circle_outline,
                            label: 'Hold',
                            color: const Color(0xFF4B5563),
                            onTap: canHoldAction
                                ? () => onSubmitAction('hold')
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
            ],
          ),
        ),
        ),
        ),
      ],
    );
  }

  Widget _buildKotBatchBlock(
    BuildContext context,
    AppState state,
    int batchIndex,
    KotBatch batch,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            color: const Color(0xFFE5E7EB),
            child: Row(
              children: [
                Text(
                  batch.kotNumber,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    color: Color(0xFF374151),
                  ),
                ),
                const Spacer(),
                Text(
                  _formatKotClock(batch.createdAt),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF4B5563),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < batch.items.length; i++) ...[
            _buildKotSentRow(state, batchIndex, i, batch.items[i]),
            if (i < batch.items.length - 1) const Divider(height: 1),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: const BoxDecoration(
              color: Color(0xFFF9FAFB),
              border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
            ),
            child: Row(
              children: [
                const Text(
                  'Total:',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    color: Color(0xFF111827),
                  ),
                ),
                const Spacer(),
                Text(
                  state.formatCurrency(batch.subtotal, respectHide: false),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: Color(0xFF15803D),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKotSentRow(
    AppState state,
    int batchIndex,
    int itemIndex,
    OrderLineItem item,
  ) {
    return Builder(
      builder: (context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(
                  state.formatCurrency(item.unitPrice, respectHide: false),
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF6B7280),
                  ),
                ),
                if (item.hasNotes)
                  Text(
                    item.notesSummary,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.brandPlum,
                    ),
                  ),
              ],
            ),
          ),
          if (!lockKotBatches)
            InkWell(
              onTap: () => onDecreaseKotItem(batchIndex, itemIndex),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  border: Border.all(color: const Color(0xFFD1D5DB)),
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(6),
                  ),
                ),
                child: const Icon(Icons.remove, size: 14),
              ),
            )
          else
            const Padding(
              padding: EdgeInsets.only(right: 6),
              child: Icon(
                Icons.lock_outline,
                size: 14,
                color: Color(0xFF9CA3AF),
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: const Color(0xFFD1D5DB)),
              borderRadius: lockKotBatches
                  ? BorderRadius.circular(6)
                  : const BorderRadius.horizontal(right: Radius.circular(6)),
            ),
            child: Text(
              '${item.quantity}',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                state.formatCurrency(item.lineTotal, respectHide: false),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                  color: Color(0xFF15803D),
                ),
              ),
              Text(
                'x${item.quantity}',
                style: const TextStyle(
                  fontSize: 10.5,
                  color: Color(0xFF6B7280),
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
          if (lockKotBatches)
            const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(
                Icons.delete_outline,
                size: 16,
                color: Color(0xFFD1D5DB),
              ),
            )
          else
            InkWell(
              onTap: () =>
                  onDecreaseKotItem(batchIndex, itemIndex, removeAll: true),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(
                  Icons.delete_outline,
                  size: 16,
                  color: Color(0xFFDC2626),
                ),
              ),
            ),
        ],
      ),
    ),
    );
  }

  Widget _buildNewItemRow(
    BuildContext context,
    AppState state,
    int idx,
    OrderLineItem item,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          InkWell(
            onTap: () => onRemoveNewItem(idx),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(
                Icons.close,
                size: 16,
                color: Color(0xFFDC2626),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                if (item.hasNotes)
                  Text(
                    item.notesSummary,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.brandPlum,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Modify item',
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.edit_outlined,
              size: 16,
              color: AppTheme.primaryOrange,
            ),
            onPressed: () => onModifyNewItem(idx),
          ),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFD1D5DB)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => onUpdateNewItemQty(idx, -1),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Icon(Icons.remove, size: 14),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    '${item.quantity}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => onUpdateNewItemQty(idx, 1),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Icon(Icons.add, size: 14),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 68,
            child: Text(
              state.formatCurrency(item.lineTotal, respectHide: false),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
                color: Color(0xFF15803D),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Top order-type switcher row (Dine In / Pick Up / Delivery).
class PosOrderTypeTabs extends StatelessWidget {
  const PosOrderTypeTabs({
    super.key,
    required this.orderType,
    required this.onChanged,
    required this.compact,
  });

  final OrderType orderType;
  final ValueChanged<OrderType> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: OrderType.values.map((t) {
        final selected = orderType == t;
        final label = switch (t) {
          OrderType.dineIn => 'Dine In',
          OrderType.pickup => 'Pick Up',
          OrderType.delivery => 'Delivery',
        };
        return Expanded(
          child: InkWell(
            onTap: () => onChanged(t),
            child: Container(
              padding: EdgeInsets.symmetric(vertical: compact ? 10 : 12),
              decoration: BoxDecoration(
                color: selected
                    ? AppTheme.brandPlum
                    : const Color(0xFF3F2338),
                border: Border(
                  bottom: BorderSide(
                    color: selected
                        ? AppTheme.primaryOrange
                        : Colors.transparent,
                    width: 2.5,
                  ),
                ),
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: selected ? 1.0 : 0.78),
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// Tactile POS billing action button sized cleanly for phone and tablet tapping.
class PosActionBtn extends StatelessWidget {
  const PosActionBtn({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFE5E7EB),
          disabledForegroundColor: const Color(0xFF9CA3AF),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        onPressed: onTap,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniOptionCheck extends StatelessWidget {
  const _MiniOptionCheck({
    required this.label,
    required this.icon,
    required this.value,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return Opacity(
      opacity: disabled ? 0.5 : 1.0,
      child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: value
              ? AppTheme.brandPlum.withValues(alpha: 0.08)
              : const Color(0xFFF9FAFB),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: value ? AppTheme.brandPlum : const Color(0xFFE5E7EB),
          ),
        ),
        child: Row(
          children: [
            Icon(
              value ? Icons.check_box : Icons.check_box_outline_blank,
              size: 18,
              color: value ? AppTheme.brandPlum : const Color(0xFF6B7280),
            ),
            const SizedBox(width: 5),
            Icon(icon, size: 15, color: const Color(0xFF4B5563)),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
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

class _InlineDiscountField extends StatefulWidget {
  const _InlineDiscountField({
    required this.isPercent,
    required this.value,
    required this.onChanged,
  });

  final bool isPercent;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_InlineDiscountField> createState() => _InlineDiscountFieldState();
}

class _InlineDiscountFieldState extends State<_InlineDiscountField> {
  late final TextEditingController _ctrl;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.value > 0 ? _fmt(widget.value) : '',
    );
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void didUpdateWidget(covariant _InlineDiscountField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPercent != widget.isPercent ||
        (!_focusNode.hasFocus && widget.value == 0 && _ctrl.text.isNotEmpty)) {
      _ctrl.text = widget.value > 0 ? _fmt(widget.value) : '';
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _ctrl,
      focusNode: _focusNode,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        hintText: widget.isPercent ? 'Enter %' : 'Enter ₹',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 8,
        ),
        border: const OutlineInputBorder(),
      ),
      onChanged: (v) => widget.onChanged(double.tryParse(v.trim()) ?? 0),
    );
  }
}

/// Dialog prompting for manual flat discount amount in ₹.
Future<double?> showDiscountDialog(BuildContext context, double initialAmount) {
  return showDialog<double>(
    context: context,
    builder: (_) => _DiscountDialog(initialAmount: initialAmount),
  );
}

class _DiscountDialog extends StatefulWidget {
  const _DiscountDialog({required this.initialAmount});

  final double initialAmount;

  @override
  State<_DiscountDialog> createState() => _DiscountDialogState();
}

class _DiscountDialogState extends State<_DiscountDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.initialAmount > 0
          ? widget.initialAmount.toStringAsFixed(0)
          : '',
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Apply Discount (₹)'),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'Discount Amount (₹)',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final amt = double.tryParse(_ctrl.text.trim()) ?? 0.0;
            Navigator.of(context).pop(amt);
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

/// Dialog capturing loyalty member details and optional loyalty discount perk.
Future<({String name, String phone, bool applyReward})?> showLoyaltyDialog(
  BuildContext context, {
  required String initialName,
  required String initialPhone,
}) {
  return showDialog<({String name, String phone, bool applyReward})>(
    context: context,
    builder: (_) => _LoyaltyDialog(
      initialName: initialName,
      initialPhone: initialPhone,
    ),
  );
}

class _LoyaltyDialog extends StatefulWidget {
  const _LoyaltyDialog({
    required this.initialName,
    required this.initialPhone,
  });

  final String initialName;
  final String initialPhone;

  @override
  State<_LoyaltyDialog> createState() => _LoyaltyDialogState();
}

class _LoyaltyDialogState extends State<_LoyaltyDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  bool _applyReward = true;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
    _phoneCtrl = TextEditingController(text: widget.initialPhone);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Loyalty Program'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _phoneCtrl,
            autofocus: true,
            keyboardType: TextInputType.phone,
            maxLength: 10,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            decoration: const InputDecoration(
              labelText: 'Member Phone Number',
              hintText: 'e.g. 9876543210',
              counterText: '',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Member Name',
              hintText: 'Optional',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: _applyReward,
            title: const Text('Apply 5% Loyalty Reward Discount'),
            onChanged: (v) => setState(() => _applyReward = v ?? true),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
          onPressed: () {
            Navigator.of(context).pop((
              name: _nameCtrl.text.trim(),
              phone: _phoneCtrl.text.trim(),
              applyReward: _applyReward,
            ));
          },
          child: const Text('Apply Loyalty'),
        ),
      ],
    );
  }
}

class _ExpandableTotalBreakdown extends StatefulWidget {
  const _ExpandableTotalBreakdown({
    required this.subtotal,
    required this.discount,
    this.bogoDiscount = 0,
    this.manualDiscount = 0,
    required this.tax,
    required this.total,
    required this.taxPercent,
    required this.isComplimentary,
    required this.formatCurrency,
  });

  final double subtotal;
  final double discount;
  final double bogoDiscount;
  final double manualDiscount;
  final double tax;
  final double total;
  final int taxPercent;
  final bool isComplimentary;
  final String Function(double) formatCurrency;

  @override
  State<_ExpandableTotalBreakdown> createState() =>
      _ExpandableTotalBreakdownState();
}

class _ExpandableTotalBreakdownState extends State<_ExpandableTotalBreakdown> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final appState = AppStateScope.of(context);
    final totalRate = appState.cgstRate + appState.sgstRate;
    final cgst = totalRate > 0
        ? widget.tax * (appState.cgstRate / totalRate)
        : widget.tax / 2;
    final sgst = widget.tax - cgst;
    final servicePct = appState.taxRules.servicePercent;
    final cgstPct = appState.cgstPercent.toStringAsFixed(1);
    final sgstPct = appState.sgstPercent.toStringAsFixed(1);

    return Column(
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          borderRadius: BorderRadius.circular(8),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.isComplimentary
                            ? 'Complimentary • ₹0.00'
                            : 'Sub ${widget.formatCurrency(widget.subtotal)} + CGST ($cgstPct%) ${widget.formatCurrency(cgst)} + SGST ($sgstPct%) ${widget.formatCurrency(sgst)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 16,
                      color: const Color(0xFF6B7280),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'Total',
                    style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
                  ),
                  Text(
                    widget.formatCurrency(widget.total),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF15803D),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_expanded && !widget.isComplimentary) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              children: [
                _BreakdownLine('Subtotal', widget.formatCurrency(widget.subtotal)),
                if (widget.bogoDiscount > 0)
                  _BreakdownLine(
                    'BOGO Offer',
                    '-${widget.formatCurrency(widget.bogoDiscount)}',
                  ),
                if (widget.manualDiscount > 0)
                  _BreakdownLine(
                    'Discount',
                    '-${widget.formatCurrency(widget.manualDiscount)}',
                  )
                else if (widget.discount > 0 && widget.bogoDiscount == 0)
                  _BreakdownLine(
                    'Discount',
                    '-${widget.formatCurrency(widget.discount)}',
                  ),
                _BreakdownLine('CGST ($cgstPct%)', widget.formatCurrency(cgst)),
                _BreakdownLine('SGST ($sgstPct%)', widget.formatCurrency(sgst)),
                if (servicePct > 0)
                  _BreakdownLine(
                    'Service Charge (${servicePct.toStringAsFixed(1)}%)',
                    widget.formatCurrency(widget.subtotal * servicePct / 100),
                  ),
                const Divider(height: 10),
                _BreakdownLine(
                  'Total Amount',
                  widget.formatCurrency(widget.total),
                  bold: true,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _BreakdownLine extends StatelessWidget {
  const _BreakdownLine(this.label, this.value, {this.bold = false});

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: const Color(0xFF4B5563),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: bold ? const Color(0xFF15803D) : const Color(0xFF111827),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlinePartPaymentCard extends StatefulWidget {
  const _InlinePartPaymentCard({required this.totalBill});

  final double totalBill;

  @override
  State<_InlinePartPaymentCard> createState() => _InlinePartPaymentCardState();
}

class _InlinePartPaymentCardState extends State<_InlinePartPaymentCard> {
  static const _methods = ['Cash', 'UPI', 'Card', 'Cheque', 'Other'];
  final List<({String method, TextEditingController ctrl})> _rows = [];

  @override
  void initState() {
    super.initState();
    _rows.add((
      method: 'Cash',
      ctrl: TextEditingController(text: widget.totalBill.toStringAsFixed(2)),
    ));
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.ctrl.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalPaid = _rows.fold<double>(
      0.0,
      (s, r) => s + (double.tryParse(r.ctrl.text.trim()) ?? 0.0),
    );
    final remaining = (widget.totalBill - totalPaid).clamp(0.0, double.infinity);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'SPLIT PAYMENT',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
              ),
              Text(
                'Total: ₹${widget.totalBill.toStringAsFixed(2)}',
                style: const TextStyle(
                    fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < _rows.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  DropdownButton<String>(
                    value: _rows[i].method,
                    isDense: true,
                    items: _methods
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _rows[i] = (method: v, ctrl: _rows[i].ctrl));
                      }
                    },
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _rows[i].ctrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        prefixText: '₹',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: _rows.length > 1
                        ? () => setState(() {
                              _rows[i].ctrl.dispose();
                              _rows.removeAt(i);
                            })
                        : null,
                  ),
                ],
              ),
            ),
          TextButton.icon(
            onPressed: () => setState(() {
              _rows.add((
                method: 'UPI',
                ctrl: TextEditingController(text: remaining.toStringAsFixed(2)),
              ));
            }),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('Add Another Payment Method',
                style: TextStyle(fontSize: 12)),
          ),
          const Divider(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Paid: ₹${totalPaid.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 11.5)),
              Text(
                remaining > 0.01
                    ? 'Remaining: ₹${remaining.toStringAsFixed(2)}'
                    : 'Balanced ✓',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: remaining > 0.01
                      ? const Color(0xFFB45309)
                      : const Color(0xFF047857),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/printing/receipt_printer.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/order_detail_sheet.dart';

enum _KitchenTab {
  newOrders('New Orders'),
  cooking('Cooking'),
  prepList('Prep List'),
  ready('Ready'),
  completed('Completed');

  const _KitchenTab(this.label);
  final String label;
}

/// Kitchen Display (KDS) screen focused strictly on KOT preparation stages.
class KitchenScreen extends StatefulWidget {
  const KitchenScreen({super.key});

  @override
  State<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends State<KitchenScreen> {
  _KitchenTab _selectedTab = _KitchenTab.newOrders;
  final Set<String> _checkedItemKeys = {};
  Timer? _elapsedTicker;
  bool _tickerStarted = false;
  String _datePreset = 'All Time';
  OrderType? _orderTypeFilter;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    if (state.enableLiveSync && !_tickerStarted) {
      _tickerStarted = true;
      _elapsedTicker = Timer.periodic(const Duration(seconds: 5), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _elapsedTicker?.cancel();
    super.dispose();
  }

  String _itemKey(String orderId, String itemName, int idx) =>
      '$orderId::$idx::$itemName';

  /// Dishes whose tick is on its way to the server, as it will be.
  final Map<int, bool> _sendingReady = {};

  bool _isChecked(String key, OrderLineItem item) => item.orderItemId == null
      ? _checkedItemKeys.contains(key)
      : _sendingReady[item.orderItemId] ??
          const {'ready', 'served'}.contains(item.status);

  Future<void> _toggleItemCheck(String key, OrderLineItem item) async {
    final state = AppStateScope.of(context);
    final row = item.orderItemId;
    if (!state.enableLiveSync || row == null) {
      setState(() {
        if (!_checkedItemKeys.remove(key)) _checkedItemKeys.add(key);
      });
      return;
    }
    if (_sendingReady.containsKey(row)) return;
    final ready = !_isChecked(key, item);
    setState(() => _sendingReady[row] = ready);
    final refused = await state.setDishReady(row, ready);
    if (!mounted) return;
    setState(() => _sendingReady.remove(row));
    if (refused != null) showAppToast(context, refused, isError: true);
  }

  String _formatElapsed(DateTime createdAt) {
    final diff = DateTime.now().difference(createdAt);
    if (diff.isNegative) return '0s';
    if (diff.inHours >= 1) {
      return '${diff.inHours}h ${diff.inMinutes.remainder(60)}m';
    }
    if (diff.inMinutes >= 1) {
      return '${diff.inMinutes}m ${diff.inSeconds.remainder(60)}s';
    }
    return '${diff.inSeconds}s';
  }

  String _formatClock(DateTime dt) {
    final h24 = dt.hour;
    final period = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$h12:$mm $period';
  }

  Future<void> _printKot(BuildContext context, OrderRecord ticket) async {
    final state = AppStateScope.of(context);
    await ReceiptPrinter.printKot(
      context,
      state,
      order: ticket,
      kotNumber: ticket.displayKot,
      kotItems: ticket.kitchenDisplayItems,
      openPreviewIfDesktop: true,
    );
  }

  Future<void> _openFiltersModal() async {
    var tempPreset = _datePreset;
    var tempType = _orderTypeFilter;
    await showDialog<void>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setDialogState) => AlertDialog(
          title: const Text('KDS Filters'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Date Range',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in const [
                    'Today',
                    'This Week',
                    'This Month',
                    'Last 30 Days',
                    'All Time',
                  ])
                    ChoiceChip(
                      label: Text(p),
                      selected: tempPreset == p,
                      onSelected: (_) =>
                          setDialogState(() => tempPreset = p),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<OrderType?>(
                initialValue: tempType,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Order Type',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(value: null, child: Text('All Types')),
                  ...OrderType.values.map(
                    (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                  ),
                ],
                onChanged: (v) => setDialogState(() => tempType = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                setState(() {
                  _datePreset = 'All Time';
                  _orderTypeFilter = null;
                });
                Navigator.of(dCtx).pop();
              },
              child: const Text('Reset'),
            ),
            FilledButton(
              onPressed: () {
                setState(() {
                  _datePreset = tempPreset;
                  _orderTypeFilter = tempType;
                });
                Navigator.of(dCtx).pop();
              },
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final kdsSource = (state.enableLiveSync && state.liveKdsTickets.isNotEmpty)
        ? state.liveKdsTickets
        : state.allOrders;
    final orders = kdsSource.where((o) {
      if (o.isCancelled || o.bucket == BillBucket.hold) return false;
      // Only saved, not sent to the kitchen
      if (state.enableLiveSync && o.kotItems.isEmpty) return false;
      if (_orderTypeFilter != null && o.orderType != _orderTypeFilter) {
        return false;
      }
      final d = DateTime(o.createdAt.year, o.createdAt.month, o.createdAt.day);
      if (_datePreset == 'Today' && d != today) return false;
      if (_datePreset == 'This Week' && today.difference(d).inDays > 7) {
        return false;
      }
      if (_datePreset == 'This Month' &&
          (o.createdAt.year != now.year || o.createdAt.month != now.month)) {
        return false;
      }
      if (_datePreset == 'Last 30 Days' && today.difference(d).inDays > 30) {
        return false;
      }
      return true;
    }).toList();

    final newOrders = orders
        .where((o) => o.kitchenStatus == KitchenStatus.newOrder)
        .toList();
    final cookingOrders = orders
        .where((o) => o.kitchenStatus == KitchenStatus.cooking)
        .toList();
    final readyOrders = orders
        .where((o) => o.kitchenStatus == KitchenStatus.ready)
        .toList();
    final completedOrders = orders
        .where((o) => o.kitchenStatus == KitchenStatus.completed)
        .toList();

    // Aggregate unchecked items from orders currently cooking for Prep List.
    final Map<String, int> prepCounts = {};
    for (final ticket in cookingOrders) {
      final kItems = ticket.kitchenDisplayItems;
      for (var i = 0; i < kItems.length; i++) {
        final item = kItems[i];
        final key = _itemKey(ticket.id, item.name, i);
        if (_checkedItemKeys.contains(key)) continue;
        prepCounts.update(
          item.name,
          (v) => v + item.quantity,
          ifAbsent: () => item.quantity,
        );
      }
    }

    final activeCount =
        newOrders.length + cookingOrders.length + readyOrders.length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header strip
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppTheme.brandPlum.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.soup_kitchen_outlined,
                      size: 18,
                      color: AppTheme.brandPlum,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Kitchen Display',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        SizedBox(width: 6),
                        Icon(
                          Icons.circle,
                          size: 8,
                          color: AppTheme.onlineGreen,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _formatClock(DateTime.now()),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                      Text(
                        '$activeCount Active',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _openFiltersModal,
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                    icon: const Icon(Icons.filter_alt_outlined, size: 15),
                    label: Text(
                      _datePreset == 'All Time' && _orderTypeFilter == null
                          ? 'Filters'
                          : 'Filters (Active)',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  InkWell(
                    onTap: state.toggleSound,
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: state.soundEnabled
                            ? const Color(0xFFDCFCE7)
                            : const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: state.soundEnabled
                              ? const Color(0xFF86EFAC)
                              : const Color(0xFFFCA5A5),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            state.soundEnabled
                                ? Icons.volume_up_rounded
                                : Icons.volume_off_rounded,
                            size: 16,
                            color: state.soundEnabled
                                ? const Color(0xFF15803D)
                                : const Color(0xFFDC2626),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            state.soundEnabled ? 'Voice On' : 'Muted',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: state.soundEnabled
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFFDC2626),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 5-stage horizontal tab strip matching reference KDS
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFDCE7FE)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _TabPill(
                    icon: Icons.hourglass_bottom_rounded,
                    label: 'New Orders',
                    count: newOrders.length,
                    selected: _selectedTab == _KitchenTab.newOrders,
                    activeColor: const Color(0xFF1D64F2),
                    onTap: () =>
                        setState(() => _selectedTab = _KitchenTab.newOrders),
                  ),
                  const SizedBox(width: 6),
                  _TabPill(
                    icon: Icons.local_fire_department_rounded,
                    label: 'Cooking',
                    count: cookingOrders.length,
                    selected: _selectedTab == _KitchenTab.cooking,
                    activeColor: const Color(0xFFEA580C),
                    onTap: () =>
                        setState(() => _selectedTab = _KitchenTab.cooking),
                  ),
                  const SizedBox(width: 6),
                  _TabPill(
                    icon: Icons.fact_check_outlined,
                    label: 'Prep List',
                    count: prepCounts.length,
                    selected: _selectedTab == _KitchenTab.prepList,
                    activeColor: const Color(0xFFDC2626),
                    onTap: () =>
                        setState(() => _selectedTab = _KitchenTab.prepList),
                  ),
                  const SizedBox(width: 6),
                  _TabPill(
                    icon: Icons.check_circle_outline_rounded,
                    label: 'Ready',
                    count: readyOrders.length,
                    selected: _selectedTab == _KitchenTab.ready,
                    activeColor: AppTheme.brandPlum,
                    onTap: () =>
                        setState(() => _selectedTab = _KitchenTab.ready),
                  ),
                  const SizedBox(width: 6),
                  _TabPill(
                    icon: Icons.celebration_outlined,
                    label: 'Completed',
                    count: completedOrders.length,
                    selected: _selectedTab == _KitchenTab.completed,
                    activeColor: const Color(0xFF334155),
                    onTap: () =>
                        setState(() => _selectedTab = _KitchenTab.completed),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Tab content
          _buildTabBody(
            context: context,
            state: state,
            newOrders: newOrders,
            cookingOrders: cookingOrders,
            prepCounts: prepCounts,
            readyOrders: readyOrders,
            completedOrders: completedOrders,
          ),
        ],
      ),
    );
  }

  Widget _buildTabBody({
    required BuildContext context,
    required AppState state,
    required List<OrderRecord> newOrders,
    required List<OrderRecord> cookingOrders,
    required Map<String, int> prepCounts,
    required List<OrderRecord> readyOrders,
    required List<OrderRecord> completedOrders,
  }) {
    if (_selectedTab == _KitchenTab.prepList) {
      return _PrepListView(prepCounts: prepCounts);
    }

    final List<OrderRecord> list;
    final String heading;
    final IconData headingIcon;
    final Color headingColor;
    switch (_selectedTab) {
      case _KitchenTab.newOrders:
        list = newOrders;
        heading = 'New Orders';
        headingIcon = Icons.hourglass_bottom_rounded;
        headingColor = const Color(0xFF1D64F2);
      case _KitchenTab.cooking:
        list = cookingOrders;
        heading = 'Cooking';
        headingIcon = Icons.local_fire_department_rounded;
        headingColor = const Color(0xFFEA580C);
      case _KitchenTab.ready:
        list = readyOrders;
        heading = 'Ready to Serve';
        headingIcon = Icons.check_circle_rounded;
        headingColor = const Color(0xFF16A34A);
      case _KitchenTab.completed:
        list = completedOrders;
        heading = 'Completed';
        headingIcon = Icons.celebration_rounded;
        headingColor = const Color(0xFF334155);
      case _KitchenTab.prepList:
        list = const [];
        heading = 'Prep List';
        headingIcon = Icons.fact_check_outlined;
        headingColor = const Color(0xFFDC2626);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(headingIcon, size: 18, color: headingColor),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                heading,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Center(
                child: Text(
                  'No tickets in $heading right now.',
                  style: const TextStyle(color: Color(0xFF6B7280)),
                ),
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 900
                  ? 3
                  : (constraints.maxWidth >= 600 ? 2 : 1);
              if (cols == 1) {
                return ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (ctx, idx) => _buildTicketCard(ctx, state, list[idx]),
                );
              }
              final itemWidth =
                  (constraints.maxWidth - (cols - 1) * 12) / cols;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: list
                    .map(
                      (t) => SizedBox(
                        width: itemWidth,
                        child: _buildTicketCard(context, state, t),
                      ),
                    )
                    .toList(),
              );
            },
          ),
      ],
    );
  }

  Widget _buildTicketCard(
    BuildContext context,
    AppState state,
    OrderRecord ticket,
  ) {
    final stage = ticket.kitchenStatus;
    final Color topAccent = switch (stage) {
      KitchenStatus.newOrder => const Color(0xFF1D64F2),
      KitchenStatus.cooking => const Color(0xFFEA580C),
      KitchenStatus.ready => const Color(0xFF16A34A),
      KitchenStatus.completed => const Color(0xFFCBD5E1),
    };

    final Color badgeBg = switch (stage) {
      KitchenStatus.newOrder => const Color(0xFFDBEAFE),
      KitchenStatus.cooking => const Color(0xFFFFEDD5),
      KitchenStatus.ready => const Color(0xFFDCFCE7),
      KitchenStatus.completed => const Color(0xFFE2E8F0),
    };

    final Color badgeFg = switch (stage) {
      KitchenStatus.newOrder => const Color(0xFF1D4ED8),
      KitchenStatus.cooking => const Color(0xFFC2410C),
      KitchenStatus.ready => const Color(0xFF15803D),
      KitchenStatus.completed => const Color(0xFF334155),
    };

    final String badgeText = switch (stage) {
      KitchenStatus.newOrder => 'NEW',
      KitchenStatus.cooking => 'COOKING',
      KitchenStatus.ready => 'READY',
      KitchenStatus.completed => 'COMPLETED',
    };

    return Material(
      color: Colors.white,
      elevation: 1,
      shadowColor: Colors.black12,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            height: 4,
            color: topAccent,
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            if (stage != KitchenStatus.ready)
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badgeText,
                      style: TextStyle(
                        color: badgeFg,
                        fontWeight: FontWeight.w800,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (stage == KitchenStatus.newOrder ||
                      stage == KitchenStatus.cooking)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _formatElapsed(ticket.createdAt),
                          style: TextStyle(
                            color: topAccent,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                        const Text(
                          'elapsed',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF9CA3AF),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            if (stage != KitchenStatus.ready) const SizedBox(height: 8),

            // Ticket title (tappable for details without triggering settle!)
            Builder(
              builder: (_) {
                final kotLabel = ticket.displayKot.toUpperCase().startsWith('KOT')
                    ? ticket.displayKot
                    : 'KOT ${ticket.displayKot}';
                return InkWell(
                  onTap: () => showOrderDetailSheet(context, ticket),
                  child: Text(
                    stage == KitchenStatus.completed
                        ? 'Ticket #$kotLabel • ${ticket.tableName}'
                        : 'Ticket #$kotLabel',
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 6),

            if (stage != KitchenStatus.completed) ...[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.restaurant,
                          size: 12,
                          color: Color(0xFF15803D),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          ticket.orderType.label,
                          style: const TextStyle(
                            color: Color(0xFF15803D),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.push_pin_rounded,
                        size: 13,
                        color: Color(0xFFE11D48),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '${ticket.tableName} • ${ticket.customerName}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF047857),
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],

            // Line items block
            if (ticket.kitchenDisplayItems.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${ticket.itemsCount} item(s) • ${ticket.customerName}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              )
            else if (stage == KitchenStatus.ready ||
                stage == KitchenStatus.completed)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: stage == KitchenStatus.completed
                      ? const Color(0xFFF8FAFC)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: ticket.kitchenDisplayItems
                      .map(
                        (item) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${item.quantity}x ${item.name}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              if (item.hasNotes)
                                Text(
                                  item.notesSummary,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFFB45309),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
              )
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: List.generate(ticket.kitchenDisplayItems.length, (idx) {
                    final item = ticket.kitchenDisplayItems[idx];
                    final key = _itemKey(ticket.id, item.name, idx);
                    final checked = _isChecked(key, item);
                    return InkWell(
                      onTap: () => _toggleItemCheck(key, item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${item.quantity}x ${item.name.trim()}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13.5,
                                      decoration: checked
                                          ? TextDecoration.lineThrough
                                          : null,
                                      color: checked
                                          ? const Color(0xFF9CA3AF)
                                          : const Color(0xFF111827),
                                    ),
                                  ),
                                  if (item.hasNotes)
                                    Text(
                                      item.notesSummary,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFFB45309),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: checked
                                    ? const Color(0xFF16A34A)
                                    : const Color(0xFFE5E7EB),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(
                                checked
                                    ? Icons.check
                                    : Icons.radio_button_unchecked,
                                size: 16,
                                color: checked
                                    ? Colors.white
                                    : const Color(0xFF374151),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ),

            const SizedBox(height: 12),

            // Stage-specific action buttons (NEVER triggers payment settlement)
            _buildStageActions(context, state, ticket, stage),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStageActions(
    BuildContext context,
    AppState state,
    OrderRecord ticket,
    KitchenStatus stage,
  ) {
    switch (stage) {
      case KitchenStatus.newOrder:
        return Row(
          children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF1D64F2),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () =>
                    state.updateKitchenStatus(ticket.id, KitchenStatus.cooking),
                child: const Text(
                  'Start',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _PrintIconBtn(onPressed: () => _printKot(context, ticket)),
          ],
        );

      case KitchenStatus.cooking:
        return Row(
          children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFEA580C),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () =>
                    state.updateKitchenStatus(ticket.id, KitchenStatus.ready),
                child: const Text(
                  'Ready',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _PrintIconBtn(onPressed: () => _printKot(context, ticket)),
          ],
        );

      case KitchenStatus.ready:
        return SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () =>
                state.updateKitchenStatus(ticket.id, KitchenStatus.completed),
            icon: const Icon(Icons.check_box_outlined, size: 18),
            label: const Text(
              'Serve',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        );

      case KitchenStatus.completed:
        return SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF475569),
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => _printKot(context, ticket),
            icon: const Icon(Icons.print_outlined, size: 17),
            label: const Text(
              'Print',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        );
    }
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.activeColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool selected;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = count > 0 ? '$label ($count)' : label;
    return Material(
      color: selected ? activeColor : const Color(0xFFF3F4F6),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? Colors.white : const Color(0xFF4B5563),
              ),
              const SizedBox(width: 6),
              Text(
                text,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : const Color(0xFF1F2937),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrintIconBtn extends StatelessWidget {
  const _PrintIconBtn({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF475569),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Icon(
            Icons.print_outlined,
            color: Colors.white,
            size: 19,
          ),
        ),
      ),
    );
  }
}

class _PrepListView extends StatelessWidget {
  const _PrepListView({required this.prepCounts});

  final Map<String, int> prepCounts;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(
              Icons.restaurant_menu_rounded,
              size: 18,
              color: Color(0xFFDC2626),
            ),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                'Prep List - Cook These Items',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (prepCounts.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'No items currently cooking in the prep queue.',
                  style: TextStyle(color: Color(0xFF6B7280)),
                ),
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 700 ? 2 : 1;
              final itemWidth = cols == 1
                  ? constraints.maxWidth
                  : (constraints.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: prepCounts.entries.map((entry) {
                  return Container(
                    width: itemWidth,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 18,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF5F5),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFFCA5A5),
                        width: 1.5,
                      ),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'COOK',
                          style: TextStyle(
                            color: Color(0xFFB91C1C),
                            fontWeight: FontWeight.w700,
                            fontSize: 11.5,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${entry.value}',
                          style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          entry.key,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
          ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFFEFCE8),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFDE047)),
          ),
          child: const Row(
            children: [
              Icon(
                Icons.lightbulb_outline_rounded,
                size: 18,
                color: Color(0xFFCA8A04),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tip: Toggle items ready to remove from this list!',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF713F12),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

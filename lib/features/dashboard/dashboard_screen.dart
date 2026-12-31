import 'package:flutter/material.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/csv_downloader.dart';
import '../../core/widgets/app_toast.dart';
import 'daily_trend_chart.dart';

/// Home Dashboard with header, privacy toggle, 3-tab metrics, and Daily Trend chart.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _filtersExpanded = false;
  late DateTime _draftFromDate;
  late DateTime _draftToDate;
  TimeOfDay _draftFromTime = const TimeOfDay(hour: 0, minute: 0);
  TimeOfDay _draftToTime = const TimeOfDay(hour: 23, minute: 59);

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _draftFromDate = DateTime(now.year, now.month, now.day);
    _draftToDate = DateTime(now.year, now.month, now.day);
    _tabController = TabController(length: 3, vsync: this)
      ..addListener(() {
        if (!_tabController.indexIsChanging) {
          setState(() {});
        }
      });
  }

  String _fmtD(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

  String _fmtShort(DateTime d) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${d.day} ${months[d.month - 1]}';
  }

  String _fmtT(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  SalesMetricsSnapshot _resolveSales(
    AppState state,
    List<OrderRecord> fallbackOrders,
  ) {
    final live = state.liveDashboard?.salesMetrics;
    if (live != null) return live;

    final valid = fallbackOrders
        .where((o) => !o.isCancelled && !o.isComplimentary)
        .toList();
    final dineIn = valid.where((o) => o.orderType == OrderType.dineIn).toList();
    final pickup = valid.where((o) => o.orderType == OrderType.pickup).toList();
    final delivery =
        valid.where((o) => o.orderType == OrderType.delivery).toList();
    final comp = fallbackOrders.where((o) => o.isComplimentary).toList();
    final cancelled = fallbackOrders.where((o) => o.isCancelled).toList();
    final due =
        valid.where((o) => o.paymentMethod == PaymentMethodType.due).toList();

    return SalesMetricsSnapshot(
      totalRevenue: valid.fold<double>(0, (s, o) => s + o.total),
      totalOrders: fallbackOrders.length,
      dineInRevenue: dineIn.fold<double>(0, (s, o) => s + o.total),
      dineInOrders: dineIn.length,
      pickupRevenue: pickup.fold<double>(0, (s, o) => s + o.total),
      pickupOrders: pickup.length,
      deliveryRevenue: delivery.fold<double>(0, (s, o) => s + o.total),
      deliveryOrders: delivery.length,
      totalDiscount: valid.fold<double>(0, (s, o) => s + o.discount),
      complimentaryOrders: comp.length,
      complimentaryWaived: comp.fold<double>(0, (s, o) => s + o.subtotal),
      cancelledOrders: cancelled.length,
      cancelledAmount: cancelled.fold<double>(0, (s, o) => s + o.subtotal),
      dueRevenue: due.fold<double>(0, (s, o) => s + o.total),
      dueOrders: due.length,
      totalTax: valid.fold<double>(0, (s, o) => s + o.tax),
    );
  }

  Map<PaymentMethodType, PaymentBucket> _resolvePayments(
    AppState state,
    List<OrderRecord> fallbackOrders,
  ) {
    final live = state.liveDashboard?.paymentMethods;
    if (live != null) return live;

    final valid = fallbackOrders
        .where((o) => !o.isCancelled && !o.isComplimentary)
        .toList();
    return {
      for (final m in PaymentMethodType.values)
        m: PaymentBucket(
          amount: valid
              .where((o) => o.paymentMethod == m)
              .fold<double>(0, (s, o) => s + o.total),
          count: valid.where((o) => o.paymentMethod == m).length,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final orders = state.filteredDashboardOrders;
    final floor = state.floorStats;
    final sales = _resolveSales(state, orders);
    final payments = _resolvePayments(state, orders);

    return RefreshIndicator(
      onRefresh: () => state.syncFromApi(),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Header Section
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Welcome back, ${state.currentUserName}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                IconButton(
                  tooltip: state.hideRevenue ? 'Show amounts' : 'Hide amounts',
                  onPressed: state.toggleHideRevenue,
                  icon: Icon(
                    state.hideRevenue
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Container(
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: state.selectedDateFilter,
                        isDense: true,
                        isExpanded: true,
                        icon: const Icon(Icons.keyboard_arrow_down, size: 16),
                        items: AppState.dateFilters
                            .map(
                              (filter) => DropdownMenuItem<String>(
                                value: filter,
                                child: Text(
                                  filter,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF1F2937),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            state.setDateFilter(value);
                          }
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () =>
                        setState(() => _filtersExpanded = !_filtersExpanded),
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: (_filtersExpanded || state.hasDashboardSubFilters)
                            ? const Color(0xFFEDE9FE)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color:
                              (_filtersExpanded || state.hasDashboardSubFilters)
                                  ? const Color(0xFF7C3AED)
                                  : const Color(0xFFE5E7EB),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 14,
                            color: (_filtersExpanded ||
                                    state.hasDashboardSubFilters)
                                ? const Color(0xFF5B21B6)
                                : const Color(0xFF374151),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Advance Filter',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: (_filtersExpanded ||
                                        state.hasDashboardSubFilters)
                                    ? const Color(0xFF5B21B6)
                                    : const Color(0xFF1F2937),
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            _filtersExpanded
                                ? Icons.keyboard_arrow_up
                                : Icons.keyboard_arrow_down,
                            size: 15,
                            color: (_filtersExpanded ||
                                    state.hasDashboardSubFilters)
                                ? const Color(0xFF5B21B6)
                                : const Color(0xFF6B7280),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (state.outlets.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: const Color(0xFFE5E7EB)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: state.outlets
                                  .any((o) => o.id == state.selectedOutletId)
                              ? state.selectedOutletId
                              : state.outlets.first.id,
                          isDense: true,
                          isExpanded: true,
                          icon: const Icon(Icons.storefront, size: 14),
                          items: state.outlets
                              .map(
                                (o) => DropdownMenuItem<int>(
                                  value: o.id,
                                  child: Text(
                                    o.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF1F2937),
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) {
                            if (value != null) {
                              state.setOutlet(value);
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => state.syncFromApi(),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: state.isApiConnected
                          ? AppTheme.mintBg
                          : AppTheme.amberBg,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          state.isApiConnected
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_off_outlined,
                          size: 13,
                          color: state.isApiConnected
                              ? AppTheme.mintAccent
                              : AppTheme.amberAccent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          state.pendingSyncCount > 0 && !state.isApiConnected
                              ? 'Queued (${state.pendingSyncCount})'
                              : (state.isLiveStreamConnected
                                  ? 'Live Stream'
                                  : (state.isApiConnected
                                      ? 'Live DB'
                                      : 'Offline Mode')),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: state.isApiConnected
                                ? AppTheme.mintAccent
                                : AppTheme.amberAccent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Text(
                  state.lastUpdatedLabel,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: const Color(0xFF6B7280),
                      ),
                ),
              ],
            ),
            if (_filtersExpanded) ...[
              const SizedBox(height: 12),
              _buildAdvancedFiltersCard(context, state),
            ],
            const SizedBox(height: 12),
            // Compact 1-Line Summary
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'Revenue: ${state.formatCurrency(sales.totalRevenue)}  •  Orders: ${sales.totalOrders}  •  Tables: ${floor.totalTables - floor.availableTables}/${floor.totalTables}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: Color(0xFF1F2937),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 2. Upgraded 3-Tab Pill Section
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: TabBar(
                controller: _tabController,
                onTap: (_) => setState(() {}),
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                indicator: BoxDecoration(
                  color: const Color(0xFFFFEDE0),
                  borderRadius: BorderRadius.circular(10),
                ),
                labelColor: AppTheme.primaryOrange,
                unselectedLabelColor: const Color(0xFF6B7280),
                tabs: const [
                  _DashboardTab(
                    icon: Icons.analytics_outlined,
                    label: 'Sales Metrics',
                  ),
                  _DashboardTab(
                    icon: Icons.account_balance_wallet_outlined,
                    label: 'Payment Methods',
                  ),
                  _DashboardTab(
                    icon: Icons.table_bar_outlined,
                    label: 'Floor Status',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: KeyedSubtree(
                key: ValueKey(_tabController.index),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 900
                        ? 4
                        : constraints.maxWidth >= 600
                            ? 3
                            : 2;
                    switch (_tabController.index) {
                      case 0:
                        return _buildSalesMetricsGrid(state, sales, columns);
                      case 1:
                        return _buildPaymentMethodGrid(
                            state, payments, columns);
                      default:
                        return _buildFloorStatusGrid(state, floor, columns);
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),
            _buildAuditSummarySection(context, state),
            const SizedBox(height: 16),

            // 3. Bottom Section: Daily Trend (Filtered)
            const DailyTrendChartCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvancedFiltersCard(BuildContext context, AppState state) {
    final (fromDt, toDt) = state.effectiveDashboardRange;
    final rangeLabel = fromDt.day == toDt.day && fromDt.month == toDt.month
        ? _fmtShort(fromDt)
        : '${_fmtShort(fromDt)} – ${_fmtShort(toDt)}';
    const presets = ['Today', 'This Week', 'This Month', 'Last 30 Days', 'Custom'];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () =>
                      setState(() => _filtersExpanded = !_filtersExpanded),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Icon(
                        Icons.filter_alt_outlined,
                        size: 18,
                        color: Color(0xFF374151),
                      ),
                      const Text(
                        'Advanced Filters',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDBEAFE),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          state.dashboardPreset,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1D4ED8),
                          ),
                        ),
                      ),
                      Text(
                        rangeLabel,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                      Icon(
                        _filtersExpanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 18,
                        color: const Color(0xFF4B5563),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                onPressed: () {
                  final now = DateTime.now();
                  setState(() {
                    _draftFromDate = DateTime(now.year, now.month, now.day);
                    _draftToDate = DateTime(now.year, now.month, now.day);
                    _draftFromTime = const TimeOfDay(hour: 0, minute: 0);
                    _draftToTime = const TimeOfDay(hour: 23, minute: 59);
                  });
                  state.resetDashboardFilters();
                },
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                ),
                icon: const Icon(Icons.restart_alt, size: 15),
                label: const Text('Reset', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (_filtersExpanded) ...[
            const SizedBox(height: 12),
            const Text(
              'QUICK PRESETS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: Color(0xFF6B7280),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: presets.map((p) {
                final selected = state.dashboardPreset == p;
                return ChoiceChip(
                  label: Text(p),
                  selected: selected,
                  selectedColor: const Color(0xFF2563EB),
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : const Color(0xFF374151),
                  ),
                  onSelected: (_) {
                    if (p == 'Custom') {
                      state.setDashboardAdvancedFilter(
                        preset: 'Custom',
                        fromDate: _draftFromDate,
                        toDate: _draftToDate,
                        fromMinutes: _draftFromTime.hour * 60 + _draftFromTime.minute,
                        toMinutes: _draftToTime.hour * 60 + _draftToTime.minute,
                      );
                    } else {
                      state.setDashboardAdvancedFilter(preset: p);
                    }
                  },
                );
              }).toList(),
            ),
            if (state.dashboardPreset == 'Custom') ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  _FilterPickerField(
                    label: 'From Date',
                    value: _fmtD(_draftFromDate),
                    icon: Icons.calendar_today_outlined,
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _draftFromDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2030),
                      );
                      if (picked != null) setState(() => _draftFromDate = picked);
                    },
                  ),
                  _FilterPickerField(
                    label: 'From Time',
                    value: _fmtT(_draftFromTime),
                    icon: Icons.access_time,
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: _draftFromTime,
                      );
                      if (picked != null) setState(() => _draftFromTime = picked);
                    },
                  ),
                  _FilterPickerField(
                    label: 'To Date',
                    value: _fmtD(_draftToDate),
                    icon: Icons.calendar_today_outlined,
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _draftToDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2030),
                      );
                      if (picked != null) setState(() => _draftToDate = picked);
                    },
                  ),
                  _FilterPickerField(
                    label: 'To Time',
                    value: _fmtT(_draftToTime),
                    icon: Icons.access_time,
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: _draftToTime,
                      );
                      if (picked != null) setState(() => _draftToTime = picked);
                    },
                  ),
                  FilledButton(
                    onPressed: () {
                      state.setDashboardAdvancedFilter(
                        preset: 'Custom',
                        fromDate: _draftFromDate,
                        toDate: _draftToDate,
                        fromMinutes: _draftFromTime.hour * 60 + _draftFromTime.minute,
                        toMinutes: _draftToTime.hour * 60 + _draftToTime.minute,
                      );
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                    ),
                    child: const Text('Apply'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<OrderType?>(
                    initialValue: state.dashboardOrderType,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Order Type',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<OrderType?>(
                        value: null,
                        child: Text('All Types'),
                      ),
                      ...OrderType.values.map(
                        (t) => DropdownMenuItem<OrderType?>(
                          value: t,
                          child: Text(t.label),
                        ),
                      ),
                    ],
                    onChanged: (v) => state.setDashboardAdvancedFilter(
                      orderType: v,
                      clearOrderType: v == null,
                    ),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<PaymentMethodType?>(
                    initialValue: state.dashboardPaymentMethod,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Payment Method',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<PaymentMethodType?>(
                        value: null,
                        child: Text('All Methods'),
                      ),
                      ...PaymentMethodType.values.map(
                        (m) => DropdownMenuItem<PaymentMethodType?>(
                          value: m,
                          child: Text(m.label),
                        ),
                      ),
                    ],
                    onChanged: (v) => state.setDashboardAdvancedFilter(
                      paymentMethod: v,
                      clearPaymentMethod: v == null,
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

  Widget _buildAuditSummarySection(BuildContext context, AppState state) {
    final modified = state.modifiedOrdersSummary;
    final cancelled = state.cancelledKotSummary;

    final modifiedCard = _AuditStatusCard(
      icon: Icons.edit_note_rounded,
      iconBg: const Color(0xFFFFEDD5),
      iconColor: const Color(0xFFD97706),
      bgColor: const Color(0xFFFFFBF4),
      borderColor: const Color(0xFFFED7AA),
      title: 'Modified Orders',
      subtitle: 'Items changed after the bill was generated',
      ordersCount: modified.ordersCount,
      trailingText: modified.changesCount > 0
          ? '${modified.changesCount} changes'
          : null,
      accentLinkColor: const Color(0xFFB45309),
      onViewDetails: () => _showAuditDetailsSheet(
        context,
        state,
        title: 'Modified Orders',
        events: modified.events,
        emptyText: 'No post-bill item modifications for this period.',
      ),
    );

    final cancelledCard = _AuditStatusCard(
      icon: Icons.block_rounded,
      iconBg: const Color(0xFFE2E8F0),
      iconColor: const Color(0xFF475569),
      bgColor: const Color(0xFFF8FAFC),
      borderColor: const Color(0xFFE2E8F0),
      title: 'Cancelled KOT',
      subtitle: 'Items changed or removed after the KOT was sent',
      ordersCount: cancelled.ordersCount,
      trailingText: cancelled.changesCount > 0
          ? '${cancelled.changesCount} changes  •  -${state.formatCurrency(cancelled.amount)} removed'
          : null,
      trailingColor: const Color(0xFFDC2626),
      accentLinkColor: const Color(0xFF334155),
      onViewDetails: () => _showAuditDetailsSheet(
        context,
        state,
        title: 'Cancelled KOT',
        events: cancelled.events,
        emptyText: 'No KOT items decreased or removed for this period.',
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 760) {
          return Row(
            children: [
              Expanded(child: modifiedCard),
              const SizedBox(width: 12),
              Expanded(child: cancelledCard),
            ],
          );
        }
        return Column(
          children: [
            modifiedCard,
            const SizedBox(height: 10),
            cancelledCard,
          ],
        );
      },
    );
  }

  void _showAuditDetailsSheet(
    BuildContext context,
    AppState state, {
    required String title,
    required List<OrderAuditEvent> events,
    required String emptyText,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '$title (${events.length})',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: events.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          emptyText,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFF6B7280)),
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.all(14),
                      itemCount: events.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final ev = events[idx];
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF9FAFB),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${ev.itemName} (${ev.oldQty} → ${ev.newQty})',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                  ),
                                  if (ev.removedAmount > 0)
                                    Text(
                                      '-${state.formatCurrency(ev.removedAmount)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                        color: Color(0xFFDC2626),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${ev.billNumber}${ev.tableName.isNotEmpty ? ' • ${ev.tableName}' : ''} • Reason: ${ev.reason.isNotEmpty ? ev.reason : 'Not specified'}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF4B5563),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFloorStatusGrid(AppState state, FloorStats floor, int columns) {
    final cards = [
      _PastelFloorCard(
        title: 'Available Tables',
        value: '${floor.availableTables}/${floor.totalTables}',
        subtitle: 'Ready to seat',
        icon: Icons.event_available,
        bgColor: AppTheme.mintBg,
        accentColor: AppTheme.mintAccent,
      ),
      _PastelFloorCard(
        title: 'Bill Requested',
        value: '${floor.billRequested}',
        subtitle: 'Awaiting payment',
        icon: Icons.receipt_long,
        bgColor: AppTheme.periwinkleBg,
        accentColor: AppTheme.periwinkleAccent,
      ),
      _PastelFloorCard(
        title: 'Expecting Vacant',
        value: '${floor.expectingVacant}',
        subtitle: 'In ~5 minutes',
        icon: Icons.hourglass_bottom,
        bgColor: AppTheme.amberBg,
        accentColor: AppTheme.amberAccent,
      ),
      _PastelFloorCard(
        title: 'Occupied Tables',
        value: '${floor.occupiedTables}',
        subtitle: 'Currently dining',
        icon: Icons.restaurant,
        bgColor: AppTheme.lavenderBg,
        accentColor: AppTheme.lavenderAccent,
      ),
      _PastelFloorCard(
        title: 'Occupancy Rate',
        value:
            '${floor.totalTables > 0 ? (((floor.totalTables - floor.availableTables) / floor.totalTables) * 100).round() : 0}%',
        subtitle: 'Overall utilization',
        icon: Icons.pie_chart_outline,
        bgColor: AppTheme.skyBg,
        accentColor: AppTheme.skyAccent,
      ),
      _PastelFloorCard(
        title: 'Hold Table',
        value: '${floor.holdTables}',
        subtitle: 'Pending orders',
        icon: Icons.pause_circle_outline,
        bgColor: AppTheme.violetBg,
        accentColor: AppTheme.violetAccent,
      ),
      _PastelFloorCard(
        title: 'Reserved Table',
        value: '${floor.reservedTables}',
        subtitle: 'Upcoming bookings',
        icon: Icons.bookmark_outline,
        bgColor: AppTheme.pinkBg,
        accentColor: AppTheme.pinkAccent,
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        mainAxisExtent: 112 * state.fontScale,
      ),
      itemCount: cards.length,
      itemBuilder: (_, index) => cards[index],
    );
  }

  Widget _buildSalesMetricsGrid(
    AppState state,
    SalesMetricsSnapshot sales,
    int columns,
  ) {
    List<OrderRecord> _filteredOrders({
      bool Function(OrderRecord)? extra,
    }) {
      return state.filteredDashboardOrders.where((o) {
        if (extra != null && !extra(o)) return false;
        return true;
      }).toList();
    }

    final cards = [
      _AccentMetricCard(
        title: 'Total Revenue',
        primaryValue: state.formatCurrency(sales.totalRevenue),
        subtitle: 'Latest metrics',
        icon: Icons.currency_rupee,
        accentColor: AppTheme.mintAccent,
        bgColor: AppTheme.mintBg,
        onTap: () => _showMetricOrdersModal(
          state,
          title: 'Total Revenue',
          orders: _filteredOrders(
              extra: (o) => !o.isCancelled && !o.isComplimentary),
        ),
      ),
      _AccentMetricCard(
        title: 'Total Orders',
        primaryValue: '${sales.totalOrders}',
        subtitle: 'Latest metrics',
        icon: Icons.receipt_long,
        accentColor: AppTheme.periwinkleAccent,
        bgColor: AppTheme.periwinkleBg,
        onTap: () => _showMetricOrdersModal(
          state,
          title: 'Total Orders',
          orders: _filteredOrders(),
        ),
      ),
      _AccentMetricCard(
        title: 'Dine-In',
        primaryValue: state.formatCurrency(sales.dineInRevenue),
        subtitle: '${sales.dineInOrders} ${sales.dineInOrders == 1 ? 'order' : 'orders'} • Latest metrics',
        icon: Icons.restaurant,
        accentColor: AppTheme.lavenderAccent,
        bgColor: AppTheme.lavenderBg,
        onTap: () => _showMetricOrdersModal(
          state,
          title: 'Dine-In Orders',
          orders: _filteredOrders(
              extra: (o) => !o.isCancelled && o.orderType == OrderType.dineIn),
        ),
      ),
      _AccentMetricCard(
        title: 'Pickup',
        primaryValue: state.formatCurrency(sales.pickupRevenue),
        subtitle: '${sales.pickupOrders} ${sales.pickupOrders == 1 ? 'order' : 'orders'} • Latest metrics',
        icon: Icons.shopping_bag_outlined,
        accentColor: AppTheme.skyAccent,
        bgColor: AppTheme.skyBg,
        onTap: () => _showMetricOrdersModal(
          state,
          title: 'Pickup Orders',
          orders: _filteredOrders(
              extra: (o) => !o.isCancelled && o.orderType == OrderType.pickup),
        ),
      ),
      _AccentMetricCard(
        title: 'Delivery',
        primaryValue: state.formatCurrency(sales.deliveryRevenue),
        subtitle: '${sales.deliveryOrders} ${sales.deliveryOrders == 1 ? 'order' : 'orders'} • Latest metrics',
        icon: Icons.delivery_dining,
        accentColor: AppTheme.amberAccent,
        bgColor: AppTheme.amberBg,
        onTap: () => _showMetricOrdersModal(
          state,
          title: 'Delivery Orders',
          orders: _filteredOrders(
              extra: (o) =>
                  !o.isCancelled && o.orderType == OrderType.delivery),
        ),
      ),
      _AccentMetricCard(
        title: 'Total Discount',
        primaryValue: state.formatCurrency(sales.totalDiscount),
        subtitle: 'Latest metrics',
        icon: Icons.discount_outlined,
        accentColor: AppTheme.violetAccent,
        bgColor: AppTheme.violetBg,
        onTap: () => _showMetricOrdersModal(
          state,
          title: 'Discounted Orders',
          orders: _filteredOrders(extra: (o) => o.discount > 0),
        ),
      ),
      _AccentMetricCard(
        title: 'Complimentary Orders',
        primaryValue: '${sales.complimentaryOrders}',
        subtitle:
            '${state.formatCurrency(sales.complimentaryWaived)} waived',
        icon: Icons.card_giftcard,
        accentColor: AppTheme.pinkAccent,
        bgColor: AppTheme.pinkBg,
        onTap: () => _showMetricOrdersModal(
          state,
          title: 'Complimentary Orders',
          orders: _filteredOrders(extra: (o) => o.isComplimentary),
        ),
      ),
      _AccentMetricCard(
        title: 'Cancelled Orders',
        primaryValue: '${sales.cancelledOrders}',
        subtitle: state.formatCurrency(sales.cancelledAmount),
        icon: Icons.cancel_outlined,
        accentColor: AppTheme.offlineRed,
        bgColor: const Color(0xFFFEE2E2),
        onTap: () => _showMetricOrdersModal(
          state,
          title: 'Cancelled Orders',
          orders: _filteredOrders(extra: (o) => o.isCancelled),
        ),
      ),
      _AccentMetricCard(
        title: 'Due Orders',
        primaryValue: state.formatCurrency(sales.dueRevenue),
        subtitle: '${sales.dueOrders} ${sales.dueOrders == 1 ? 'order' : 'orders'} • Latest metrics',
        icon: Icons.schedule,
        accentColor: AppTheme.primaryOrange,
        bgColor: const Color(0xFFFFEDE0),
        onTap: () => _showMetricOrdersModal(
          state,
          title: 'Due Orders',
          orders: _filteredOrders(
              extra: (o) =>
                  !o.isCancelled && o.paymentMethod == PaymentMethodType.due),
        ),
      ),
      _AccentMetricCard(
        title: 'Total Tax',
        primaryValue: state.formatCurrency(sales.totalTax),
        subtitle: 'Latest metrics',
        icon: Icons.account_balance_outlined,
        accentColor: AppTheme.skyAccent,
        bgColor: AppTheme.skyBg,
        onTap: () => _showMetricOrdersModal(
          state,
          title: 'Tax Breakdown Orders',
          orders: _filteredOrders(extra: (o) => !o.isCancelled && o.tax > 0),
        ),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        mainAxisExtent: 114 * state.fontScale,
      ),
      itemCount: cards.length,
      itemBuilder: (_, index) => cards[index],
    );
  }

  Widget _buildPaymentMethodGrid(
    AppState state,
    Map<PaymentMethodType, PaymentBucket> payments,
    int columns,
  ) {
    final totalValidRevenue = payments.values.fold<double>(
      0,
      (s, b) => s + b.amount,
    );

    final methodSpecs = [
      (
        PaymentMethodType.cash,
        AppTheme.mintBg,
        AppTheme.mintAccent,
        Icons.payments_outlined,
      ),
      (
        PaymentMethodType.upi,
        AppTheme.periwinkleBg,
        AppTheme.periwinkleAccent,
        Icons.qr_code_scanner,
      ),
      (
        PaymentMethodType.card,
        AppTheme.lavenderBg,
        AppTheme.lavenderAccent,
        Icons.credit_card,
      ),
      (
        PaymentMethodType.online,
        AppTheme.skyBg,
        AppTheme.skyAccent,
        Icons.public,
      ),
      (
        PaymentMethodType.due,
        AppTheme.amberBg,
        AppTheme.amberAccent,
        Icons.pending_actions,
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        mainAxisExtent: 122 * state.fontScale,
      ),
      itemCount: methodSpecs.length,
      itemBuilder: (_, index) {
        final (method, bg, accent, icon) = methodSpecs[index];
        final bucket = payments[method] ?? const PaymentBucket(amount: 0, count: 0);
        final ratio = totalValidRevenue <= 0
            ? 0.0
            : (bucket.amount / totalValidRevenue);
        final pct = (ratio * 100).round();

        return _AccentMetricCard(
          title: method.label,
          primaryValue: state.formatCurrency(bucket.amount),
          subtitle: '${bucket.count} ${bucket.count == 1 ? 'txn' : 'txns'} • $pct% share',
          icon: icon,
          accentColor: accent,
          bgColor: bg,
          progressRatio: ratio,
          onTap: () => _showMetricOrdersModal(
            state,
            title: '${method.label} Orders',
            orders: state.filteredDashboardOrders
                .where((o) =>
                    !o.isCancelled &&
                    !o.isComplimentary &&
                    o.paymentMethod == method)
                .toList(),
          ),
        );
      },
    );
  }

  Future<void> _showMetricOrdersModal(
    AppState state, {
    required String title,
    required List<OrderRecord> orders,
  }) async {
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780, maxHeight: 540),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                color: const Color(0xFF2563EB),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Date: $dateStr to $dateStr',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: orders.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(28),
                        child: Text(
                          'No matching orders found.',
                          style: TextStyle(color: Color(0xFF6B7280)),
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(right: 12),
                          child: DataTable(
                            headingRowHeight: 38,
                            dataRowMinHeight: 36,
                            dataRowMaxHeight: 44,
                            columnSpacing: 14,
                            columns: const [
                              DataColumn(label: Text('Bill #')),
                              DataColumn(label: Text('Order #')),
                              DataColumn(label: Text('Customer')),
                              DataColumn(label: Text('Mobile')),
                              DataColumn(label: Text('Subtotal')),
                              DataColumn(label: Text('Discount Type')),
                              DataColumn(label: Text('Discount')),
                              DataColumn(label: Text('Tax')),
                              DataColumn(label: Text('Amount Paid')),
                              DataColumn(label: Text('Payment')),
                            ],
                            rows: orders.map((o) {
                              final discType = o.isComplimentary
                                  ? 'Complimentary'
                                  : (o.discount > 0 ? 'Discount' : 'N/A');
                              return DataRow(cells: [
                                DataCell(Text(o.billNumber,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700))),
                                DataCell(Text(o.id)),
                                DataCell(Text(o.customerName.isEmpty
                                    ? 'N/A'
                                    : o.customerName)),
                                DataCell(Text((o.customerPhone == null ||
                                        o.customerPhone!.isEmpty)
                                    ? 'N/A'
                                    : o.customerPhone!)),
                                DataCell(
                                    Text('₹${o.subtotal.toStringAsFixed(2)}')),
                                DataCell(Text(discType)),
                                DataCell(Text(
                                  '₹${o.discount.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      color: Color(0xFFDC2626)),
                                )),
                                DataCell(Text('₹${o.tax.toStringAsFixed(2)}')),
                                DataCell(Text(
                                  '₹${o.total.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      color: Color(0xFF2563EB),
                                      fontWeight: FontWeight.w700),
                                )),
                                DataCell(
                                    Text(o.paymentMethod.label.toLowerCase())),
                              ]);
                            }).toList(),
                          ),
                        ),
                      ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: const BoxDecoration(
                  color: Color(0xFFF9FAFB),
                  border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      orders.isEmpty
                          ? 'Showing 0 of 0'
                          : 'Showing 1 - ${orders.length} of ${orders.length}',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF4B5563)),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        final buf = StringBuffer()
                          ..writeln(
                              'Bill #,Order #,Customer,Mobile,Subtotal,Discount Type,Discount,Tax,Amount Paid,Payment');
                        for (final o in orders) {
                          final discType = o.isComplimentary
                              ? 'Complimentary'
                              : (o.discount > 0 ? 'Discount' : 'N/A');
                          buf.writeln(
                            '"${o.billNumber}","${o.id}","${o.customerName}","${o.customerPhone}",${o.subtotal.toStringAsFixed(2)},$discType,${o.discount.toStringAsFixed(2)},${o.tax.toStringAsFixed(2)},${o.total.toStringAsFixed(2)},${o.paymentMethod.label}',
                          );
                        }
                        final msg = await downloadCsvFile(
                          filename:
                              '${title.toLowerCase().replaceAll(' ', '_')}.csv',
                          csvContent: buf.toString(),
                        );
                        if (ctx.mounted) showAppToast(ctx, msg);
                      },
                      icon: const Icon(Icons.download, size: 16),
                      label: const Text('Export CSV'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardTab extends StatelessWidget {
  const _DashboardTab({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Tab(
      height: 40,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PastelFloorCard extends StatelessWidget {
  const _PastelFloorCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.bgColor,
    required this.accentColor,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color bgColor;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accentColor.withAlpha(60)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF374151),
                  ),
                ),
              ),
              Icon(icon, size: 15, color: accentColor),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: accentColor,
              ),
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              color: Color(0xFF4B5563),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccentMetricCard extends StatelessWidget {
  const _AccentMetricCard({
    required this.title,
    required this.primaryValue,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.bgColor,
    this.progressRatio,
    this.onTap,
  });

  final String title;
  final String primaryValue;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final Color bgColor;
  final double? progressRatio;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Material(
        color: bgColor,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: accentColor, width: 4),
              ),
            ),
            padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF374151),
                    ),
                  ),
                ),
                Icon(icon, size: 16, color: accentColor),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                primaryValue,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF111827),
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF4B5563),
                  ),
                ),
                if (progressRatio != null) ...[
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progressRatio!.clamp(0.0, 1.0),
                      minHeight: 4,
                      backgroundColor: Colors.white.withAlpha(180),
                      valueColor: AlwaysStoppedAnimation<Color>(accentColor),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
      ),
      ),
    );
  }
}

class _AuditStatusCard extends StatelessWidget {
  const _AuditStatusCard({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.bgColor,
    required this.borderColor,
    required this.title,
    required this.subtitle,
    required this.ordersCount,
    this.trailingText,
    this.trailingColor = const Color(0xFF4B5563),
    required this.accentLinkColor,
    required this.onViewDetails,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final Color bgColor;
  final Color borderColor;
  final String title;
  final String subtitle;
  final int ordersCount;
  final String? trailingText;
  final Color trailingColor;
  final Color accentLinkColor;
  final VoidCallback onViewDetails;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: InkWell(
        onTap: onViewDetails,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 17, color: iconColor),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: Color(0xFF1F2937),
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  '$ordersCount ',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: Color(0xFF111827),
                  ),
                ),
                Text(
                  ordersCount == 1 ? 'order' : 'orders',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
                ),
                if (trailingText != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trailingText!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: trailingColor,
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                const SizedBox(width: 6),
                Flexible(
                  fit: FlexFit.loose,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      'View details >',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accentLinkColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterPickerField extends StatelessWidget {
  const _FilterPickerField({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
          suffixIcon: Icon(icon, size: 17),
        ),
        child: Text(
          value,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

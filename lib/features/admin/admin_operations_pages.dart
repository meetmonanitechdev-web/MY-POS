import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/printing/qr_image_picker.dart';
import '../../core/qr/qr_encoder.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/csv_downloader.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/code_dialog.dart';
import '../../core/widgets/date_range_button.dart';
import 'admin_screens.dart';
import 'backup_schedule_dialog.dart';
import 'whatsapp_card.dart';

/// 1. Loyalty Program Page (SS 1)
class LoyaltyProgramPage extends StatefulWidget {
  const LoyaltyProgramPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<LoyaltyProgramPage> createState() => _LoyaltyProgramPageState();
}

class _LoyaltyProgramPageState extends State<LoyaltyProgramPage> {
  bool _loaded = false;
  bool _active = false;
  bool _allowPartial = true;
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _ptsPerInrCtrl = TextEditingController();
  final _minOrderCtrl = TextEditingController();
  final _redeemPtsCtrl = TextEditingController();
  final _redeemValCtrl = TextEditingController();
  final _minRedeemCtrl = TextEditingController();
  final _expiryCtrl = TextEditingController();
  Map<String, dynamic>? _stats; // null until the server has answered

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      final state = AppStateScope.of(context);
      _loadFromState(state);
      if (state.enableLiveSync) unawaited(_loadStats(state));
    }
  }

  Future<void> _loadStats(AppState state) async {
    try {
      final stats = await state.apiClient.fetchLoyaltyStats();
      if (mounted) setState(() => _stats = stats);
    } on Exception {
      // No permission or no connection: the figures of this device stay
    }
  }

  void _loadFromState(AppState state) {
    _active = state.loyaltyProgramActive;
    _allowPartial = state.loyaltyAllowPartial;
    _nameCtrl.text = state.loyaltyProgramName;
    _descCtrl.text = state.loyaltyProgramDesc;
    _ptsPerInrCtrl.text = state.loyaltyPointsPerRupee.toStringAsFixed(2);
    _minOrderCtrl.text = state.loyaltyMinOrderAmount.toStringAsFixed(2);
    _redeemPtsCtrl.text = state.loyaltyRedeemPoints.toStringAsFixed(2);
    _redeemValCtrl.text = state.loyaltyRedeemValue.toStringAsFixed(0);
    _minRedeemCtrl.text = '${state.loyaltyMinRedeemPoints}';
    _expiryCtrl.text =
        state.loyaltyExpiryDays == null ? '' : '${state.loyaltyExpiryDays}';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _ptsPerInrCtrl.dispose();
    _minOrderCtrl.dispose();
    _redeemPtsCtrl.dispose();
    _redeemValCtrl.dispose();
    _minRedeemCtrl.dispose();
    _expiryCtrl.dispose();
    super.dispose();
  }

  Future<void> _showCustomersDialog(
      AppState state, List<OrderRecord> loyaltyOrders) async {
    final customers =
        <({String name, String phone, double spend, int orders, int points})>[];
    if (state.enableLiveSync) {
      final loaded = await savedOrToast(context, () async {
        for (final c in await state.apiClient.fetchLoyaltyCustomers()) {
          customers.add((
            name: '${c['customer_name'] ?? 'Guest'}',
            phone: '${c['phone'] ?? ''}',
            spend: doubleOrNull(c['total_spent']) ?? 0,
            orders: intOrNull(c['total_orders']) ?? 0,
            points: (doubleOrNull(c['available_points']) ?? 0).round(),
          ));
        }
      });
      if (!loaded || !mounted) return;
    } else {
      final byCustomer = <String, List<OrderRecord>>{};
      for (final o in loyaltyOrders) {
        final phone = o.customerPhone ?? '';
        (byCustomer[phone.isNotEmpty ? phone : o.customerName] ??= []).add(o);
      }
      for (final orders in byCustomer.values) {
        final spend = orders.fold<double>(0, (s, o) => s + o.total);
        customers.add((
          name: orders.last.customerName,
          phone: orders.last.customerPhone ?? '',
          spend: spend,
          orders: orders.length,
          points: (spend * state.loyaltyPointsPerRupee).round(),
        ));
      }
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Loyalty Customers'),
        content: SizedBox(
          width: 420,
          child: customers.isEmpty
              ? const Text('No loyalty customers recorded yet.')
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: customers.length,
                  itemBuilder: (ctx, i) {
                    final c = customers[i];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      onTap: state.enableLiveSync && c.phone.isNotEmpty
                          ? () => _showPointsHistory(ctx, state, c.name, c.phone)
                          : null,
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFEDE9FE),
                        child: Icon(Icons.person,
                            size: 18, color: AppTheme.brandPlum),
                      ),
                      title: Text(c.name,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                          '${c.phone.isEmpty ? 'No phone' : c.phone} • ${c.orders} order(s)'),
                      trailing: Text(
                        '${c.points} pts\n₹${c.spend.toStringAsFixed(0)}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPointsHistory(
      BuildContext context, AppState state, String name, String phone) async {
    var rows = const <Map<String, dynamic>>[];
    final loaded = await savedOrToast(context,
        () async => rows = await state.apiClient.fetchLoyaltyTransactions(phone));
    if (!loaded || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Points of $name'),
        content: SizedBox(
          width: 420,
          child: rows.isEmpty
              ? const Text('No points earned or used yet.')
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: rows.length,
                  itemBuilder: (ctx, i) {
                    final r = rows[i];
                    final points = (doubleOrNull(r['points_change']) ?? 0).round();
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                          '${r['description'] ?? r['transaction_type'] ?? ''}'),
                      subtitle: Text('${r['created_at'] ?? ''}'
                          .replaceFirst('T', ' ')
                          .split('.')
                          .first),
                      trailing: Text(
                        '${points > 0 ? '+' : ''}$points',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: points < 0
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF16A34A),
                        ),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    String stat(String key, num onDevice) =>
        (doubleOrNull(_stats?[key]) ?? onDevice).toStringAsFixed(0);
    final loyaltyOrders = state.allOrders.where((o) => o.isLoyalty).toList();
    final uniqueCustomers = loyaltyOrders
        .map((o) =>
            (o.customerPhone ?? '').isNotEmpty ? o.customerPhone! : o.customerName)
        .toSet()
        .length;
    final totalSpend = loyaltyOrders.fold<double>(0, (s, o) => s + o.total);
    final ptsIssued = (totalSpend * state.loyaltyPointsPerRupee).round();

    final body = ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '💳 Loyalty Program',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB)),
                onPressed: () => _showCustomersDialog(state, loyaltyOrders),
                icon: const Icon(Icons.groups_outlined, size: 17),
                label: const Text('View Customers'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _card(
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Program Status',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              subtitle: Text(_active ? '● Active' : '⏸️ Inactive',
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _active
                          ? const Color(0xFF15803D)
                          : const Color(0xFF6B7280))),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
          ),
          const SizedBox(height: 10),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Program Details',
                    style:
                        TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Program Name',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('🎁 Earning Rules',
                    style:
                        TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                TextField(
                  controller: _ptsPerInrCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Points per ₹1 spent',
                    helperText: 'Example: Order of ₹1000 = 100 points',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _minOrderCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Minimum Order Amount',
                    helperText: 'Orders below this amount won\'t earn points',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('🏆 Redemption Rules',
                    style:
                        TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _redeemPtsCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Points Redemption Value',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Text('points =', style: TextStyle(fontSize: 12.5)),
                    ),
                    SizedBox(
                      width: 90,
                      child: TextField(
                        controller: _redeemValCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          prefixText: '₹',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _minRedeemCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Minimum Points to Redeem',
                    helperText:
                        'Customers need at least this many points to redeem',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 6),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Allow Partial Redemption',
                      style: TextStyle(fontSize: 13.5)),
                  value: _allowPartial,
                  onChanged: (v) => setState(() => _allowPartial = v ?? true),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _expiryCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Points Expiry (days)',
                    hintText: 'Leave empty for no expiry',
                    helperText: 'Points never expire when empty',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F9FF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFBAE6FD)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('📊 Program Statistics',
                    style:
                        TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _statTile('Total Customers',
                        stat('total_customers', uniqueCustomers),
                        const Color(0xFF2563EB)),
                    _statTile(
                        'Points Issued',
                        stat('total_points_issued', ptsIssued),
                        const Color(0xFF16A34A)),
                    _statTile(
                        'Points Redeemed',
                        stat('total_points_redeemed', 0),
                        const Color(0xFFEA580C)),
                    _statTile(
                        'Customer Spend',
                        '₹${stat('total_customer_spend', totalSpend)}',
                        AppTheme.brandPlum),
                    _statTile(
                        'Loyalty Orders',
                        stat('total_orders_through_loyalty',
                            loyaltyOrders.length),
                        const Color(0xFFDB2777)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: () {
                    setState(() => _loadFromState(state));
                    Navigator.of(context).pop();
                  },
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () {
                    state.updateLoyaltyConfig(
                      active: _active,
                      name: _nameCtrl.text,
                      desc: _descCtrl.text,
                      pointsPerRupee:
                          double.tryParse(_ptsPerInrCtrl.text.trim()) ?? 0.1,
                      minOrderAmount:
                          double.tryParse(_minOrderCtrl.text.trim()) ?? 0.0,
                      redeemPoints:
                          double.tryParse(_redeemPtsCtrl.text.trim()) ?? 100.0,
                      redeemValue:
                          double.tryParse(_redeemValCtrl.text.trim()) ?? 100.0,
                      minRedeemPoints:
                          int.tryParse(_minRedeemCtrl.text.trim()) ?? 10,
                      allowPartial: _allowPartial,
                      expiryDays: int.tryParse(_expiryCtrl.text.trim()),
                    );
                    showAppToast(context, 'Loyalty settings saved');
                  },
                  icon: const Icon(Icons.save_outlined, size: 17),
                  label: const Text('Save Settings'),
                ),
              ),
            ],
          ),
        ],
      );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Loyalty Program',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ),
      body: body,
    );
  }

  Widget _statTile(String label, String val, Color color) {
    return Container(
      width: 145,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(label,
              style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
          const SizedBox(height: 4),
          Text(val,
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}

/// 2. Expense Management Page (SS 2-3)
class ExpenseManagementPage extends StatefulWidget {
  const ExpenseManagementPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<ExpenseManagementPage> createState() => _ExpenseManagementPageState();
}

class _ExpenseManagementPageState extends State<ExpenseManagementPage> {
  int _tab = 0; // 0 Create, 1 Categories, 2 View, 3 Reports
  String? _selectedCategory;
  final _amountCtrl = TextEditingController();
  final _vendorCtrl = TextEditingController();
  final _dateCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _catCtrl = TextEditingController();
  String _attachmentName = '';
  String _viewFilter = 'All';
  DateTimeRange? _period;
  String? _filterCategory;
  String _filterVendor = '';

  /// The expenses of the chosen period, category and vendor.
  List<ExpenseRecord> _filtered(AppState state) => state.expenses.where((e) {
        final period = _period;
        final vendor = _filterVendor.trim().toLowerCase();
        return (period == null ||
                (e.dateLabel.compareTo(isoDay(period.start)) >= 0 &&
                    e.dateLabel.compareTo(isoDay(period.end)) <= 0)) &&
            (_filterCategory == null || e.category == _filterCategory) &&
            e.vendor.toLowerCase().contains(vendor);
      }).toList();

  Widget _buildFilters(AppState state) {
    final cats = {for (final e in state.expenses) e.category}.toList()..sort();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DateRangeButton(
          range: _period,
          onPick: (r) => setState(() => _period = r),
        ),
        SizedBox(
          width: 190,
          child: DropdownButtonFormField<String?>(
            initialValue: _filterCategory,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Category',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              const DropdownMenuItem(value: null, child: Text('All')),
              for (final c in {...cats, ?_filterCategory})
                DropdownMenuItem(
                  value: c,
                  child: Text(c, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _filterCategory = v),
          ),
        ),
        SizedBox(
          width: 190,
          child: TextFormField(
            initialValue: _filterVendor,
            decoration: const InputDecoration(
              labelText: 'Vendor',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _filterVendor = v),
          ),
        ),
        if (_period != null)
          TextButton(
            onPressed: () => setState(() => _period = null),
            child: const Text('All dates'),
          ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _dateCtrl.text =
        '${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppStateScope.of(context).syncPriority2LiveModules();
    });
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _vendorCtrl.dispose();
    _dateCtrl.dispose();
    _notesCtrl.dispose();
    _catCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final cats = state.expenseCategories;
    final activeCat = (_selectedCategory != null && cats.contains(_selectedCategory))
        ? _selectedCategory
        : null;

    final body = ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const Text(
            '💰 Expense Management',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          const Text(
            'Track, approve, and analyze operational expenses',
            style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in [
                  (0, '+ Create Expense'),
                  (1, '🏷️ Categories'),
                  (2, '📋 View Expenses (${state.expenses.length})'),
                  (3, '📊 Reports'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(item.$2),
                      selected: _tab == item.$1,
                      selectedColor: const Color(0xFF16A34A),
                      labelStyle: TextStyle(
                        color: _tab == item.$1
                            ? Colors.white
                            : const Color(0xFF374151),
                        fontWeight: FontWeight.w700,
                      ),
                      onSelected: (_) => setState(() => _tab = item.$1),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_tab == 0) _buildCreateTab(state, cats, activeCat),
          if (_tab == 1) _buildCategoriesTab(state, cats),
          if (_tab == 2) _buildViewTab(state),
          if (_tab == 3) _buildReportsTab(state),
          const SizedBox(height: 14),
          Column(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _quickNavCard(
                        '+ Create',
                        'Add new expenses with category & vendor',
                        const Color(0xFFEFF6FF),
                        () => setState(() => _tab = 0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _quickNavCard(
                        '🏷️ Categories',
                        'Manage expense categories',
                        const Color(0xFFFDF2F8),
                        () => setState(() => _tab = 1),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _quickNavCard(
                        '📋 View',
                        'Browse, approve/reject expenses',
                        const Color(0xFFFFFBEB),
                        () => setState(() => _tab = 2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _quickNavCard(
                        '📊 Reports',
                        'Analytics, category & vendor trends',
                        const Color(0xFFF0FDF4),
                        () => setState(() => _tab = 3),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Expenses',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ),
      body: body,
    );
  }

  Widget _buildCreateTab(AppState state, List<String> cats, String? activeCat) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Create New Expense',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: activeCat,
            decoration: const InputDecoration(
              labelText: 'Category *',
              hintText: 'Select a category...',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: cats
                .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                .toList(),
            onChanged: (v) => setState(() => _selectedCategory = v),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Amount *',
              hintText: '0.00',
              prefixText: '₹ ',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _vendorCtrl,
            decoration: const InputDecoration(
              labelText: 'Vendor/Supplier',
              hintText: 'e.g., ABC Supplies Ltd.',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _dateCtrl,
            readOnly: true,
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime(2035),
              );
              if (d != null) {
                setState(() {
                  _dateCtrl.text =
                      '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';
                });
              }
            },
            decoration: const InputDecoration(
              labelText: 'Expense Date *',
              suffixIcon: Icon(Icons.calendar_today_outlined, size: 17),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notesCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Notes',
              hintText: 'Add any additional notes...',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: () {
              setState(() => _attachmentName = 'receipt_${DateTime.now().second}.pdf');
              showAppToast(context, 'Attached $_attachmentName');
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFD1D5DB)),
                borderRadius: BorderRadius.circular(10),
                color: const Color(0xFFF9FAFB),
              ),
              child: Column(
                children: [
                  const Icon(Icons.attach_file, color: Color(0xFF6B7280)),
                  const SizedBox(height: 4),
                  Text(
                    _attachmentName.isEmpty
                        ? 'Tap to attach Receipt/Invoice (PNG, JPG, PDF)'
                        : 'Attached: $_attachmentName',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: () {
              final amt = double.tryParse(_amountCtrl.text.trim()) ?? 0;
              if (activeCat == null || amt <= 0) {
                showAppToast(context, 'Select category and enter valid amount');
                return;
              }
              state.addExpense(ExpenseRecord(
                id: '${DateTime.now().millisecondsSinceEpoch}',
                category: activeCat,
                amount: amt,
                vendor: _vendorCtrl.text.trim(),
                // Shown as day-month-year; the server and the list use 2027-01-31
                dateLabel:
                    _dateCtrl.text.trim().split('-').reversed.join('-'),
                notes: _notesCtrl.text.trim(),
                attachmentName: _attachmentName,
              ));
              _amountCtrl.clear();
              _vendorCtrl.clear();
              _notesCtrl.clear();
              setState(() => _attachmentName = '');
              showAppToast(context, 'Expense created as Draft');
            },
            icon: const Icon(Icons.check_box_outlined, size: 17),
            label: const Text('Create Expense (Draft)',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Text(
              '💡 Tip: Expenses are created as drafts and require manager approval before being marked as paid.',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF1E40AF)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoriesTab(AppState state, List<String> cats) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Expense Categories',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _catCtrl,
                  decoration: const InputDecoration(
                    hintText: 'New category name...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
                onPressed: () {
                  if (_catCtrl.text.trim().isEmpty) return;
                  state.addExpenseCategory(_catCtrl.text.trim());
                  _catCtrl.clear();
                },
                child: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final c in cats)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(c, style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline,
                    size: 18, color: Color(0xFFDC2626)),
                onPressed: () => state.removeExpenseCategory(c),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildViewTab(AppState state) {
    final list = _filtered(state).where((e) {
      if (_viewFilter == 'All') return true;
      return e.status == _viewFilter;
    }).toList();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            children: ['All', 'Draft', 'Approved', 'Paid', 'Rejected'].map((s) {
              return ChoiceChip(
                label: Text(s, style: const TextStyle(fontSize: 11.5)),
                selected: _viewFilter == s,
                onSelected: (_) => setState(() => _viewFilter = s),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          _buildFilters(state),
          const SizedBox(height: 10),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                  child: Text(state.expenses.isEmpty
                      ? 'No expenses recorded yet.'
                      : 'No expenses match these filters.')),
            )
          else
            for (final e in list)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(e.category,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 14)),
                        ),
                        Text('₹${e.amount.toStringAsFixed(2)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 14)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${e.vendor.isEmpty ? 'No vendor' : e.vendor} • ${e.dateLabel}',
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF6B7280)),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: switch (e.status.toLowerCase()) {
                              'approved' => const Color(0xFFDBEAFE),
                              'paid' => const Color(0xFFDCFCE7),
                              'rejected' => const Color(0xFFFEE2E2),
                              _ => const Color(0xFFF3F4F6),
                            },
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            e.status,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: switch (e.status.toLowerCase()) {
                                'approved' => const Color(0xFF1E40AF),
                                'paid' => const Color(0xFF166534),
                                'rejected' => const Color(0xFF991B1B),
                                _ => const Color(0xFF374151),
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (e.status == 'Draft') ...[
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () async {
                              final reason = await _promptExpenseReason(
                                context,
                                title: 'Approve Expense',
                                label: 'Approval reason (optional)',
                                confirmLabel: 'Approve',
                                confirmColor: const Color(0xFF2563EB),
                              );
                              if (reason != null) {
                                state.updateExpenseStatus(e.id, 'Approved',
                                    reason: reason);
                              }
                            },
                            icon: const Icon(Icons.check_circle_outline,
                                size: 15),
                            label: const Text('Approve',
                                style: TextStyle(fontSize: 12)),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFDC2626),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () async {
                              final reason = await _promptExpenseReason(
                                context,
                                title: 'Reject Expense',
                                label: 'Rejection reason',
                                confirmLabel: 'Reject',
                                confirmColor: const Color(0xFFDC2626),
                              );
                              if (reason != null) {
                                state.updateExpenseStatus(e.id, 'Rejected',
                                    reason: reason);
                              }
                            },
                            icon: const Icon(Icons.cancel_outlined, size: 15),
                            label: const Text('Reject',
                                style: TextStyle(fontSize: 12)),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF4B5563),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Delete Expense?'),
                                  content: const Text(
                                      'Delete this expense? This cannot be undone.'),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFFDC2626)),
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok == true) state.deleteExpense(e.id);
                            },
                            icon: const Icon(Icons.delete_outline, size: 15),
                            label: const Text('Delete',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ],
                        if (e.status == 'Approved')
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () async {
                              final reason = await _promptExpenseReason(
                                context,
                                title: 'Mark as Paid',
                                label: 'Payment note (optional)',
                                confirmLabel: 'Mark as Paid',
                                confirmColor: const Color(0xFF16A34A),
                              );
                              if (reason != null) {
                                state.updateExpenseStatus(e.id, 'Paid',
                                    reason: reason);
                              }
                            },
                            icon: const Icon(Icons.payments_outlined, size: 15),
                            label: const Text('Mark as Paid',
                                style: TextStyle(fontSize: 12)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildReportsTab(AppState state) {
    final exps = _filtered(state);
    double sumStatus(String? st) => exps
        .where((e) => st == null || e.status == st)
        .fold<double>(0, (s, e) => s + e.amount);

    final byCat = <String, double>{};
    for (final e in exps) {
      byCat[e.category] = (byCat[e.category] ?? 0) + e.amount;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Report Period',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              _buildFilters(state),
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB)),
                onPressed: () async {
                  final csv = StringBuffer('Category,Vendor,Amount,Date,Status\n');
                  for (final e in exps) {
                    csv.writeln(
                        '"${e.category}","${e.vendor.replaceAll('"', '""')}",${e.amount},${e.dateLabel},${e.status}');
                  }
                  final msg = await downloadCsvFile(
                    filename: 'expenses_${isoDay(DateTime.now())}.csv',
                    csvContent: csv.toString(),
                  );
                  if (mounted) showAppToast(context, msg);
                },
                icon: const Icon(Icons.download, size: 17),
                label: const Text('Export CSV'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _expenseSumBox('Total Expenses', sumStatus(null), exps.length,
                const Color(0xFF2563EB)),
            _expenseSumBox('Draft', sumStatus('Draft'),
                exps.where((e) => e.status == 'Draft').length, const Color(0xFFD97706)),
            _expenseSumBox(
                'Approved',
                sumStatus('Approved'),
                exps.where((e) => e.status == 'Approved').length,
                const Color(0xFF2563EB)),
            _expenseSumBox('Paid', sumStatus('Paid'),
                exps.where((e) => e.status == 'Paid').length, const Color(0xFF16A34A)),
            _expenseSumBox(
                'Rejected',
                sumStatus('Rejected'),
                exps.where((e) => e.status == 'Rejected').length,
                const Color(0xFFDC2626)),
          ],
        ),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Expenses by Category',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (byCat.isEmpty)
                const Center(
                    child: Padding(
                        padding: EdgeInsets.all(16), child: Text('No data')))
              else
                for (final entry in byCat.entries)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(entry.key),
                    trailing: Text('₹${entry.value.toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _expenseSumBox(String title, double amt, int count, Color color) {
    return Container(
      width: 155,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withAlpha(18),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(60)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('₹${amt.toStringAsFixed(2)}',
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, color: color)),
          Text('$count item(s)',
              style: const TextStyle(fontSize: 10.5, color: Color(0xFF6B7280))),
        ],
      ),
    );
  }

  Widget _quickNavCard(
      String title, String sub, Color bg, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 3),
            Text(sub,
                style:
                    const TextStyle(fontSize: 10.5, color: Color(0xFF4B5563))),
          ],
        ),
      ),
    );
  }
}

/// 3. Audit Logs Page (SS 4)
class AuditLogsPage extends StatefulWidget {
  const AuditLogsPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<AuditLogsPage> createState() => _AuditLogsPageState();
}

class _AuditLogsPageState extends State<AuditLogsPage> {
  int _rangeDays = 7;
  String _actionFilter = 'All Actions';
  String _statusFilter = 'All Statuses';
  int _page = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppStateScope.of(context).syncPriority2LiveModules();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final cutoff = DateTime.now().subtract(Duration(days: _rangeDays));
    final all = state.auditActionLogs.where((l) {
      if (l.timestamp.isBefore(cutoff)) return false;
      if (_actionFilter != 'All Actions' && l.action != _actionFilter) {
        return false;
      }
      if (_statusFilter != 'All Statuses' && l.status != _statusFilter) {
        return false;
      }
      return true;
    }).toList();

    final actionsSet = <String>{'All Actions', ...state.auditActionLogs.map((e) => e.action)};
    final successCount = all.where((e) => e.status == 'Success').length;
    final failedCount = all.length - successCount;
    final uniqueUsers = all.map((e) => e.userId).toSet().length;
    final uniqueActions = all.map((e) => e.action).toSet().length;

    const pageSize = 10;
    final start = (_page * pageSize).clamp(0, all.length);
    final end = (start + pageSize).clamp(0, all.length);
    final pageRows = all.sublist(start, end);

    final body = ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
                onPressed: () async {
                  await state.syncPriority2LiveModules();
                  if (context.mounted) {
                    showAppToast(context, 'Audit logs refreshed');
                  }
                },
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Refresh'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: const Text(
              '📋 Audit Logs provide a complete record of all actions performed in the system.\nTrack staff management, role changes, permission grants, and sensitive overrides.',
              style: TextStyle(fontSize: 12, color: Color(0xFF1E3A8A)),
            ),
          ),
          const SizedBox(height: 10),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('📅 Statistics Time Range',
                    style:
                        TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [7, 30, 90].map((d) {
                    final sel = _rangeDays == d;
                    return ChoiceChip(
                      label: Text('Last $d Days'),
                      selected: sel,
                      selectedColor: AppTheme.brandPlum,
                      labelStyle: TextStyle(
                        color: sel ? Colors.white : const Color(0xFF1F2937),
                        fontWeight: FontWeight.w700,
                      ),
                      onSelected: (_) => setState(() => _rangeDays = d),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('📊 Statistics',
                    style:
                        TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _auditStat('Total Actions', '${all.length}', Colors.black87),
                    _auditStat('Successful', '$successCount',
                        const Color(0xFF16A34A)),
                    _auditStat('Failed / Denied', '$failedCount',
                        const Color(0xFFDC2626)),
                    _auditStat('Unique Users', '$uniqueUsers',
                        AppTheme.brandPlum),
                    _auditStat('Unique Actions', '$uniqueActions',
                        const Color(0xFF2563EB)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('🔍 Filters',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: actionsSet.contains(_actionFilter)
                            ? _actionFilter
                            : 'All Actions',
                        decoration: const InputDecoration(
                          labelText: 'Action',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: actionsSet
                            .map((a) =>
                                DropdownMenuItem(value: a, child: Text(a)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _actionFilter = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _statusFilter,
                        decoration: const InputDecoration(
                          labelText: 'Status',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: ['All Statuses', 'Success', 'Failed']
                            .map((s) =>
                                DropdownMenuItem(value: s, child: Text(s)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _statusFilter = v);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columnSpacing: 16,
                    columns: const [
                      DataColumn(label: Text('User')),
                      DataColumn(label: Text('Action')),
                      DataColumn(label: Text('Resource')),
                      DataColumn(label: Text('Status')),
                      DataColumn(label: Text('Value')),
                      DataColumn(label: Text('Timestamp')),
                      DataColumn(label: Text('Actions')),
                    ],
                    rows: pageRows.map((r) {
                      final ts =
                          '${r.timestamp.day.toString().padLeft(2, '0')}/${r.timestamp.month.toString().padLeft(2, '0')} ${r.timestamp.hour.toString().padLeft(2, '0')}:${r.timestamp.minute.toString().padLeft(2, '0')}';
                      return DataRow(cells: [
                        DataCell(Text('${r.userName}\nID: ${r.userId}',
                            style: const TextStyle(fontSize: 11.5))),
                        DataCell(Text(r.action,
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700))),
                        DataCell(Text(r.resource,
                            style: const TextStyle(fontSize: 12))),
                        DataCell(Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text('✓ ${r.status}',
                              style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF15803D))),
                        )),
                        DataCell(Text(r.value,
                            style: const TextStyle(fontSize: 12))),
                        DataCell(Text(ts,
                            style: const TextStyle(fontSize: 11.5))),
                        DataCell(TextButton(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(r.action),
                              content: Text(
                                'User: ${r.userName} (ID ${r.userId})\nResource: ${r.resource}\nStatus: ${r.status}\nValue: ${r.value}\nTime: ${r.timestamp}',
                              ),
                              actions: [
                                TextButton(
                                    onPressed: () => Navigator.of(ctx).pop(),
                                    child: const Text('Close')),
                              ],
                            ),
                          ),
                          child: const Text('View Details'),
                        )),
                      ]);
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('Showing ${all.isEmpty ? 0 : start + 1} to $end of ${all.length} logs',
                        style: const TextStyle(fontSize: 12)),
                    const Spacer(),
                    OutlinedButton(
                      onPressed:
                          _page > 0 ? () => setState(() => _page--) : null,
                      child: const Text('← Previous'),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed:
                          end < all.length ? () => setState(() => _page++) : null,
                      child: const Text('Next →'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Audit Logs',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ),
      body: body,
    );
  }

  Widget _auditStat(String title, String val, Color color) {
    return Container(
      width: 145,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
          const SizedBox(height: 4),
          Text(val,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}

/// 4. Logs & Audits Page (SS 5)
class LogsAndAuditsPage extends StatefulWidget {
  const LogsAndAuditsPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<LogsAndAuditsPage> createState() => _LogsAndAuditsPageState();
}

class _LogsAndAuditsPageState extends State<LogsAndAuditsPage> {
  int _tab = 0; // 0 Order Logs, 1 Error Logs
  String _orderQuery = '';
  String _tableQuery = '';

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final orders = state.allOrders.where((o) {
      if (_orderQuery.trim().isNotEmpty &&
          !o.billNumber.toLowerCase().contains(_orderQuery.toLowerCase()) &&
          !o.id.toLowerCase().contains(_orderQuery.toLowerCase())) {
        return false;
      }
      if (_tableQuery.trim().isNotEmpty &&
          !o.tableName.toLowerCase().contains(_tableQuery.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();

    final body = ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const Text('📋 Logs & Audits',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          const Text('Complete order audit trail and system error tracking',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
          const SizedBox(height: 12),
          Row(
            children: [
              ChoiceChip(
                label: const Text('📊 Order Logs'),
                selected: _tab == 0,
                onSelected: (_) => setState(() => _tab = 0),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text('⚠️ Error Logs (${state.systemErrorLogs.length})'),
                selected: _tab == 1,
                onSelected: (_) => setState(() => _tab = 1),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_tab == 0) ...[
            _card(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Order ID',
                        hintText: 'e.g., 1041',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _orderQuery = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Table',
                        hintText: 'e.g., Table 5',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _tableQuery = v),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 16,
                      columns: const [
                        DataColumn(label: Text('Order #')),
                        DataColumn(label: Text('Table')),
                        DataColumn(label: Text('Items')),
                        DataColumn(label: Text('Total')),
                        DataColumn(label: Text('User')),
                        DataColumn(label: Text('Latest Event')),
                        DataColumn(label: Text('Action')),
                      ],
                      rows: orders.take(25).map((o) {
                        final evts = state.localAuditEvents
                            .where((e) =>
                                e.orderRef == o.id ||
                                e.billNumber == o.billNumber)
                            .toList();
                        final latest = evts.isNotEmpty
                            ? evts.first.eventType.toUpperCase()
                            : (o.bucket == BillBucket.settled
                                ? 'ORDER SETTLED'
                                : (o.isKotSent
                                    ? 'KOT PRINTED'
                                    : 'ORDER CREATED'));
                        return DataRow(cells: [
                          DataCell(Text(o.billNumber,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 12))),
                          DataCell(Text(o.tableName,
                              style: const TextStyle(fontSize: 12))),
                          DataCell(Text('${o.itemsCount} items',
                              style: const TextStyle(fontSize: 12))),
                          DataCell(Text('₹${o.total.toStringAsFixed(2)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 12))),
                          // The server's order list does not say who made an order
                          DataCell(Text(
                              state.enableLiveSync
                                  ? '—'
                                  : state.currentUserName,
                              style: const TextStyle(fontSize: 12))),
                          DataCell(Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(latest,
                                style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700)),
                          )),
                          DataCell(TextButton(
                            onPressed: () => showDialog<void>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text('Events • ${o.billNumber}'),
                                content: evts.isEmpty
                                    ? Text(
                                        'Status: $latest\nTable: ${o.tableName}\nTotal: ₹${o.total.toStringAsFixed(2)}')
                                    : Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: evts
                                            .map((e) => ListTile(
                                                  dense: true,
                                                  title: Text(e.eventType),
                                                  subtitle: Text(
                                                      '${e.itemName} • ${e.reason}'),
                                                ))
                                            .toList(),
                                      ),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.of(ctx).pop(),
                                      child: const Text('Close')),
                                ],
                              ),
                            ),
                            child: const Text('View All Events'),
                          )),
                        ]);
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('Showing ${orders.length} unique orders',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF6B7280))),
                ],
              ),
            ),
          ] else
            _card(
              child: state.systemErrorLogs.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: Text('No system errors recorded.')),
                    )
                  : Column(
                      children: state.systemErrorLogs
                          .map((err) => ListTile(
                                leading: const Icon(Icons.error_outline,
                                    color: Colors.red),
                                title: Text(err),
                              ))
                          .toList(),
                    ),
            ),
        ],
      );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Logs & Audits',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ),
      body: body,
    );
  }
}

/// 5. Extended Admin Settings Page matching SS 6 (wraps SettingsScreen core + Admin operational settings)
class AdminSettingsPortalPage extends StatefulWidget {
  const AdminSettingsPortalPage({super.key});

  @override
  State<AdminSettingsPortalPage> createState() =>
      _AdminSettingsPortalPageState();
}

class _AdminSettingsPortalPageState extends State<AdminSettingsPortalPage> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  final _gstinCtrl = TextEditingController();
  final _fssaiCtrl = TextEditingController();
  final _sgstCtrl = TextEditingController();
  final _cgstCtrl = TextEditingController();
  final _latCtrl = TextEditingController();
  final _lngCtrl = TextEditingController();
  final _upiCtrl = TextEditingController();
  bool _loaded = false;
  bool _uploadingQr = false;

  double _radius = 1000;
  bool _restrict = false;
  late RestaurantLocation _shownLocation; // as it was before any edit here

  RestaurantLocation get _location => (
        latitude: _latCtrl.text.trim(),
        longitude: _lngCtrl.text.trim(),
        radius: _radius,
        restrict: _restrict,
      );

  void _showLocation(RestaurantLocation l) {
    _latCtrl.text = l.latitude;
    _lngCtrl.text = l.longitude;
    _radius = l.radius;
    _restrict = l.restrict;
    _shownLocation = l;
  }

  static const _noBackups =
      'No backups found. Click "Create Backup Now" to start.';
  List<Map<String, dynamic>> _backups = const [];
  int _backupsTotal = 0;
  String _backupsNote = _noBackups;
  String _backupSchedule = '…';
  Map<String, dynamic>? _schedule;
  bool _backingUp = false;

  Future<void> _loadBackups(AppState state) async {
    try {
      final found = await state.fetchBackupsAdmin();
      _backups = found.rows;
      _backupsTotal = found.total;
      _backupsNote = _noBackups;
    } on Exception catch (e) {
      _backupsNote = AppState.errorText(e);
    }
    if (mounted) setState(() {});
  }

  Future<void> _loadBackupSchedule(AppState state) async {
    try {
      final s = await state.fetchBackupScheduleAdmin();
      _schedule = s;
      _backupSchedule = s == null ? 'Not connected' : _scheduleText(s);
    } on Exception catch (e) {
      _backupSchedule = AppState.errorText(e);
    }
    if (mounted) setState(() {});
  }

  static String _scheduleText(Map<String, dynamic> s) {
    String mark(String key) =>
        s[key] == true || intOrNull(s[key]) == 1 ? '✓' : '✗';
    const days = [
      'Sunday', 'Monday', 'Tuesday', 'Wednesday', //
      'Thursday', 'Friday', 'Saturday', 'Sunday',
    ];
    final day = days[(intOrNull(s['weekly_day']) ?? 1).clamp(0, 7)];
    return '${mark('daily_enabled')} Daily at ${s['daily_time']} • '
        '${mark('weekly_enabled')} Weekly on $day at ${s['weekly_time']}\n'
        '${mark('monthly_enabled')} Monthly on day ${s['monthly_day']} • '
        'Keep up to ${s['max_backups_to_keep']} backups';
  }

  static String _backupText(Map<String, dynamic> b) {
    final at = DateTime.tryParse('${b['created_at']}'.replaceFirst(' ', 'T'));
    return 'Backup ${at == null ? '' : at.toLocal().toString().substring(0, 16)}'
        ' • ${b['backup_type']}'
        ' • ${(doubleOrNull(b['file_size_mb']) ?? 0).toStringAsFixed(2)} MB';
  }

  Future<void> _changePin(AppState state) async {
    if (!state.enableLiveSync) {
      showAppToast(context, 'Use Staff Edit to update PIN');
      return;
    }
    Future<String?> ask(String message) => showCodeDialog(context,
        title: 'Change PIN', message: message, length: 4, obscure: true);
    final old = await ask('Enter your current PIN.');
    if (old == null || !mounted) return;
    final pin = await ask('Choose a new PIN. Not 1234, 4321 or four times the same digit.');
    if (pin == null || !mounted) return;
    final again = await ask('Enter the new PIN again.');
    if (again == null || !mounted) return;
    if (pin != again) {
      showAppToast(context, 'The new PINs do not match', isError: true);
      return;
    }
    final saved = await savedOrToast(context,
        () => state.apiClient.changeOwnPin(oldPin: old, newPin: pin));
    if (saved && mounted) showAppToast(context, 'PIN changed');
  }

  Future<void> _logoutAll(AppState state) async {
    if (!state.enableLiveSync) return state.logout();
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Logout All'),
        content: const Text(
            'This device is logged out. Your other devices need the code of your authenticator app at their next login. '
            'A device that is logged in now stays logged in until then.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Logout All'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    if (await savedOrToast(context, state.apiClient.forgetOtherDevices)) {
      state.logout();
    }
  }

  Future<void> _createBackup(AppState state) async {
    setState(() => _backingUp = true);
    final saved = await savedOrToast(context, state.createBackupAdmin);
    if (saved && mounted) showAppToast(context, 'Backup created');
    // Also after an error: the server may have finished it after the wait was over
    await _loadBackups(state);
    if (mounted) setState(() => _backingUp = false);
  }

  Future<void> _pickAndSaveQr(AppState state) async {
    if (_uploadingQr) return;
    setState(() => _uploadingQr = true);
    try {
      final b64 = await pickQrImageBase64();
      if (!mounted) return;
      if (b64 == null || b64.isEmpty) {
        showAppToast(context, 'No QR photo selected');
        return;
      }
      final escpos = await buildEscPosQrRasterBase64(b64);
      if (!mounted) return;
      state.setRestaurantProfile(qrBase64: b64, qrEscPosBase64: escpos);
      showAppToast(context, 'Payment QR saved for bills');
    } finally {
      if (mounted) setState(() => _uploadingQr = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    if (!_loaded) {
      _loaded = true;
      _syncFromState(state);
      unawaited(_loadBackups(state));
      unawaited(_loadBackupSchedule(state));
    } else if (_location == _shownLocation &&
        state.restaurantLocation != _shownLocation) {
      _showLocation(state.restaurantLocation); // loaded after the page opened
    }
  }

  void _syncFromState(AppState state) {
    _nameCtrl.text = state.activeRestaurantName;
    _emailCtrl.text = state.restaurantEmail;
    _phoneCtrl.text = state.restaurantPhone;
    _addrCtrl.text = state.restaurantAddress;
    _gstinCtrl.text = state.restaurantGstin;
    _fssaiCtrl.text = state.restaurantFssai;
    _sgstCtrl.text = state.sgstPercent.toStringAsFixed(1);
    _cgstCtrl.text = state.cgstPercent.toStringAsFixed(1);
    _showLocation(state.restaurantLocation);
    _upiCtrl.text = state.merchantUpiId;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _addrCtrl.dispose();
    _gstinCtrl.dispose();
    _fssaiCtrl.dispose();
    _sgstCtrl.dispose();
    _cgstCtrl.dispose();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _upiCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAll(AppState state) async {
    final location = _location;
    var locationSaved = Future.value(true);
    if (location != _shownLocation) {
      final lat = double.tryParse(location.latitude);
      final lng = double.tryParse(location.longitude);
      if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
        showAppToast(
            context, 'Enter the latitude and longitude of the restaurant',
            isError: true);
        return;
      }
      locationSaved = state.saveRestaurantLocation(location);
    }
    state.setRestaurantProfile(
      name: _nameCtrl.text,
      address: _addrCtrl.text,
      phone: _phoneCtrl.text,
      gstin: _gstinCtrl.text,
      fssai: _fssaiCtrl.text,
      tagline: state.restaurantTagline,
      footer: state.restaurantFooter,
      upiId: _upiCtrl.text,
    );
    state.setRestaurantEmail(_emailCtrl.text.trim());
    final sgst = (double.tryParse(_sgstCtrl.text.trim()) ?? 0) / 100.0;
    final cgst = (double.tryParse(_cgstCtrl.text.trim()) ?? 0) / 100.0;
    state.setCgstSgst(cgst: cgst, sgst: sgst);
    unawaited(state.saveBillingSettingsLive());
    state.notifyAdminSettingsChanged();
    if (!await locationSaved) return; // the reason is already shown
    if (mounted) {
      setState(() => _shownLocation = location);
      showAppToast(context, 'Admin settings saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final totalPct = state.sgstPercent + state.cgstPercent;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Settings',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () {
                    setState(() => _syncFromState(state));
                    showAppToast(context, 'Reset unsaved edits');
                  },
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Reset'),
                ),
                FilledButton.icon(
                  style:
                      FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
                  onPressed: () => _saveAll(state),
                  icon: const Icon(Icons.save_outlined, size: 16),
                  label: const Text('Save Changes'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Outlet / Restaurant Details (Shown on Bills)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Restaurant Name',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _emailCtrl,
                decoration: const InputDecoration(
                  labelText: 'Email Address',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _phoneCtrl,
                decoration: const InputDecoration(
                  labelText: 'Phone Number',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _addrCtrl,
                decoration: const InputDecoration(
                  labelText: 'Address',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _upiCtrl,
                onChanged: (v) {
                  state.setRestaurantProfile(upiId: v);
                  setState(() {});
                },
                decoration: const InputDecoration(
                  labelText: 'Merchant UPI ID (Exact-Amount Bill QR)',
                  hintText: 'e.g., merchant@okicici',
                  helperText:
                      'Used on UPI payment & bills to generate QR with exact payable amount',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_upiCtrl.text.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    RealQrCodeWidget(
                      data: BillMath.buildUpiUri(
                        upiId: _upiCtrl.text.trim(),
                        merchantName: _nameCtrl.text.trim().isEmpty
                            ? state.activeRestaurantName
                            : _nameCtrl.text.trim(),
                        amount: 100,
                        billNumber: 'PREVIEW',
                      ),
                      size: 56,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Live UPI QR active for ${_upiCtrl.text.trim()} (prints exact payable amount on every bill & split)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF15803D),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFD1D5DB)),
                      ),
                      child: state.paymentQrBase64.trim().isNotEmpty
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(7),
                              child: Image.memory(
                                base64Decode(state.paymentQrBase64.trim()),
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => const Icon(
                                    Icons.qr_code_2,
                                    color: Colors.grey),
                              ),
                            )
                          : const Icon(Icons.qr_code_2, color: Colors.grey),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Stored Payment QR Photo',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 13)),
                          Text(
                            state.paymentQrBase64.trim().isNotEmpty
                                ? 'Fallback/static QR stored for bills'
                                : 'Optional: upload your QR photo if not using UPI ID',
                            style: const TextStyle(
                                fontSize: 11, color: Color(0xFF6B7280)),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _uploadingQr
                                    ? null
                                    : () => _pickAndSaveQr(state),
                                icon: _uploadingQr
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : const Icon(Icons.upload_outlined,
                                        size: 16),
                                label: Text(
                                    state.paymentQrBase64.trim().isNotEmpty
                                        ? 'Change QR'
                                        : 'Upload QR Photo'),
                              ),
                              if (state.paymentQrBase64.trim().isNotEmpty)
                                TextButton.icon(
                                  onPressed: () {
                                    state.setRestaurantProfile(
                                        qrBase64: '', qrEscPosBase64: '');
                                    showAppToast(
                                        context, 'Payment QR removed');
                                  },
                                  icon: const Icon(Icons.delete_outline,
                                      size: 16, color: Colors.red),
                                  label: const Text('Remove',
                                      style: TextStyle(color: Colors.red)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('🕒 Operating Hours',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800)),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: state.isDefaultOperatingHours
                          ? const Color(0xFFECFDF3)
                          : const Color(0xFFF5EFF3),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: state.isDefaultOperatingHours
                            ? const Color(0xFF86EFAC)
                            : const Color(0xFFE5D6E0),
                      ),
                    ),
                    child: Text(
                      state.isDefaultOperatingHours
                          ? 'Default for All'
                          : 'Admin Custom (All)',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: state.isDefaultOperatingHours
                            ? const Color(0xFF15803D)
                            : AppTheme.brandPlum,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Applied by default to all outlets and users. 1 full business day is counted only when the full operating hours window completes. Admin can edit these anytime.',
                style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: state.isOvernightOperatingHours
                      ? const Color(0xFFFAF5FF)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: state.isOvernightOperatingHours
                        ? const Color(0xFFE9D5FF)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.isOvernightOperatingHours
                          ? '🌙 1 Full Day Cycle: ${state.openingTime} today → ${state.closingTime} next day (${state.operatingDayDurationLabel})'
                          : '☀️ 1 Full Day Cycle: ${state.openingTime} → ${state.closingTime} (${state.operatingDayDurationLabel})',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: state.isOvernightOperatingHours
                            ? AppTheme.brandPlum
                            : const Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      state.isCurrentBusinessDayCompleted
                          ? '✓ Operating hours completed — counted as 1 full business day'
                          : '⏳ Day in progress — completes at ${state.closingTime}${state.isOvernightOperatingHours ? " (next day)" : ""}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: state.isCurrentBusinessDayCompleted
                            ? const Color(0xFF15803D)
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final p = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay(
                            hour: state.openingMinutes ~/ 60,
                            minute: state.openingMinutes % 60,
                          ),
                        );
                        if (p != null) {
                          final open =
                              '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}';
                          setState(() => state.setOperatingHours(open: open));
                          if (context.mounted) {
                            showAppToast(context,
                                'Operating hours updated for all outlets ($open – ${state.closingTime})');
                          }
                        }
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Opening Time',
                          border: OutlineInputBorder(),
                          isDense: true,
                          suffixIcon: Icon(Icons.access_time, size: 16),
                        ),
                        child: Text(state.openingTime),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final p = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay(
                            hour: state.closingMinutes ~/ 60,
                            minute: state.closingMinutes % 60,
                          ),
                        );
                        if (p != null) {
                          final close =
                              '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}';
                          setState(() => state.setOperatingHours(close: close));
                          if (context.mounted) {
                            showAppToast(context,
                                'Operating hours updated for all outlets (${state.openingTime} – $close)');
                          }
                        }
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Closing Time',
                          border: OutlineInputBorder(),
                          isDense: true,
                          suffixIcon: Icon(Icons.access_time, size: 16),
                        ),
                        child: Text(state.closingTime),
                      ),
                    ),
                  ),
                ],
              ),
              if (!state.isDefaultOperatingHours) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      setState(() => state.resetOperatingHoursToDefault());
                      showAppToast(context,
                          'Reset operating hours to default (09:00 – 23:00)');
                    },
                    icon: const Icon(Icons.restore, size: 16),
                    label: const Text('Reset Default (09:00 – 23:00)'),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('📋 Compliance Details',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              TextField(
                controller: _gstinCtrl,
                decoration: InputDecoration(
                  labelText: 'GSTIN Number',
                  hintText: 'e.g., 24BWMPD9043F1ZL',
                  helperText:
                      'Current: ${_gstinCtrl.text.trim().isEmpty ? "Not set" : _gstinCtrl.text.trim()}',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _fssaiCtrl,
                decoration: InputDecoration(
                  labelText: 'License / FSSAI Number',
                  hintText: 'e.g., 10719026001485',
                  helperText:
                      'Current: ${_fssaiCtrl.text.trim().isEmpty ? "Not set" : _fssaiCtrl.text.trim()}',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('🌍 Tax Configuration by Country',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Row(
                children: const [
                  Expanded(
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Country',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      child: Text('IN India (SGST/CGST)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Currency',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      child: Text('₹ INR (Indian Rupee)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _sgstCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'SGST (%)',
                        suffixText: '%',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _cgstCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'CGST (%)',
                        suffixText: '%',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        const Text('Total Tax',
                            style: TextStyle(fontSize: 10)),
                        Text('${totalPct.toStringAsFixed(2)}%',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 13)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('GST-Inclusive Pricing',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                subtitle: const Text(
                    'When enabled, menu prices include GST. Tax is extracted backwards on invoices.',
                    style: TextStyle(fontSize: 11)),
                value: state.gstInclusivePricing,
                onChanged: (v) {
                  setState(() => state.gstInclusivePricing = v ?? false);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('🔥 Service Charge Configuration',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Enable Service Charge',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  state.serviceChargeEnabled
                      ? 'Enabled: ${state.serviceChargePercent.toStringAsFixed(1)}% applied on orders'
                      : 'Disabled: Service charge will not be applied to orders',
                  style: const TextStyle(fontSize: 11.5),
                ),
                value: state.serviceChargeEnabled,
                onChanged: (v) =>
                    setState(() => state.serviceChargeEnabled = v ?? false),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _card(
          child: DropdownButtonFormField<String>(
            initialValue: state.timezone,
            decoration: const InputDecoration(
              labelText: '🌐 System Timezone',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(
                  value: 'Asia/Kolkata (IST)',
                  child: Text('Asia/Kolkata (IST)')),
              DropdownMenuItem(value: 'UTC', child: Text('UTC')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => state.timezone = v);
            },
          ),
        ),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('📍 Restaurant Location',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _shownLocation.restrict
                      ? const Color(0xFFFEF3C7)
                      : const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _shownLocation.restrict
                      ? '⚠️ Staff Location Restrictions: ENABLED'
                      : '✓ Staff Location Restrictions: DISABLED\nStaff can login from anywhere.',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _latCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Latitude',
                        hintText: '28.6139',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _lngCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Longitude',
                        hintText: '77.2090',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Geofence Radius: ${_radius.round()}m',
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              Slider(
                value: _radius.clamp(200, 2000),
                min: 200,
                max: 2000,
                divisions: 18,
                label: '${_radius.round()}m',
                onChanged: (v) => setState(() => _radius = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Restrict Staff to On-Site Only',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                value: _restrict,
                onChanged: (v) => setState(() => _restrict = v),
              ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB)),
                  onPressed: () => _saveAll(state),
                  icon: const Icon(Icons.check, size: 17),
                  label: const Text('Save Settings'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('🔔 Notifications & 🔒 Security',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Email order notifications'),
                value: state.notifyEmailOrders,
                onChanged: (v) =>
                    setState(() => state.notifyEmailOrders = v ?? true),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Low inventory alerts'),
                value: state.notifyLowInventory,
                onChanged: (v) =>
                    setState(() => state.notifyLowInventory = v ?? true),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Daily sales report'),
                value: state.notifyDailySales,
                onChanged: (v) =>
                    setState(() => state.notifyDailySales = v ?? true),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _changePin(state),
                      icon: const Icon(Icons.key, size: 16),
                      label: const Text('Change PIN'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626)),
                      onPressed: () => _logoutAll(state),
                      icon: const Icon(Icons.logout, size: 16),
                      label: const Text('Logout All'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const WhatsAppCard(),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('💾 Backup & Restore',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A)),
                    onPressed: _backingUp ? null : () => _createBackup(state),
                    icon: const Icon(Icons.backup_outlined, size: 16),
                    label: Text(
                        _backingUp ? 'Creating…' : 'Create Backup Now'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '📅 Backup Schedule\n$_backupSchedule',
                        style: const TextStyle(
                            fontSize: 11.5, color: Color(0xFF1E3A8A)),
                      ),
                    ),
                    if (_schedule != null)
                      TextButton(
                        onPressed: () async {
                          if (await showBackupSchedule(context, _schedule!)) {
                            await _loadBackupSchedule(state);
                          }
                        },
                        child: const Text('Change'),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text('Backups ($_backupsTotal)',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              if (_backups.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(_backupsNote,
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF6B7280))),
                )
              else
                for (final b in _backups)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.archive_outlined,
                        color: AppTheme.brandPlum),
                    title: Text(_backupText(b),
                        style: const TextStyle(fontSize: 12)),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: ExpansionTile(
            title: const Text('Hardware Printers, Server Sync & Payment QR',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            children: const [
              SizedBox(
                height: 620,
                child: SettingsScreen(embedded: true),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Widget _card({required Widget child}) {
  return Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: Color(0xFFE5E7EB)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: child,
    ),
  );
}

Future<String?> _promptExpenseReason(
  BuildContext context, {
  required String title,
  required String label,
  required String confirmLabel,
  required Color confirmColor,
}) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text(title,
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLines: 2,
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: confirmColor),
          onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          child: Text(confirmLabel),
        ),
      ],
    ),
  ).whenComplete(ctrl.dispose);
}

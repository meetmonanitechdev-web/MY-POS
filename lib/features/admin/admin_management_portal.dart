import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/data/mock_data.dart';
import '../../core/data/rbac_models.dart';
import '../../core/qr/qr_encoder.dart';
import '../../core/qr/table_qr_service.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/code_dialog.dart';
import 'admin_modules.dart';
import 'admin_screens.dart';
import 'bogo_offers_screen.dart';
import 'combos_page.dart';
import 'menu_management_screen.dart';

enum _AdminNavSection {
  dashboard('Dashboard', 'Management Dashboard', Icons.bar_chart_rounded),
  roles('Roles', 'Roles Management', Icons.sell_outlined),
  staff('Staff', 'Staff Management', Icons.people_outline),
  zones('Zone & Tables', 'Zone & Tables', Icons.grid_view_rounded),
  menu('Menu', 'Menu Management', Icons.restaurant_menu),
  combos('Combo Meals', 'Combo Meals', Icons.fastfood_outlined),
  reports('Reports', 'Reports', Icons.assessment_outlined),
  banquet('Banquet', 'Banquet Management', Icons.celebration_outlined),
  bogo('BOGO Offers', 'BOGO Offers', Icons.card_giftcard),
  settings('Settings & 2FA', 'Admin Settings & 2FA', Icons.settings_outlined);

  const _AdminNavSection(this.navLabel, this.pageTitle, this.icon);
  final String navLabel;
  final String pageTitle;
  final IconData icon;
}

/// Completely separate Admin Management Portal with its own sidebar,
/// top bar (`POS Dashboard` exit button), Management Dashboard, Roles, Staff, and Settings.
class AdminManagementPortal extends StatefulWidget {
  const AdminManagementPortal({super.key});

  @override
  State<AdminManagementPortal> createState() => _AdminManagementPortalState();
}

class _AdminManagementPortalState extends State<AdminManagementPortal> {
  _AdminNavSection _section = _AdminNavSection.dashboard;

  Widget _buildSidebar(AppState state, {required bool isDrawer}) {
    final initials = state.currentUserName
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();

    return Container(
      width: 240,
      color: Colors.white,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Image.asset(
                        'assets/images/logo.png',
                        height: 24,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                children: _AdminNavSection.values.map((s) {
                  final active = _section == s;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Material(
                      color: active ? const Color(0xFF1D4ED8) : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          setState(() => _section = s);
                          if (isDrawer) Navigator.of(context).pop();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 11),
                          child: Row(
                            children: [
                              Icon(
                                s.icon,
                                size: 19,
                                color: active
                                    ? Colors.white
                                    : const Color(0xFF4B5563),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  s.navLabel,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: active
                                        ? Colors.white
                                        : const Color(0xFF1F2937),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: const BoxDecoration(
                color: Color(0xFFF9FAFB),
                border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: const Color(0xFFEDE9FE),
                    child: Text(
                      initials.isEmpty ? 'AD' : initials,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.brandPlum,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          state.currentUserName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          state.currentUserRole,
                          style: const TextStyle(
                              fontSize: 11, color: Color(0xFF6B7280)),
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
    );
  }

  Widget _buildBody(AppState state) {
    return switch (_section) {
      _AdminNavSection.dashboard => _ManagementDashboardView(state: state),
      _AdminNavSection.roles => PortalRolesManagementView(state: state),
      _AdminNavSection.staff => PortalStaffManagementView(state: state),
      _AdminNavSection.zones => PortalZonesTablesView(state: state),
      _AdminNavSection.menu => const MenuManagementScreen(),
      _AdminNavSection.combos => const CombosPage(),
      _AdminNavSection.reports => const ReportsScreen(),
      _AdminNavSection.banquet => const BanquetManagementScreen(),
      _AdminNavSection.bogo => const BogoOffersScreen(),
      _AdminNavSection.settings => const SettingsScreen(embedded: true),
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 820;

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      drawer: isWide ? null : Drawer(child: _buildSidebar(state, isDrawer: true)),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: isWide ? 16 : 4,
        title: Row(
          children: [
            Icon(_section.icon, size: 20, color: const Color(0xFF1F2937)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _section.pageTitle,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 16.5, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF047857),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 34),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.point_of_sale, size: 15),
              label: const Text('POS Dashboard',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
      body: Row(
        children: [
          if (isWide)
            Container(
              decoration: const BoxDecoration(
                border: Border(right: BorderSide(color: Color(0xFFE5E7EB))),
              ),
              child: _buildSidebar(state, isDrawer: false),
            ),
          Expanded(child: _buildBody(state)),
        ],
      ),
    );
  }
}

/// Management Dashboard matching the uploaded Web Management Dashboard screenshot.
class _ManagementDashboardView extends StatelessWidget {
  const _ManagementDashboardView({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final orders = state.filteredDashboardOrders;
    final nonCancelled = orders.where((o) => !o.isCancelled).toList();
    final totalRevenue =
        nonCancelled.fold<double>(0, (s, o) => s + o.total);
    final totalDiscount =
        nonCancelled.fold<double>(0, (s, o) => s + o.discount);
    final totalTax = nonCancelled.fold<double>(0, (s, o) => s + o.tax);
    final dineIn = nonCancelled
        .where((o) => o.orderType == OrderType.dineIn)
        .fold<double>(0, (s, o) => s + o.total);
    final pickup = nonCancelled
        .where((o) => o.orderType == OrderType.pickup)
        .fold<double>(0, (s, o) => s + o.total);
    final delivery = nonCancelled
        .where((o) => o.orderType == OrderType.delivery)
        .fold<double>(0, (s, o) => s + o.total);
    final cancelledCount = orders.where((o) => o.isCancelled).length;
    final compCount = nonCancelled.where((o) => o.isComplimentary).length;
    final dueOrders =
        nonCancelled.where((o) => o.statusLabel.toLowerCase() != 'paid').toList();
    final dueAmt = dueOrders.fold<double>(0, (s, o) => s + o.total);
    final floor = state.floorStats;
    final occupied = floor.totalTables - floor.availableTables;
    final occRate = floor.totalTables > 0
        ? ((occupied / floor.totalTables) * 100).round()
        : 0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'Welcome back, ${state.currentUserName}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  onPressed: state.toggleHideRevenue,
                  icon: Icon(
                    state.hideRevenue
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 20,
                  ),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: Text(
                state.selectedDateFilter,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1D4ED8)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF3C7),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Text(
            'Floor Status • Real-time table management & occupancy tracking',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF92400E)),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _MgmtMiniCard(
              title: 'Available Tables',
              value: '${floor.availableTables}/${floor.totalTables}',
              bg: const Color(0xFFD1FAE5),
              accent: const Color(0xFF065F46),
            ),
            _MgmtMiniCard(
              title: 'Bill Requested',
              value: '${floor.billRequested}',
              bg: const Color(0xFFDBEAFE),
              accent: const Color(0xFF1E40AF),
            ),
            _MgmtMiniCard(
              title: 'Occupied Tables',
              value: '$occupied',
              bg: const Color(0xFFEDE9FE),
              accent: const Color(0xFF5B21B6),
            ),
            _MgmtMiniCard(
              title: 'Occupancy Rate',
              value: '$occRate%',
              bg: const Color(0xFFE0F2FE),
              accent: const Color(0xFF0369A1),
            ),
            _MgmtMiniCard(
              title: 'Hold Table',
              value: '${state.heldCartOrders.length}',
              bg: const Color(0xFFF3E8FF),
              accent: const Color(0xFF6B21A8),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _MgmtMetricCard(
              title: 'Total Revenue',
              value: state.formatCurrency(totalRevenue),
              bg: const Color(0xFFECFDF5),
              accent: const Color(0xFF047857),
              icon: Icons.attach_money,
            ),
            _MgmtMetricCard(
              title: 'Total Orders',
              value: '${nonCancelled.length}',
              bg: const Color(0xFFEFF6FF),
              accent: const Color(0xFF1D4ED8),
              icon: Icons.shopping_cart_outlined,
            ),
            _MgmtMetricCard(
              title: 'Dine-In',
              value: state.formatCurrency(dineIn),
              bg: const Color(0xFFF5F3FF),
              accent: const Color(0xFF6D28D9),
              icon: Icons.restaurant,
            ),
            _MgmtMetricCard(
              title: 'Pickup',
              value: state.formatCurrency(pickup),
              bg: const Color(0xFFF0FDFA),
              accent: const Color(0xFF0F766E),
              icon: Icons.shopping_bag_outlined,
            ),
            _MgmtMetricCard(
              title: 'Delivery',
              value: state.formatCurrency(delivery),
              bg: const Color(0xFFECFDF5),
              accent: const Color(0xFF059669),
              icon: Icons.local_shipping_outlined,
            ),
            _MgmtMetricCard(
              title: 'Total Discount',
              value: state.formatCurrency(totalDiscount),
              bg: const Color(0xFFFDF2F8),
              accent: const Color(0xFFBE185D),
              icon: Icons.local_offer_outlined,
            ),
            _MgmtMetricCard(
              title: 'Complimentary',
              value: '$compCount',
              bg: const Color(0xFFFEF2F2),
              accent: const Color(0xFFB91C1C),
              icon: Icons.card_giftcard,
            ),
            _MgmtMetricCard(
              title: 'Cancelled Orders',
              value: '$cancelledCount',
              bg: const Color(0xFFF3F4F6),
              accent: const Color(0xFF374151),
              icon: Icons.cancel_outlined,
            ),
            _MgmtMetricCard(
              title: 'Due Orders',
              value: state.formatCurrency(dueAmt),
              bg: const Color(0xFFFFFBEB),
              accent: const Color(0xFFB45309),
              icon: Icons.hourglass_bottom,
            ),
            _MgmtMetricCard(
              title: 'Total Tax',
              value: state.formatCurrency(totalTax),
              bg: const Color(0xFFEEF2FF),
              accent: const Color(0xFF4338CA),
              icon: Icons.receipt_long_outlined,
            ),
          ],
        ),
      ],
    );
  }
}

class _MgmtMiniCard extends StatelessWidget {
  const _MgmtMiniCard({
    required this.title,
    required this.value,
    required this.bg,
    required this.accent,
  });
  final String title;
  final String value;
  final Color bg;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 145,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: accent)),
          const SizedBox(height: 6),
          Text(value,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w900, color: accent)),
        ],
      ),
    );
  }
}

class _MgmtMetricCard extends StatelessWidget {
  const _MgmtMetricCard({
    required this.title,
    required this.value,
    required this.bg,
    required this.accent,
    required this.icon,
  });
  final String title;
  final String value;
  final Color bg;
  final Color accent;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 165,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withAlpha(45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accent)),
              ),
              Icon(icon, size: 17, color: accent),
            ],
          ),
          const SizedBox(height: 8),
          Text(value,
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w900, color: accent)),
        ],
      ),
    );
  }
}

/// Roles Management View matching Screenshots 1–7 (KPIs, search, Create New Role with categorized permissions).
class PortalRolesManagementView extends StatefulWidget {
  const PortalRolesManagementView({super.key, required this.state});
  final AppState state;

  @override
  State<PortalRolesManagementView> createState() =>
      _PortalRolesManagementViewState();
}

class _PortalRolesManagementViewState
    extends State<PortalRolesManagementView> {
  String _search = '';
  PosRole? _editingRole;
  String _templateId = 'blank';
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  Set<AppPermission> _selected = {};
  List<PosRole> _templates = const [];

  @override
  void initState() {
    super.initState();
    if (!widget.state.enableLiveSync) return;
    // Without them a new role can still start blank or from another role
    widget.state.apiClient.fetchRoleTemplates().then((t) {
      if (mounted) setState(() => _templates = t);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _openCreateOrEdit(PosRole? role) {
    setState(() {
      if (role == null) {
        _editingRole = PosRole(
          id: 'role_${DateTime.now().millisecondsSinceEpoch}',
          name: '',
          description: '',
          permissions: const {},
        );
        _templateId = 'blank';
        _nameCtrl.text = '';
        _descCtrl.text = '';
        _selected = {};
      } else {
        _editingRole = role;
        _templateId = role.id;
        _nameCtrl.text = role.name;
        _descCtrl.text = role.description;
        _selected = role.permissions.toSet();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    if (_editingRole != null) {
      const categoryOrder = [
        'Order Management',
        'Payments',
        'Bill Management',
        'Discounts',
        'Reports',
        'Menu Management',
        'Inventory',
        'Expenses',
        'Staff Management',
        'Settings',
        'Audit',
        'Admin',
      ];
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _editingRole = null),
              icon: const Icon(Icons.arrow_back, size: 16),
              label: const Text('Back to List'),
            ),
          ),
          Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _editingRole!.name.isEmpty
                        ? '+ Create New Role'
                        : 'Edit Role • ${_editingRole!.name}',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _templateId,
                    decoration: const InputDecoration(
                      labelText: 'Start from',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                          value: 'blank', child: Text('Blank')),
                      for (final t in _templates)
                        DropdownMenuItem(
                            value: 'template ${t.name}',
                            child: Text('${t.name} (ready-made)')),
                      ...state.roles.map((r) => DropdownMenuItem(
                          value: r.id, child: Text('Copy from ${r.name}'))),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        _templateId = v;
                        if (v == 'blank') {
                          _selected = {};
                        } else if (v.startsWith('template ')) {
                          final t = _templates
                              .firstWhere((t) => 'template ${t.name}' == v);
                          _selected = t.permissions.toSet();
                          if (_nameCtrl.text.trim().isEmpty) {
                            _nameCtrl.text = t.name;
                            _descCtrl.text = t.description;
                          }
                        } else {
                          final src = state.roles.firstWhere((r) => r.id == v);
                          _selected = src.permissions.toSet();
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Role Name *',
                      hintText: 'e.g., Senior Waiter, Kitchen Supervisor',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      hintText: 'What is this role responsible for?',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Assign Permissions',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  for (final cat in categoryOrder) ...[
                    Builder(builder: (_) {
                      final catPerms = AppPermission.values
                          .where((p) => p.category == cat)
                          .toList();
                      final selCount =
                          catPerms.where((p) => _selected.contains(p)).length;
                      final allSelected = selCount == catPerms.length;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: const BorderSide(color: Color(0xFFE5E7EB)),
                        ),
                        child: Column(
                          children: [
                            CheckboxListTile(
                              value: allSelected,
                              activeColor: AppTheme.brandPlum,
                              title: Text(
                                cat,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 13.5),
                              ),
                              secondary: Text(
                                '$selCount / ${catPerms.length} selected',
                                style: const TextStyle(
                                    fontSize: 11.5, color: Color(0xFF6B7280)),
                              ),
                              onChanged: (v) {
                                setState(() {
                                  if (v == true) {
                                    _selected.addAll(catPerms);
                                  } else {
                                    _selected.removeAll(catPerms);
                                  }
                                });
                              },
                            ),
                            const Divider(height: 1),
                            for (final p in catPerms)
                              CheckboxListTile(
                                dense: true,
                                value: _selected.contains(p),
                                activeColor: AppTheme.brandPlum,
                                title: Text(p.label,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12.5)),
                                subtitle: Text(p.description,
                                    style: const TextStyle(fontSize: 11)),
                                onChanged: (v) {
                                  setState(() {
                                    if (v == true) {
                                      _selected.add(p);
                                    } else {
                                      _selected.remove(p);
                                    }
                                  });
                                },
                              ),
                          ],
                        ),
                      );
                    }),
                  ],
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${_selected.length} ${_selected.length == 1 ? 'permission' : 'permissions'} selected',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEFCE8),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: const Text(
                      'Important: Permissions take effect on staff member\'s next request. Active sessions keep their current permissions until refresh.',
                      style: TextStyle(fontSize: 11.5, color: Color(0xFF92400E)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.brandPlum,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: () {
                            final name = _nameCtrl.text.trim();
                            if (name.isEmpty) {
                              showAppToast(context, 'Enter a role name');
                              return;
                            }
                            state.upsertRole(_editingRole!.copyWith(
                              name: name,
                              description: _descCtrl.text.trim(),
                              permissions: _selected,
                            ));
                            setState(() => _editingRole = null);
                            showAppToast(context, 'Role "$name" saved');
                          },
                          child: Text(
                              _editingRole!.name.isEmpty ? 'Create Role' : 'Save Role'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14)),
                          onPressed: () => setState(() => _editingRole = null),
                          child: const Text('Cancel'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final filtered = state.roles.where((r) {
      if (_search.trim().isEmpty) return true;
      final q = _search.toLowerCase();
      return r.name.toLowerCase().contains(q) ||
          r.description.toLowerCase().contains(q);
    }).toList();
    final emptyRoles = state.roles.where((r) => r.permissions.isEmpty).length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 540;
            final kpiRow = Row(
              children: [
                Expanded(
                  child: _MgmtMiniCard(
                    title: 'Total Roles',
                    value: '${state.roles.length}',
                    bg: Colors.white,
                    accent: const Color(0xFF111827),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MgmtMiniCard(
                    title: 'Roles without permissions',
                    value: '$emptyRoles',
                    bg: Colors.white,
                    accent: const Color(0xFF111827),
                  ),
                ),
              ],
            );
            final createBtn = FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.brandPlum,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
              onPressed: () => _openCreateOrEdit(null),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Create Role'),
            );
            if (isNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  kpiRow,
                  const SizedBox(height: 10),
                  createBtn,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: kpiRow),
                const SizedBox(width: 12),
                createBtn,
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: InputDecoration(
            hintText: 'Search by role name or description...',
            prefixIcon: const Icon(Icons.search, size: 18),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _search = v),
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
            'Make the roles your restaurant needs and tick what each one may do. Staff can do exactly what is ticked on their role. Only Owner is built in and always has full access.',
            style: TextStyle(fontSize: 12, color: Color(0xFF1E40AF)),
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 960
                ? 3
                : (constraints.maxWidth >= 560 ? 2 : 1);
            const spacing = 12.0;
            final cardW =
                (constraints.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: filtered.map((role) {
                final isOwner = role.id == 'role_admin';
                return SizedBox(
                  width: cardW,
                  child: Card(
                    margin: EdgeInsets.zero,
                    color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(role.name,
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w800)),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDBEAFE),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              isOwner
                                  ? 'Full access'
                                  : '${role.permissions.length} perms',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1D4ED8),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        role.description,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF4B5563)),
                      ),
                      const SizedBox(height: 8),
                      if (isOwner)
                        const Text(
                          'Built in, cannot be changed',
                          style: TextStyle(
                              fontSize: 11,
                              fontStyle: FontStyle.italic,
                              color: Color(0xFF6B7280)),
                        )
                      else
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: () => _openCreateOrEdit(role),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('Edit'),
                            ),
                            if (!role.isSystem)
                              TextButton.icon(
                                onPressed: () {
                                  state.deleteRole(role.id);
                                  showAppToast(
                                      context, 'Deleted "${role.name}"');
                                },
                                icon: const Icon(Icons.delete_outline,
                                    size: 16, color: Colors.red),
                                label: const Text('Delete',
                                    style: TextStyle(color: Colors.red)),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
          },
        ),
      ],
    );
  }
}

/// Staff Management View matching Screenshots 8, 10, 11.
class PortalStaffManagementView extends StatefulWidget {
  const PortalStaffManagementView({super.key, required this.state});
  final AppState state;

  @override
  State<PortalStaffManagementView> createState() =>
      _PortalStaffManagementViewState();
}

class _PortalStaffManagementViewState
    extends State<PortalStaffManagementView> {
  int _tab = 0; // 0: Active & Invited, 1: Disabled, 2: Removed
  String _search = '';
  bool _creating = false;
  PosStaffUser? _editing;

  final _firstCtrl = TextEditingController();
  final _lastCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _joiningCtrl = TextEditingController();
  final _salaryCtrl = TextEditingController();
  final _sectionCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  String _roleId = 'role_user';
  bool _geofence = false;
  bool _shiftRestrictions = false;
  bool _allowAllTables = true;
  String _shiftStart = '08:00';
  String _shiftEnd = '16:00';
  static const _weekDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final Set<String> _allowedDays = {..._weekDays};
  final Set<int> _selectedTableIds = <int>{};

  @override
  void dispose() {
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _phoneCtrl.dispose();
    _joiningCtrl.dispose();
    _salaryCtrl.dispose();
    _sectionCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _openForm(PosStaffUser? user) async {
    Map<String, dynamic>? limits;
    if (user != null) {
      // Without them the form would show, and save, "no limits"
      final loaded = await savedOrToast(context,
          () async => limits = await widget.state.fetchStaffLimits(user));
      if (!loaded || !mounted) return;
    }
    setState(() {
      _shiftStart = '08:00';
      _shiftEnd = '16:00';
      _allowedDays.addAll(_weekDays);
      _selectedTableIds.clear();
      _creating = true;
      _editing = user;
      if (user == null) {
        _firstCtrl.text = '';
        _lastCtrl.text = '';
        _phoneCtrl.text = '';
        _joiningCtrl.text = '';
        _salaryCtrl.text = '';
        _sectionCtrl.text = '';
        _pinCtrl.text = '';
        _roleId = widget.state.roles.last.id;
        _geofence = false;
        _shiftRestrictions = false;
        _allowAllTables = true;
      } else {
        final parts = user.name.split(' ');
        _firstCtrl.text = parts.first;
        _lastCtrl.text = parts.length > 1 ? parts.sublist(1).join(' ') : '';
        _phoneCtrl.text = user.phone;
        _joiningCtrl.text = user.joiningDate;
        _salaryCtrl.text = user.salary > 0 ? user.salary.toStringAsFixed(0) : '';
        _sectionCtrl.text = user.assignedSection;
        _pinCtrl.text = user.pin;
        _roleId = user.roleId;
        _geofence = user.geofenceLogin;
        _shiftRestrictions = user.shiftRestrictions;
        _allowAllTables = user.allowAllTables;
        if (limits != null) _useLimits(limits!);
      }
    });
  }

  Future<void> _remove(PosStaffUser u) async {
    final state = widget.state;
    // Only a warning: when it cannot be loaded the question is still asked
    final open = await state.fetchOpenSalary(u).then((o) => o,
        onError: (_) => null);
    if (!mounted) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${u.name}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
                'They can no longer log in. Their records are kept, and "Enable" under Removed brings them back.'),
            if (open != null && (open.slipMissing || open.advance > 0)) ...[
              const SizedBox(height: 12),
              Text(
                [
                  'Salary still open',
                  if (open.slipMissing)
                    'The salary slip of ${open.month} is not made yet.',
                  if (open.advance > 0)
                    'Advance not yet taken off a salary: ₹${open.advance.toStringAsFixed(0)}',
                ].join('\n'),
                style: const TextStyle(
                    color: Color(0xFFB91C1C), fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure == true) await state.upsertStaffUser(u.copyWith(isRemoved: true));
  }

  void _useLimits(Map<String, dynamic> l) {
    bool on(String key) => l[key] == true || intOrNull(l[key]) == 1;
    // The server has 08:00:00, the form 08:00
    String time(String key, String otherwise) {
      final v = '${l[key] ?? ''}';
      return v.length >= 5 ? v.substring(0, 5) : otherwise;
    }

    _geofence = on('require_location_restriction');
    _shiftRestrictions = on('shift_enabled');
    _shiftStart = time('shift_start_time', _shiftStart);
    _shiftEnd = time('shift_end_time', _shiftEnd);
    final days = '${l['shift_days'] ?? ''}'.split(',').map((d) => d.trim());
    if (_weekDays.any(days.contains)) _allowedDays.retainAll(days);
    final tables = l['assigned_tables'];
    final ids = tables is String && tables.isNotEmpty ? jsonDecode(tables) : tables;
    if (ids is List) _selectedTableIds.addAll(ids.map(intOrNull).nonNulls);
    _allowAllTables = _selectedTableIds.isEmpty;
  }

  Map<String, dynamic> get _limits => {
        'requireLocationRestriction': _geofence,
        'shiftEnabled': _shiftRestrictions,
        'shiftStartTime': _shiftRestrictions ? _shiftStart : null,
        'shiftEndTime': _shiftRestrictions ? _shiftEnd : null,
        'shiftDays': _shiftRestrictions
            ? _weekDays.where(_allowedDays.contains).join(',')
            : null,
        // For the server an empty list is every table
        'assignedTableIds':
            _allowAllTables ? const <int>[] : _selectedTableIds.toList(),
      };

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    if (_creating) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _creating = false),
              icon: const Icon(Icons.arrow_back, size: 16),
              label: const Text('Back to List'),
            ),
          ),
          Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _editing == null ? '+ Create New Staff' : '✏️ Edit Staff',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _firstCtrl,
                          decoration: const InputDecoration(
                            labelText: 'First Name *',
                            hintText: 'John',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _lastCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Last Name',
                            hintText: 'Doe',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Builder(builder: (context) {
                    final digits =
                        _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
                    final validPhone = digits.length == 10;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  TextField(
                                    controller: _phoneCtrl,
                                    keyboardType: TextInputType.phone,
                                    maxLength: 10,
                                    onChanged: (_) => setState(() {}),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(10),
                                    ],
                                    decoration: InputDecoration(
                                      labelText: 'Phone Number *',
                                      hintText: '8128010202',
                                      counterText: '',
                                      isDense: true,
                                      suffixIcon: validPhone
                                          ? const Icon(Icons.check_box,
                                              color: Color(0xFF16A34A),
                                              size: 20)
                                          : null,
                                      enabledBorder: OutlineInputBorder(
                                        borderSide: BorderSide(
                                          color: validPhone
                                              ? const Color(0xFF16A34A)
                                              : const Color(0xFFD1D5DB),
                                          width: validPhone ? 1.5 : 1,
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderSide: BorderSide(
                                          color: validPhone
                                              ? const Color(0xFF16A34A)
                                              : AppTheme.brandPlum,
                                          width: 1.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (validPhone)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(
                                        '✓ Valid Indian phone number\nStored as: +91$digits',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF15803D),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  TextField(
                                    controller: _joiningCtrl,
                                    readOnly: true,
                                    onTap: () async {
                                      final picked = await showDatePicker(
                                        context: context,
                                        initialDate: DateTime.now(),
                                        firstDate: DateTime(2015),
                                        lastDate: DateTime(2035),
                                      );
                                      if (picked != null) {
                                        final d = picked.day
                                            .toString()
                                            .padLeft(2, '0');
                                        final m = picked.month
                                            .toString()
                                            .padLeft(2, '0');
                                        setState(() {
                                          _joiningCtrl.text =
                                              '$d-$m-${picked.year}';
                                        });
                                      }
                                    },
                                    decoration: const InputDecoration(
                                      labelText: 'Joining Date',
                                      hintText: 'dd-mm-yyyy',
                                      suffixIcon: Icon(
                                          Icons.calendar_today_outlined,
                                          size: 18),
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.only(top: 4),
                                    child: Text(
                                      'Onboarding date (optional)',
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          color: Color(0xFF6B7280)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  }),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DropdownButtonFormField<String>(
                              initialValue:
                                  state.roles.any((r) => r.id == _roleId)
                                      ? _roleId
                                      : state.roles.first.id,
                              decoration: const InputDecoration(
                                labelText: 'Role *',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: state.roles
                                  .map((r) => DropdownMenuItem(
                                      value: r.id, child: Text(r.name)))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _roleId = v);
                              },
                            ),
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Total: ${state.roles.length} role(s)',
                                style: const TextStyle(
                                    fontSize: 10.5, color: Color(0xFF6B7280)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _salaryCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Salary',
                                prefixText: '₹ ',
                                hintText: '2000.00',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Text(
                                'Enter staff salary amount (optional)',
                                style: TextStyle(
                                    fontSize: 10.5, color: Color(0xFF6B7280)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _sectionCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Assigned Section',
                            hintText: 'e.g., Floor, Counter, Kitchen',
                            helperText: 'Work area assignment',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _pinCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 4,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(4),
                          ],
                          decoration: const InputDecoration(
                            labelText: '4-Digit PIN *',
                            helperText: 'Login PIN',
                            counterText: '',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: CheckboxListTile(
                      value: _geofence,
                      controlAffinity: ListTileControlAffinity.leading,
                      onChanged: (v) => setState(() => _geofence = v == true),
                      title: const Text('Geofence Login',
                          style: TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w700)),
                      subtitle: Text(
                          'Restrict to ${state.restaurantLocation.radius.round()}m radius',
                          style: const TextStyle(fontSize: 11.5)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _shiftRestrictions,
                          onChanged: (v) =>
                              setState(() => _shiftRestrictions = v == true),
                          title: const Text('⏰ Enable Shift Restrictions',
                              style: TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w700)),
                        ),
                        if (_shiftRestrictions)
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Shift Preset',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700)),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ChoiceChip(
                                        label: const Text(
                                            '☀️ Morning (08:00-16:00)',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 11.5)),
                                        selected: _shiftStart == '08:00' &&
                                            _shiftEnd == '16:00',
                                        selectedColor: AppTheme.brandPlum,
                                        labelStyle: TextStyle(
                                          color: (_shiftStart == '08:00' &&
                                                  _shiftEnd == '16:00')
                                              ? Colors.white
                                              : const Color(0xFF1F2937),
                                          fontWeight: FontWeight.w600,
                                        ),
                                        onSelected: (_) => setState(() {
                                          _shiftStart = '08:00';
                                          _shiftEnd = '16:00';
                                        }),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: ChoiceChip(
                                        label: const Text(
                                            '🌙 Evening (16:00-23:59)',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 11.5)),
                                        selected: _shiftStart == '16:00' &&
                                            _shiftEnd == '23:59',
                                        selectedColor: AppTheme.brandPlum,
                                        labelStyle: TextStyle(
                                          color: (_shiftStart == '16:00' &&
                                                  _shiftEnd == '23:59')
                                              ? Colors.white
                                              : const Color(0xFF1F2937),
                                          fontWeight: FontWeight.w600,
                                        ),
                                        onSelected: (_) => setState(() {
                                          _shiftStart = '16:00';
                                          _shiftEnd = '23:59';
                                        }),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: InkWell(
                                        onTap: () async {
                                          final picked = await showTimePicker(
                                            context: context,
                                            initialTime: const TimeOfDay(
                                                hour: 8, minute: 0),
                                          );
                                          if (picked != null) {
                                            setState(() {
                                              _shiftStart =
                                                  '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                                            });
                                          }
                                        },
                                        child: InputDecorator(
                                          decoration: const InputDecoration(
                                            labelText: 'Start Time',
                                            filled: true,
                                            fillColor: Colors.white,
                                            border: OutlineInputBorder(),
                                            isDense: true,
                                            suffixIcon: Icon(
                                                Icons.access_time,
                                                size: 16),
                                          ),
                                          child: Text(_shiftStart),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: InkWell(
                                        onTap: () async {
                                          final picked = await showTimePicker(
                                            context: context,
                                            initialTime: const TimeOfDay(
                                                hour: 16, minute: 0),
                                          );
                                          if (picked != null) {
                                            setState(() {
                                              _shiftEnd =
                                                  '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                                            });
                                          }
                                        },
                                        child: InputDecorator(
                                          decoration: const InputDecoration(
                                            labelText: 'End Time',
                                            filled: true,
                                            fillColor: Colors.white,
                                            border: OutlineInputBorder(),
                                            isDense: true,
                                            suffixIcon: Icon(
                                                Icons.access_time,
                                                size: 16),
                                          ),
                                          child: Text(_shiftEnd),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                const Text('Allowed Days',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700)),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 4,
                                  children: [
                                    'Mon',
                                    'Tue',
                                    'Wed',
                                    'Thu',
                                    'Fri',
                                    'Sat',
                                    'Sun',
                                  ].map((d) {
                                    final checked = _allowedDays.contains(d);
                                    return FilterChip(
                                      label: Text(d,
                                          style:
                                              const TextStyle(fontSize: 11.5)),
                                      selected: checked,
                                      onSelected: (sel) => setState(() {
                                        if (sel) {
                                          _allowedDays.add(d);
                                        } else {
                                          _allowedDays.remove(d);
                                        }
                                      }),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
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
                            const Expanded(
                              child: Text('👥 Table Assignments',
                                  style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700)),
                            ),
                            Checkbox(
                              value: _allowAllTables,
                              onChanged: (v) =>
                                  setState(() => _allowAllTables = v ?? true),
                            ),
                            const Text('Allow all tables',
                                style: TextStyle(fontSize: 12.5)),
                          ],
                        ),
                        if (_allowAllTables)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDCFCE7),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              '✓ Staff can take orders from all tables',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF15803D),
                              ),
                            ),
                          )
                        else
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: state.tables.map((t) {
                              final sel = _selectedTableIds.contains(t.id);
                              return FilterChip(
                                label: Text(t.shortName,
                                    style: const TextStyle(fontSize: 11.5)),
                                selected: sel,
                                onSelected: (v) => setState(() {
                                  if (v) {
                                    _selectedTableIds.add(t.id);
                                  } else {
                                    _selectedTableIds.remove(t.id);
                                  }
                                }),
                              );
                            }).toList(),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.brandPlum,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: () async {
                            final fullName =
                                '${_firstCtrl.text.trim()} ${_lastCtrl.text.trim()}'
                                    .trim();
                            final phone =
                                _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
                            final pin = _pinCtrl.text.trim();
                            // On the server the staff member chooses the PIN
                            final live = state.enableLiveSync;
                            if (fullName.isEmpty ||
                                phone.length != 10 ||
                                (!live && pin.length != 4)) {
                              showAppToast(
                                  context,
                                  live
                                      ? 'Enter Name & 10-digit Phone'
                                      : 'Enter Name, 10-digit Phone & 4-digit PIN');
                              return;
                            }
                            final wrongLimit = _shiftRestrictions &&
                                    _allowedDays.isEmpty
                                ? 'Choose at least one day of the shift'
                                : _shiftRestrictions &&
                                        _shiftStart.compareTo(_shiftEnd) >= 0
                                    ? 'The shift must end later than it starts'
                                    : !_allowAllTables &&
                                            _selectedTableIds.isEmpty
                                        ? 'Choose at least one table, or "Allow all tables"'
                                        : null;
                            if (wrongLimit != null) {
                              showAppToast(context, wrongLimit, isError: true);
                              return;
                            }
                            final user = (_editing ??
                                    PosStaffUser(
                                      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
                                      name: fullName,
                                      phone: phone,
                                      roleId: _roleId,
                                      pin: pin,
                                    ))
                                .copyWith(
                              name: fullName,
                              phone: phone,
                              roleId: _roleId,
                              pin: pin,
                              joiningDate: _joiningCtrl.text.trim(),
                              salary:
                                  double.tryParse(_salaryCtrl.text.trim()) ?? 0,
                              assignedSection: _sectionCtrl.text.trim(),
                              geofenceLogin: _geofence,
                              shiftRestrictions: _shiftRestrictions,
                              allowAllTables: _allowAllTables,
                            );
                            setState(() => _creating = false);
                            final result = await state.upsertStaffUser(user,
                                limits: _limits);
                            if (!context.mounted || !result.saved) return;
                            if (result.setupCode.isNotEmpty) {
                              await showStaffSetupCode(
                                  context, fullName, result.setupCode);
                              return;
                            }
                            showAppToast(context, 'Staff "$fullName" saved');
                          },
                          icon: const Icon(Icons.check, size: 17),
                          label: Text(_editing == null
                              ? 'Create Staff'
                              : 'Update Staff'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 14)),
                          onPressed: () => setState(() => _creating = false),
                          icon: const Icon(Icons.close, size: 17),
                          label: const Text('Cancel'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final activeList =
        state.staffUsers.where((u) => (u.isActive || u.isInvited) && !u.isRemoved).toList();
    final disabledList =
        state.staffUsers.where((u) => !u.isActive && !u.isInvited && !u.isRemoved).toList();
    final removedList = state.staffUsers.where((u) => u.isRemoved).toList();
    final shown = (switch (_tab) {
      1 => disabledList,
      2 => removedList,
      _ => activeList,
    })
        .where((u) {
      if (_search.trim().isEmpty) return true;
      final q = _search.toLowerCase();
      return u.name.toLowerCase().contains(q) || u.phone.contains(q);
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: _MgmtMiniCard(
                title: 'Total Staff',
                value: '${state.staffUsers.length}',
                bg: Colors.white,
                accent: const Color(0xFF111827),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MgmtMiniCard(
                title: 'Active',
                value: '${activeList.length}',
                bg: Colors.white,
                accent: const Color(0xFF15803D),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MgmtMiniCard(
                title: 'Disabled',
                value: '${disabledList.length}',
                bg: Colors.white,
                accent: const Color(0xFF2563EB),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.brandPlum,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => _openForm(null),
            icon: const Icon(Icons.person_add_alt_1, size: 18),
            label: const Text(
              'Create Staff',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final item in [
              (0, 'Active & Invited (${activeList.length})'),
              (1, 'Disabled (${disabledList.length})'),
              (2, 'Removed (${removedList.length})'),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ChoiceChip(
                    selected: _tab == item.$1,
                    label: Text(item.$2, overflow: TextOverflow.ellipsis),
                    onSelected: (_) => setState(() => _tab = item.$1),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          decoration: InputDecoration(
            hintText: 'Search by name or phone...',
            prefixIcon: const Icon(Icons.search, size: 18),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _search = v),
        ),
        const SizedBox(height: 10),
        for (final u in shown)
          Card(
            color: Colors.white,
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(u.name,
                            style: const TextStyle(
                                fontSize: 14.5, fontWeight: FontWeight.w800)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: u.isActive
                              ? const Color(0xFFDCFCE7)
                              : const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          u.isRemoved
                              ? 'Removed'
                              : u.isInvited
                                  ? 'Invited'
                                  : (u.isActive ? 'Active' : 'Disabled'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: u.isActive
                                ? const Color(0xFF15803D)
                                : const Color(0xFF6B7280),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '+91 ${u.phone} • ${state.roles.firstWhere((r) => r.id == u.roleId, orElse: () => state.roles.first).name}${u.assignedSection.isNotEmpty ? ' • ${u.assignedSection}' : ''}',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF4B5563)),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _openForm(u),
                        icon: const Icon(Icons.edit_outlined, size: 15),
                        label: const Text('Edit'),
                      ),
                      if (u.isInvited && u.setupCode.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: () =>
                              showStaffSetupCode(context, u.name, u.setupCode),
                          icon: const Icon(Icons.key_outlined, size: 15),
                          label: const Text('Setup Code'),
                        ),
                      if (!u.isInvited)
                      OutlinedButton.icon(
                        onPressed: () async {
                          final newPinCtrl = TextEditingController();
                          final updated = await showDialog<String>(
                            context: context,
                            builder: (dCtx) => AlertDialog(
                              title: Text('Change PIN for ${u.name}'),
                              content: state.enableLiveSync
                                  ? Text(
                                      'The old PIN stops working. ${u.name} chooses a new one at the next login.')
                                  : TextField(
                                controller: newPinCtrl,
                                keyboardType: TextInputType.number,
                                maxLength: 4,
                                obscureText: true,
                                decoration: const InputDecoration(
                                  labelText: 'New 4-Digit PIN',
                                  border: OutlineInputBorder(),
                                  counterText: '',
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(dCtx).pop(),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () {
                                    final p = newPinCtrl.text.trim();
                                    if (p.length == 4 || state.enableLiveSync) {
                                      Navigator.of(dCtx).pop(p);
                                    }
                                  },
                                  child: Text(state.enableLiveSync
                                      ? 'Reset PIN'
                                      : 'Save PIN'),
                                ),
                              ],
                            ),
                          );
                          newPinCtrl.dispose();
                          if (updated != null && mounted) {
                            await state.resetStaffPinLive(u, newPin: updated);
                            if (mounted && !state.enableLiveSync) {
                              showAppToast(
                                  context, 'PIN updated for ${u.name}');
                            }
                          }
                        },
                        icon: const Icon(Icons.lock_reset, size: 15),
                        label: const Text('Change PIN'),
                      ),
                      if (u.id != 'user_admin' && !u.isInvited)
                        OutlinedButton(
                          onPressed: () =>
                              state.setStaffActiveStatus(u, !u.isActive),
                          child: Text(u.isActive ? 'Disable' : 'Enable'),
                        ),
                      if (u.id != 'user_admin' && !u.isRemoved)
                        TextButton(
                          onPressed: () => _remove(u),
                          child: const Text('Remove',
                              style: TextStyle(color: Colors.red)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class PortalZonesTablesView extends StatefulWidget {
  const PortalZonesTablesView({super.key, required this.state});
  final AppState state;

  @override
  State<PortalZonesTablesView> createState() => _PortalZonesTablesViewState();
}

class _PortalZonesTablesViewState extends State<PortalZonesTablesView> {
  final Set<String> _expandedZones = <String>{};
  final Map<String, String> _zoneDescriptions = <String, String>{};
  final Set<String> _inactiveZones = <String>{};

  Map<String, List<TableOption>> _groupByZone(List<TableOption> tables) {
    final map = <String, List<TableOption>>{};
    for (final t in tables) {
      final z = t.zone.trim().isEmpty ? 'Main Hall' : t.zone.trim();
      map.putIfAbsent(z, () => <TableOption>[]).add(t);
    }
    return map;
  }

  Future<void> _showCreateZoneDialog() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final countCtrl = TextEditingController();
    final capCtrl = TextEditingController(text: '4');
    final zoneCapCtrl = TextEditingController(text: '0');
    var active = true;
    var creating = false;

    void recomputeZoneCap() {
      final cnt = int.tryParse(countCtrl.text.trim()) ?? 0;
      final cap = int.tryParse(capCtrl.text.trim()) ?? 4;
      zoneCapCtrl.text = '${cnt * cap}';
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final tableCount = int.tryParse(countCtrl.text.trim()) ?? 0;
          return AlertDialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                const Text('📍 Create Zone',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Zone Name *',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        hintText: 'e.g., Main Hall, Patio, Bar',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('Description',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: descCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        hintText: 'Zone description (optional)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('How many tables? *',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: countCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setDlg(recomputeZoneCap),
                      decoration: const InputDecoration(
                        hintText: 'Enter number (e.g., 5, 10, 20)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Tables will be named: "Zone - Table 1", "Zone - Table 2", etc.',
                      style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 12),
                    const Text('Capacity per Table (seats) *',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: capCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setDlg(recomputeZoneCap),
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Number of seats per individual table',
                      style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 12),
                    const Text('Zone Capacity (persons)',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: zoneCapCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Total seating capacity for this zone',
                      style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 12),
                    const Text('Status',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('🟢 Active'),
                          selected: active,
                          onSelected: (_) => setDlg(() => active = true),
                        ),
                        ChoiceChip(
                          label: const Text('🔴 Inactive'),
                          selected: !active,
                          onSelected: (_) => setDlg(() => active = false),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: creating ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.brandPlum,
                ),
                onPressed: creating
                    ? null
                    : () async {
                        final zName = nameCtrl.text.trim();
                        final count = int.tryParse(countCtrl.text.trim()) ?? 0;
                        final cap = int.tryParse(capCtrl.text.trim()) ?? 4;
                        if (zName.isEmpty || count <= 0) {
                          showAppToast(context,
                              'Enter zone name and at least 1 table');
                          return;
                        }
                        setDlg(() => creating = true);
                        try {
                          await widget.state.createZoneLive(
                            name: zName,
                            description: descCtrl.text.trim(),
                            isActive: active,
                            capacity: int.tryParse(zoneCapCtrl.text.trim()) ?? 0,
                            tables: count,
                            seats: cap.clamp(1, 50),
                          );
                        } on Exception catch (e) {
                          if (ctx.mounted) {
                            setDlg(() => creating = false);
                            showAppToast(ctx,
                                'Not all created: ${AppState.errorText(e)}',
                                isError: true,
                                duration: const Duration(seconds: 4));
                          }
                          return;
                        }
                        if (mounted) {
                          setState(() {
                            _zoneDescriptions[zName] = descCtrl.text.trim();
                            if (!active) {
                              _inactiveZones.add(zName);
                            } else {
                              _inactiveZones.remove(zName);
                            }
                            _expandedZones.add(zName);
                          });
                        }
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) {
                          showAppToast(
                              context, 'Created $zName with $count table(s)');
                        }
                      },
                icon: const Icon(Icons.auto_awesome, size: 16),
                label: Text(
                  creating
                      ? 'Creating...'
                      : 'Create Zone & ${tableCount > 0 ? tableCount : '?'} Tables',
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showEditZoneDialog(String zoneName) async {
    final nameCtrl = TextEditingController(text: zoneName);
    final row = widget.state.zoneRow(zoneName);
    final oldDesc = row == null
        ? _zoneDescriptions[zoneName] ?? ''
        : '${row['zone_description'] ?? ''}';
    final wasActive = row == null
        ? !_inactiveZones.contains(zoneName)
        : row['is_active'] != 0 && row['is_active'] != false;
    final descCtrl = TextEditingController(text: oldDesc);
    var active = wasActive;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Edit Zone: $zoneName'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Zone Name',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active'),
                value: active,
                onChanged: (v) => setDlg(() => active = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final newName = nameCtrl.text.trim();
                if (newName.isEmpty) return;
                if (newName != zoneName ||
                    descCtrl.text.trim() != oldDesc ||
                    active != wasActive) {
                  widget.state.renameZone(
                    zoneName,
                    newName,
                    description: descCtrl.text.trim(),
                    isActive: active,
                  );
                }
                setState(() {
                  _zoneDescriptions[newName] = descCtrl.text.trim();
                  if (!active) {
                    _inactiveZones.add(newName);
                  } else {
                    _inactiveZones.remove(newName);
                  }
                });
                Navigator.of(ctx).pop();
                showAppToast(context, 'Updated zone $newName');
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditTableDialog(TableOption t) async {
    final nameCtrl =
        TextEditingController(text: t.shortName.isEmpty ? t.name : t.shortName);
    final capCtrl = TextEditingController(text: '${t.capacity}');
    final zoneNames = widget.state.tables
        .map((tb) => tb.zone.trim().isEmpty ? 'Main Hall' : tb.zone.trim())
        .toSet()
        .toList();
    var selectedZone = t.zone.trim().isEmpty ? 'Main Hall' : t.zone.trim();
    if (!zoneNames.contains(selectedZone)) zoneNames.insert(0, selectedZone);
    final oldStatus = t.isOccupied ? 'occupied' : 'available';
    var status = oldStatus;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Edit Table • ${t.shortName}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Table Name *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedZone,
                  decoration: const InputDecoration(
                    labelText: 'Zone',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: zoneNames
                      .map((z) => DropdownMenuItem(value: z, child: Text(z)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => selectedZone = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: capCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Capacity (seats)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(
                    labelText: 'Status',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'available', child: Text('✓ Available')),
                    DropdownMenuItem(
                        value: 'occupied', child: Text('Occupied')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => status = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
              onPressed: () {
                final clean = nameCtrl.text.trim();
                if (clean.isEmpty) return;
                widget.state.updateTable(
                  tableId: t.id,
                  tableName: clean,
                  capacity: int.tryParse(capCtrl.text.trim()) ?? t.capacity,
                  zone: selectedZone,
                  // "Occupied" stands for several states of the server: only a real change is sent
                  status: status == oldStatus ? null : status,
                );
                Navigator.of(ctx).pop();
                showAppToast(context, 'Updated $clean');
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showQrPreviewDialog(List<TableOption> tables, {String title = 'Print All QR'}) {
    widget.state.syncTableQrTokens();
    final outletName = widget.state.activeRestaurantName;
    final phone = widget.state.restaurantPhone;
    var printing = false;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
        title: Row(
          children: [
            const Icon(Icons.qr_code_2, color: Color(0xFF7C3AED)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
        content: SizedBox(
          width: 560,
          height: 500,
          child: tables.isEmpty
              ? const Center(child: Text('No tables available for QR'))
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.78,
                  ),
                  itemCount: tables.length,
                  itemBuilder: (_, idx) {
                    final t = tables[idx];
                    final z = t.zone.isEmpty ? 'Main Hall' : t.zone;
                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE5E7EB)),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  outletName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                              Text(
                                phone.isEmpty ? '' : phone,
                                style: const TextStyle(
                                    fontSize: 8.5, color: Color(0xFF6B7280)),
                              ),
                            ],
                          ),
                          Text(
                            '$z • ${t.shortName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF4B5563)),
                          ),
                          RealQrCodeWidget(
                            data: widget.state.tableQrUrl(t),
                            size: 156,
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Text(
                                'Scan to Order',
                                style: TextStyle(
                                    fontSize: 9.5, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(width: 4),
                              InkWell(
                                onTap: () {
                                  Clipboard.setData(ClipboardData(
                                      text: widget.state.tableQrUrl(t)));
                                  showAppToast(
                                      context, 'Copied QR URL for ${t.shortName}');
                                },
                                child: const Icon(Icons.copy,
                                    size: 12, color: AppTheme.brandPlum),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.brandPlum,
            ),
            onPressed: printing
                ? null
                : () async {
                    setDialogState(() => printing = true);
                    await printTableQrSheet(context, widget.state, tables);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
            icon: printing
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.print, size: 16),
            label: Text(printing ? 'Preparing...' : 'Print QR Sheet'),
          ),
        ],
      ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tables = widget.state.tables;
    final grouped = _groupByZone(tables);
    final zoneNames = grouped.keys.toList();
    final totalZones = zoneNames.length;
    final totalTables = tables.length;
    final occupiedCount = tables.where((t) => t.isOccupied).length;
    final availableCount = totalTables - occupiedCount;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text(
          'Zone & Tables',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.brandPlum,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => _showQrPreviewDialog(tables),
                icon: const Icon(Icons.qr_code_2, size: 19),
                label: const Text('Print All QR',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.brandPlum,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _showCreateZoneDialog,
                icon: const Icon(Icons.add, size: 19),
                label: const Text('Create Zone',
                    style:
                        TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (zoneNames.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: Text(
                  'No zones yet. Tap "Create Zone" to add zones and tables.',
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              ),
            ),
          )
        else
          ...zoneNames.map((zName) {
            final zTables = grouped[zName] ?? const <TableOption>[];
            final zAvail = zTables.where((t) => !t.isOccupied).length;
            final zOcc = zTables.length - zAvail;
            final zCap = zTables.fold<int>(0, (s, t) => s + t.capacity);
            final expanded = _expandedZones.contains(zName);
            final isActive = !_inactiveZones.contains(zName);
            final desc = _zoneDescriptions[zName] ?? '';

            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
              child: Column(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        if (expanded) {
                          _expandedZones.remove(zName);
                        } else {
                          _expandedZones.add(zName);
                        }
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                expanded
                                    ? Icons.arrow_drop_down
                                    : Icons.arrow_right,
                                size: 22,
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      zName,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15),
                                    ),
                                    if (desc.isNotEmpty)
                                      Text(desc,
                                          style: const TextStyle(
                                              fontSize: 11.5,
                                              color: Color(0xFF6B7280))),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? const Color(0xFFDBEAFE)
                                      : const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  isActive ? '● Active' : '● Inactive',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: isActive
                                        ? const Color(0xFF1D4ED8)
                                        : const Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('${zTables.length} Tables',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDCFCE7),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text('Avail: $zAvail',
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF15803D))),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text('Occ: $zOcc',
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFD97706))),
                              ),
                              Text('$zCap person',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF4B5563))),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFB45309),
                                    side: const BorderSide(
                                        color: Color(0xFFFDE68A)),
                                    backgroundColor: const Color(0xFFFFFBEB),
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 9),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: () => _showEditZoneDialog(zName),
                                  icon:
                                      const Icon(Icons.edit_outlined, size: 16),
                                  label: const Text('Edit Zone',
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFDC2626),
                                    side: const BorderSide(
                                        color: Color(0xFFFECACA)),
                                    backgroundColor: const Color(0xFFFEF2F2),
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 9),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: () {
                                    widget.state.deleteZone(zName);
                                    showAppToast(
                                        context, 'Deleted zone $zName');
                                  },
                                  icon: const Icon(Icons.delete_outline,
                                      size: 16),
                                  label: const Text('Delete Zone',
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (expanded)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      decoration: const BoxDecoration(
                        color: Color(0xFFF9FAFB),
                        border: Border(
                          top: BorderSide(color: Color(0xFFE5E7EB)),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '📍 Tables in $zName (${zTables.length})',
                            style: const TextStyle(
                                fontSize: 13.5, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 10),
                          for (final t in zTables)
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: const Color(0xFFE5E7EB)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          t.shortName.isEmpty
                                              ? t.name
                                              : t.shortName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 16),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: t.isOccupied
                                              ? const Color(0xFFFEF3C7)
                                              : const Color(0xFFDCFCE7),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          t.isOccupied
                                              ? 'Occupied'
                                              : '✓ Available',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: t.isOccupied
                                                ? const Color(0xFFD97706)
                                                : const Color(0xFF15803D),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      RealQrCodeWidget(
                                        data: widget.state.tableQrUrl(t),
                                        size: 112,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(Icons.people_outline,
                                                    size: 15,
                                                    color: Color(0xFF6B7280)),
                                                const SizedBox(width: 4),
                                                Text(
                                                  'Capacity: ${t.capacity} seats',
                                                  style: const TextStyle(
                                                      fontSize: 13,
                                                      color: Color(0xFF4B5563),
                                                      fontWeight:
                                                          FontWeight.w600),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                OutlinedButton.icon(
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    foregroundColor:
                                                        const Color(0xFFB45309),
                                                    side: const BorderSide(
                                                        color:
                                                            Color(0xFFFDE68A)),
                                                    backgroundColor:
                                                        const Color(0xFFFFFBEB),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 10,
                                                        vertical: 6),
                                                  ),
                                                  onPressed: () =>
                                                      _showEditTableDialog(t),
                                                  icon: const Icon(
                                                      Icons.edit_outlined,
                                                      size: 16),
                                                  label: const Text('Edit',
                                                      style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w700)),
                                                ),
                                                OutlinedButton.icon(
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    foregroundColor:
                                                        AppTheme.brandPlum,
                                                    side: const BorderSide(
                                                        color:
                                                            Color(0xFFE9D5FF)),
                                                    backgroundColor:
                                                        const Color(0xFFFAF5FF),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 10,
                                                        vertical: 6),
                                                  ),
                                                  onPressed: () =>
                                                      _showQrPreviewDialog(
                                                          [t],
                                                          title:
                                                              'QR • ${t.shortName}'),
                                                  icon: const Icon(
                                                      Icons.qr_code_2,
                                                      size: 16),
                                                  label: const Text('View QR',
                                                      style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w700)),
                                                ),
                                                IconButton(
                                                  tooltip: 'Delete Table',
                                                  onPressed: () {
                                                    widget.state
                                                        .removeTableById(t.id);
                                                    showAppToast(context,
                                                        'Removed ${t.shortName}');
                                                  },
                                                  icon: const Icon(
                                                      Icons.delete_outline,
                                                      size: 20,
                                                      color: Color(0xFFDC2626)),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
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
            );
          }),
        const SizedBox(height: 8),
        Row(
          children: [
            _zoneStatCard('Total Zones', '$totalZones', AppTheme.brandPlum),
            const SizedBox(width: 8),
            _zoneStatCard(
                'Total Tables', '$totalTables', const Color(0xFF2563EB)),
            const SizedBox(width: 8),
            _zoneStatCard(
                'Available', '$availableCount', const Color(0xFF16A34A)),
            const SizedBox(width: 8),
            _zoneStatCard(
                'Occupied', '$occupiedCount', const Color(0xFFEA580C)),
          ],
        ),
      ],
    );
  }

  Widget _zoneStatCard(String label, String val, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
            const SizedBox(height: 4),
            Text(val,
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: color)),
          ],
        ),
      ),
    );
  }
}

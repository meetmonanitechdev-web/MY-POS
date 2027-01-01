import 'package:flutter/material.dart';
import '../data/rbac_models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

/// Destinations selectable from the Sidebar Drawer in Normal POS Mode.
enum DrawerDestination {
  newOrder,
  settledBills,
  recentBills,
  orderDetails,
  masterDashboard,
  reports,
  banquetManagement,
  kitchenDisplay,
  holdOrders,
  profile,
}

/// Destinations selectable from the Admin Sidebar Drawer (matching Management screenshots).
enum AdminSidebarDestination {
  dashboard,
  roles,
  staff,
  zoneTables,
  menu,
  combos,
  bogo,
  loyaltyProgram,
  expenses,
  attendanceSalary,
  recipes,
  stockManagement,
  banquet,
  auditLogs,
  logs,
  reportsAnalytics,
  printerServer,
  settings,
  backToPos,
}

/// Full desktop-style sidebar navigation drawer (switches between Normal POS & Admin sidebars).
class AppSidebarDrawer extends StatelessWidget {
  const AppSidebarDrawer({
    super.key,
    required this.onSelectDestination,
    required this.onLogout,
    this.isAdminMode = false,
    this.onSelectAdminDestination,
  });

  final ValueChanged<DrawerDestination> onSelectDestination;
  final VoidCallback onLogout;
  final bool isAdminMode;
  final ValueChanged<AdminSidebarDestination>? onSelectAdminDestination;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final fontPercent = (state.fontScale * 100).round();

    return Drawer(
      backgroundColor: Colors.white,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 12, 14),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Image.asset(
                          'assets/images/logo.png',
                          height: 24,
                          fit: BoxFit.contain,
                          alignment: Alignment.centerLeft,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Admin & POS',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    children: [
                      Switch.adaptive(
                        value: state.isOnline,
                        activeTrackColor: AppTheme.onlineGreen,
                        onChanged: state.toggleOnline,
                      ),
                      Text(
                        state.isOnline ? 'Online' : 'Offline',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: state.isOnline
                              ? AppTheme.onlineGreen
                              : AppTheme.offlineRed,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: isAdminMode
                  ? ListView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      children: [
                        _DrawerItem(
                          icon: Icons.bar_chart_rounded,
                          label: 'Dashboard',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.dashboard),
                        ),
                        _DrawerItem(
                          icon: Icons.sell_outlined,
                          label: 'Roles',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.roles),
                        ),
                        _DrawerItem(
                          icon: Icons.people_outline,
                          label: 'Staff',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.staff),
                        ),
                        _DrawerItem(
                          icon: Icons.grid_view_rounded,
                          label: 'Zone & Tables',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.zoneTables),
                        ),
                        _DrawerItem(
                          icon: Icons.restaurant_menu,
                          label: 'Menu',
                          onTap: () =>
                              _pickAdmin(context, AdminSidebarDestination.menu),
                        ),
                        _DrawerItem(
                          icon: Icons.fastfood_outlined,
                          label: 'Combo Meals',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.combos),
                        ),
                        _DrawerItem(
                          icon: Icons.card_giftcard,
                          label: 'BOGO Offers',
                          onTap: () =>
                              _pickAdmin(context, AdminSidebarDestination.bogo),
                        ),
                        _DrawerItem(
                          icon: Icons.credit_card_outlined,
                          label: 'Loyalty Program',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.loyaltyProgram),
                        ),
                        _DrawerItem(
                          icon: Icons.attach_money_rounded,
                          label: 'Expenses',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.expenses),
                        ),
                        _DrawerItem(
                          icon: Icons.event_available_outlined,
                          label: 'Attendance & Salary',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.attendanceSalary),
                        ),
                        _DrawerItem(
                          icon: Icons.menu_book_outlined,
                          label: 'Recipes',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.recipes),
                        ),
                        _DrawerItem(
                          icon: Icons.inventory_2_outlined,
                          label: 'Stock Management',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.stockManagement),
                        ),
                        _DrawerItem(
                          icon: Icons.celebration_outlined,
                          label: 'Banquet Management',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.banquet),
                        ),
                        _DrawerItem(
                          icon: Icons.fact_check_outlined,
                          label: 'Audit Logs',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.auditLogs),
                        ),
                        _DrawerItem(
                          icon: Icons.receipt_long_outlined,
                          label: 'Logs',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.logs),
                        ),
                        _DrawerItem(
                          icon: Icons.analytics_outlined,
                          label: 'Reports & Analytics',
                          onTap: () => _pickAdmin(context,
                              AdminSidebarDestination.reportsAnalytics),
                        ),
                        const Divider(height: 16),
                        _DrawerItem(
                          icon: Icons.print_outlined,
                          label: 'Printer Server',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.printerServer),
                        ),
                        _DrawerItem(
                          icon: Icons.settings_outlined,
                          label: 'Settings',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.settings),
                        ),
                        const Divider(height: 16),
                        _DrawerItem(
                          icon: Icons.point_of_sale,
                          label: 'POS Dashboard',
                          onTap: () => _pickAdmin(
                              context, AdminSidebarDestination.backToPos),
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      children: [
                        if (state.hasPermission(AppPermission.createOrder))
                          _DrawerItem(
                            icon: Icons.add_circle_outline,
                            label: 'New Order',
                            onTap: () =>
                                _pick(context, DrawerDestination.newOrder),
                          ),
                        if (state.hasPermission(AppPermission.viewBills)) ...[
                          _DrawerItem(
                            icon: Icons.receipt_long_outlined,
                            label: 'Settled Bills',
                            onTap: () =>
                                _pick(context, DrawerDestination.settledBills),
                          ),
                          _DrawerItem(
                            icon: Icons.history,
                            label: 'Recent Bills',
                            onTap: () =>
                                _pick(context, DrawerDestination.recentBills),
                          ),
                          _DrawerItem(
                            icon: Icons.fact_check_outlined,
                            label: 'Order Details',
                            onTap: () =>
                                _pick(context, DrawerDestination.orderDetails),
                          ),
                        ],
                        const Divider(height: 16),
                        if (state.hasPermission(AppPermission.viewDashboard))
                          _DrawerItem(
                            icon: Icons.dashboard_outlined,
                            label: 'Master Dashboard',
                            onTap: () => _pick(
                                context, DrawerDestination.masterDashboard),
                          ),
                        if (state.hasPermission(AppPermission.viewReports))
                          _DrawerItem(
                            icon: Icons.bar_chart_outlined,
                            label: 'Reports',
                            onTap: () =>
                                _pick(context, DrawerDestination.reports),
                          ),
                        if (state.hasPermission(AppPermission.manageBanquet))
                          _DrawerItem(
                            icon: Icons.celebration_outlined,
                            label: 'Banquet Management',
                            onTap: () => _pick(
                                context, DrawerDestination.banquetManagement),
                          ),
                        if (state.hasPermission(AppPermission.viewKitchen))
                          _DrawerItem(
                            icon: Icons.soup_kitchen_outlined,
                            label: 'Kitchen Display',
                            onTap: () => _pick(
                                context, DrawerDestination.kitchenDisplay),
                          ),
                        if (state.hasPermission(AppPermission.viewBills))
                          _DrawerItem(
                            icon: Icons.pause_circle_outline,
                            label: 'Hold Orders',
                            onTap: () =>
                                _pick(context, DrawerDestination.holdOrders),
                          ),
                        _DrawerItem(
                          icon: Icons.person_outline,
                          label: 'Profile',
                          onTap: () => _pick(context, DrawerDestination.profile),
                        ),
                      ],
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Customer Details (Pickup)',
                      style: TextStyle(fontSize: 13),
                    ),
                    value: state.customerDetailsPickup,
                    onChanged: state.toggleCustomerDetailsPickup,
                  ),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Font Size',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline, size: 20),
                        onPressed: () => state.adjustFontScale(-0.05),
                      ),
                      Text(
                        '$fontPercent%',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline, size: 20),
                        onPressed: () => state.adjustFontScale(0.05),
                      ),
                    ],
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading:
                        const Icon(Icons.logout, color: AppTheme.offlineRed),
                    title: const Text(
                      'Logout',
                      style: TextStyle(
                        color: AppTheme.offlineRed,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      onLogout();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _pick(BuildContext context, DrawerDestination dest) {
    Navigator.of(context).pop();
    onSelectDestination(dest);
  }

  void _pickAdmin(BuildContext context, AdminSidebarDestination dest) {
    Navigator.of(context).pop();
    onSelectAdminDestination?.call(dest);
  }
}

class _DrawerItem extends StatelessWidget {
  const _DrawerItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 20, color: const Color(0xFF374151)),
      title: Text(
        label,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      onTap: onTap,
    );
  }
}

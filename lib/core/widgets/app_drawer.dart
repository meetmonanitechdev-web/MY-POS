import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

/// Destinations selectable from the Sidebar Drawer.
enum DrawerDestination {
  newOrder,
  settledBills,
  recentBills,
  orderDetails,
  masterDashboard,
  reports,
  banquetManagement,
  kitchenDisplay,
  adminPanel,
  settings,
}

/// Full desktop-style sidebar navigation drawer.
class AppSidebarDrawer extends StatelessWidget {
  const AppSidebarDrawer({
    super.key,
    required this.onSelectDestination,
    required this.onLogout,
  });

  final ValueChanged<DrawerDestination> onSelectDestination;
  final VoidCallback onLogout;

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
                  Container(
                    width: 44,
                    height: 44,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Image.asset(
                      'assets/images/logo.png',
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                            children: [
                              TextSpan(
                                text: 'Live',
                                style: TextStyle(color: Color(0xFF111827)),
                              ),
                              TextSpan(
                                text: 'Restro',
                                style: TextStyle(color: AppTheme.brandPlum),
                              ),
                            ],
                          ),
                        ),
                        Text(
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
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  _DrawerItem(
                    icon: Icons.add_circle_outline,
                    label: 'New Order',
                    onTap: () => _pick(context, DrawerDestination.newOrder),
                  ),
                  _DrawerItem(
                    icon: Icons.receipt_long_outlined,
                    label: 'Settled Bills',
                    onTap: () => _pick(context, DrawerDestination.settledBills),
                  ),
                  _DrawerItem(
                    icon: Icons.history,
                    label: 'Recent Bills',
                    onTap: () => _pick(context, DrawerDestination.recentBills),
                  ),
                  _DrawerItem(
                    icon: Icons.fact_check_outlined,
                    label: 'Order Details',
                    onTap: () => _pick(context, DrawerDestination.orderDetails),
                  ),
                  const Divider(height: 16),
                  _DrawerItem(
                    icon: Icons.dashboard_outlined,
                    label: 'Master Dashboard',
                    onTap: () =>
                        _pick(context, DrawerDestination.masterDashboard),
                  ),
                  _DrawerItem(
                    icon: Icons.bar_chart_outlined,
                    label: 'Reports',
                    onTap: () => _pick(context, DrawerDestination.reports),
                  ),
                  _DrawerItem(
                    icon: Icons.celebration_outlined,
                    label: 'Banquet Management',
                    onTap: () =>
                        _pick(context, DrawerDestination.banquetManagement),
                  ),
                  _DrawerItem(
                    icon: Icons.soup_kitchen_outlined,
                    label: 'Kitchen Display',
                    onTap: () =>
                        _pick(context, DrawerDestination.kitchenDisplay),
                  ),
                  _DrawerItem(
                    icon: Icons.admin_panel_settings_outlined,
                    label: 'Admin Panel',
                    onTap: () => _pick(context, DrawerDestination.adminPanel),
                  ),
                  _DrawerItem(
                    icon: Icons.settings_outlined,
                    label: 'Settings',
                    onTap: () => _pick(context, DrawerDestination.settings),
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

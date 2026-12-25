import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../features/admin/admin_modules.dart';
import '../../features/admin/admin_screens.dart';
import '../../features/admin/bogo_offers_screen.dart';
import '../../features/admin/combos_page.dart';
import '../../features/admin/menu_management_screen.dart';
import '../../features/bills/bills_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/kitchen/kitchen_screen.dart';
import '../../features/order_details/order_details_screen.dart';
import '../../features/orders/new_order_screen.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'app_drawer.dart';
import 'app_toast.dart';
import 'order_detail_sheet.dart';
import 'pending_orders_dialog.dart';

enum _OverflowAction { refresh, logout }

/// Main responsive shell containing Top AppBar, Sidebar Drawer, and 5-item Bottom Nav.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _bottomNavIndex = 0;
  int _billsInitialTab = 0;
  int _lastNoticeSeq = 0;
  String? _activeAdminModule;
  final List<int> _tabHistory = [0];
  bool Function()? _ordersBackHandler;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    if (state.liveNoticeSeq > _lastNoticeSeq) {
      _lastNoticeSeq = state.liveNoticeSeq;
      final msg = state.latestLiveNotice;
      if (msg != null && msg.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (state.soundEnabled && state.isKitchenSectionActive) {
            SystemSound.play(SystemSoundType.alert);
          }
          showAppToast(context, msg);
        });
      }
    }
  }

  void _openModule(String title, IconData icon) {
    if (title == 'Menu & Pricing') {
      setState(() {
        _activeAdminModule = 'Menu & Pricing';
        _bottomNavIndex = 4;
      });
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => switch (title) {
          'Menu & Pricing' => const MenuPricingScreen(),
          'Combo Meals' => const CombosPage(),
          'Staff & Roles' => const StaffRolesScreen(),
          'Tax & Discounts' => const TaxDiscountsScreen(),
          'Reports' => const ReportsScreen(),
          'Banquet Management' => const BanquetManagementScreen(),
          'BOGO Offers' => const BogoOffersScreen(),
          'Settings' => const SettingsScreen(),
          _ => const SettingsScreen(),
        },
      ),
    );
  }

  void _openOrderDetails() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const OrderDetailsScreen(),
      ),
    );
  }

  void _selectNavTab(int index, {int? billsTab, bool recordHistory = true}) {
    setState(() {
      _activeAdminModule = null;
      if (billsTab != null) {
        _billsInitialTab = billsTab;
      } else if (index == 1 && _bottomNavIndex != 1) {
        _billsInitialTab = 0;
      }
      if (recordHistory && (_tabHistory.isEmpty || _tabHistory.last != index)) {
        _tabHistory.add(index);
      }
      _bottomNavIndex = index;
    });
    AppStateScope.of(context).setKitchenSectionActive(index == 3);
  }

  void _handleSystemBack() {
    if (_bottomNavIndex == 4 && _activeAdminModule != null) {
      setState(() => _activeAdminModule = null);
      return;
    }
    if (_bottomNavIndex == 2 && (_ordersBackHandler?.call() ?? false)) {
      return;
    }
    if (_tabHistory.length > 1) {
      _tabHistory.removeLast();
      _selectNavTab(_tabHistory.last, recordHistory: false);
      return;
    }
    if (_bottomNavIndex != 0) {
      _tabHistory
        ..clear()
        ..add(0);
      _selectNavTab(0, recordHistory: false);
      return;
    }
    SystemNavigator.pop();
  }

  void _handleDrawerDestination(DrawerDestination dest) {
    switch (dest) {
      case DrawerDestination.newOrder:
        _selectNavTab(2);
      case DrawerDestination.settledBills:
        _selectNavTab(1, billsTab: 1);
      case DrawerDestination.recentBills:
        _selectNavTab(1, billsTab: 0);
      case DrawerDestination.orderDetails:
        _openOrderDetails();
      case DrawerDestination.masterDashboard:
        _selectNavTab(0);
      case DrawerDestination.reports:
        _openModule('Reports', Icons.bar_chart);
      case DrawerDestination.banquetManagement:
        _openModule('Banquet Management', Icons.celebration);
      case DrawerDestination.kitchenDisplay:
        _selectNavTab(3);
      case DrawerDestination.adminPanel:
        _selectNavTab(4);
      case DrawerDestination.settings:
        _openModule('Settings', Icons.settings);
    }
  }

  void _showSearchDialog(AppState state) {
    showDialog<void>(
      context: context,
      builder: (context) {
        var query = '';
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final matches = state.allOrders.where((o) {
              if (query.trim().isEmpty) return true;
              final q = query.toLowerCase();
              return o.billNumber.toLowerCase().contains(q) ||
                  o.tableName.toLowerCase().contains(q) ||
                  o.customerName.toLowerCase().contains(q);
            }).take(6).toList();

            return AlertDialog(
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              title: const Text('Quick Search'),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Bill #, table, or guest name...',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (value) => setDialogState(() => query = value),
                    ),
                    const SizedBox(height: 12),
                    if (matches.isEmpty)
                      const Text('No matching orders found.')
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 260),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: matches
                                .map(
                                  (o) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    onTap: () {
                                      Navigator.of(context).pop();
                                      showOrderDetailSheet(this.context, o);
                                    },
                                    title:
                                        Text('${o.billNumber} • ${o.tableName}'),
                                    subtitle:
                                        Text('${o.customerName} • ${o.statusLabel}'),
                                    trailing: Text(
                                      state.formatCurrency(
                                        o.total,
                                        respectHide: false,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showLogoutNotice() {
    AppStateScope.of(context).logout();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final pendingCount = state.pendingQrOrders.length;

    final pages = [
      const DashboardScreen(),
      BillsScreen(initialTabIndex: _billsInitialTab),
      NewOrderScreen(
        onRegisterBackHandler: (fn) => _ordersBackHandler = fn,
      ),
      const KitchenScreen(),
      if (_activeAdminModule == 'Menu & Pricing')
        MenuManagementScreen(
          onBack: () => setState(() => _activeAdminModule = null),
        )
      else
        AdminScreen(onOpenModule: _openModule),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleSystemBack();
        }
      },
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(state.fontScale),
        ),
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 60,
            leadingWidth: 42,
            titleSpacing: 0,
            title: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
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
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: (state.isOnline
                              ? AppTheme.onlineGreen
                              : AppTheme.offlineRed)
                          .withAlpha(24),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.circle,
                          size: 7,
                          color: state.isOnline
                              ? AppTheme.onlineGreen
                              : AppTheme.offlineRed,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          state.isOnline ? 'Online' : 'Offline',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: state.isOnline
                                ? AppTheme.onlineGreen
                                : AppTheme.offlineRed,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Search',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                icon: const Icon(Icons.search, size: 20),
                onPressed: () => _showSearchDialog(state),
              ),
              IconButton(
                tooltip: 'Pending Orders (QR)',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => const PendingOrdersDialog(),
                  );
                },
                icon: Badge(
                  isLabelVisible: pendingCount > 0,
                  backgroundColor: AppTheme.primaryOrange,
                  label: Text('$pendingCount'),
                  child: const Icon(Icons.notifications_outlined, size: 20),
                ),
              ),
              Tooltip(
                message: state.soundEnabled
                    ? 'Kitchen voice active'
                    : 'Kitchen voice muted',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: state.soundEnabled
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFFEE2E2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      state.soundEnabled
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_rounded,
                      size: 18,
                      color: state.soundEnabled
                          ? const Color(0xFF15803D)
                          : const Color(0xFFDC2626),
                    ),
                  ),
                ),
              ),
              PopupMenuButton<_OverflowAction>(
                padding: EdgeInsets.zero,
                iconSize: 20,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onSelected: (action) {
                  switch (action) {
                    case _OverflowAction.refresh:
                      state.refreshData();
                      showAppToast(context, 'Dashboard refreshed');
                    case _OverflowAction.logout:
                      _showLogoutNotice();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: _OverflowAction.refresh,
                    child: Text('Refresh'),
                  ),
                  PopupMenuItem(
                    value: _OverflowAction.logout,
                    child: Text('Logout'),
                  ),
                ],
              ),
            ],
          ),
          drawer: AppSidebarDrawer(
            onSelectDestination: _handleDrawerDestination,
            onLogout: _showLogoutNotice,
          ),
          body: Column(
            children: [
              if (state.pendingSyncCount > 0)
                Container(
                  width: double.infinity,
                  color: const Color(0xFFFEF3C7),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.cloud_upload_outlined,
                        size: 16,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${state.pendingSyncCount} offline change(s) pending sync',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: state.isSyncing ? null : state.syncNow,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: Text(state.isSyncing ? 'Syncing...' : 'Sync Now'),
                      ),
                    ],
                  ),
                ),
              Expanded(child: pages[_bottomNavIndex]),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _bottomNavIndex,
            onDestinationSelected: (index) => _selectNavTab(index),
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.dashboard_outlined),
                selectedIcon: Icon(Icons.dashboard),
                label: 'Dashboard',
              ),
              const NavigationDestination(
                icon: Icon(Icons.receipt_long_outlined),
                selectedIcon: Icon(Icons.receipt_long),
                label: 'Bills',
              ),
              NavigationDestination(
                icon: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: const BoxDecoration(
                    color: AppTheme.primaryOrange,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 22),
                ),
                selectedIcon: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: const BoxDecoration(
                    color: AppTheme.primaryOrange,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 22),
                ),
                label: 'New Order',
              ),
              const NavigationDestination(
                icon: Icon(Icons.soup_kitchen_outlined),
                selectedIcon: Icon(Icons.soup_kitchen),
                label: 'Kitchen',
              ),
              const NavigationDestination(
                icon: Icon(Icons.admin_panel_settings_outlined),
                selectedIcon: Icon(Icons.admin_panel_settings),
                label: 'Admin',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

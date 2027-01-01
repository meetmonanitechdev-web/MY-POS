import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../features/admin/access_management_dialog.dart';
import '../../features/admin/admin_management_portal.dart';
import '../../features/admin/admin_modules.dart';
import '../../features/admin/admin_operations_pages.dart';
import '../../features/admin/admin_screens.dart';
import '../../features/admin/attendance_salary_page.dart';
import '../../features/admin/bogo_offers_screen.dart';
import '../../features/admin/combos_page.dart';
import '../../features/admin/menu_management_screen.dart';
import '../../features/admin/printer_server_page.dart';
import '../../features/admin/recipes_page.dart';
import '../../features/admin/stock_management_page.dart';
import '../../features/auth/user_profile_page.dart';
import '../../features/bills/bills_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/kitchen/kitchen_screen.dart';
import '../../features/order_details/order_details_screen.dart';
import '../../features/orders/new_order_screen.dart';
import '../data/rbac_models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'app_drawer.dart';
import 'app_toast.dart';
import 'bill_search_dialog.dart';
import 'code_dialog.dart';
import 'pending_orders_dialog.dart';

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
  bool _isAdminMode = false;
  bool _initializedEntryMode = false;
  bool _showAdminSplash = false;
  int _adminTabIndex = 0;
  String? _activeAdminModule;
  final List<int> _tabHistory = [0];
  bool Function()? _ordersBackHandler;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    if (!_initializedEntryMode) {
      _initializedEntryMode = true;
      _isAdminMode = state.initialAdminDashboard;
      if (_isAdminMode) {
        state.setKitchenSectionActive(false);
      }
      state.askManagerPin = (message) async => mounted
          ? showCodeDialog(
              context,
              title: 'Manager PIN',
              message: message,
              length: 4,
              obscure: true,
            )
          : null;
    }
    if (state.liveNoticeSeq > _lastNoticeSeq) {
      _lastNoticeSeq = state.liveNoticeSeq;
      final msg = state.latestLiveNotice;
      final isError = state.liveNoticeIsError;
      if (msg != null && msg.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (state.soundEnabled && state.isKitchenSectionActive) {
            SystemSound.play(SystemSoundType.alert);
          }
          showAppToast(
            context,
            msg,
            isError: isError,
            duration: Duration(milliseconds: msg.length > 40 ? 4500 : 1600),
          );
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
          'Management Dashboard' => Scaffold(
              appBar: AppBar(title: const Text('Management Dashboard')),
              body: const DashboardScreen(),
            ),
          'Menu & Pricing' => const MenuPricingScreen(),
          'Combo Meals' => const CombosPage(),
          'Roles & Permissions' => Scaffold(
              appBar: AppBar(title: const Text('Roles & Permissions')),
              body: PortalRolesManagementView(state: AppStateScope.of(context)),
            ),
          'Staff & Users' => Scaffold(
              appBar: AppBar(title: const Text('Staff & Users')),
              body: PortalStaffManagementView(state: AppStateScope.of(context)),
            ),
          'Staff & Roles' => const StaffRolesScreen(),
          'Tax & Discounts' => const TaxDiscountsScreen(),
          'Reports' => const ReportsScreen(),
          'Banquet Management' => const BanquetManagementScreen(),
          'BOGO Offers' => const BogoOffersScreen(),
          'Admin Settings' || 'Settings' => const SettingsScreen(),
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

  Future<void> _openAdminPortalWithPin() async {
    final state = AppStateScope.of(context);
    if (!state.isAdminUser) {
      showAppToast(
        context,
        'Admin dashboard is restricted to Admin accounts',
        isError: true,
      );
      return;
    }
    if (_isAdminMode) return;
    final verified = await showAccessManagementPinDialog(context, state);
    if (!verified || !mounted) return;
    setState(() {
      _showAdminSplash = true;
      _isAdminMode = true;
      _adminTabIndex = 0;
      _activeAdminModule = null;
    });
    state.setKitchenSectionActive(false);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (mounted) {
      setState(() => _showAdminSplash = false);
    }
  }

  Future<void> _exitAdminMode() async {
    setState(() {
      _showAdminSplash = true;
      _isAdminMode = false;
      _activeAdminModule = null;
      _bottomNavIndex = 0;
    });
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (mounted) {
      setState(() => _showAdminSplash = false);
    }
  }

  void _selectNavTab(int index, {int? billsTab, bool recordHistory = true}) {
    if (index == 4) {
      _openAdminPortalWithPin();
      return;
    }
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
    if (_isAdminMode) {
      if (_adminTabIndex != 0) {
        setState(() => _adminTabIndex = 0);
        return;
      }
      _exitAdminMode();
      return;
    }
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
      case DrawerDestination.holdOrders:
        _selectNavTab(1, billsTab: 2);
      case DrawerDestination.profile:
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const UserProfilePage()),
        );
    }
  }

  void _handleAdminDrawerDestination(AdminSidebarDestination dest) {
    switch (dest) {
      case AdminSidebarDestination.dashboard:
        setState(() {
          _activeAdminModule = null;
          _adminTabIndex = 0;
        });
      case AdminSidebarDestination.roles:
        setState(() {
          _activeAdminModule = null;
          _adminTabIndex = 1;
        });
      case AdminSidebarDestination.staff:
        setState(() {
          _activeAdminModule = null;
          _adminTabIndex = 2;
        });
      case AdminSidebarDestination.reportsAnalytics:
        setState(() {
          _activeAdminModule = null;
          _adminTabIndex = 3;
        });
      case AdminSidebarDestination.settings:
        setState(() {
          _activeAdminModule = null;
          _adminTabIndex = 4;
        });
      case AdminSidebarDestination.printerServer:
        setState(() => _activeAdminModule = 'Printer Server');
      case AdminSidebarDestination.menu:
        setState(() => _activeAdminModule = 'Menu');
      case AdminSidebarDestination.combos:
        setState(() => _activeAdminModule = 'Combo Meals');
      case AdminSidebarDestination.bogo:
        setState(() => _activeAdminModule = 'BOGO Offers');
      case AdminSidebarDestination.banquet:
        setState(() => _activeAdminModule = 'Banquet Management');
      case AdminSidebarDestination.zoneTables:
        setState(() => _activeAdminModule = 'Zone & Tables');
      case AdminSidebarDestination.loyaltyProgram:
        setState(() => _activeAdminModule = 'Loyalty Program');
      case AdminSidebarDestination.expenses:
        setState(() => _activeAdminModule = 'Expenses');
      case AdminSidebarDestination.attendanceSalary:
        setState(() => _activeAdminModule = 'Attendance & Salary');
      case AdminSidebarDestination.recipes:
        setState(() => _activeAdminModule = 'Recipes');
      case AdminSidebarDestination.stockManagement:
        setState(() => _activeAdminModule = 'Stock Management');
      case AdminSidebarDestination.auditLogs:
        setState(() => _activeAdminModule = 'Audit Logs');
      case AdminSidebarDestination.logs:
        setState(() => _activeAdminModule = 'Logs');
      case AdminSidebarDestination.backToPos:
        _exitAdminMode();
    }
  }

  void _showLogoutNotice() {
    AppStateScope.of(context).logout();
  }

  @override
  Widget build(BuildContext context) {
    if (_showAdminSplash) {
      return Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/images/logo.png',
                height: 54,
                fit: BoxFit.contain,
                semanticLabel: 'LiveRestro POS',
              ),
              const SizedBox(height: 14),
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: AppTheme.brandPlum,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final state = AppStateScope.of(context);
    if (_isAdminMode && !state.isAdminUser) {
      _isAdminMode = false;
    }
    final pendingCount =
        state.pendingQrOrders.length + state.refundsDue.length;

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
            title: Image.asset(
              'assets/images/logo.png',
              height: 24,
              fit: BoxFit.contain,
              semanticLabel: 'LiveRestro',
            ),
            actions: [
              if (!_isAdminMode) ...[
                Tooltip(
                  message: 'Search Bill by Number',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => showBillSearchDialog(
                      context,
                      onBackToTables: () => setState(() => _bottomNavIndex = 2),
                      onGoToDashboard: () => setState(() => _bottomNavIndex = 0),
                    ),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: const BoxDecoration(
                        color: Color(0xFFDBEAFE),
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.search_rounded,
                          size: 19,
                          color: Color(0xFF2563EB),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 34,
                  height: 34,
                  child: IconButton(
                    tooltip: 'Pending Orders (QR)',
                    padding: EdgeInsets.zero,
                    onPressed: () {
                      showDialog<void>(
                        context: context,
                        builder: (_) => const PendingOrdersDialog(),
                      );
                    },
                    icon: Badge(
                      isLabelVisible: pendingCount > 0,
                      backgroundColor: AppTheme.brandPlum,
                      label: Text('$pendingCount'),
                      child: const Icon(Icons.notifications_outlined,
                          size: 21, color: Color(0xFF374151)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: state.soundEnabled
                      ? 'Kitchen voice active'
                      : 'Kitchen voice muted',
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: state.soundEnabled
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFFEE2E2),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Icon(
                        state.soundEnabled
                            ? Icons.volume_up_rounded
                            : Icons.volume_off_rounded,
                        size: 19,
                        color: state.soundEnabled
                            ? const Color(0xFF15803D)
                            : const Color(0xFFDC2626),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (_isAdminMode)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF047857),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      minimumSize: const Size(0, 38),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _exitAdminMode,
                    icon: const Icon(Icons.point_of_sale, size: 17),
                    label: const Text('POS',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w800)),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: PopupMenuButton<String>(
                  tooltip: 'Account',
                  offset: const Offset(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  onSelected: (value) {
                    if (value == 'profile') {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const UserProfilePage(),
                        ),
                      );
                    } else if (value == 'logout') {
                      _showLogoutNotice();
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem<String>(
                      value: 'profile',
                      child: Row(
                        children: [
                          Icon(Icons.person_outline_rounded,
                              size: 19, color: Color(0xFF374151)),
                          SizedBox(width: 10),
                          Text('My Profile',
                              style: TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(height: 1),
                    const PopupMenuItem<String>(
                      value: 'logout',
                      child: Row(
                        children: [
                          Icon(Icons.logout_rounded,
                              size: 19, color: Color(0xFFDC2626)),
                          SizedBox(width: 10),
                          Text('Logout',
                              style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFDC2626))),
                        ],
                      ),
                    ),
                  ],
                  child: () {
                    final rawPhoto = state.currentUserPhotoBase64.isNotEmpty
                        ? state.currentUserPhotoBase64
                        : state.userPhotoForPhone(state.currentUserPhone);
                    ImageProvider? avatarImg;
                    if (rawPhoto.trim().isNotEmpty) {
                      try {
                        avatarImg = MemoryImage(base64Decode(rawPhoto.trim()));
                      } catch (_) {}
                    }
                    final initials = state.currentUserName
                        .trim()
                        .split(RegExp(r'\s+'))
                        .where((s) => s.isNotEmpty)
                        .take(2)
                        .map((s) => s[0].toUpperCase())
                        .join();
                    return CircleAvatar(
                      radius: 19,
                      backgroundColor: const Color(0xFFEDE9FE),
                      backgroundImage: avatarImg,
                      child: avatarImg == null
                          ? Text(
                              initials.isEmpty ? 'AD' : initials,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.brandPlum,
                              ),
                            )
                          : null,
                    );
                  }(),
                ),
              ),
            ],
          ),
          drawer: AppSidebarDrawer(
            isAdminMode: _isAdminMode,
            onSelectDestination: _handleDrawerDestination,
            onSelectAdminDestination: _handleAdminDrawerDestination,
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
                        onPressed: state.isSyncing
                            ? null
                            : () async {
                                await state.syncNow();
                                if (!context.mounted) return;
                                final err = state.lastApiError;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      state.pendingSyncCount == 0 && err == null
                                          ? 'Synced with live POS'
                                          : (err != null
                                              ? 'Sync issue: $err'
                                              : '${state.pendingSyncCount} item(s) still pending'),
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: Text(state.isSyncing ? 'Syncing...' : 'Sync Now'),
                      ),
                      TextButton(
                        onPressed:
                            state.isSyncing ? null : state.clearPendingSyncQueue,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: const Color(0xFFB45309),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: () {
                  if (_isAdminMode) {
                    if (_activeAdminModule != null) {
                      return switch (_activeAdminModule) {
                        'Zone & Tables' =>
                          PortalZonesTablesView(state: state),
                        'Menu' => const MenuManagementScreen(),
                        'Combo Meals' => const CombosPage(),
                        'BOGO Offers' => const BogoOffersScreen(),
                        'Banquet Management' =>
                          const BanquetManagementScreen(),
                        'Loyalty Program' =>
                          const LoyaltyProgramPage(embedded: true),
                        'Expenses' =>
                          const ExpenseManagementPage(embedded: true),
                        'Attendance & Salary' =>
                          const AttendanceSalaryPage(embedded: true),
                        'Recipes' => const RecipesPage(embedded: true),
                        'Stock Management' =>
                          const StockManagementPage(embedded: true),
                        'Audit Logs' => const AuditLogsPage(embedded: true),
                        'Logs' => const LogsAndAuditsPage(embedded: true),
                        'Printer Server' =>
                          const PrinterServerManagementPage(embedded: true),
                        _ => const DashboardScreen(),
                      };
                    }
                    return switch (_adminTabIndex) {
                      0 => const DashboardScreen(),
                      1 => PortalRolesManagementView(state: state),
                      2 => PortalStaffManagementView(state: state),
                      3 => const ReportsScreen(embedded: true),
                      _ => const AdminSettingsPortalPage(),
                    };
                  }
                  final visible = <int>[
                    if (state.hasPermission(AppPermission.viewDashboard)) 0,
                    if (state.hasPermission(AppPermission.viewBills)) 1,
                    if (state.hasPermission(AppPermission.createOrder)) 2,
                    if (state.hasPermission(AppPermission.viewKitchen)) 3,
                    if (state.hasAnyAdminPermission) 4,
                  ];
                  final activeIdx = visible.contains(_bottomNavIndex)
                      ? _bottomNavIndex
                      : (visible.isNotEmpty ? visible.first : 0);
                  return pages[activeIdx];
                }(),
              ),
            ],
          ),
          bottomNavigationBar: () {
            if (_isAdminMode) {
              return NavigationBar(
                selectedIndex: _adminTabIndex,
                onDestinationSelected: (pos) => setState(() {
                  _activeAdminModule = null;
                  _adminTabIndex = pos;
                }),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    selectedIcon: Icon(Icons.dashboard),
                    label: 'Dashboard',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.sell_outlined),
                    selectedIcon: Icon(Icons.sell),
                    label: 'Role',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.people_outline),
                    selectedIcon: Icon(Icons.people),
                    label: 'Staff',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.bar_chart_outlined),
                    selectedIcon: Icon(Icons.bar_chart),
                    label: 'Reports & Analysis',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings),
                    label: 'Setting',
                  ),
                ],
              );
            }
            final allDestinations = <(int, NavigationDestination)>[
              if (state.hasPermission(AppPermission.viewDashboard))
                (
                  0,
                  const NavigationDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    selectedIcon: Icon(Icons.dashboard),
                    label: 'Dashboard',
                  ),
                ),
              if (state.hasPermission(AppPermission.viewBills))
                (
                  1,
                  const NavigationDestination(
                    icon: Icon(Icons.receipt_long_outlined),
                    selectedIcon: Icon(Icons.receipt_long),
                    label: 'Bills',
                  ),
                ),
              if (state.hasPermission(AppPermission.createOrder))
                (
                  2,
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
                ),
              if (state.hasPermission(AppPermission.viewKitchen))
                (
                  3,
                  const NavigationDestination(
                    icon: Icon(Icons.soup_kitchen_outlined),
                    selectedIcon: Icon(Icons.soup_kitchen),
                    label: 'Kitchen',
                  ),
                ),
              if (state.hasAnyAdminPermission)
                (
                  4,
                  const NavigationDestination(
                    icon: Icon(Icons.admin_panel_settings_outlined),
                    selectedIcon: Icon(Icons.admin_panel_settings),
                    label: 'Admin',
                  ),
                ),
            ];
            if (allDestinations.length < 2) return null;
            final activePos = allDestinations
                .indexWhere((e) => e.$1 == _bottomNavIndex);
            return NavigationBar(
              selectedIndex: activePos >= 0 ? activePos : 0,
              onDestinationSelected: (pos) =>
                  _selectNavTab(allDestinations[pos].$1),
              destinations: allDestinations.map((e) => e.$2).toList(),
            );
          }(),
        ),
      ),
    );
  }
}

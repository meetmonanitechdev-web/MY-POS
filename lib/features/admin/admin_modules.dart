import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/api/live_restro_api.dart' show ApiException;
import '../../core/data/mock_data.dart';
import '../../core/data/rbac_models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/csv_downloader.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/code_dialog.dart';
import '../order_details/order_details_screen.dart';
import 'banquet_reports_page.dart';
import 'bogo_offers_screen.dart';
import 'menu_management_screen.dart';
import 'new_banquet_booking_page.dart';
import 'report_detail_page.dart';
import 'specialized_reports_pages.dart';

/// 1. Menu & Pricing Admin Screen (standalone route wrapper around MenuManagementScreen)
class MenuPricingScreen extends StatelessWidget {
  const MenuPricingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Menu & Pricing')),
      body: const MenuManagementScreen(),
    );
  }
}

typedef _ReportCard = ({
  String id,
  String title,
  String subtitle,
  IconData icon,
  Color border,
  Color bg,
  Color iconColor,
});

/// 2. Available Reports Hub (matches POS Web Reports Grid + Quick Access + Tips + Live Report Detail)
class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key, this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final reports = <_ReportCard>[
      (
        id: 'cashier_closing',
        title: 'Cashier Closing (Z-Report)',
        subtitle: 'Money received on a day and the cash that was counted',
        icon: Icons.point_of_sale_outlined,
        border: const Color(0xFFBBF7D0),
        bg: const Color(0xFFF0FDF4),
        iconColor: const Color(0xFF15803D),
      ),
      (
        id: 'daily',
        title: 'Daily Sales Report',
        subtitle: 'View sales, orders, and metrics for a specific day',
        icon: Icons.calendar_today_outlined,
        border: const Color(0xFFBFDBFE),
        bg: const Color(0xFFEFF6FF),
        iconColor: const Color(0xFF2563EB),
      ),
      (
        id: 'weekly',
        title: 'Weekly Sales Report',
        subtitle: 'Analyze weekly trends and daily breakdowns',
        icon: Icons.bar_chart_rounded,
        border: const Color(0xFFBBF7D0),
        bg: const Color(0xFFF0FDF4),
        iconColor: const Color(0xFF16A34A),
      ),
      (
        id: 'monthly',
        title: 'Monthly Sales Report',
        subtitle: 'Review monthly performance and weekly patterns',
        icon: Icons.trending_up_rounded,
        border: const Color(0xFFE5E7EB),
        bg: const Color(0xFFF9FAFB),
        iconColor: const Color(0xFF4F46E5),
      ),
      (
        id: 'items',
        title: 'Item-wise Sales Report',
        subtitle: 'Analyze sales and revenue by individual menu items',
        icon: Icons.restaurant_menu_outlined,
        border: const Color(0xFF99F6E4),
        bg: const Color(0xFFF0FDFA),
        iconColor: const Color(0xFF0D9488),
      ),
      (
        id: 'payments',
        title: 'Payment Breakdown',
        subtitle: 'Analyze payment methods and transaction distribution',
        icon: Icons.credit_card_outlined,
        border: const Color(0xFFFDE68A),
        bg: const Color(0xFFFFFBEB),
        iconColor: const Color(0xFFD97706),
      ),
      (
        id: 'staff',
        title: 'Staff Performance',
        subtitle: 'Track individual staff member performance metrics',
        icon: Icons.groups_outlined,
        border: const Color(0xFFFBCFE8),
        bg: const Color(0xFFFDF2F8),
        iconColor: const Color(0xFF7C3AED),
      ),
      (
        id: 'hourly',
        title: 'Hourly Distribution',
        subtitle: 'Understand peak hours and hourly sales patterns',
        icon: Icons.access_time_rounded,
        border: const Color(0xFFFDE68A),
        bg: const Color(0xFFFEFCE8),
        iconColor: const Color(0xFFCA8A04),
      ),
      (
        id: 'mod_items',
        title: 'Item Modifications',
        subtitle: 'Track all changes, deletions, and modifications to order items',
        icon: Icons.edit_note_rounded,
        border: const Color(0xFFE5E7EB),
        bg: const Color(0xFFF8FAFC),
        iconColor: const Color(0xFFEA580C),
      ),
      (
        id: 'mod_orders',
        title: 'Modified Orders',
        subtitle: 'Orders whose items were changed after the bill was generated',
        icon: Icons.edit_outlined,
        border: const Color(0xFFFED7AA),
        bg: const Color(0xFFFFF7ED),
        iconColor: const Color(0xFFD97706),
      ),
      (
        id: 'cancelled_kot',
        title: 'Cancelled KOT',
        subtitle: 'Items changed or removed after their KOT was sent to the kitchen',
        icon: Icons.block_rounded,
        border: const Color(0xFFFECACA),
        bg: const Color(0xFFFEF2F2),
        iconColor: const Color(0xFFDC2626),
      ),
      (
        id: 'order_details',
        title: 'Order Details',
        subtitle: 'View all orders with items and modifications - expandable order details',
        icon: Icons.list_alt_rounded,
        border: const Color(0xFFDDD6FE),
        bg: const Color(0xFFF5F3FF),
        iconColor: const Color(0xFF7C3AED),
      ),
      (
        id: 'order_types',
        title: 'Order Types',
        subtitle: 'Analyze order distribution by type (dine-in, takeaway, delivery, platforms)',
        icon: Icons.pie_chart_outline_rounded,
        border: const Color(0xFFA5F3FC),
        bg: const Color(0xFFECFEFF),
        iconColor: const Color(0xFF0891B2),
      ),
      (
        id: 'complimentary',
        title: 'Complimentary Orders',
        subtitle: 'Track complimentary orders and their impact on revenue',
        icon: Icons.card_giftcard_outlined,
        border: const Color(0xFFFECACA),
        bg: const Color(0xFFFFF1F2),
        iconColor: const Color(0xFFE11D48),
      ),
      (
        id: 'advanced',
        title: 'Advanced Analytics',
        subtitle: 'Custom date range with advanced filters and analytics',
        icon: Icons.analytics_outlined,
        border: const Color(0xFFC7D2FE),
        bg: const Color(0xFFEEF2FF),
        iconColor: const Color(0xFF4338CA),
      ),
    ];

    void openReport(String id, String title, {String? presetFilter}) {
      if (presetFilter != null) {
        AppStateScope.of(context).setDateFilter(presetFilter);
      }
      final Widget page = switch (id) {
        'cashier_closing' => const CashierClosingPage(),
        'order_details' => const OrderDetailsScreen(),
        'items' => const ItemWiseSalesReportPage(),
        'payments' => const PaymentBreakdownReportPage(),
        'hourly' => const HourlyDistributionReportPage(),
        'mod_items' => const ItemModificationsReportPage(),
        'mod_orders' => const AuditSummaryReportPage(isCancelledKot: false),
        'cancelled_kot' => const AuditSummaryReportPage(isCancelledKot: true),
        'order_types' => const OrderTypesReportPage(),
        _ => ReportDetailPage(reportId: id, title: title),
      };
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => page),
      );
    }

    Widget grid(List<_ReportCard> cards, ValueChanged<_ReportCard> onOpen) =>
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 900
                ? 3
                : (constraints.maxWidth >= 520 ? 2 : 1);
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                mainAxisExtent: 138,
              ),
              itemCount: cards.length,
              itemBuilder: (_, idx) {
                final r = cards[idx];
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => onOpen(r),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: r.border, width: 1.2),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: r.bg,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(r.icon, size: 18, color: r.iconColor),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                r.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: Text(
                            r.subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF4B5563),
                            ),
                          ),
                        ),
                        const Text(
                          'View Report →',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );

    final body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: const [
              Icon(Icons.assignment_outlined, size: 20, color: Color(0xFF374151)),
              SizedBox(width: 8),
              Text(
                'Available Reports',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 12),
          grid(reports, (r) => openReport(r.id, r.title)),
          for (final (name, icon, group) in [
            ...serverReports,
            if (AppStateScope.of(context)
                .hasPermission(AppPermission.viewInventory))
              ('Stock and Food Cost', Icons.inventory_2_outlined, stockReports),
          ])
            Container(
              margin: const EdgeInsets.only(top: 12),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ExpansionTile(
                  shape: const Border(),
                  leading: Icon(icon, size: 20, color: const Color(0xFF4338CA)),
                  title: Text('$name (${group.length})',
                      style: const TextStyle(
                          fontSize: 14.5, fontWeight: FontWeight.w800)),
                  childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  children: [
                    grid([
                      for (final r in group)
                        (
                          id: '',
                          title: r.title,
                          subtitle: r.subtitle,
                          icon: icon,
                          border: const Color(0xFFC7D2FE),
                          bg: const Color(0xFFEEF2FF),
                          iconColor: const Color(0xFF4338CA),
                        ),
                    ], (card) {
                      Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => ServerReportPage(
                          report:
                              group.firstWhere((r) => r.title == card.title),
                        ),
                      ));
                    }),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.bolt, size: 18, color: Color(0xFFD97706)),
                    SizedBox(width: 6),
                    Text(
                      'Quick Access',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _QuickAccessChip(
                      label: "Today's Report",
                      bg: const Color(0xFFDBEAFE),
                      fg: const Color(0xFF1D4ED8),
                      onTap: () => openReport(
                        'daily',
                        'Daily Sales Report',
                        presetFilter: "Today's Overview",
                      ),
                    ),
                    _QuickAccessChip(
                      label: 'This Week',
                      bg: const Color(0xFFDCFCE7),
                      fg: const Color(0xFF15803D),
                      onTap: () => openReport(
                        'weekly',
                        'Weekly Sales Report',
                        presetFilter: 'Last 7 Days',
                      ),
                    ),
                    _QuickAccessChip(
                      label: 'This Month',
                      bg: const Color(0xFFF3E8FF),
                      fg: const Color(0xFF7E22CE),
                      onTap: () => openReport(
                        'monthly',
                        'Monthly Sales Report',
                        presetFilter: 'This Month',
                      ),
                    ),
                    _QuickAccessChip(
                      label: 'Last 30 Days',
                      bg: const Color(0xFFFEF3C7),
                      fg: const Color(0xFFB45309),
                      onTap: () => openReport(
                        'advanced',
                        'Advanced Analytics',
                        presetFilter: 'Last 7 Days',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final tipCards = [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '💡 Tips for Better Analysis',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E3A8A),
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        '• Compare daily reports to identify peak sales days\n• Review item-wise performance to optimize your menu\n• Monitor payment trends to manage cash flow effectively',
                        style: TextStyle(fontSize: 12, color: Color(0xFF1E40AF)),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '🎯 Recommended Actions',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF78350F),
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        '• Export reports for detailed record keeping\n• Track cancelled KOTs & post-bill modifications\n• Check hourly patterns to schedule staff shifts',
                        style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                      ),
                    ],
                  ),
                ),
              ];
              if (constraints.maxWidth >= 650) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: tipCards[0]),
                    const SizedBox(width: 12),
                    Expanded(child: tipCards[1]),
                  ],
                );
              }
              return Column(
                children: [
                  tipCards[0],
                  const SizedBox(height: 10),
                  tipCards[1],
                ],
              );
            },
          ),
        ],
      );
    if (embedded) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('Available Reports')),
      body: body,
    );
  }
}

class _QuickAccessChip extends StatelessWidget {
  const _QuickAccessChip({
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
  });

  final String label;
  final Color bg;
  final Color fg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: fg,
          ),
        ),
      ),
    );
  }
}

/// 3. Tax & Discounts Screen (GST %, BOGO shortcut)
class TaxDiscountsScreen extends StatelessWidget {
  const TaxDiscountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    const rates = [0.0, 0.05, 0.12, 0.18];

    return Scaffold(
      appBar: AppBar(title: const Text('Tax & Discounts')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SeparateGstCard(
            cgstRate: state.cgstRate,
            sgstRate: state.sgstRate,
            onChanged: (cgst, sgst) {
              state.setCgstSgst(cgst: cgst, sgst: sgst);
              showAppToast(
                context,
                'Tax updated: CGST ${(cgst * 100).toStringAsFixed(1)}% + SGST ${(sgst * 100).toStringAsFixed(1)}%',
              );
            },
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Quick Total GST Presets (${(state.taxRate * 100).toStringAsFixed(1)}%)',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: rates.map((r) {
                      final pct = (r * 100).round();
                      return ChoiceChip(
                        label: Text('$pct% GST'),
                        selected: (state.taxRate - r).abs() < 0.001,
                        onSelected: (_) {
                          state.setTaxRate(r);
                          showAppToast(context, 'GST set to $pct%');
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.card_giftcard, color: Color(0xFFDC2626)),
              title: const Text(
                'BOGO Offers',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${state.bogoOffers.length} rule(s) configured',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const BogoOffersScreen(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 4. Staff & Roles Screen
class StaffRolesScreen extends StatefulWidget {
  const StaffRolesScreen({super.key});

  @override
  State<StaffRolesScreen> createState() => _StaffRolesScreenState();
}

class _StaffRolesScreenState extends State<StaffRolesScreen> {
  List<Map<String, dynamic>> _staff = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await AppStateScope.of(context).fetchStaffAdmin();
    if (!mounted) return;
    setState(() {
      _staff = list;
      _loading = false;
    });
  }

  Future<void> _addStaffDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final state = AppStateScope.of(context);
    // The server only knows the roles of this restaurant; there is one owner
    final roleNames = state.enableLiveSync
        ? [
            for (final r in state.roles)
              if (r.id != 'role_admin') r.name,
          ]
        : const ['Owner', 'Manager', 'Cashier', 'Waiter', 'Kitchen'];
    if (roleNames.isEmpty) {
      showAppToast(context, 'Make a role first under Roles & Permissions',
          isError: true);
      return;
    }
    var role = roleNames.contains('Waiter') ? 'Waiter' : roleNames.first;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setD) => AlertDialog(
          title: const Text('Add Staff Member'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Full Name *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                maxLength: 10,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: const InputDecoration(
                  labelText: 'Phone Number',
                  counterText: '',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: role,
                decoration: const InputDecoration(
                  labelText: 'Role',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: roleNames
                    .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setD(() => role = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dCtx).pop(true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && nameCtrl.text.trim().isNotEmpty && mounted) {
      final name = nameCtrl.text.trim();
      try {
        final code = await state.createStaffAdmin(
          name: name,
          role: role,
          phone: phoneCtrl.text.trim(),
        );
        if (mounted) {
          if (code.isEmpty) {
            showAppToast(context, '$name added');
          } else {
            await showStaffSetupCode(context, name, code);
          }
          if (mounted) await _load();
        }
      } on Exception catch (e) {
        if (mounted) {
          showAppToast(context, '$name not added: ${AppState.errorText(e)}',
              isError: true);
        }
      }
    }
    nameCtrl.dispose();
    phoneCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Staff & Roles'),
        actions: [
          FilledButton.icon(
            onPressed: _addStaffDialog,
            icon: const Icon(Icons.person_add_outlined, size: 18),
            label: const Text('Add'),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryOrange,
              foregroundColor: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _staff.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final s = _staff[idx];
                final active = (s['status'] ?? 'active') == 'active';
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      child: Text(
                        (s['name'] ?? 'S').toString().characters.first.toUpperCase(),
                      ),
                    ),
                    title: Text(
                      (s['name'] ?? 'Staff').toString(),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${s['role'] ?? 'Staff'}${(s['phone'] ?? '').toString().isNotEmpty ? ' • ${s['phone']}' : ''}',
                    ),
                    trailing: Switch(
                      value: active,
                      onChanged: (v) async {
                        final id = intOrNull(s['id']) ?? 0;
                        if (id > 0) {
                          try {
                            await AppStateScope.of(context).updateStaffAdmin(
                              id,
                              status: v ? 'active' : 'inactive',
                            );
                          } on Exception catch (e) {
                            if (context.mounted) {
                              showAppToast(context, AppState.errorText(e),
                                  isError: true);
                            }
                          }
                          if (mounted) await _load();
                        }
                      },
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// 5. Banquet Management Screen (6 KPI Cards + Interactive Monthly Calendar + Selected Date Bookings)
class BanquetManagementScreen extends StatefulWidget {
  const BanquetManagementScreen({super.key});

  @override
  State<BanquetManagementScreen> createState() =>
      _BanquetManagementScreenState();
}

class _BanquetManagementScreenState extends State<BanquetManagementScreen> {
  List<Map<String, dynamic>> _bookings = const [];
  bool _loading = true;
  late DateTime _visibleMonth;
  DateTime? _selectedDate;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _visibleMonth = DateTime(now.year, now.month, 1);
    _selectedDate = DateTime(now.year, now.month, now.day);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await AppStateScope.of(context).fetchBanquetsAdmin();
    if (!mounted) return;
    setState(() {
      _bookings = list;
      _loading = false;
    });
  }

  String _isoDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _openNewBookingPage({DateTime? initialDate}) async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => NewBanquetBookingPage(
          initialDate: initialDate ?? _selectedDate ?? DateTime.now(),
        ),
      ),
    );
    if (created == true && mounted) {
      await _load();
    }
  }

  /// Shows one booking with its items and payments; from there to the invoice and the edit form.
  Future<void> _openBooking(Map<String, dynamic> row) async {
    Map<String, dynamic>? found;
    final loaded = await savedOrToast(context, () async {
      found = await AppStateScope.of(context)
          .apiClient
          .fetchBanquet('${row['id'] ?? row['banquet_id']}');
    });
    if (!loaded || !mounted) return;
    final edit = await showDialog<bool>(
      context: context,
      builder: (_) => _BanquetDetailsDialog(detail: found!),
    );
    if (edit != true || !mounted) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => NewBanquetBookingPage(
          booking: Map<String, dynamic>.from(found!['banquet'] as Map),
        ),
      ),
    );
    if (changed == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    const monthNames = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    final active = _bookings.where((b) => b['status'] != 'Cancelled').toList();
    final cancelled = _bookings.where((b) => b['status'] == 'Cancelled').toList();
    final totalEstimated = active.fold<double>(
      0,
      (s, b) => s + (doubleOrNull(b['package_amount']) ?? 0.0),
    );
    final advanceCollected = active.fold<double>(
      0,
      (s, b) => s + (doubleOrNull(b['advance_paid']) ?? 0.0),
    );
    final totalCollected = active.fold<double>(0, (s, b) {
      final pkg = doubleOrNull(b['package_amount']) ?? 0.0;
      final adv = doubleOrNull(b['advance_paid']) ?? 0.0;
      return s + (b['status'] == 'Completed' ? pkg : adv);
    });
    final pendingAmt = (totalEstimated - totalCollected).clamp(0.0, totalEstimated);
    final confirmedCount = active.where((b) => b['status'] == 'Confirmed').length;
    final refundedAmt = cancelled.fold<double>(
      0,
      (s, b) => s + (doubleOrNull(b['advance_paid']) ?? 0.0),
    );

    final kpiCards = [
      (
        'Total Estimated',
        '₹${totalEstimated.toStringAsFixed(2)}',
        'Bookings: ${_bookings.length}',
        const Color(0xFFEFF6FF),
        const Color(0xFFBFDBFE),
        const Color(0xFF1D4ED8),
      ),
      (
        'Total Collected',
        '₹${totalCollected.toStringAsFixed(2)}',
        '$confirmedCount confirmed',
        const Color(0xFFF0FDF4),
        const Color(0xFFBBF7D0),
        const Color(0xFF15803D),
      ),
      (
        'Advance Collected',
        '₹${advanceCollected.toStringAsFixed(2)}',
        'First payment received',
        const Color(0xFFEEF2FF),
        const Color(0xFFC7D2FE),
        const Color(0xFF4338CA),
      ),
      (
        'Pending Amount',
        '₹${pendingAmt.toStringAsFixed(2)}',
        'Still to be collected',
        const Color(0xFFFFFBEB),
        const Color(0xFFFDE68A),
        const Color(0xFFD97706),
      ),
      (
        'Cancelled Bookings',
        '${cancelled.length}',
        'Refunded: ₹${refundedAmt.toStringAsFixed(2)}',
        const Color(0xFFFEF2F2),
        const Color(0xFFFECACA),
        const Color(0xFFDC2626),
      ),
      (
        'Refunded Amount',
        '₹${refundedAmt.toStringAsFixed(2)}',
        'From cancelled bookings',
        const Color(0xFFF5F3FF),
        const Color(0xFFDDD6FE),
        const Color(0xFF7C3AED),
      ),
    ];

    final byDate = <String, List<Map<String, dynamic>>>{};
    for (final b in _bookings) {
      final d = (b['event_date'] ?? '').toString();
      if (d.isNotEmpty) {
        byDate.putIfAbsent(d, () => []).add(b);
      }
    }

    final selKey = _selectedDate != null ? _isoDate(_selectedDate!) : null;
    final dayBookings = selKey != null
        ? (byDate[selKey] ?? const <Map<String, dynamic>>[])
        : _bookings;

    // Build 6-week calendar cells starting Sunday
    final firstDay = _visibleMonth;
    final leadingBlanks = firstDay.weekday % 7; // Sunday = 0
    final gridStart = firstDay.subtract(Duration(days: leadingBlanks));
    final cells = List<DateTime>.generate(
      42,
      (i) => gridStart.add(Duration(days: i)),
    );

    final calendarCard = Container(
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
                child: Text(
                  '${monthNames[_visibleMonth.month - 1]} ${_visibleMonth.year}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() {
                  _visibleMonth = DateTime(
                    _visibleMonth.year,
                    _visibleMonth.month - 1,
                    1,
                  );
                }),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(() {
                  _visibleMonth = DateTime(
                    _visibleMonth.year,
                    _visibleMonth.month + 1,
                    1,
                  );
                }),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
                .map(
                  (d) => Expanded(
                    child: Center(
                      child: Text(
                        d,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF4B5563),
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: 1.0,
            ),
            itemCount: cells.length,
            itemBuilder: (_, idx) {
              final cellDate = cells[idx];
              final inMonth = cellDate.month == _visibleMonth.month;
              final key = _isoDate(cellDate);
              final dayList = byDate[key] ?? const [];
              final isSelected = selKey == key;

              Color? dotColor;
              if (dayList.isNotEmpty) {
                final b = dayList.first;
                final pkg = doubleOrNull(b['package_amount']) ?? 0.0;
                final adv = doubleOrNull(b['advance_paid']) ?? 0.0;
                if (b['status'] == 'Completed' || (pkg > 0 && adv >= pkg)) {
                  dotColor = const Color(0xFF16A34A);
                } else if (adv > 0) {
                  dotColor = const Color(0xFFD97706);
                } else {
                  dotColor = const Color(0xFFDC2626);
                }
              }

              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _selectedDate = cellDate),
                child: Container(
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFFEFF6FF)
                        : (inMonth ? Colors.white : const Color(0xFFF3F4F6)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF2563EB)
                          : (inMonth
                              ? const Color(0xFFE5E7EB)
                              : const Color(0xFF93C5FD)),
                      width: isSelected ? 1.6 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${cellDate.day}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              isSelected ? FontWeight.w800 : FontWeight.w600,
                          color: inMonth
                              ? const Color(0xFF111827)
                              : const Color(0xFF9CA3AF),
                        ),
                      ),
                      if (dotColor != null) ...[
                        const SizedBox(height: 3),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 14,
            children: [
              _LegendDot(color: Color(0xFF16A34A), label: 'Paid'),
              _LegendDot(color: Color(0xFFD97706), label: 'Partial'),
              _LegendDot(color: Color(0xFFDC2626), label: 'Unpaid'),
            ],
          ),
        ],
      ),
    );

    final bookingsPanel = Container(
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
                child: Text(
                  selKey != null ? 'Bookings • $selKey' : 'Select a date',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _openNewBookingPage(),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.add, size: 17),
                label: const Text('New Booking'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (dayBookings.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No bookings on this date.',
                  style: TextStyle(color: Color(0xFF6B7280)),
                ),
              ),
            )
          else
            ...dayBookings.map((b) {
              final status = (b['status'] ?? 'Confirmed').toString();
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${b['customer_name']} • ${b['hall_name']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Chip(label: Text(status)),
                        ],
                      ),
                      Text(
                        'Guests: ${b['guest_count']} • Package: ₹${(doubleOrNull(b['package_amount']) ?? 0).toStringAsFixed(0)} • Advance: ₹${(doubleOrNull(b['advance_paid']) ?? 0).toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF4B5563),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Builder(
                        builder: (ctx) {
                          final pkg = doubleOrNull(b['package_amount']) ?? 0;
                          final paid = doubleOrNull(b['advance_paid']) ?? 0;
                          final remaining = (pkg - paid).clamp(0.0, pkg);
                          final isCancelled =
                              status.toLowerCase() == 'cancelled';
                          return Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              OutlinedButton(
                                onPressed: () => _openBooking(b),
                                child: const Text('Details'),
                              ),
                              if (!isCancelled && remaining > 0)
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF16A34A),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () async {
                                    final done = await _showBanquetPaymentDialog(
                                      context,
                                      bookingId: '${b['id'] ?? b['banquet_id']}',
                                      remaining: remaining,
                                      alreadyPaid: paid,
                                      totalDue: pkg,
                                    );
                                    if (done == true && mounted) await _load();
                                  },
                                  icon: const Icon(Icons.payments_outlined,
                                      size: 15),
                                  label: const Text('Record Payment',
                                      style: TextStyle(fontSize: 12)),
                                ),
                              if (!isCancelled && status != 'Confirmed')
                                OutlinedButton(
                                  onPressed: () async {
                                    await savedOrToast(
                                      context,
                                      () => AppStateScope.of(context)
                                          .updateBanquetStatusAdmin(
                                        '${b['id'] ?? b['banquet_id']}',
                                        'Confirmed',
                                      ),
                                    );
                                    if (mounted) await _load();
                                  },
                                  child: const Text('Confirmed'),
                                ),
                              if (!isCancelled && status != 'Completed')
                                OutlinedButton(
                                  onPressed: () async {
                                    await savedOrToast(
                                      context,
                                      () => AppStateScope.of(context)
                                          .updateBanquetStatusAdmin(
                                        '${b['id'] ?? b['banquet_id']}',
                                        'Completed',
                                      ),
                                    );
                                    if (mounted) await _load();
                                  },
                                  child: const Text('Completed'),
                                ),
                              if (!isCancelled)
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFFDC2626),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () async {
                                    final done = await _showBanquetCancelDialog(
                                      context,
                                      bookingId: '${b['id'] ?? b['banquet_id']}',
                                      totalAmount: pkg,
                                      totalPaid: paid,
                                    );
                                    if (done == true && mounted) await _load();
                                  },
                                  icon: const Icon(Icons.cancel_outlined,
                                      size: 15),
                                  label: const Text('Cancel Booking',
                                      style: TextStyle(fontSize: 12)),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Banquet Management'),
        actions: [
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const BanquetReportsPage(),
              ),
            ),
            icon: const Icon(Icons.bar_chart, size: 17),
            label: const Text('View Reports'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2563EB),
              foregroundColor: Colors.white,
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final cols = constraints.maxWidth >= 1000
                        ? 6
                        : (constraints.maxWidth >= 600 ? 3 : 2);
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                        mainAxisExtent: 102,
                      ),
                      itemCount: kpiCards.length,
                      itemBuilder: (_, idx) {
                        final (title, val, sub, bg, border, fg) = kpiCards[idx];
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF374151),
                                ),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  val,
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: fg,
                                  ),
                                ),
                              ),
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF6B7280),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 780) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 6, child: calendarCard),
                          const SizedBox(width: 14),
                          Expanded(flex: 4, child: bookingsPanel),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        calendarCard,
                        const SizedBox(height: 14),
                        bookingsPanel,
                      ],
                    );
                  },
                ),
              ],
            ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
        ),
      ],
    );
  }
}

class _SeparateGstCard extends StatefulWidget {
  const _SeparateGstCard({
    required this.cgstRate,
    required this.sgstRate,
    required this.onChanged,
  });

  final double cgstRate;
  final double sgstRate;
  final void Function(double cgst, double sgst) onChanged;

  @override
  State<_SeparateGstCard> createState() => _SeparateGstCardState();
}

class _SeparateGstCardState extends State<_SeparateGstCard> {
  late final TextEditingController _cgstCtrl;
  late final TextEditingController _sgstCtrl;

  @override
  void initState() {
    super.initState();
    _cgstCtrl = TextEditingController(
      text: (widget.cgstRate * 100).toStringAsFixed(1),
    );
    _sgstCtrl = TextEditingController(
      text: (widget.sgstRate * 100).toStringAsFixed(1),
    );
  }

  @override
  void didUpdateWidget(covariant _SeparateGstCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.cgstRate - widget.cgstRate).abs() > 0.0001) {
      _cgstCtrl.text = (widget.cgstRate * 100).toStringAsFixed(1);
    }
    if ((oldWidget.sgstRate - widget.sgstRate).abs() > 0.0001) {
      _sgstCtrl.text = (widget.sgstRate * 100).toStringAsFixed(1);
    }
  }

  @override
  void dispose() {
    _cgstCtrl.dispose();
    _sgstCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalPct = ((widget.cgstRate + widget.sgstRate) * 100).toStringAsFixed(1);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'CGST & SGST Settings (Total: $totalPct%)',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'Set CGST % and SGST % independently for all Dine-In, Pickup, and Delivery bills.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _cgstCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'CGST (%)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _sgstCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'SGST (%)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'CGST Quick Presets',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [0.0, 0.025, 0.06, 0.09, 0.14].map((r) {
                final pct = (r * 100).toStringAsFixed(r == 0.025 ? 1 : 0);
                return ChoiceChip(
                  label: Text('CGST $pct%'),
                  selected: (widget.cgstRate - r).abs() < 0.0005,
                  onSelected: (_) => widget.onChanged(r, widget.sgstRate),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            const Text(
              'SGST Quick Presets',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [0.0, 0.025, 0.06, 0.09, 0.14].map((r) {
                final pct = (r * 100).toStringAsFixed(r == 0.025 ? 1 : 0);
                return ChoiceChip(
                  label: Text('SGST $pct%'),
                  selected: (widget.sgstRate - r).abs() < 0.0005,
                  onSelected: (_) => widget.onChanged(widget.cgstRate, r),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  final cgstPct = double.tryParse(_cgstCtrl.text.trim()) ?? 0.0;
                  final sgstPct = double.tryParse(_sgstCtrl.text.trim()) ?? 0.0;
                  widget.onChanged(
                    (cgstPct / 100.0).clamp(0.0, 0.15),
                    (sgstPct / 100.0).clamp(0.0, 0.15),
                  );
                },
                child: const Text('Apply CGST & SGST'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One booking as the server has it. Closes with true to change the booking.
class _BanquetDetailsDialog extends StatefulWidget {
  const _BanquetDetailsDialog({required this.detail});

  final Map<String, dynamic> detail;

  @override
  State<_BanquetDetailsDialog> createState() => _BanquetDetailsDialogState();
}

class _BanquetDetailsDialogState extends State<_BanquetDetailsDialog> {
  bool _downloading = false;

  Future<void> _invoice(Map booking) async {
    setState(() => _downloading = true);
    final overlay = Overlay.of(context, rootOverlay: true);
    await savedOrToast(context, () async {
      final bytes = await AppStateScope.of(context)
          .apiClient
          .fetchBanquetInvoice('${booking['id']}');
      final message = await downloadFile(
        filename: 'Invoice_${booking['booking_reference'] ?? booking['id']}.pdf',
        bytes: bytes,
        mimeType: 'application/pdf',
      );
      showAppToastWithOverlay(overlay, message);
    });
    if (mounted) setState(() => _downloading = false);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.detail['banquet'] as Map;
    final items = [
      ...widget.detail['items'] as List? ?? const [],
    ].whereType<Map>();
    final payments = [
      ...widget.detail['payments'] as List? ?? const [],
    ].whereType<Map>();
    final total = doubleOrNull(b['estimated_amount']) ?? 0;
    final paid = payments.fold<double>(
        0, (s, p) => s + (doubleOrNull(p['amount_paid']) ?? 0));
    final status = '${b['status'] ?? 'pending'}';
    String day(Object? v) => '${v ?? ''}'.split(RegExp('[T ]')).first;
    String money(Object? v) => '₹${(doubleOrNull(v) ?? 0).toStringAsFixed(2)}';
    const heading = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800);

    Widget line(String label, String value) => value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 92,
                  child: Text(label,
                      style: const TextStyle(
                          fontSize: 12.5, color: Color(0xFF6B7280))),
                ),
                Expanded(
                  child: Text(value,
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          );

    Widget amount(String label, String value, [String? note]) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 12.5)),
                    if (note != null && note.isNotEmpty)
                      Text(note,
                          style: const TextStyle(
                              fontSize: 11, color: Color(0xFF6B7280))),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(value,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text('${b['booking_reference'] ?? 'Booking'}',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              line('Guest', '${b['guest_name'] ?? ''}'),
              line('Phone', '${b['guest_phone'] ?? ''}'),
              line('Email', '${b['guest_email'] ?? ''}'),
              line('Event', '${b['event_title'] ?? ''}'),
              line('Date', day(b['event_date'])),
              line('Time', '${b['event_time'] ?? ''}'.split(':').take(2).join(':')),
              line('Hall', '${b['location_address'] ?? ''}'),
              line('Guests', '${b['party_size'] ?? 0}'),
              line('Status', status[0].toUpperCase() + status.substring(1)),
              line('Notes', '${b['notes'] ?? ''}'),
              if (items.isNotEmpty) ...[
                const Divider(height: 20),
                const Text('Items', style: heading),
                for (final i in items)
                  amount(
                    '${i['item_name'] ?? 'Item'}',
                    money(i['amount']),
                    '${doubleOrNull(i['quantity'])?.toStringAsFixed(0) ?? 0} x ${money(i['rate'])}',
                  ),
              ],
              const Divider(height: 20),
              const Text('Payments', style: heading),
              for (final p in payments)
                amount(
                  '${p['payment_stage'] ?? ''}'.replaceFirstMapped(
                      RegExp('^.'), (m) => m[0]!.toUpperCase()),
                  '${money(p['amount_paid'])} of ${money(p['amount_due'])}',
                  [
                    if (day(p['payment_date']).isNotEmpty) day(p['payment_date']),
                    if ('${p['payment_method'] ?? ''}'.isNotEmpty)
                      '${p['payment_method']}'.replaceAll('_', ' '),
                    if ('${p['reference_id'] ?? ''}'.isNotEmpty)
                      '${p['reference_id']}',
                    if ('${p['notes'] ?? ''}'.isNotEmpty) '${p['notes']}',
                  ].join(' • '),
                ),
              const Divider(height: 20),
              amount('Total', money(total)),
              amount('Paid', money(paid)),
              if (status != 'cancelled')
                amount('Still to pay', money((total - paid).clamp(0, total))),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _downloading ? null : () => _invoice(b),
          child: Text(_downloading ? 'Downloading...' : 'Invoice'),
        ),
        if (status != 'cancelled')
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Edit'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

Future<bool?> _showBanquetPaymentDialog(
  BuildContext context, {
  required String bookingId,
  required double remaining,
  required double alreadyPaid,
  required double totalDue,
}) async {
  // The server takes a payment only on a stage that this booking has
  final due = <String, double>{};
  final loaded = await savedOrToast(context, () async {
    for (final p in await AppStateScope.of(context)
        .fetchBanquetPaymentsAdmin(bookingId)) {
      final left = (doubleOrNull(p['amount_due']) ?? 0) -
          (doubleOrNull(p['amount_paid']) ?? 0);
      if (left > 0) due['${p['payment_stage']}'] = left;
    }
    if (due.isEmpty) {
      throw const ApiException(
          400, 'This booking has no open payment on the server.');
    }
  });
  if (!loaded || !context.mounted) return null;
  var stage = due.keys.first;
  var method = 'cash';
  final today = DateTime.now();
  final defaultDate =
      '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
  final amountCtrl =
      TextEditingController(text: due[stage]!.toStringAsFixed(2));
  final dateCtrl = TextEditingController(text: defaultDate);
  final refCtrl = TextEditingController();
  final notesCtrl = TextEditingController();
  String? error;
  var saving = false;

  return showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Record Payment',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Total: ₹${totalDue.toStringAsFixed(2)}  •  Paid: ₹${alreadyPaid.toStringAsFixed(2)}  •  Remaining: ₹${remaining.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: stage,
                decoration: const InputDecoration(
                  labelText: 'Payment Stage',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final s in due.keys)
                    DropdownMenuItem(
                      value: s,
                      child: Text(s[0].toUpperCase() + s.substring(1)),
                    ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setModalState(() => stage = v);
                  amountCtrl.text = due[v]!.toStringAsFixed(2);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Amount to Collect (₹) *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: dateCtrl,
                decoration: const InputDecoration(
                  labelText: 'Payment Date (YYYY-MM-DD) *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(
                  labelText: 'Payment Method',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'upi', child: Text('UPI')),
                  DropdownMenuItem(
                      value: 'credit_card', child: Text('Credit Card')),
                  DropdownMenuItem(
                      value: 'debit_card', child: Text('Debit Card')),
                  DropdownMenuItem(
                      value: 'bank_transfer', child: Text('Bank Transfer')),
                  DropdownMenuItem(value: 'cheque', child: Text('Cheque')),
                  DropdownMenuItem(value: 'other', child: Text('Other')),
                ],
                onChanged: (v) {
                  if (v != null) setModalState(() => method = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: refCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reference ID (Optional)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (Optional)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!,
                    style: const TextStyle(
                        color: Color(0xFFB91C1C),
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A)),
            onPressed: saving
                ? null
                : () async {
                    final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
                    if (amt <= 0 || amt > due[stage]! + 0.01) {
                      setModalState(() => error =
                          'Enter an amount between 1 and ₹${due[stage]!.toStringAsFixed(2)}');
                      return;
                    }
                    setModalState(() {
                      saving = true;
                      error = null;
                    });
                    try {
                      await AppStateScope.of(context)
                          .recordBanquetPaymentAdmin(
                        id: bookingId,
                        paymentStage: stage,
                        amountPaid: amt,
                        paymentDate: dateCtrl.text.trim().isEmpty
                            ? defaultDate
                            : dateCtrl.text.trim(),
                        paymentMethod: method,
                        referenceId: refCtrl.text,
                        notes: notesCtrl.text,
                      );
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } on Exception catch (e) {
                      setModalState(() {
                        saving = false;
                        error = AppState.errorText(e);
                      });
                    }
                  },
            child: Text(saving ? 'Processing...' : 'Record Payment'),
          ),
        ],
      ),
    ),
  );
}

Future<bool?> _showBanquetCancelDialog(
  BuildContext context, {
  required String bookingId,
  required double totalAmount,
  required double totalPaid,
}) {
  var refundMode = 'none';
  var refundMethod = 'cash';
  var feePercent = 50.0;
  final refundCtrl =
      TextEditingController(text: totalPaid.toStringAsFixed(2));
  final feeCtrl = TextEditingController(
      text: (totalAmount * 0.5).toStringAsFixed(0));
  final reasonCtrl = TextEditingController();
  String? error;
  var saving = false;

  return showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Cancel Booking',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Total Package: ₹${totalAmount.toStringAsFixed(2)}  •  Paid: ₹${totalPaid.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
              ),
              if (totalPaid > 0) ...[
                const SizedBox(height: 12),
                const Text('Refund Options',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('No Refund'),
                      selected: refundMode == 'none',
                      onSelected: (_) =>
                          setModalState(() => refundMode = 'none'),
                    ),
                    ChoiceChip(
                      label: const Text('Full Refund'),
                      selected: refundMode == 'full',
                      onSelected: (_) => setModalState(() {
                        refundMode = 'full';
                        refundCtrl.text = totalPaid.toStringAsFixed(2);
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('Partial'),
                      selected: refundMode == 'partial',
                      onSelected: (_) =>
                          setModalState(() => refundMode = 'partial'),
                    ),
                  ],
                ),
              ],
              if (refundMode == 'partial') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: refundCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText:
                        'Refund Amount (Max: ₹${totalPaid.toStringAsFixed(0)})',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
              if (refundMode != 'none' && totalPaid > 0) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: refundMethod,
                  decoration: const InputDecoration(
                    labelText: 'Refund Method',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'upi', child: Text('UPI')),
                    DropdownMenuItem(
                        value: 'bank_transfer', child: Text('Bank Transfer')),
                    DropdownMenuItem(value: 'card', child: Text('Card')),
                    DropdownMenuItem(
                        value: 'credit', child: Text('Credit Note')),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => refundMethod = v);
                  },
                ),
              ],
              if (refundMode == 'none') ...[
                const SizedBox(height: 12),
                const Text('Cancellation Fee (%)',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [0.0, 25.0, 50.0, 100.0].map((p) {
                    return ChoiceChip(
                      label: Text('${p.toInt()}%'),
                      selected: feePercent == p,
                      onSelected: (_) => setModalState(() {
                        feePercent = p;
                        feeCtrl.text =
                            (totalAmount * p / 100).toStringAsFixed(0);
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: feeCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Cancellation Fee Amount (₹)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Cancellation Reason *',
                  hintText: 'e.g., Guest requested cancellation',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!,
                    style: const TextStyle(
                        color: Color(0xFFB91C1C),
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(ctx, false),
            child: const Text('Keep Booking'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626)),
            onPressed: saving
                ? null
                : () async {
                    final reason = reasonCtrl.text.trim();
                    if (reason.isEmpty) {
                      setModalState(
                          () => error = 'Cancellation reason is required');
                      return;
                    }
                    final refundAmt = refundMode == 'full'
                        ? totalPaid
                        : (refundMode == 'partial'
                            ? (double.tryParse(refundCtrl.text.trim()) ?? 0)
                                .clamp(0.0, totalPaid)
                            : 0.0);
                    final feeAmt = refundMode == 'none'
                        ? (double.tryParse(feeCtrl.text.trim()) ?? 0)
                        : 0.0;
                    setModalState(() {
                      saving = true;
                      error = null;
                    });
                    try {
                      await AppStateScope.of(context)
                          .cancelBanquetBookingAdmin(
                        id: bookingId,
                        cancellationReason: reason,
                        cancellationFee: feeAmt,
                        refundAmount: refundAmt,
                        refundMode: refundMode,
                        refundMethod: refundAmt > 0 ? refundMethod : null,
                      );
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    } on Exception catch (e) {
                      setModalState(() {
                        saving = false;
                        error = AppState.errorText(e);
                      });
                    }
                  },
            child: Text(saving ? 'Cancelling...' : 'Confirm Cancel'),
          ),
        ],
      ),
    ),
  ).whenComplete(() {
    refundCtrl.dispose();
    feeCtrl.dispose();
    reasonCtrl.dispose();
  });
}

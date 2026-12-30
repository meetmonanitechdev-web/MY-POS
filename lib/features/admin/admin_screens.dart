import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/data/rbac_models.dart';
import '../../core/printing/qr_image_picker.dart';
import '../../core/printing/receipt_printer.dart';
import '../../core/qr/qr_encoder.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';

/// Admin Dashboard & Control Center with role-gated management modules.
class AdminScreen extends StatelessWidget {
  const AdminScreen({
    super.key,
    required this.onOpenModule,
  });

  final void Function(String title, IconData icon) onOpenModule;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final modules = <(String, IconData, Color, Color, AppPermission)>[
      (
        'Management Dashboard',
        Icons.dashboard_customize_outlined,
        const Color(0xFFDBEAFE),
        const Color(0xFF1D4ED8),
        AppPermission.viewDashboard,
      ),
      (
        'Menu & Pricing',
        Icons.restaurant_menu,
        AppTheme.mintBg,
        AppTheme.mintAccent,
        AppPermission.manageMenu,
      ),
      (
        'Combo Meals',
        Icons.fastfood_outlined,
        const Color(0xFFEDE9FE),
        const Color(0xFF7C3AED),
        AppPermission.manageCombos,
      ),
      (
        'Roles & Permissions',
        Icons.admin_panel_settings_outlined,
        const Color(0xFFE0E7FF),
        const Color(0xFF4338CA),
        AppPermission.manageStaffRoles,
      ),
      (
        'Staff & Users',
        Icons.badge_outlined,
        AppTheme.periwinkleBg,
        AppTheme.periwinkleAccent,
        AppPermission.manageStaffRoles,
      ),
      (
        'Admin Settings',
        Icons.settings,
        AppTheme.pinkBg,
        AppTheme.pinkAccent,
        AppPermission.manageAdminSettings,
      ),
      (
        'Tax & Discounts',
        Icons.percent,
        AppTheme.amberBg,
        AppTheme.amberAccent,
        AppPermission.manageAdminSettings,
      ),
      (
        'BOGO Offers',
        Icons.card_giftcard,
        const Color(0xFFFEE2E2),
        const Color(0xFFDC2626),
        AppPermission.manageMenu,
      ),
      (
        'Reports',
        Icons.bar_chart,
        AppTheme.lavenderBg,
        AppTheme.lavenderAccent,
        AppPermission.viewReports,
      ),
      (
        'Banquet Management',
        Icons.celebration,
        AppTheme.skyBg,
        AppTheme.skyAccent,
        AppPermission.manageBanquet,
      ),
    ].where((m) => state.hasPermission(m.$5)).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Admin Dashboard',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    Text(
                      'Signed in as ${state.currentUserName} (${state.currentUserRole})',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3E8FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${state.roles.length} Roles • ${state.staffUsers.where((u) => u.isActive).length} Staff',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.brandPlum,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _AdminStatPill(
                label: 'Menu Items',
                value: '${state.menuItems.length}',
                color: AppTheme.mintAccent,
              ),
              _AdminStatPill(
                label: 'Combos',
                value:
                    '${state.menuItems.where((m) => m.category.toLowerCase() == 'combos').length}',
                color: const Color(0xFF7C3AED),
              ),
              _AdminStatPill(
                label: 'GST Rate',
                value: '${state.taxPercent}%',
                color: AppTheme.amberAccent,
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 900
                  ? 4
                  : (constraints.maxWidth >= 600 ? 3 : 2);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  mainAxisExtent: 108,
                ),
                itemCount: modules.length,
                itemBuilder: (context, index) {
                  final (title, icon, bg, accent, _) = modules[index];
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onOpenModule(title, icon),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: accent.withAlpha(60)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Icon(icon, color: accent),
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: Color(0xFF1F2937),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AdminStatPill extends StatelessWidget {
  const _AdminStatPill({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Interactive Settings screen for API Server URL & Outlet selection.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _urlController;
  late final TextEditingController _printerHostCtrl;
  late final TextEditingController _printerPortCtrl;
  late final TextEditingController _printerWinCtrl;
  String _lastSyncedUrl = '';
  bool _initialized = false;
  PrinterDiagnostics? _printerDiag;
  bool _checkingPrinters = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    final apiUrl = state.apiBaseUrl;
    if (!_initialized) {
      _lastSyncedUrl = apiUrl;
      _urlController = TextEditingController(text: apiUrl);
      _printerHostCtrl = TextEditingController(text: state.printerHost);
      _printerPortCtrl = TextEditingController(text: '${state.printerPort}');
      _printerWinCtrl = TextEditingController(text: state.printerWindowsName);
      _initialized = true;
      _refreshPrinterDiagnostics();
    } else if (apiUrl != _lastSyncedUrl && _urlController.text == _lastSyncedUrl) {
      _urlController.text = apiUrl;
      _lastSyncedUrl = apiUrl;
    }
  }

  Future<void> _refreshPrinterDiagnostics() async {
    if (_checkingPrinters) return;
    _checkingPrinters = true;
    try {
      final diag = await ReceiptPrinter.getPrinterDiagnostics();
      if (!mounted) return;
      setState(() => _printerDiag = diag);
    } finally {
      _checkingPrinters = false;
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _printerHostCtrl.dispose();
    _printerPortCtrl.dispose();
    _printerWinCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickBluetoothPrinter(AppState state) async {
    try {
      var devices = <BluetoothPrinterDevice>[];
      var loading = true;
      var scanning = false;
      var startedLoad = false;
      String? loadError;

      final picked = await showDialog<BluetoothPrinterDevice>(
        context: context,
        builder: (dCtx) => StatefulBuilder(
          builder: (dCtx, setDlgState) {
            if (!startedLoad) {
              startedLoad = true;
              ReceiptPrinter.listBluetoothPrinters()
                  .timeout(const Duration(seconds: 6), onTimeout: () => const [])
                  .then((res) {
                if (!dCtx.mounted) return;
                setDlgState(() {
                  devices = res;
                  loading = false;
                });
              }).catchError((e) {
                if (!dCtx.mounted) return;
                setDlgState(() {
                  loading = false;
                  loadError = e.toString();
                });
              });
            }
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.bluetooth, color: AppTheme.brandPlum, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Select Bluetooth Printer',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 340,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            scanning
                                ? 'Scanning nearby Bluetooth / BLE...'
                                : (loading
                                    ? 'Checking paired devices...'
                                    : '${devices.length} device(s) found'),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF4B5563),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: scanning
                              ? null
                              : () async {
                                  setDlgState(() {
                                    scanning = true;
                                    loadError = null;
                                  });
                                  try {
                                    final scanned =
                                        await ReceiptPrinter.scanBluetoothPrinters()
                                            .timeout(
                                              const Duration(seconds: 10),
                                              onTimeout: () => const [],
                                            );
                                    if (dCtx.mounted) {
                                      setDlgState(() {
                                        if (scanned.isNotEmpty) {
                                          devices = scanned;
                                        }
                                        scanning = false;
                                      });
                                    }
                                  } catch (e) {
                                    if (dCtx.mounted) {
                                      setDlgState(() {
                                        scanning = false;
                                        loadError = e.toString();
                                      });
                                    }
                                  }
                                },
                          icon: scanning
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.radar, size: 16),
                          label: Text(scanning ? 'Scanning' : 'Scan Nearby'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (loadError != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          loadError!,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFFB91C1C),
                          ),
                        ),
                      ),
                    if (loading && devices.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (devices.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Text(
                          scanning
                              ? 'Searching for nearby printers...\nKeep thermal printer switched ON.'
                              : 'No paired printers shown.\nTurn ON Bluetooth & printer power, then tap "Scan Nearby".',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: devices.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final d = devices[idx];
                            final isCurrent = d.address == state.printerBtAddress;
                            final badge = d.isPrinter
                                ? (d.transport == 'ble' ? 'BLE Printer' : 'Printer')
                                : (d.paired ? 'Paired' : 'Nearby');
                            return ListTile(
                              dense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              leading: Icon(
                                d.isPrinter
                                    ? Icons.print_outlined
                                    : Icons.bluetooth,
                                color: isCurrent
                                    ? AppTheme.brandPlum
                                    : (d.isPrinter
                                        ? AppTheme.onlineGreen
                                        : const Color(0xFF4B5563)),
                              ),
                              title: Text(
                                d.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                '${d.address} • $badge',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              trailing: isCurrent
                                  ? const Icon(
                                      Icons.check_circle,
                                      color: AppTheme.onlineGreen,
                                      size: 18,
                                    )
                                  : (!d.paired && d.transport != 'ble'
                                      ? const Text(
                                          'Pair',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: AppTheme.brandPlum,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        )
                                      : null),
                              onTap: () => Navigator.of(dCtx).pop(d),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dCtx).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        ),
      );
      if (picked != null && mounted) {
        if (!picked.paired && picked.transport != 'ble') {
          await ReceiptPrinter.pairBluetoothDevice(picked.address);
        }
        state.setPrinterConfig(btName: picked.name, btAddress: picked.address);
        _refreshPrinterDiagnostics();
        if (!mounted) return;
        showAppToast(context, 'Bluetooth printer set: ${picked.name}');
      }
    } catch (e) {
      if (mounted) showAppToast(context, 'Bluetooth scan error: $e', isError: true);
    }
  }

  Future<void> _pickUsbPrinter(AppState state) async {
    try {
      final devices = await ReceiptPrinter.listUsbPrinters();
      if (!mounted) return;
      if (devices.isEmpty) {
        showAppToast(
          context,
          'No USB Type-C / OTG printer detected — plug cable & enable OTG in phone Settings',
          isError: true,
        );
        return;
      }
      final picked = await showDialog<UsbPrinterDevice>(
        context: context,
        builder: (dCtx) => AlertDialog(
          title: const Text('Select USB Type-C Printer'),
          content: SizedBox(
            width: 320,
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: devices.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, idx) {
                final d = devices[idx];
                final isCurrent = d.vendorId == state.printerUsbVendorId &&
                    d.productId == state.printerUsbProductId &&
                    state.printerUsbVendorId != 0;
                return ListTile(
                  dense: true,
                  leading: Icon(
                    Icons.usb,
                    color: isCurrent ? AppTheme.brandPlum : const Color(0xFF4B5563),
                  ),
                  title: Text(d.productName, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'VID: ${d.vendorId.toRadixString(16).toUpperCase()} • PID: ${d.productId.toRadixString(16).toUpperCase()}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: isCurrent
                      ? const Icon(Icons.check_circle, color: AppTheme.onlineGreen, size: 18)
                      : null,
                  onTap: () => Navigator.of(dCtx).pop(d),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
      if (picked != null && mounted) {
        state.setPrinterConfig(
          usbName: picked.productName,
          usbVendorId: picked.vendorId,
          usbProductId: picked.productId,
        );
        showAppToast(context, 'USB printer set: ${picked.productName}');
      }
    } catch (e) {
      if (mounted) showAppToast(context, 'USB scan error: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);

    final body = SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          state.isApiConnected
                              ? Icons.cloud_done
                              : Icons.cloud_off,
                          color: state.isApiConnected
                              ? AppTheme.onlineGreen
                              : AppTheme.amberAccent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            state.isApiConnected
                                ? 'Connected to LiveRestro API (${state.activeRestaurantName})'
                                : 'API Offline — Running Locally',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _urlController,
                      decoration: const InputDecoration(
                        labelText: 'Backend API Base URL',
                        hintText: 'http://127.0.0.1:8080',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Saved automatically across app restarts. Tip: Over Wi-Fi enter your PC IP (e.g. 192.168.29.12) or tap Auto-Find Server.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: state.isSyncing || state.isDiscoveringServer
                                ? null
                                : () async {
                                    final found = await state.discoverServer();
                                    if (!mounted) return;
                                    if (found != null) {
                                      _urlController.text = found;
                                    }
                                    showAppToast(
                                      this.context,
                                      found != null
                                          ? 'Found & saved server: $found'
                                          : 'No LiveRestro server found on local Wi-Fi.',
                                    );
                                  },
                            icon: state.isDiscoveringServer
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.wifi_find, size: 18),
                            label: Text(
                              state.isDiscoveringServer
                                  ? 'Scanning...'
                                  : 'Auto-Find',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.primaryOrange,
                            ),
                            onPressed: state.isSyncing
                                ? null
                                : () async {
                                    await state.updateApiBaseUrl(
                                      _urlController.text,
                                    );
                                    if (!mounted) return;
                                    _urlController.text = state.apiBaseUrl;
                                    showAppToast(
                                      this.context,
                                      state.isApiConnected
                                          ? 'Saved & synced: ${state.apiBaseUrl}'
                                          : 'Saved ${state.apiBaseUrl}, but API unreachable',
                                    );
                                  },
                            icon: const Icon(Icons.sync, size: 18),
                            label: const Text('Save & Sync'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (state.outlets.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: state.outlets
                            .any((o) => o.id == state.selectedOutletId)
                        ? state.selectedOutletId
                        : state.outlets.first.id,
                    decoration: const InputDecoration(
                      labelText: 'Active Restaurant / Outlet',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: state.outlets
                        .map(
                          (o) => DropdownMenuItem<int>(
                            value: o.id,
                            child: Text(
                              '${o.name} (${o.billCount} bills)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) state.setOutlet(v);
                    },
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            _RestaurantProfileCard(state: state),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text(
                      'Show Item Prices in POS Menu',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Saved automatically across restarts and screens',
                    ),
                    value: state.showMenuPrices,
                    onChanged: (_) => state.toggleShowMenuPrices(),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text(
                      'Kitchen Voice Alerts',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'Only announces new orders when Kitchen Display is open',
                    ),
                    value: state.soundEnabled,
                    onChanged: (_) => state.toggleSound(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.print_outlined, color: AppTheme.brandPlum),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Receipt & KOT Printer Driver',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Detect Printers',
                          visualDensity: VisualDensity.compact,
                          onPressed: _refreshPrinterDiagnostics,
                          icon: const Icon(Icons.refresh, size: 18),
                        ),
                      ],
                    ),
                    if (_printerDiag != null && _printerDiag!.bluetoothSupported) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'BT: ${_printerDiag!.bluetoothEnabled ? (_printerDiag!.btConnectGranted ? "ON (${_printerDiag!.pairedPrinterCount} printer / ${_printerDiag!.pairedCount} paired)" : "Permission needed") : "OFF"}  •  USB: ${_printerDiag!.usbCount > 0 ? "${_printerDiag!.usbPrinterCount} printer (${_printerDiag!.usbSummary})" : "None plugged"}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF374151),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    DropdownButtonFormField<PrinterDriverMode>(
                      isExpanded: true,
                      initialValue: state.printerDriverMode,
                      decoration: const InputDecoration(
                        labelText: 'Printer Driver Mode',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: PrinterDriverMode.values
                          .map(
                            (m) => DropdownMenuItem(
                              value: m,
                              child: Text(m.label, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                      onChanged: (m) {
                        if (m != null) state.setPrinterConfig(mode: m);
                      },
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'Paper Width:',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF4B5563),
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('58mm (32ch)'),
                          selected: state.printerPaperWidthMm == 58,
                          onSelected: (_) =>
                              state.setPrinterConfig(paperWidthMm: 58),
                        ),
                        ChoiceChip(
                          label: const Text('76mm (42ch)'),
                          selected: state.printerPaperWidthMm == 76,
                          onSelected: (_) =>
                              state.setPrinterConfig(paperWidthMm: 76),
                        ),
                        ChoiceChip(
                          label: const Text('80mm (48ch)'),
                          selected: state.printerPaperWidthMm == 80,
                          onSelected: (_) =>
                              state.setPrinterConfig(paperWidthMm: 80),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text(
                        'Auto-Cut Paper',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Feeds receipt & triggers cutter after every Bill/KOT',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: state.printerAutoCut,
                      onChanged: (v) => state.setPrinterConfig(autoCut: v),
                    ),
                    if (state.printerDriverMode == PrinterDriverMode.bluetooth ||
                        state.printerDriverMode == PrinterDriverMode.silentAuto) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.bluetooth,
                              size: 18,
                              color: AppTheme.brandPlum,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    state.printerBtAddress.isEmpty
                                        ? 'No Bluetooth Printer Selected'
                                        : (state.printerBtName.isNotEmpty
                                            ? state.printerBtName
                                            : 'Bluetooth Printer'),
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    state.printerBtAddress.isEmpty
                                        ? 'Pair in Android Settings or tap Pick BT'
                                        : state.printerBtAddress,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF6B7280),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (state.printerBtAddress.isNotEmpty)
                              IconButton(
                                tooltip: 'Clear Bluetooth printer',
                                icon: const Icon(Icons.close, size: 17),
                                onPressed: () => state.setPrinterConfig(
                                  btName: '',
                                  btAddress: '',
                                ),
                              ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => _pickBluetoothPrinter(state),
                              child: const Text('Pick BT'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (state.printerDriverMode == PrinterDriverMode.usbOtg ||
                        state.printerDriverMode == PrinterDriverMode.silentAuto) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.usb,
                              size: 18,
                              color: AppTheme.brandPlum,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    state.printerUsbVendorId == 0
                                        ? 'USB Type-C / OTG Auto-Detect'
                                        : (state.printerUsbName.isNotEmpty
                                            ? state.printerUsbName
                                            : 'USB Thermal Printer'),
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    state.printerUsbVendorId == 0
                                        ? 'Plug thermal printer via Type-C OTG cable to auto-print'
                                        : 'VID ${state.printerUsbVendorId.toRadixString(16).toUpperCase()} : PID ${state.printerUsbProductId.toRadixString(16).toUpperCase()}',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF6B7280),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (state.printerUsbVendorId != 0)
                              IconButton(
                                tooltip: 'Clear USB printer',
                                icon: const Icon(Icons.close, size: 17),
                                onPressed: () => state.setPrinterConfig(
                                  usbName: '',
                                  usbVendorId: 0,
                                  usbProductId: 0,
                                ),
                              ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => _pickUsbPrinter(state),
                              child: const Text('Pick USB'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (state.printerDriverMode == PrinterDriverMode.escposTcp ||
                        state.printerDriverMode == PrinterDriverMode.silentAuto) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: _printerHostCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Printer LAN IP (optional)',
                                hintText: '192.168.1.200',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _printerPortCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Port',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (state.printerDriverMode ==
                        PrinterDriverMode.windowsSpooler) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _printerWinCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Windows Printer Name (optional)',
                          hintText: 'Leave blank for default Windows printer',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (state.printerDriverMode != PrinterDriverMode.previewOnly &&
                            state.printerDriverMode !=
                                PrinterDriverMode.systemSpooler) ...[
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 12,
                                ),
                              ),
                              onPressed: () {
                                state.setPrinterConfig(
                                  host: _printerHostCtrl.text,
                                  port: int.tryParse(_printerPortCtrl.text) ?? 9100,
                                  windowsName: _printerWinCtrl.text,
                                );
                                showAppToast(context, 'Printer settings saved');
                              },
                              child: const Text(
                                'Save Printer',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 12,
                              ),
                            ),
                            onPressed: () {
                              state.setPrinterConfig(
                                host: _printerHostCtrl.text,
                                port: int.tryParse(_printerPortCtrl.text) ?? 9100,
                                windowsName: _printerWinCtrl.text,
                              );
                              final sampleOrder = OrderRecord(
                                id: 'TEST-1',
                                billNumber: 'TEST-100',
                                tableName: 'Test Table 1',
                                customerName: 'Sample Guest',
                                orderType: OrderType.dineIn,
                                bucket: BillBucket.recent,
                                statusLabel: 'Open',
                                paymentMethod: PaymentMethodType.cash,
                                itemsCount: 2,
                                subtotal: 450,
                                discount: 0,
                                tax: 450 * state.taxRate,
                                createdAt: DateTime.now(),
                                items: const [
                                  OrderLineItem(
                                    name: 'Paneer Tikka',
                                    quantity: 1,
                                    unitPrice: 320,
                                  ),
                                  OrderLineItem(
                                    name: 'Butter Naan',
                                    quantity: 2,
                                    unitPrice: 65,
                                  ),
                                ],
                              );
                              ReceiptPrinter.printBill(
                                context,
                                state,
                                sampleOrder,
                                openPreviewIfDesktop: true,
                              );
                            },
                            icon: const Icon(Icons.receipt_long_outlined, size: 17),
                            label: const Text(
                              'Test Print Bill',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('API & Store Settings')),
      body: body,
    );
  }
}

class _RestaurantProfileCard extends StatefulWidget {
  const _RestaurantProfileCard({required this.state});

  final AppState state;

  @override
  State<_RestaurantProfileCard> createState() => _RestaurantProfileCardState();
}

class _RestaurantProfileCardState extends State<_RestaurantProfileCard> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _taglineCtrl;
  late final TextEditingController _addrCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _gstinCtrl;
  late final TextEditingController _fssaiCtrl;
  late final TextEditingController _footerCtrl;
  late final TextEditingController _upiCtrl;
  bool _uploadingQr = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.state.activeRestaurantName);
    _taglineCtrl = TextEditingController(text: widget.state.restaurantTagline);
    _addrCtrl = TextEditingController(text: widget.state.restaurantAddress);
    _phoneCtrl = TextEditingController(text: widget.state.restaurantPhone);
    _gstinCtrl = TextEditingController(text: widget.state.restaurantGstin);
    _fssaiCtrl = TextEditingController(text: widget.state.restaurantFssai);
    _footerCtrl = TextEditingController(text: widget.state.restaurantFooter);
    _upiCtrl = TextEditingController(text: widget.state.merchantUpiId);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _taglineCtrl.dispose();
    _addrCtrl.dispose();
    _phoneCtrl.dispose();
    _gstinCtrl.dispose();
    _fssaiCtrl.dispose();
    _footerCtrl.dispose();
    _upiCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndSaveQr() async {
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
      widget.state.setRestaurantProfile(
        qrBase64: b64,
        qrEscPosBase64: escpos,
      );
      showAppToast(context, 'Payment QR photo saved for bills');
    } finally {
      if (mounted) setState(() => _uploadingQr = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.storefront_outlined,
                    size: 19, color: AppTheme.brandPlum),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Outlet / Restaurant Details (Shown on Bills)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Restaurant / Outlet Name *',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _taglineCtrl,
              decoration: const InputDecoration(
                labelText: 'Restaurant Tagline (e.g. GOOD FOOD. GREAT MEMORIES.)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _addrCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Restaurant Address',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone Number',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _gstinCtrl,
                    decoration: const InputDecoration(
                      labelText: 'GSTIN',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _fssaiCtrl,
                    decoration: const InputDecoration(
                      labelText: 'FSSAI Number',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _footerCtrl,
              decoration: const InputDecoration(
                labelText: 'Bill Footer Note',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _upiCtrl,
              onChanged: (v) {
                widget.state.setRestaurantProfile(upiId: v);
                setState(() {});
              },
              decoration: const InputDecoration(
                labelText: 'Merchant UPI ID (Exact-Amount Bill QR)',
                hintText: 'e.g., merchant@okicici',
                helperText: 'Automatically generates UPI QR with exact bill total',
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
                          ? widget.state.activeRestaurantName
                          : _nameCtrl.text.trim(),
                      amount: 100,
                      billNumber: 'PREVIEW',
                    ),
                    size: 56,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Live UPI QR active for ${_upiCtrl.text.trim()} (prints exact total on every bill & split)',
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
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Row(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: widget.state.paymentQrBase64.isNotEmpty
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(7),
                            child: Image.memory(
                              base64Decode(widget.state.paymentQrBase64),
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.qr_code_2,
                                size: 32,
                                color: Colors.grey,
                              ),
                            ),
                          )
                        : const Icon(
                            Icons.qr_code_2,
                            size: 32,
                            color: Colors.grey,
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Payment QR Code',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.state.paymentQrBase64.isNotEmpty
                              ? 'Printed at the bottom of bills for customer payment'
                              : 'Upload your UPI / payment QR photo to print on bills',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.grey.shade700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _uploadingQr ? null : _pickAndSaveQr,
                              icon: _uploadingQr
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.upload_outlined, size: 16),
                              label: Text(
                                widget.state.paymentQrBase64.isNotEmpty
                                    ? 'Change QR'
                                    : 'Upload QR Photo',
                              ),
                            ),
                            if (widget.state.paymentQrBase64.isNotEmpty)
                              TextButton.icon(
                                onPressed: () {
                                  widget.state.setRestaurantProfile(
                                    qrBase64: '',
                                    qrEscPosBase64: '',
                                  );
                                  showAppToast(context, 'Payment QR removed');
                                },
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 16,
                                  color: Colors.red,
                                ),
                                label: const Text(
                                  'Remove',
                                  style: TextStyle(color: Colors.red),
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
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.brandPlum,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  widget.state.setRestaurantProfile(
                    name: _nameCtrl.text,
                    tagline: _taglineCtrl.text,
                    address: _addrCtrl.text,
                    phone: _phoneCtrl.text,
                    gstin: _gstinCtrl.text,
                    fssai: _fssaiCtrl.text,
                    footer: _footerCtrl.text,
                    upiId: _upiCtrl.text,
                  );
                  showAppToast(context, 'Restaurant details saved');
                },
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('Save Outlet Details'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

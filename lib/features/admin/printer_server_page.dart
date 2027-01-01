import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import 'printer_dishes_dialog.dart';

class _PrintJobItem {
  _PrintJobItem({
    required this.jobId,
    required this.type,
    required this.printer,
    required this.status,
    required this.created,
  });

  final String jobId;
  final String type;
  final String printer;
  String status;
  final String created;
}

class _ConfiguredPrinterItem {
  _ConfiguredPrinterItem({
    this.serverId,
    required this.name,
    required this.role,
    required this.type,
    required this.connection,
    required this.device,
    this.enabled = true,
    this.printMode = '',
  });

  String? serverId;

  /// Only for a KOT printer that is not the main one: 'complete' or 'category-wise'.
  String printMode;
  String name;
  String role;
  String type;
  String connection;
  String device;
  bool enabled;
}

class PrinterServerManagementPage extends StatefulWidget {
  const PrinterServerManagementPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<PrinterServerManagementPage> createState() =>
      _PrinterServerManagementPageState();
}

class _PrinterServerManagementPageState
    extends State<PrinterServerManagementPage> {
  bool _serverConnected = false;
  bool _checking = false;
  bool _initializedJobs = false;
  String _printerToken = '';
  final List<_PrintJobItem> _jobs = <_PrintJobItem>[];
  final List<_ConfiguredPrinterItem> _printers = <_ConfiguredPrinterItem>[
    _ConfiguredPrinterItem(
      name: 'Default Bill Printer',
      role: 'Bill Only',
      type: 'thermal',
      connection: 'usb',
      device: '_80Series2',
    ),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedJobs) {
      _initializedJobs = true;
      final state = AppStateScope.of(context);
      if (state.enableLiveSync) {
        _printers.clear();
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted) return;
          await state.syncPriority2LiveModules();
          if (mounted) _showServerPrinters(state);
          await _loadServer(state);
        });
        return;
      }
      for (final o in state.allOrders.take(10)) {
        _jobs.add(
          _PrintJobItem(
            jobId: '#${o.billNumber.replaceAll(RegExp(r'[^0-9]'), '').padLeft(6, '1')}',
            type: 'Bill',
            printer: 'Default Bill Printer',
            status: 'PENDING',
            created:
                '${o.createdAt.hour.toString().padLeft(2, '0')}:${o.createdAt.minute.toString().padLeft(2, '0')}',
          ),
        );
      }
      if (_jobs.isEmpty) {
        _jobs.add(
          _PrintJobItem(
            jobId: '#16523745',
            type: 'Bill',
            printer: 'Default Bill Printer',
            status: 'PENDING',
            created: 'Today',
          ),
        );
      }
    }
  }

  void _showServerPrinters(AppState state) {
    setState(() {
      _printers
        ..clear()
        ..addAll(state.livePrinters.map((p) => _ConfiguredPrinterItem(
              serverId: (p['id'] ?? p['printer_id'])?.toString(),
              name: (p['printer_name'] ?? p['name'] ?? 'Printer').toString(),
              role: (p['role'] ?? 'Bill & KOT').toString(),
              type: (p['type'] ?? 'thermal').toString(),
              connection: (p['connection_type'] ?? p['connection'] ?? 'network')
                  .toString(),
              device: (p['device_path'] ?? p['device'] ?? '').toString(),
              enabled: p['is_enabled'] != false &&
                  p['is_enabled'] != 0 &&
                  p['is_enabled'] != '0',
              printMode: '${p['print_type']}'.startsWith('kot') &&
                      p['is_default'] != 1 &&
                      p['is_default'] != true
                  ? '${p['print_mode'] ?? 'complete'}'
                  : '',
            )));
    });
  }

  /// The print program's state, its last slips and its token. Returns what went wrong, or null.
  Future<String?> _loadServer(AppState state) async {
    try {
      final server = await state.fetchPrintServer();
      final token = await state.fetchPrinterToken();
      if (!mounted) return null;
      setState(() {
        _serverConnected = server.online;
        _printerToken = token;
        _jobs
          ..clear()
          ..addAll(server.jobs.map((j) {
            final created = '${j['created_at'] ?? ''}';
            return _PrintJobItem(
              jobId: '#${j['job_id']}',
              type: '${j['type'] ?? ''}'.toUpperCase(),
              printer: '${j['printer'] ?? '-'}',
              status: '${j['status'] ?? ''}'.toUpperCase(),
              created: created.length >= 16 ? created.substring(5, 16) : created,
            );
          }));
      });
      return null;
    } on Exception catch (e) {
      return AppState.errorText(e);
    }
  }

  /// Runs one change on the server and shows how it went.
  Future<bool> _onServer(Future<void> Function() change, String done) async {
    String? problem;
    try {
      await change();
    } on Exception catch (e) {
      problem = AppState.errorText(e);
    }
    if (mounted) showAppToast(context, problem ?? done, isError: problem != null);
    return problem == null;
  }

  Future<void> _checkStatus() async {
    setState(() => _checking = true);
    final state = AppStateScope.of(context);
    if (state.enableLiveSync) {
      final problem = await _loadServer(state);
      if (!mounted) return;
      setState(() => _checking = false);
      showAppToast(
        context,
        problem ??
            (_serverConnected
                ? 'Printer server is running'
                : 'Printer server is not running'),
        isError: problem != null,
      );
      return;
    }
    final ok = await state.checkApiHealth();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _serverConnected = ok && state.printerHost.trim().isNotEmpty;
    });
    showAppToast(
      context,
      _serverConnected
          ? 'Printer server is running'
          : 'Local print bridge not detected',
    );
  }

  Future<void> _showAddEditPrinterDialog({_ConfiguredPrinterItem? edit}) async {
    final nameCtrl =
        TextEditingController(text: edit?.name ?? 'Kitchen KOT Printer');
    final deviceCtrl =
        TextEditingController(text: edit?.device ?? '192.168.1.50:9100');
    var role = edit?.role ?? 'Bill Only';
    var conn = edit?.connection ?? 'network';
    var enabled = edit?.enabled ?? true;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(edit == null ? 'Add Printer' : 'Edit Printer'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Printer Name',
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
                  items: const [
                    DropdownMenuItem(
                        value: 'Bill Only', child: Text('Bill Only')),
                    DropdownMenuItem(
                        value: 'KOT Only', child: Text('KOT Only')),
                    DropdownMenuItem(
                        value: 'Item Wise KOT',
                        child: Text('Item Wise KOT')),
                    DropdownMenuItem(
                        value: 'Bill & KOT', child: Text('Bill & KOT')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => role = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: conn,
                  decoration: const InputDecoration(
                    labelText: 'Connection',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'network', child: Text('Network (IP:9100)')),
                    DropdownMenuItem(value: 'usb', child: Text('USB')),
                    DropdownMenuItem(
                        value: 'bluetooth', child: Text('Bluetooth')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => conn = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: deviceCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Device / IP Address',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enabled'),
                  value: enabled,
                  onChanged: (v) => setDlg(() => enabled = v),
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
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final pName = nameCtrl.text.trim();
                final pDevice = deviceCtrl.text.trim();
                final state = AppStateScope.of(context);
                if (state.enableLiveSync) {
                  final saved = await _onServer(
                    () => state.savePrinterLive(
                      id: edit?.serverId,
                      name: pName,
                      role: role,
                      connection: conn,
                      device: pDevice,
                      enabled: enabled,
                    ),
                    'Printer saved',
                  );
                  if (!saved || !mounted) return;
                  _showServerPrinters(state);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  return;
                }
                setState(() {
                  if (edit == null) {
                    _printers.add(_ConfiguredPrinterItem(
                      name: pName,
                      role: role,
                      type: 'thermal',
                      connection: conn,
                      device: pDevice,
                      enabled: enabled,
                    ));
                  } else {
                    edit.name = pName;
                    edit.role = role;
                    edit.connection = conn;
                    edit.device = pDevice;
                    edit.enabled = enabled;
                  }
                });
                Navigator.of(ctx).pop();
                showAppToast(context, 'Printer saved');
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _copyValue(String label, String val) {
    Clipboard.setData(ClipboardData(text: val));
    showAppToast(context, '$label copied');
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final printerToken = _printerToken.isNotEmpty
        ? _printerToken
        : 'No token yet: make one on the website';

    final content = ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  '🖨️ Printer Server Management',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 4),
                Text(
                  'Monitor and control your local printer server',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.circle,
                      size: 14,
                      color: _serverConnected
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFDC2626),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Printer Server Status',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  _serverConnected
                      ? 'Printer server is online and ready to process print jobs.'
                      : 'Printer server not detected - please ensure it\'s running on your local machine',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _serverConnected
                        ? const Color(0xFFDCFCE7)
                        : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _serverConnected
                        ? '✓ Connected to local print bridge.'
                        : '⚠️ Printer server is not running. Please start it on your local machine to enable print functionality.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _serverConnected
                          ? const Color(0xFF15803D)
                          : const Color(0xFFDC2626),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                  ),
                  onPressed: _checking ? null : _checkStatus,
                  icon: _checking
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.refresh, size: 17),
                  label: Text(_checking ? 'Checking...' : 'Check Status'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '📋 Print Jobs Queue',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_jobs.length} jobs found',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowHeight: 38,
                    dataRowMinHeight: 42,
                    dataRowMaxHeight: 48,
                    columnSpacing: 18,
                    columns: const [
                      DataColumn(label: Text('Job ID')),
                      DataColumn(label: Text('Type')),
                      DataColumn(label: Text('Printer')),
                      DataColumn(label: Text('Status')),
                      DataColumn(label: Text('Created')),
                      DataColumn(label: Text('Actions')),
                    ],
                    rows: _jobs.map((j) {
                      final isPending = j.status == 'PENDING';
                      return DataRow(
                        cells: [
                          DataCell(Text(j.jobId,
                              style: const TextStyle(fontSize: 12))),
                          DataCell(Text(j.type,
                              style: const TextStyle(fontSize: 12))),
                          DataCell(Text(j.printer,
                              style: const TextStyle(fontSize: 12))),
                          DataCell(
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isPending
                                    ? const Color(0xFFFEF3C7)
                                    : const Color(0xFFF3F4F6),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                isPending ? '⏳ PENDING' : j.status,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: isPending
                                      ? const Color(0xFFB45309)
                                      : const Color(0xFF4B5563),
                                ),
                              ),
                            ),
                          ),
                          DataCell(Text(j.created,
                              style: const TextStyle(fontSize: 12))),
                          DataCell(
                            isPending
                                ? TextButton(
                                    onPressed: () async {
                                      if (state.enableLiveSync) {
                                        await _onServer(
                                          () => state.cancelPrintJob(
                                              j.jobId.substring(1)),
                                          'Cancelled ${j.jobId}',
                                        );
                                        await _loadServer(state);
                                        return;
                                      }
                                      setState(() => j.status = 'CANCELLED');
                                      showAppToast(
                                          context, 'Cancelled ${j.jobId}');
                                    },
                                    child: const Text('✕ Cancel',
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFFDC2626))),
                                  )
                                : j.status == 'FAILED'
                                    ? TextButton(
                                        onPressed: () async {
                                          await _onServer(
                                            () => state.retryPrintJob(
                                                j.jobId.substring(1)),
                                            'Printing ${j.jobId} again',
                                          );
                                          await _loadServer(state);
                                        },
                                        child: const Text('↻ Retry',
                                            style: TextStyle(fontSize: 12)),
                                      )
                                    : const Text('-',
                                        style: TextStyle(color: Colors.grey)),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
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
                const Text(
                  '⬇️ Download Print Bridge Service',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Install the local print service on your restaurant machine for reliable printer connectivity',
                  style: TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
                ),
                const SizedBox(height: 10),
                _bridgeOsCard(
                  os: 'macOS (Intel & Apple Silicon)',
                  badge: 'Available',
                  badgeColor: const Color(0xFF2563EB),
                  details:
                      'File: LiveRestroPrintBridge-1.0.0.dmg\nSize: ~45 MB • Requires: macOS 10.12+, Node.js 18+',
                  buttonLabel: 'Download DMG',
                  buttonColor: const Color(0xFF2563EB),
                  onPressed: () =>
                      showAppToast(context, 'macOS Print Bridge DMG ready'),
                ),
                const SizedBox(height: 8),
                _bridgeOsCard(
                  os: 'Windows',
                  badge: 'Your OS',
                  badgeColor: const Color(0xFFD97706),
                  details:
                      'File: LiveRestroPrintBridge-1.0.0-setup.exe\nSize: ~55 MB • Requires: Windows 7+, Node.js 18+',
                  buttonLabel: 'Build Instructions',
                  buttonColor: const Color(0xFFD97706),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Windows Print Bridge Setup'),
                      content: const Text(
                        '1. Install Node.js 18+ on your Windows POS PC.\n'
                        '2. Open Command Prompt in local-print-bridge.\n'
                        '3. Run: npm install && node bridge.js',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _bridgeOsCard(
                  os: 'Linux',
                  badge: 'Shell Script',
                  badgeColor: const Color(0xFF4B5563),
                  details:
                      'Requires: Node.js 18+ • DEB / RPM / Shell Script available',
                  buttonLabel: 'View Script',
                  buttonColor: const Color(0xFF4B5563),
                  onPressed: () =>
                      showAppToast(context, 'Linux bridge script ready'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Printer Configuration',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _checkStatus,
                          icon: const Icon(Icons.refresh, size: 16),
                          label: const Text('Refresh'),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB)),
                          onPressed: () => _showAddEditPrinterDialog(),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add Printer'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: const Text(
                    '🌐 Option 1: Network Printer\n• No local setup required • Works from anywhere\n• Enter IP address and port (9100)',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF1E40AF)),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: const Text(
                    '🖥️ Option 2: USB Printer (Browser)\n• No server or network required • Works offline\n• USB printer plugged into local device',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF166534)),
                  ),
                ),
                const SizedBox(height: 12),
                for (final p in _printers)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name,
                            style: const TextStyle(
                                fontSize: 14.5, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(
                            '📄 ${p.role}${p.printMode == 'category-wise' ? ' • chosen dishes only' : ''}',
                            style: const TextStyle(fontSize: 12)),
                        Text(
                            'Type: ${p.type} | Connection: ${p.connection}\nDevice: ${p.device}',
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF4B5563))),
                        const SizedBox(height: 4),
                        Text(
                          p.enabled ? '✓ Enabled' : 'Disabled',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.enabled
                                ? const Color(0xFF15803D)
                                : const Color(0xFF6B7280),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: () => p.serverId == null
                                  ? showAppToast(
                                      context, 'Test print sent to ${p.name}')
                                  : _onServer(
                                      () => state.testPrinter(p.serverId!),
                                      'Test print sent to ${p.name}',
                                    ),
                              child: const Text('Test'),
                            ),
                            OutlinedButton(
                              onPressed: () =>
                                  _showAddEditPrinterDialog(edit: p),
                              child: const Text('Edit'),
                            ),
                            if (p.printMode.isNotEmpty && p.serverId != null)
                              OutlinedButton(
                                onPressed: () async {
                                  await showPrinterDishes(context,
                                      printerId: p.serverId!,
                                      name: p.name,
                                      mode: p.printMode);
                                  if (mounted) _showServerPrinters(state);
                                },
                                child: const Text('Dishes'),
                              ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFDC2626)),
                              onPressed: () async {
                                final id = p.serverId;
                                if (id != null) {
                                  await _onServer(
                                    () => state.deletePrinterLive(id),
                                    'Deleted ${p.name}',
                                  );
                                  if (mounted) _showServerPrinters(state);
                                  return;
                                }
                                setState(() => _printers.remove(p));
                                showAppToast(context, 'Deleted ${p.name}');
                              },
                              child: const Text('Delete'),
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
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '❓ Printer Server Setup',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1E3A8A)),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFDBEAFE)),
                  ),
                  child: const SelectableText(
                    'cd /path/to/pos-api/local-print-bridge && node bridge.js',
                    style: TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Troubleshooting:\n• If status shows "Offline", ensure the printer server is running\n• Check that your local machine is connected to the network\n• Verify the printer is powered on and connected',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF1E40AF)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '🔑 Printer Authentication Details',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Use these credentials when setting up the print bridge on your local machine',
                  style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: '🏪 Restaurant ID',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        child: Text(
                          '${state.selectedOutletId}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.brandPlum),
                      onPressed: () =>
                          _copyValue('Restaurant ID', '${state.selectedOutletId}'),
                      icon: const Icon(Icons.copy, size: 15),
                      label: const Text('Copy'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: '🔒 Printer Token',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        child: Text(
                          printerToken,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 11.5),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.brandPlum),
                      onPressed: () =>
                          _copyValue('Printer Token', printerToken),
                      icon: const Icon(Icons.copy, size: 15),
                      label: const Text('Copy'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F9FF),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFBAE6FD)),
                  ),
                  child: const Text(
                    'ℹ️ How to Use\n• Copy your Restaurant ID to identify your establishment\n• Copy your Printer Token for secure authentication with the print bridge\n• Keep your printer token secure and do not share it publicly',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF1E3A8A)),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    if (widget.embedded) return content;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Printer Server Management',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ),
      body: content,
    );
  }

  Widget _sectionCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: child,
    );
  }

  Widget _bridgeOsCard({
    required String os,
    required String badge,
    required Color badgeColor,
    required String details,
    required String buttonLabel,
    required Color buttonColor,
    required VoidCallback onPressed,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(os,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w800)),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withAlpha(24),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(badge,
                    style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: badgeColor)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(details,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF4B5563))),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: buttonColor),
              onPressed: onPressed,
              child: Text(buttonLabel),
            ),
          ),
        ],
      ),
    );
  }
}

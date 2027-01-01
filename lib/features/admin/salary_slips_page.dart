import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/csv_downloader.dart';
import '../../core/widgets/app_toast.dart';

/// The salary slips made for a month: approve, reject, or save them as CSV.
/// A slip is made with "Calc" on the salary page.
class SalarySlipsPage extends StatefulWidget {
  const SalarySlipsPage({super.key, required this.month, required this.staff});

  /// 2027-01
  final String month;
  final List<Map<String, dynamic>> staff;

  @override
  State<SalarySlipsPage> createState() => _SalarySlipsPageState();
}

class _SalarySlipsPageState extends State<SalarySlipsPage> {
  late String _month = widget.month;
  List<Map<String, dynamic>> _slips = const [];
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final month = _month;
    setState(() {
      _busy = true;
      _error = null;
    });
    List<Map<String, dynamic>> slips = const [];
    String? error;
    try {
      slips = await AppStateScope.of(context).apiClient.fetchSalarySlips(month);
    } on Exception catch (e) {
      error = AppState.errorText(e);
    }
    if (!mounted || month != _month) return;
    setState(() {
      _busy = false;
      _slips = slips;
      _error = error;
    });
  }

  void _moveMonth(int by) {
    final parts = _month.split('-').map(int.parse).toList();
    final d = DateTime(parts[0], parts[1] + by);
    _month = '${d.year}-${d.month.toString().padLeft(2, '0')}';
    _load();
  }

  Future<void> _change(Future<void> Function() work, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await savedOrToast(context, work);
    if (!mounted) return;
    if (ok) showAppToast(context, done);
    await _load();
  }

  Future<void> _reject(int staffId, String name) async {
    var reason = '';
    final given = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reject the slip of $name'),
        content: TextField(
          autofocus: true,
          onChanged: (v) => reason = v.trim(),
          decoration: const InputDecoration(
            labelText: 'Reason *',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (reason.isNotEmpty) Navigator.pop(ctx, reason);
            },
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (given == null || !mounted) return;
    final api = AppStateScope.of(context).apiClient;
    await _change(() => api.rejectSalarySlip(staffId, _month, given),
        'Slip of $name rejected');
  }

  double _n(Map s, String key) => doubleOrNull(s[key]) ?? 0;
  String _money(double v) => '₹${v.toStringAsFixed(2)}';
  String _nameOf(Map s) =>
      '${s['FirstName'] ?? ''} ${s['LastName'] ?? ''}'.trim();

  Future<void> _export() async {
    String cell(Object? v) => '"${'${v ?? ''}'.replaceAll('"', '""')}"';
    final staff = {for (final s in widget.staff) '${s['UserID']}': s};
    final lines = [
      [
        'Staff Name', 'Role', 'Joining Date', 'Base Salary', 'Present Days', //
        'Half Days', 'Absent Days', 'Overtime Hours', 'Overtime Pay',
        'Net Salary', 'Advance Taken', 'Remaining to Pay', 'Advance Left',
        'Status',
      ],
      for (final s in _slips)
        [
          _nameOf(s),
          staff['${s['UserID']}']?['role_name'] ?? '',
          '${staff['${s['UserID']}']?['joining_date'] ?? ''}'
              .split(RegExp('[T ]'))
              .first,
          for (final k in const [
            'base_salary', 'present_days', 'half_days', 'absent_days', //
            'overtime_hours', 'bonus_overtime', 'net_salary',
            'advance_deducted', 'payable', 'advance_carried',
          ])
            _n(s, k),
          s['status'],
        ],
    ];
    final where = await downloadCsvFile(
      filename: 'salary_slips_$_month.csv',
      csvContent: lines.map((l) => l.map(cell).join(',')).join('\n'),
    );
    if (mounted) showAppToast(context, where);
  }

  @override
  Widget build(BuildContext context) {
    final api = AppStateScope.of(context).apiClient;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Salary Slips',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'Save as CSV',
            onPressed: _slips.isEmpty || _busy ? null : _export,
            icon: const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                  tooltip: 'Month before',
                  onPressed: () => _moveMonth(-1),
                  icon: const Icon(Icons.chevron_left)),
              Text(_month,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800)),
              IconButton(
                  tooltip: 'Next month',
                  onPressed: () => _moveMonth(1),
                  icon: const Icon(Icons.chevron_right)),
            ],
          ),
          const SizedBox(height: 8),
          if (_busy)
            const Center(child: CircularProgressIndicator())
          else if (_slips.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                _error ??
                    'No slips for this month yet. "Calc" on the salary page makes one.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF6B7280)),
              ),
            ),
          if (!_busy)
            for (final s in _slips)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(_nameOf(s),
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w800)),
                        ),
                        Text(
                          switch ('${s['status']}') {
                            'approved' => 'Approved',
                            'rejected' => 'Rejected',
                            _ => 'Waiting',
                          },
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: switch ('${s['status']}') {
                              'approved' => const Color(0xFF15803D),
                              'rejected' => const Color(0xFFB91C1C),
                              _ => const Color(0xFFB45309),
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Base ${_money(_n(s, 'base_salary'))} • Present ${s['present_days'] ?? 0} • Half ${s['half_days'] ?? 0} • Absent ${s['absent_days'] ?? 0}\n'
                      'Overtime ${_n(s, 'overtime_hours').toStringAsFixed(1)} h (${_money(_n(s, 'bonus_overtime'))})\n'
                      'Net ${_money(_n(s, 'net_salary'))} • Advance taken off ${_money(_n(s, 'advance_deducted'))}'
                      '${'${s['notes'] ?? ''}'.isEmpty ? '' : '\nNote: ${s['notes']}'}',
                      style: const TextStyle(
                          fontSize: 12.5, color: Color(0xFF4B5563)),
                    ),
                    const SizedBox(height: 6),
                    Text('To pay ${_money(_n(s, 'payable'))}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppTheme.brandPlum)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (s['status'] != 'approved')
                          FilledButton(
                            style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF16A34A)),
                            onPressed: () => _change(
                                () => api.approveSalarySlip(
                                    intOrNull(s['UserID']) ?? 0, _month),
                                'Slip of ${_nameOf(s)} approved'),
                            child: const Text('Approve'),
                          ),
                        if (s['status'] != 'rejected')
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFDC2626)),
                            onPressed: () => _reject(
                                intOrNull(s['UserID']) ?? 0, _nameOf(s)),
                            child: const Text('Reject'),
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
}

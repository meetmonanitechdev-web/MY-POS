import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';
import 'salary_slips_page.dart';

/// Attendance & Salary page matching `pos.liverestro.com/management/attendance`.
/// Uses exact backend routes:
/// - GET  /api/v1/staff
/// - GET  /api/v1/attendance/monthly/{YYYY-MM}
/// - POST /api/v1/attendance/mark
/// - POST /api/v1/attendance/salary/config (+ PUT /api/v1/staff/{id})
/// - POST /api/v1/attendance/salary/calculate
/// - GET/POST/DELETE /api/v1/attendance/salary/advances/{staffId}
class AttendanceSalaryPage extends StatefulWidget {
  const AttendanceSalaryPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<AttendanceSalaryPage> createState() => _AttendanceSalaryPageState();
}

class _AttendanceSalaryPageState extends State<AttendanceSalaryPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  bool _loading = true;
  String? _error;

  DateTime _selectedDate = DateTime.now();
  late String _selectedMonth;
  int? _calendarStaffId;

  List<Map<String, dynamic>> _staff = const [];
  List<Map<String, dynamic>> _monthlyRecords = const [];
  Map<String, dynamic> _advancesSummary = const {};

  // Local draft selections for Tab 1 (Mark Attendance)
  final Map<int, String> _draftStatus = {};
  final Map<int, double> _draftOvertime = {};
  final Set<int> _savingStaff = {};

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    final now = DateTime.now();
    _selectedMonth = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _fmtMonth(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';

  double _num(dynamic v) =>
      v is num ? v.toDouble() : (double.tryParse('${v ?? 0}') ?? 0.0);

  int _int(dynamic v) =>
      v is num ? v.toInt() : (int.tryParse('${v ?? 0}') ?? 0);

  String _staffName(Map<String, dynamic> s) {
    final full = '${s['FirstName'] ?? ''} ${s['LastName'] ?? ''}'.trim();
    return full.isEmpty ? 'Staff #${s['UserID']}' : full;
  }

  Future<void> _loadAll() async {
    final state = AppStateScope.of(context);
    if (!state.enableLiveSync) {
      setState(() {
        _loading = false;
        _staff = const [];
        _monthlyRecords = const [];
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = state.apiClient;
      final results = await Future.wait([
        api.fetchStaffRaw(),
        api.fetchMonthlyAttendance(_selectedMonth),
        api
            .fetchSalaryAdvancesSummary(_selectedMonth)
            .catchError((_) => const <String, dynamic>{}),
      ]);
      if (!mounted) return;
      final staffList = results[0] as List<Map<String, dynamic>>;
      setState(() {
        _staff = staffList;
        _monthlyRecords = results[1] as List<Map<String, dynamic>>;
        _advancesSummary = results[2] as Map<String, dynamic>;
        _calendarStaffId ??=
            staffList.isNotEmpty ? _int(staffList.first['UserID']) : null;
        _syncDraftsForDate(_fmtDate(_selectedDate));
        _loading = false;
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AppState.errorText(e);
      });
    }
  }

  void _syncDraftsForDate(String dateIso) {
    _draftStatus.clear();
    _draftOvertime.clear();
    for (final rec in _monthlyRecords) {
      final uid = _int(rec['userId']);
      final entries = rec['attendance'];
      if (entries is List) {
        for (final e in entries) {
          if (e is Map &&
              '${e['attendance_date'] ?? ''}'.startsWith(dateIso)) {
            _draftStatus[uid] = '${e['status'] ?? ''}';
            _draftOvertime[uid] = _num(e['overtime_hours']);
          }
        }
      }
    }
  }

  Future<void> _saveAttendance(int staffId, String status, double ot) async {
    final state = AppStateScope.of(context);
    final dateStr = _fmtDate(_selectedDate);
    setState(() => _savingStaff.add(staffId));
    try {
      await state.apiClient.markAttendance(
        staffId: staffId,
        attendanceDate: dateStr,
        status: status,
        overtimeHours: ot,
      );
      if (!mounted) return;
      showAppToast(context, 'Attendance saved ($status)');
      await _loadAll();
    } on Exception catch (e) {
      if (!mounted) return;
      showAppToast(context, AppState.errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _savingStaff.remove(staffId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = Column(
      children: [
        Material(
          color: Colors.white,
          child: TabBar(
            controller: _tabs,
            labelColor: AppTheme.brandPlum,
            unselectedLabelColor: const Color(0xFF6B7280),
            indicatorColor: AppTheme.brandPlum,
            tabs: const [
              Tab(icon: Icon(Icons.edit_calendar_outlined, size: 18), text: 'Mark Attendance'),
              Tab(icon: Icon(Icons.calendar_month_outlined, size: 18), text: 'Calendar View'),
              Tab(icon: Icon(Icons.payments_outlined, size: 18), text: 'Salary Slip'),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Color(0xFFB91C1C))),
                            const SizedBox(height: 12),
                            FilledButton(
                                onPressed: _loadAll, child: const Text('Retry')),
                          ],
                        ),
                      ),
                    )
                  : TabBarView(
                      controller: _tabs,
                      children: [
                        _buildMarkTab(),
                        _buildCalendarTab(),
                        _buildSalaryTab(),
                      ],
                    ),
        ),
      ],
    );

    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        title: const Text('Attendance & Salary'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF111827),
        elevation: 0.5,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadAll,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _buildMarkTab() {
    final dateStr = _fmtDate(_selectedDate);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        InkWell(
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _selectedDate,
              firstDate: DateTime(2024),
              lastDate: DateTime.now(),
            );
            if (picked != null) {
              setState(() {
                _selectedDate = picked;
                final ym = _fmtMonth(picked);
                if (ym != _selectedMonth) {
                  _selectedMonth = ym;
                  _loadAll();
                } else {
                  _syncDraftsForDate(_fmtDate(picked));
                }
              });
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Row(
              children: [
                const Icon(Icons.calendar_today, size: 18, color: AppTheme.brandPlum),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Date: $dateStr',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
                const Text('Change', style: TextStyle(color: AppTheme.brandPlum, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_staff.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('No active staff found.')),
          )
        else
          for (final s in _staff) ...[
            Builder(
              builder: (_) {
                final uid = _int(s['UserID']);
                final st = _draftStatus[uid] ?? '';
                final ot = _draftOvertime[uid] ?? 0.0;
                final saving = _savingStaff.contains(uid);
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_staffName(s),
                                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                                Text(
                                  '${s['role_name'] ?? s['role'] ?? 'Staff'}',
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                                ),
                              ],
                            ),
                          ),
                          if (st.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: switch (st) {
                                  'present' => const Color(0xFFDCFCE7),
                                  'absent' => const Color(0xFFFEE2E2),
                                  _ => const Color(0xFFFEF9C3),
                                },
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                st.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: switch (st) {
                                    'present' => const Color(0xFF166534),
                                    'absent' => const Color(0xFF991B1B),
                                    _ => const Color(0xFF854D0E),
                                  },
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('PRESENT'),
                            selected: st == 'present',
                            selectedColor: const Color(0xFFDCFCE7),
                            onSelected: (_) => setState(() => _draftStatus[uid] = 'present'),
                          ),
                          ChoiceChip(
                            label: const Text('ABSENT'),
                            selected: st == 'absent',
                            selectedColor: const Color(0xFFFEE2E2),
                            onSelected: (_) => setState(() => _draftStatus[uid] = 'absent'),
                          ),
                          ChoiceChip(
                            label: const Text('HALF-DAY'),
                            selected: st == 'half-day',
                            selectedColor: const Color(0xFFFEF9C3),
                            onSelected: (_) => setState(() => _draftStatus[uid] = 'half-day'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 4,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('OT (hrs): ',
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: ot > 0
                                    ? () => setState(() => _draftOvertime[uid] = (ot - 0.5).clamp(0, 8))
                                    : null,
                                icon: const Icon(Icons.remove_circle_outline, size: 20),
                              ),
                              Text(ot.toStringAsFixed(1),
                                  style: const TextStyle(fontWeight: FontWeight.w800)),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: ot < 8
                                    ? () => setState(() => _draftOvertime[uid] = (ot + 0.5).clamp(0, 8))
                                    : null,
                                icon: const Icon(Icons.add_circle_outline, size: 20),
                              ),
                            ],
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
                            onPressed: (st.isEmpty || saving)
                                ? null
                                : () => _saveAttendance(uid, st, ot),
                            icon: saving
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.save_outlined, size: 16),
                            label: Text(st.isEmpty ? 'SAVE' : 'SAVE ${st.toUpperCase()}',
                                style: const TextStyle(fontSize: 11.5)),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
      ],
    );
  }

  Widget _buildCalendarTab() {
    final parts = _selectedMonth.split('-');
    final year = int.tryParse(parts[0]) ?? DateTime.now().year;
    final month = int.tryParse(parts.length > 1 ? parts[1] : '') ?? DateTime.now().month;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final firstWeekday = DateTime(year, month, 1).weekday % 7; // Sun=0

    Map<String, dynamic>? staffRec;
    for (final r in _monthlyRecords) {
      if (_int(r['userId']) == _calendarStaffId) {
        staffRec = r;
        break;
      }
    }
    final statusByDay = <int, String>{};
    if (staffRec != null && staffRec['attendance'] is List) {
      for (final e in staffRec['attendance'] as List) {
        if (e is Map) {
          final dStr = '${e['attendance_date'] ?? ''}'.split('T').first;
          final dp = dStr.split('-');
          if (dp.length == 3) {
            final day = int.tryParse(dp[2]);
            if (day != null) statusByDay[day] = '${e['status'] ?? ''}';
          }
        }
      }
    }
    final summary = staffRec?['summary'] is Map
        ? Map<String, dynamic>.from(staffRec!['summary'] as Map)
        : const <String, dynamic>{};

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_staff.isNotEmpty)
          DropdownButtonFormField<int>(
            initialValue: _calendarStaffId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Select Staff Member',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final s in _staff)
                DropdownMenuItem(
                  value: _int(s['UserID']),
                  child: Text(
                    '${_staffName(s)} (${s['role_name'] ?? s['role'] ?? 'Staff'})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _calendarStaffId = v),
          ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              onPressed: () {
                final prev = DateTime(year, month - 1, 1);
                setState(() => _selectedMonth = _fmtMonth(prev));
                _loadAll();
              },
              icon: const Icon(Icons.chevron_left),
            ),
            Text(
              _selectedMonth,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            IconButton(
              onPressed: () {
                final next = DateTime(year, month + 1, 1);
                if (!next.isAfter(DateTime.now())) {
                  setState(() => _selectedMonth = _fmtMonth(next));
                  _loadAll();
                }
              },
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 6),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          children: [
            for (final h in const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'])
              Center(
                child: Text(h,
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF6B7280))),
              ),
            for (var i = 0; i < firstWeekday; i++) const SizedBox.shrink(),
            for (var day = 1; day <= daysInMonth; day++)
              Builder(
                builder: (_) {
                  final st = statusByDay[day] ?? '';
                  final bg = switch (st) {
                    'present' => const Color(0xFFDCFCE7),
                    'absent' => const Color(0xFFFEE2E2),
                    'half-day' => const Color(0xFFFEF9C3),
                    _ => Colors.white,
                  };
                  return Container(
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$day',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (summary.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Wrap(
              spacing: 14,
              runSpacing: 8,
              children: [
                Text('Present: ${summary['present'] ?? 0}',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF166534))),
                Text('Absent: ${summary['absent'] ?? 0}',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF991B1B))),
                Text('Half-day: ${summary['halfDays'] ?? 0}',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF854D0E))),
                Text('Overtime: ${summary['totalOvertime'] ?? 0} hrs',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSalaryTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF3EFF8),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFD9C5E8)),
          ),
          child: Text(
            'Month: $_selectedMonth\nNet Salary = (Base ÷ 26) × Present Days + Overtime',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.brandPlum,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) =>
                    SalarySlipsPage(month: _selectedMonth, staff: _staff),
              ),
            ),
            icon: const Icon(Icons.receipt_long_outlined, size: 16),
            label: const Text('Salary slips of the month'),
          ),
        ),
        const SizedBox(height: 12),
        for (final s in _staff) ...[
          Builder(
            builder: (_) {
              final uid = _int(s['UserID']);
              final salary = _num(s['salary']);
              final adv = _num(_advancesSummary['$uid']);
              return Container(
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
                          child: Text(_staffName(s),
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                        ),
                        Text('₹${salary.toStringAsFixed(0)}',
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppTheme.brandPlum)),
                      ],
                    ),
                    Text(
                      '${s['role_name'] ?? s['role'] ?? 'Staff'}${adv > 0 ? ' • Advance: ₹${adv.toStringAsFixed(0)}' : ''}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _openSalaryConfig(uid, _staffName(s), salary),
                          icon: const Icon(Icons.settings_outlined, size: 15),
                          label: const Text('Config', style: TextStyle(fontSize: 12)),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
                          onPressed: () => _openCalculateSalary(uid, _staffName(s)),
                          icon: const Icon(Icons.calculate_outlined, size: 15),
                          label: const Text('Calc', style: TextStyle(fontSize: 12)),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                          onPressed: () => _openAdvancesDialog(uid, _staffName(s)),
                          icon: const Icon(Icons.payments_outlined, size: 15),
                          label: const Text('Advance', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Future<void> _openSalaryConfig(int staffId, String name, double currentSalary) async {
    final salCtrl = TextEditingController(text: currentSalary.toStringAsFixed(0));
    final daysCtrl = TextEditingController(text: '26');
    final otCtrl = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Configure Salary — $name'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: salCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Base Monthly Salary (₹)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: daysCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Working Days Per Month',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: otCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Overtime Rate Per Hour (₹)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Config')),
        ],
      ),
    );
    if (ok == true && mounted) {
      try {
        await AppStateScope.of(context).apiClient.saveSalaryConfig(
              staffId: staffId,
              baseSalary: double.tryParse(salCtrl.text.trim()) ?? currentSalary,
              workingDaysPerMonth: int.tryParse(daysCtrl.text.trim()) ?? 26,
              overtimeRate: double.tryParse(otCtrl.text.trim()) ?? 0,
            );
        if (!mounted) return;
        showAppToast(context, 'Salary config saved');
        await _loadAll();
      } on Exception catch (e) {
        if (!mounted) return;
        showAppToast(context, AppState.errorText(e), isError: true);
      }
    }
    salCtrl.dispose();
    daysCtrl.dispose();
    otCtrl.dispose();
  }

  Future<void> _openCalculateSalary(int staffId, String name) async {
    try {
      final slip = await AppStateScope.of(context).apiClient.calculateSalary(
            staffId: staffId,
            yearMonth: _selectedMonth,
          );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Salary Breakdown — $name'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Base Salary: ₹${_num(slip['baseSalary']).toStringAsFixed(2)}'),
              Text('Present Days: ${slip['presentDays'] ?? 0}'),
              Text('Half Days: ${slip['halfDays'] ?? 0}'),
              Text('Absent Days: ${slip['absentDays'] ?? 0}'),
              Text('Overtime Bonus: ₹${_num(slip['bonusOvertime']).toStringAsFixed(2)}'),
              const Divider(),
              Text('Net Salary: ₹${_num(slip['netSalary']).toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('Advance Deducted: ₹${_num(slip['advanceDeducted']).toStringAsFixed(2)}'),
              Text('Remaining Payable: ₹${_num(slip['payable']).toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF15803D))),
            ],
          ),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      showAppToast(context, AppState.errorText(e), isError: true);
    }
  }

  Future<void> _openAdvancesDialog(int staffId, String name) async {
    final amtCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    var method = 'cash';
    final today = _fmtDate(DateTime.now());
    Map<String, dynamic> data = const {};
    try {
      data = await AppStateScope.of(context).apiClient.fetchStaffSalaryAdvances(staffId);
    } catch (_) {}
    if (!mounted) return;
    final advances = (data['advances'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text('Salary Advance — $name'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: amtCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount (₹) *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(
                    labelText: 'Paid by',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'upi', child: Text('UPI')),
                    DropdownMenuItem(value: 'card', child: Text('Card')),
                    DropdownMenuItem(value: 'bank', child: Text('Bank Transfer')),
                  ],
                  onChanged: (v) {
                    if (v != null) setModalState(() => method = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Note (Optional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: codeCtrl,
                  maxLength: 6,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: "Owner's Google Auth Code (6 digits) *",
                    counterText: '',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                if (advances.isNotEmpty) ...[
                  const Divider(height: 20),
                  const Text('Advances Given', style: TextStyle(fontWeight: FontWeight.w800)),
                  for (final a in advances)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('₹${_num(a['amount']).toStringAsFixed(0)} (${a['payment_method']})'),
                      subtitle: Text('${a['advance_date'] ?? ''} ${a['note'] ?? ''}'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline, color: Color(0xFFDC2626), size: 18),
                        onPressed: () async {
                          await AppStateScope.of(context).apiClient.deleteStaffSalaryAdvance(
                                staffId: staffId,
                                advanceId: a['id'],
                              );
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _loadAll();
                        },
                      ),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
              onPressed: () async {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                final code = codeCtrl.text.trim();
                if (amt <= 0 || code.length != 6) {
                  showAppToast(context, 'Enter valid amount and 6-digit auth code', isError: true);
                  return;
                }
                try {
                  await AppStateScope.of(context).apiClient.giveStaffSalaryAdvance(
                        staffId: staffId,
                        amount: amt,
                        date: today,
                        paymentMethod: method,
                        note: noteCtrl.text.trim(),
                        ownerCode: code,
                      );
                  if (ctx.mounted) Navigator.pop(ctx);
                  showAppToast(context, 'Advance recorded');
                  await _loadAll();
                } on Exception catch (e) {
                  showAppToast(context, AppState.errorText(e), isError: true);
                }
              },
              child: const Text('Give Advance'),
            ),
          ],
        ),
      ),
    );
    amtCtrl.dispose();
    noteCtrl.dispose();
    codeCtrl.dispose();
  }
}

part of 'specialized_reports_pages.dart';

/// The Z-report: the money received on a day against the cash that was counted.
class CashierClosingPage extends StatefulWidget {
  const CashierClosingPage({super.key});

  @override
  State<CashierClosingPage> createState() => _CashierClosingPageState();
}

class _CashierClosingPageState extends State<CashierClosingPage> {
  late DateTime _day;
  Map<String, dynamic>? _data;
  String? _error;
  final _opening = TextEditingController();
  final _counted = TextEditingController();
  final _notes = TextEditingController();
  bool _busy = false;
  bool _started = false;

  /// Counts the requests, so a slow old answer does not replace a newer one.
  int _request = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _day = _today;
    _load();
  }

  @override
  void dispose() {
    _opening.dispose();
    _counted.dispose();
    _notes.dispose();
    super.dispose();
  }

  DateTime get _today =>
      AppStateScope.of(context).businessDateFor(DateTime.now());

  void _show(Map<String, dynamic> report) {
    _data = report;
    String typed(Object? v) => v == null ? '' : plainNumber(v);
    _opening.text =
        report['saved_at'] == null ? '' : typed(report['opening_cash']);
    _counted.text = typed(report['actual_closing']);
    _notes.text = '${report['notes'] ?? ''}';
  }

  Future<void> _load() async {
    final state = AppStateScope.of(context);
    final request = ++_request;
    setState(() {
      _data = null;
      _error = null;
    });
    try {
      final answer = await state.apiClient.fetchServerReport(
        'reports/cashier-closing',
        outletId: state.selectedOutletId,
        query: {'date': _iso(_day)},
      );
      if (!mounted || request != _request) return;
      setState(() => _show(answer['data'] as Map<String, dynamic>));
    } on Exception catch (e) {
      if (mounted && request == _request) {
        setState(() => _error = AppState.errorText(e));
      }
    }
  }

  Future<void> _save() async {
    final api = AppStateScope.of(context).apiClient;
    final opening = _opening.text.trim();
    final counted = _counted.text.trim();
    for (final (text, name) in [
      (opening, 'opening cash'),
      (counted, 'counted cash'),
    ]) {
      if (text.isNotEmpty && (doubleOrNull(text) ?? -1) < 0) {
        showAppToast(context, 'Check the $name', isError: true);
        return;
      }
    }
    setState(() => _busy = true);
    final ok = await savedOrToast(context, () async {
      _show(await api.saveCashierClosing(
        date: _iso(_day),
        openingCash: doubleOrNull(opening) ?? 0,
        actualCash: doubleOrNull(counted),
        notes: _notes.text.trim(),
      ));
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) showAppToast(context, 'Cash count saved');
  }

  Future<void> _download() async {
    final state = AppStateScope.of(context);
    setState(() => _busy = true);
    await savedOrToast(context, () async {
      final said = await downloadFile(
        filename: 'cashier-closing_${_iso(_day)}.csv',
        bytes: await state.apiClient.fetchReportFile(
          'reports/export/csv',
          outletId: state.selectedOutletId,
          query: {'reportType': 'cashier-closing', 'date': _iso(_day)},
        ),
        mimeType: 'text/csv',
      );
      if (mounted) showAppToast(context, said);
    });
    if (mounted) setState(() => _busy = false);
  }

  void _go(DateTime day) {
    _day = day;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cashier Closing'),
        actions: [
          if (state.hasPermission(AppPermission.exportReports))
            FilledButton.icon(
              onPressed: _busy ? null : _download,
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A)),
              icon: const Icon(Icons.table_chart_outlined, size: 16),
              label: const Text('CSV'),
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _ReportCardShell(
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Day before',
                  onPressed: () =>
                      _go(DateTime(_day.year, _day.month, _day.day - 1)),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: _DateBox(
                    label: 'Day',
                    date: _day,
                    onPick: (d) => _go(d.isAfter(_today) ? _today : d),
                  ),
                ),
                IconButton(
                  tooltip: 'Day after',
                  onPressed: _day.isBefore(_today)
                      ? () => _go(DateTime(_day.year, _day.month, _day.day + 1))
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_error != null)
            _ReportCardShell(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_error!,
                      style: const TextStyle(color: Color(0xFFB91C1C))),
                  const SizedBox(height: 10),
                  FilledButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            )
          else if (data == null)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            ..._report(data, state.hasPermission(AppPermission.settleBill)),
        ],
      ),
    );
  }

  List<Widget> _report(Map<String, dynamic> d, bool mayCount) {
    final difference = doubleOrNull(d['variance']);
    return [
      _KpiGrid(cards: [
        ('Opening Cash', _written('₹opening_cash', d), 'In the drawer at the start', const Color(0xFFEFF6FF), const Color(0xFF1D4ED8)),
        ('Total Sales', _written('₹totals.sales', d), '${_written('totals.orders', d)} bills', const Color(0xFFF0FDF4), const Color(0xFF15803D)),
        ('Money Received', _written('₹total_received', d), 'With old dues paid today', const Color(0xFFF5F3FF), const Color(0xFF7C3AED)),
        ('Expected Cash', _written('₹expected_cash', d), 'Opening + cash received', const Color(0xFFFFFBEB), const Color(0xFFD97706)),
      ]),
      const SizedBox(height: 14),
      _ReportCardShell(
        title: 'Cash Count',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _row('Counted', d['actual_closing'] == null
                ? 'Not counted yet'
                : _written('₹actual_closing', d)),
            _row(
              'Difference',
              difference == null
                  ? '-'
                  : difference == 0
                      ? 'Balanced'
                      : '${_rupees(difference.abs())} ${difference < 0 ? 'short' : 'extra'}',
              color: difference == null
                  ? null
                  : difference == 0
                      ? const Color(0xFF15803D)
                      : const Color(0xFFDC2626),
            ),
            if (d['saved_at'] != null)
              Text(
                'Saved ${_written('@saved_at', d)}${d['saved_by_name'] == null ? '' : ' by ${d['saved_by_name']}'}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
              ),
            if (mayCount) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final (controller, label) in [
                    (_opening, 'Opening cash'),
                    (_counted, 'Counted cash'),
                  ]) ...[
                    Expanded(
                      child: TextField(
                        controller: controller,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: stockField(label),
                      ),
                    ),
                    if (controller == _opening) const SizedBox(width: 8),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                  controller: _notes,
                  maxLength: 500,
                  decoration: stockField('Notes')),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: const Text('Save Cash Count'),
              ),
            ] else if ('${d['notes'] ?? ''}'.isNotEmpty)
              _row('Notes', '${d['notes']}'),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _ReportCardShell(
        title: 'Money Received',
        child: Column(
          children: [
            for (final (label, field) in const [
              ('Cash', '₹settled_by_method.cash'),
              ('Card', '₹settled_by_method.card'),
              ('UPI', '₹settled_by_method.upi'),
              ('Other', '₹settled_by_method.other'),
              ('Total', '₹total_received'),
            ])
              _row(label, _written(field, d)),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _ReportCardShell(
        title: 'Sales',
        child: Column(
          children: [
            for (final (label, field) in const [
              ('Before discounts and taxes', '₹totals.gross'),
              ('Discounts given', '₹totals.discounts'),
              ('Service charge', '₹totals.service_charge'),
              ('GST', '₹totals.taxes'),
              ('Total sales', '₹totals.net'),
              ('Left as due (not in the sales)', '₹totals.due'),
              ('Complimentary', '₹settled_by_method.complimentary'),
            ])
              _row(label, _written(field, d)),
          ],
        ),
      ),
    ];
  }

  Widget _row(String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontWeight: FontWeight.w700, color: color)),
            ),
          ],
        ),
      );
}

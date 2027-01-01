import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/utils/csv_downloader.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/date_range_button.dart';

/// Banquet report of the server: bookings made in a period, with their payments and refunds.
class BanquetReportsPage extends StatefulWidget {
  const BanquetReportsPage({super.key});

  @override
  State<BanquetReportsPage> createState() => _BanquetReportsPageState();
}

class _BanquetReportsPageState extends State<BanquetReportsPage> {
  late DateTimeRange _range;
  String _status = 'all';
  Map<String, dynamic>? _report;
  bool _loading = true;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _range = DateTimeRange(
      start: DateTime(now.year, now.month, 1),
      end: DateTime(now.year, now.month, now.day),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final ask = ++_asked;
    setState(() => _loading = true);
    Map<String, dynamic>? report;
    await savedOrToast(context, () async {
      final state = AppStateScope.of(context);
      report = await state.apiClient.fetchBanquetReport(
        outletId: state.selectedOutletId,
        from: isoDay(_range.start),
        to: isoDay(_range.end),
        status: _status,
      );
    });
    if (!mounted || ask != _asked) return;
    setState(() {
      _report = report;
      _loading = false;
    });
  }

  List<Map> _rows(String name) =>
      [...?(_report?[name] as List?)].whereType<Map>().toList();

  @override
  Widget build(BuildContext context) {
    final summary = _report?['summary'] as Map? ?? const {};
    final bookings = _rows('bookings');
    final cancellations = _rows('cancellations');
    final refunds = _rows('refunds');
    final payments = _rows('settlements')
        .where((p) => (doubleOrNull(p['payment_amount']) ?? 0) > 0)
        .toList();
    final due = _rows('due_payments');
    double sum(List<Map> rows, String key) =>
        rows.fold(0, (s, r) => s + (doubleOrNull(r[key]) ?? 0));
    String money(Object? v) => '₹${(doubleOrNull(v) ?? 0).toStringAsFixed(2)}';
    String day(Object? v) => '${v ?? ''}'.split(RegExp('[T ]')).first;
    String word(Object? v) => '${v ?? ''}'
        .replaceAll('_', ' ')
        .replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase());
    int count(String status) =>
        bookings.where((b) => b['status'] == status).length;

    final cards = [
      (
        'Total Bookings',
        '${intOrNull(summary['total_bookings']) ?? 0}',
        'Booked in this period',
        const Color(0xFFEFF6FF),
        const Color(0xFF1D4ED8),
      ),
      (
        'Total Amount',
        money(summary['total_revenue']),
        'Without cancelled bookings',
        const Color(0xFFEEF2FF),
        const Color(0xFF4338CA),
      ),
      (
        'Payments Received',
        money(sum(payments, 'payment_amount')),
        '${payments.length} payments',
        const Color(0xFFF0FDF4),
        const Color(0xFF15803D),
      ),
      (
        'Pending Amount',
        money(summary['total_due']),
        'Still to be collected',
        const Color(0xFFFFFBEB),
        const Color(0xFFD97706),
      ),
      (
        'Cancelled Bookings',
        '${intOrNull(summary['total_cancelled']) ?? 0}',
        'Booked in this period',
        const Color(0xFFFEF2F2),
        const Color(0xFFDC2626),
      ),
      (
        'Refunded Amount',
        money(sum(refunds, 'refund_amount')),
        'Cancelled in this period',
        const Color(0xFFF5F3FF),
        const Color(0xFF7C3AED),
      ),
    ];

    String buildCsv() {
      String cell(Object? v) => '"${'${v ?? ''}'.replaceAll('"', '""')}"';
      final buf = StringBuffer()
        ..writeln('Reference,Customer,Phone,Event Date,Time,Amount,Payment,Status');
      for (final b in bookings) {
        buf.writeln([
          cell(b['booking_reference']),
          cell(b['guest_name']),
          cell(b['guest_phone']),
          cell(day(b['event_date'])),
          cell(b['event_time']),
          (doubleOrNull(b['estimated_amount']) ?? 0).toStringAsFixed(2),
          cell(word(b['payment_status'])),
          cell(word(b['status'])),
        ].join(','));
      }
      return buf.toString();
    }

    Widget list(String title, List<Map> rows, String none,
            (String, String, String, String) Function(Map) of) =>
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const Divider(height: 16),
                if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text(
                        none,
                        style: const TextStyle(color: Color(0xFF6B7280)),
                      ),
                    ),
                  )
                else
                  for (final row in rows.map(of))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        row.$1,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(row.$2),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            row.$3,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            row.$4,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF4B5563),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Banquet Reports'),
        actions: [
          FilledButton.icon(
            onPressed: bookings.isEmpty
                ? null
                : () async {
              final msg = await downloadCsvFile(
                filename:
                    'banquet_report_${isoDay(_range.start)}_${isoDay(_range.end)}.csv',
                csvContent: buildCsv(),
              );
              if (context.mounted) showAppToast(context, msg);
            },
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
            ),
            icon: const Icon(Icons.table_chart_outlined, size: 16),
            label: const Text('CSV'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DateRangeButton(
                range: _range,
                onPick: (r) {
                  _range = r;
                  _load();
                },
              ),
              for (final s in const [
                'all', 'pending', 'confirmed', 'completed', 'cancelled',
              ])
                ChoiceChip(
                  label: Text(word(s)),
                  selected: _status == s,
                  onSelected: (_) {
                    _status = s;
                    _load();
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loading) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
          ],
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
                  mainAxisExtent: 98,
                ),
                itemCount: cards.length,
                itemBuilder: (_, idx) {
                  final (title, val, sub, bg, fg) = cards[idx];
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: fg.withAlpha(55)),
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
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            val,
                            style: TextStyle(
                              fontSize: 18,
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
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Booking Status Summary',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const Divider(height: 16),
                  _StatLine('Pending Bookings', '${count('pending')}'),
                  _StatLine('Confirmed Bookings', '${count('confirmed')}'),
                  _StatLine('Completed Bookings', '${count('completed')}'),
                  _StatLine('Cancelled Bookings', '${count('cancelled')}'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          list(
            'All Banquet Bookings',
            bookings,
            'No bookings were made in this period.',
            (b) => (
              '${b['guest_name']} • ${b['booking_reference']}',
              '${day(b['event_date'])} • ${word(b['payment_status'])}',
              money(b['estimated_amount']),
              word(b['status']),
            ),
          ),
          if (due.isNotEmpty) ...[
            const SizedBox(height: 14),
            list(
              'Due Payments',
              due,
              '',
              (d) => (
                '${d['guest_name']} • ${d['booking_reference']}',
                'Event on ${day(d['due_date'])}',
                money(d['due_amount']),
                word(d['booking_type']),
              ),
            ),
          ],
          if (payments.isNotEmpty) ...[
            const SizedBox(height: 14),
            list(
              'Payments',
              payments,
              '',
              (p) => (
                '${p['guest_name']} • ${p['booking_reference']}',
                '${day(p['payment_date'])} • ${word(p['payment_method'])}',
                money(p['payment_amount']),
                word(p['payment_stage']),
              ),
            ),
          ],
          if (cancellations.isNotEmpty) ...[
            const SizedBox(height: 14),
            list(
              'Cancellations',
              cancellations,
              '',
              (c) => (
                '${c['guest_name']} • ${c['booking_reference']}',
                '${day(c['cancellation_date'])} • ${c['cancellation_reason'] ?? ''}',
                money(c['refund_issued']),
                word(c['status']),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatLine extends StatelessWidget {
  const _StatLine(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Color(0xFF4B5563))),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../../core/utils/csv_downloader.dart';
import '../../core/widgets/app_toast.dart';

/// Full Banquet Financial & Booking Report Page (replaces the old dialog).
class BanquetReportsPage extends StatelessWidget {
  const BanquetReportsPage({super.key, required this.bookings});

  final List<Map<String, dynamic>> bookings;

  @override
  Widget build(BuildContext context) {
    final active = bookings.where((b) => b['status'] != 'Cancelled').toList();
    final cancelled = bookings.where((b) => b['status'] == 'Cancelled').toList();

    final totalEstimated = active.fold<double>(
      0,
      (s, b) => s + ((b['package_amount'] as num?)?.toDouble() ?? 0.0),
    );
    final advanceCollected = active.fold<double>(
      0,
      (s, b) => s + ((b['advance_paid'] as num?)?.toDouble() ?? 0.0),
    );
    final totalCollected = active.fold<double>(0, (s, b) {
      final pkg = (b['package_amount'] as num?)?.toDouble() ?? 0.0;
      final adv = (b['advance_paid'] as num?)?.toDouble() ?? 0.0;
      return s + (b['status'] == 'Completed' ? pkg : adv);
    });
    final pendingAmt =
        (totalEstimated - totalCollected).clamp(0.0, totalEstimated);
    final refundedAmt = cancelled.fold<double>(
      0,
      (s, b) => s + ((b['advance_paid'] as num?)?.toDouble() ?? 0.0),
    );
    final confirmedCount =
        active.where((b) => b['status'] == 'Confirmed').length;
    final completedCount =
        active.where((b) => b['status'] == 'Completed').length;

    final cards = [
      (
        'Total Estimated',
        '₹${totalEstimated.toStringAsFixed(2)}',
        'Bookings: ${bookings.length}',
        const Color(0xFFEFF6FF),
        const Color(0xFF1D4ED8),
      ),
      (
        'Total Collected',
        '₹${totalCollected.toStringAsFixed(2)}',
        '✓ $confirmedCount confirmed',
        const Color(0xFFF0FDF4),
        const Color(0xFF15803D),
      ),
      (
        'Advance Collected',
        '₹${advanceCollected.toStringAsFixed(2)}',
        'First payment received',
        const Color(0xFFEEF2FF),
        const Color(0xFF4338CA),
      ),
      (
        'Pending Amount',
        '₹${pendingAmt.toStringAsFixed(2)}',
        'Still to be collected',
        const Color(0xFFFFFBEB),
        const Color(0xFFD97706),
      ),
      (
        'Cancelled Bookings',
        '${cancelled.length}',
        'Refunded: ₹${refundedAmt.toStringAsFixed(2)}',
        const Color(0xFFFEF2F2),
        const Color(0xFFDC2626),
      ),
      (
        'Refunded Amount',
        '₹${refundedAmt.toStringAsFixed(2)}',
        'From cancelled bookings',
        const Color(0xFFF5F3FF),
        const Color(0xFF7C3AED),
      ),
    ];

    String buildCsv() {
      final buf = StringBuffer()
        ..writeln('Customer,Phone,Event Date,Hall,Guests,Package,Advance,Status');
      for (final b in bookings) {
        buf.writeln(
          '"${b['customer_name']}","${b['customer_phone'] ?? ''}","${b['event_date']}","${b['hall_name']}",${b['guest_count']},${b['package_amount']},${b['advance_paid']},"${b['status']}"',
        );
      }
      return buf.toString();
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Banquet Reports'),
        actions: [
          FilledButton.icon(
            onPressed: () async {
              final msg = await downloadCsvFile(
                filename: 'banquet_report.csv',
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
                  _StatLine('Confirmed Bookings', '$confirmedCount'),
                  _StatLine('Completed Bookings', '$completedCount'),
                  _StatLine('Cancelled Bookings', '${cancelled.length}'),
                  _StatLine(
                    'Total Guests Booked',
                    '${active.fold<int>(0, (s, b) => s + ((b['guest_count'] as num?)?.toInt() ?? 0))}',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'All Banquet Bookings',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const Divider(height: 16),
                  if (bookings.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: Text(
                          'No banquet bookings recorded yet.',
                          style: TextStyle(color: Color(0xFF6B7280)),
                        ),
                      ),
                    )
                  else
                    for (final b in bookings)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${b['customer_name']} • ${b['hall_name']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${b['event_date']} • ${b['guest_count']} guests • Adv ₹${b['advance_paid']}',
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '₹${((b['package_amount'] as num?) ?? 0).toStringAsFixed(0)}',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              '${b['status']}',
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
          ),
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

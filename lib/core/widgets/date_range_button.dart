import 'package:flutter/material.dart';

/// 2027-01-31, as the server writes and reads days.
String isoDay(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Shows a period and opens a calendar to change it. Without [range] it says "All dates".
class DateRangeButton extends StatelessWidget {
  const DateRangeButton({super.key, required this.range, required this.onPick});

  final DateTimeRange? range;
  final ValueChanged<DateTimeRange> onPick;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: () async {
          final picked = await showDateRangePicker(
            context: context,
            firstDate: DateTime(2020),
            lastDate: DateTime(DateTime.now().year + 2, 12, 31),
            initialDateRange: range,
          );
          if (picked != null) onPick(picked);
        },
        icon: const Icon(Icons.date_range_outlined, size: 17),
        label: Text(range == null
            ? 'All dates'
            : '${isoDay(range!.start)} to ${isoDay(range!.end)}'),
      );
}

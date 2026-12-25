import 'package:flutter/material.dart';
import '../../core/api/live_restro_api.dart';

/// Web POS style "Merge with Table - X" multi-select modal grouped by zone.
Future<List<TableOption>?> showMergeTablesModal(
  BuildContext context, {
  required TableOption targetTable,
  required List<TableOption> allTables,
}) {
  final others = allTables.where((t) => t.id != targetTable.id).toList();
  final grouped = <String, List<TableOption>>{};
  for (final t in others) {
    grouped.putIfAbsent(t.zone, () => []).add(t);
  }
  final selectedIds = <int>{};

  return showDialog<List<TableOption>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final selectedTables =
            others.where((t) => selectedIds.contains(t.id)).toList();
        final footerText = selectedTables.isEmpty
            ? 'Choose one or more tables'
            : 'Merge ${selectedTables.map((t) => t.shortName).join(', ')} into ${targetTable.shortName}';

        return Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(
                        bottom: BorderSide(color: Color(0xFFE5E7EB))),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Merge with ${targetTable.shortName}',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Their items come to ${targetTable.shortName}: one order, one bill. All the tables are free again once it is settled.',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF6B7280),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final entry in grouped.entries) ...[
                          Text(
                            entry.key.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF6B7280),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: entry.value.map((t) {
                              final isSel = selectedIds.contains(t.id);
                              final isFree = t.status == 'available';
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => setModalState(() {
                                  if (isSel) {
                                    selectedIds.remove(t.id);
                                  } else {
                                    selectedIds.add(t.id);
                                  }
                                }),
                                child: Container(
                                  width: 108,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: isSel
                                        ? const Color(0xFFF3E8FF)
                                        : (isFree
                                            ? Colors.white
                                            : const Color(0xFFFEF3C7)),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isSel
                                          ? const Color(0xFF7E22CE)
                                          : (isFree
                                              ? const Color(0xFFD1D5DB)
                                              : const Color(0xFFF59E0B)),
                                      width: isSel ? 2 : 1.2,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        t.shortName,
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                          color: isSel
                                              ? const Color(0xFF6B21A8)
                                              : const Color(0xFF111827),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        isFree
                                            ? 'Free'
                                            : '₹${t.runningBill.toStringAsFixed(0)}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: isFree
                                              ? const Color(0xFF6B7280)
                                              : const Color(0xFFB45309),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                        ],
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(
                    color: Color(0xFFF9FAFB),
                    border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          footerText,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF374151),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: selectedTables.isEmpty
                            ? null
                            : () => Navigator.pop(ctx, selectedTables),
                        child: const Text('Merge',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Web POS style "Select Table" modal to shift an active order to an available table.
Future<TableOption?> showShiftTableModal(
  BuildContext context, {
  required TableOption currentTable,
  required List<TableOption> allTables,
}) {
  final available = allTables
      .where((t) => t.id != currentTable.id && t.status == 'available')
      .toList();
  final grouped = <String, List<TableOption>>{};
  for (final t in available) {
    grouped.putIfAbsent(t.zone, () => []).add(t);
  }

  return showDialog<TableOption>(
    context: context,
    builder: (ctx) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Select Table',
                          style: TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '${available.length} available tables',
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF6B7280)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: available.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No available tables to shift to.'),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final entry in grouped.entries) ...[
                            Text(
                              entry.key,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF6B7280),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: entry.value
                                  .map(
                                    (t) => InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () => Navigator.pop(ctx, t),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFDCFCE7),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                              color: const Color(0xFF16A34A)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                                Icons.chair_alt_outlined,
                                                size: 16,
                                                color: Color(0xFF15803D)),
                                            const SizedBox(width: 6),
                                            Text(
                                              t.shortName,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF14532D),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                            const SizedBox(height: 14),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Web POS style "People on the table" modal.
Future<int?> showPeopleOnTableModal(
  BuildContext context, {
  required int initialCount,
}) {
  final ctrl = TextEditingController(text: '$initialCount');
  return showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        final cur = int.tryParse(ctrl.text.trim()) ?? initialCount;
        return AlertDialog(
          title: const Text('People on the table'),
          content: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline, size: 28),
                onPressed: cur > 1
                    ? () => setD(() => ctrl.text = '${cur - 1}')
                    : null,
              ),
              SizedBox(
                width: 72,
                child: TextField(
                  controller: ctrl,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline, size: 28),
                onPressed: () => setD(() => ctrl.text = '${cur + 1}'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final val = (int.tryParse(ctrl.text.trim()) ?? 1).clamp(1, 99);
                Navigator.pop(ctx, val);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    ),
  );
}

class SplitBillEntry {
  SplitBillEntry({required this.amount, required this.method});
  double amount;
  String method;
}

/// Web POS style "Split Bill" modal.
Future<List<SplitBillEntry>?> showSplitBillModal(
  BuildContext context, {
  required double totalAmount,
}) {
  int count = 2;
  const methods = ['Cash', 'UPI', 'Card', 'Cheque', 'Other'];
  List<TextEditingController> ctrls = [];
  List<String> selectedMethods = [];

  void rebuildSplits() {
    for (final c in ctrls) {
      c.dispose();
    }
    final per = count > 0 ? totalAmount / count : totalAmount;
    ctrls = List.generate(
      count,
      (i) => TextEditingController(
        text: (i == count - 1
                ? totalAmount - per * (count - 1)
                : per)
            .toStringAsFixed(2),
      ),
    );
    selectedMethods = List.generate(count, (_) => 'Cash');
  }

  rebuildSplits();

  return showDialog<List<SplitBillEntry>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) {
        return AlertDialog(
          title: Text('Split Bill: ₹${totalAmount.toStringAsFixed(2)}'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Number of bills',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: count > 2
                                ? () => setD(() {
                                      count--;
                                      rebuildSplits();
                                    })
                                : null,
                          ),
                          Text('$count',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 16)),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: count < 8
                                ? () => setD(() {
                                      count++;
                                      rebuildSplits();
                                    })
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < count; i++) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Text('#${i + 1}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: ctrls[i],
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              onChanged: (raw) {
                                final entered = (double.tryParse(raw.trim()) ?? 0.0)
                                    .clamp(0.0, totalAmount);
                                final rem = (totalAmount - entered)
                                    .clamp(0.0, totalAmount);
                                final othersCount = count - 1;
                                if (othersCount <= 0) return;
                                final perOther = rem / othersCount;
                                int assigned = 0;
                                for (var j = 0; j < count; j++) {
                                  if (j == i) continue;
                                  assigned++;
                                  final val = assigned == othersCount
                                      ? rem - perOther * (othersCount - 1)
                                      : perOther;
                                  ctrls[j].text = val.toStringAsFixed(2);
                                }
                              },
                              decoration: const InputDecoration(
                                prefixText: '₹',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          DropdownButton<String>(
                            value: selectedMethods[i],
                            items: methods
                                .map((m) =>
                                    DropdownMenuItem(value: m, child: Text(m)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setD(() => selectedMethods[i] = v);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  const Text(
                    'The KOT prints now. When the bill is printed, only these split bills come out. Items added later are shared too.',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final res = List.generate(
                  count,
                  (i) => SplitBillEntry(
                    amount: double.tryParse(ctrls[i].text.trim()) ?? 0.0,
                    method: selectedMethods[i],
                  ),
                );
                Navigator.pop(ctx, res);
              },
              child: const Text('Confirm & Print KOT'),
            ),
          ],
        );
      },
    ),
  );
}

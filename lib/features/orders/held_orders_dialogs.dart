import 'package:flutter/material.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';

/// Displays the Held Orders modal matching the web POS Held Orders view.
Future<void> showHeldOrdersDialog(
  BuildContext context, {
  required ValueChanged<HeldCartOrder> onResume,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _HeldOrdersDialog(onResume: onResume),
  );
}

class _HeldOrdersDialog extends StatelessWidget {
  const _HeldOrdersDialog({required this.onResume});

  final ValueChanged<HeldCartOrder> onResume;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final heldList = state.heldCartOrders;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 580),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
              color: AppTheme.brandPlum,
              child: Row(
                children: [
                  const Icon(Icons.pause_presentation_rounded,
                      color: Colors.white, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Held Orders',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${heldList.length} order(s) on hold',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                ],
              ),
            ),
            Flexible(
              child: heldList.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(28),
                      child: Text(
                        'No orders currently on hold.',
                        style: TextStyle(
                          color: Color(0xFF6B7280),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(14),
                      itemCount: heldList.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (ctx, idx) {
                        final h = heldList[idx];
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AppTheme.brandPlum.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.chair_alt_outlined,
                                    size: 18,
                                    color: Color(0xFF7F1D1D),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Table ${h.tableName}',
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF111827),
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.brandPlum,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '${h.totalQty} items',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              _HeldMetaRow(
                                icon: Icons.groups_outlined,
                                label: 'Guests:',
                                value: '${h.guestCount}',
                              ),
                              const SizedBox(height: 4),
                              _HeldMetaRow(
                                icon: Icons.timer_outlined,
                                label: 'Held for:',
                                value: '${h.heldMinutes} min',
                              ),
                              const SizedBox(height: 4),
                              _HeldMetaRow(
                                icon: Icons.person_outline,
                                label: 'By:',
                                value: h.heldBy,
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF16A34A),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                      ),
                                      onPressed: () {
                                        Navigator.of(context).pop();
                                        onResume(h);
                                      },
                                      icon: const Icon(Icons.check, size: 17),
                                      label: const Text('Resume'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFFEF4444),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                      ),
                                      onPressed: () =>
                                          state.discardHeldCartOrder(h.id),
                                      icon: const Icon(Icons.delete_outline,
                                          size: 17),
                                      label: const Text('Discard'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              decoration: const BoxDecoration(
                color: Color(0xFFF9FAFB),
                border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF64748B),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Close'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => state.syncFromApi(silent: false),
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Refresh'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeldMetaRow extends StatelessWidget {
  const _HeldMetaRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 15, color: AppTheme.brandPlum),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF4B5563)),
        ),
        const Spacer(),
        Text(
          value,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF111827),
          ),
        ),
      ],
    );
  }
}

/// Shows the "Held Items Found!" prompt when tapping a table that has a held order.
/// Returns `('discard' | 'merge' | 'move', targetTable?)` or `null` on cancel.
Future<(String action, TableOption? targetTable)?> showHeldItemsFoundDialog(
  BuildContext context, {
  required HeldCartOrder held,
  required List<TableOption> tables,
}) async {
  return showDialog<(String action, TableOption? targetTable)>(
    context: context,
    builder: (dCtx) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFFF8A00), Color(0xFFEA580C)],
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Held Items Found!',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'This table has items on hold from a previous customer',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Column(
                      children: [
                        _FoundInfoRow(
                          label: 'Table:',
                          value: 'Table ${held.tableName}',
                          valueColor: const Color(0xFF111827),
                        ),
                        const SizedBox(height: 6),
                        _FoundInfoRow(
                          label: 'Items on Hold:',
                          value: '${held.totalQty} items',
                          valueColor: const Color(0xFFEA580C),
                        ),
                        const SizedBox(height: 6),
                        _FoundInfoRow(
                          label: 'Time Held:',
                          value: '${held.heldMinutes} minutes',
                          valueColor: const Color(0xFFDC2626),
                        ),
                        const SizedBox(height: 6),
                        _FoundInfoRow(
                          label: 'Held By:',
                          value: held.heldBy,
                          valueColor: const Color(0xFF4B5563),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Did the previous customer return?',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xFF1E40AF),
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () =>
                          Navigator.of(dCtx).pop(('discard', null)),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text("Discard (Customer didn't return)"),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => Navigator.of(dCtx).pop(('merge', null)),
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('Merge (Same customer, add to order)'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () async {
                        final candidates = tables
                            .where((t) =>
                                t.id != held.tableId &&
                                t.name.toLowerCase() !=
                                    held.tableName.toLowerCase())
                            .toList();
                        if (candidates.isEmpty) return;
                        final picked = await showDialog<TableOption>(
                          context: dCtx,
                          builder: (pCtx) => AlertDialog(
                            title: const Text('Move Held Order to Table'),
                            content: SizedBox(
                              width: 300,
                              height: 300,
                              child: ListView.builder(
                                itemCount: candidates.length,
                                itemBuilder: (_, i) {
                                  final t = candidates[i];
                                  return ListTile(
                                    leading: const Icon(Icons.table_restaurant),
                                    title: Text(t.name),
                                    onTap: () => Navigator.of(pCtx).pop(t),
                                  );
                                },
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(pCtx).pop(),
                                child: const Text('Cancel'),
                              ),
                            ],
                          ),
                        );
                        if (picked != null && dCtx.mounted) {
                          Navigator.of(dCtx).pop(('move', picked));
                        }
                      },
                      icon: const Icon(Icons.turn_right_rounded, size: 18),
                      label: const Text('Move (Transfer to different table)'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF9CA3AF),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => Navigator.of(dCtx).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _FoundInfoRow extends StatelessWidget {
  const _FoundInfoRow({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF4B5563)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: valueColor,
            ),
          ),
        ),
      ],
    );
  }
}

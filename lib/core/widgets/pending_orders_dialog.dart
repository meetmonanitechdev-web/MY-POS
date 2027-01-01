import 'package:flutter/material.dart';
import '../data/mock_data.dart' show doubleOrNull;
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'app_toast.dart';

/// Real-time QR order queue dialog opened from the AppBar bell icon.
class PendingOrdersDialog extends StatelessWidget {
  const PendingOrdersDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final pending = state.pendingQrOrders;
    final refunds = state.refundsDue;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              color: AppTheme.brandPlum,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: [
                  const Icon(Icons.qr_code_2, color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Pending Orders (QR)',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            if (pending.isEmpty && refunds.isEmpty)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 48,
                      color: AppTheme.onlineGreen.withAlpha(200),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No pending orders',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'All QR orders have been processed',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Colors.grey.shade600,
                          ),
                    ),
                  ],
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(16),
                  itemCount: pending.length + refunds.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    if (index >= pending.length) {
                      return _RefundCard(refund: refunds[index - pending.length]);
                    }
                    final qr = pending[index];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.brandPlum.withAlpha(28),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '${qr.id} • ${qr.tableName}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: AppTheme.brandPlum,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  qr.receivedAt,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              qr.customerName,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              qr.itemsSummary,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: Colors.grey.shade700),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    state.formatCurrency(
                                      qr.amount,
                                      respectHide: false,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () => state.dismissQrOrder(qr.id),
                                  child: const Text('Reject'),
                                ),
                                const SizedBox(width: 4),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppTheme.brandPlum,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () => state.acceptQrOrder(qr.id),
                                  child: const Text('Accept'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A paid order that was rejected or cancelled: the restaurant sends the money back itself and ticks it off here.
class _RefundCard extends StatefulWidget {
  const _RefundCard({required this.refund});

  final Map<String, dynamic> refund;

  @override
  State<_RefundCard> createState() => _RefundCardState();
}

class _RefundCardState extends State<_RefundCard> {
  bool _sending = false;

  Future<void> _markRefunded(AppState state) async {
    setState(() => _sending = true);
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final refused = await state.markQrRefunded(widget.refund);
    showAppToastWithOverlay(overlay, refused ?? 'Marked as refunded',
        isError: refused != null);
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final r = widget.refund;
    String text(String key) => '${r[key] ?? ''}'.trim();
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: Colors.grey.shade700);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Refund due • ${text('order_number')}',
              style: const TextStyle(
                color: Color(0xFFB45309),
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              [text('customer_name'), text('customer_phone')]
                  .where((s) => s.isNotEmpty)
                  .join(' • '),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (text('upi_id').isNotEmpty)
              SelectableText('UPI: ${text('upi_id')}', style: small),
            if (text('reason').isNotEmpty) Text(text('reason'), style: small),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    state.formatCurrency(doubleOrNull(r['amount']) ?? 0,
                        respectHide: false),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.brandPlum,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _sending ? null : () => _markRefunded(state),
                  child: const Text('Mark refunded'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../data/mock_data.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'app_toast.dart';

/// Prompts the cashier to choose a payment mode and settles the given [order].
/// Returns `true` if payment was confirmed, `false` if dismissed.
Future<bool> showSettlePaymentDialog(
  BuildContext context,
  OrderRecord order,
) async {
  final state = AppStateScope.of(context);
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  var selectedMethod = order.paymentMethod == PaymentMethodType.due
      ? PaymentMethodType.upi
      : order.paymentMethod;

  final confirmed = await showDialog<PaymentMethodType>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: Row(
              children: [
                const Icon(
                  Icons.payments_outlined,
                  color: AppTheme.primaryOrange,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Settle ${order.billNumber}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 360,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF5EE),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppTheme.primaryOrange.withAlpha(70),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${order.tableName} • ${order.customerName}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            state.formatCurrency(order.total, respectHide: false),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: AppTheme.primaryOrange,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Select Payment Mode',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...PaymentMethodType.values.map((method) {
                      final isSelected = selectedMethod == method;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () =>
                              setDialogState(() => selectedMethod = method),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFFFEDE0)
                                  : AppTheme.background,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? AppTheme.primaryOrange
                                    : const Color(0xFFE5E7EB),
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _iconForMethod(method),
                                  size: 20,
                                  color: isSelected
                                      ? AppTheme.primaryOrange
                                      : const Color(0xFF4B5563),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    method.label,
                                    style: TextStyle(
                                      fontWeight: isSelected
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? AppTheme.primaryOrange
                                          : const Color(0xFF111827),
                                    ),
                                  ),
                                ),
                                Icon(
                                  isSelected
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off,
                                  size: 20,
                                  color: isSelected
                                      ? AppTheme.primaryOrange
                                      : const Color(0xFF9CA3AF),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryOrange,
                ),
                onPressed: () => Navigator.of(dialogContext).pop(selectedMethod),
                child: Text(
                  'Confirm (${state.formatCurrency(order.total, respectHide: false)})',
                ),
              ),
            ],
          );
        },
      );
    },
  );

  if (confirmed == null) return false;
  state.settleOrder(order.id, paymentMethod: confirmed);
  showAppToastWithOverlay(
    overlay,
    '${order.billNumber} settled via ${confirmed.label}',
  );
  return true;
}

IconData _iconForMethod(PaymentMethodType method) {
  switch (method) {
    case PaymentMethodType.cash:
      return Icons.payments_outlined;
    case PaymentMethodType.upi:
      return Icons.qr_code_scanner;
    case PaymentMethodType.card:
      return Icons.credit_card;
    case PaymentMethodType.online:
      return Icons.public;
    case PaymentMethodType.due:
      return Icons.pending_actions;
  }
}

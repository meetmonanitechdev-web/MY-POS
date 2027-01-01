import 'dart:convert';
import 'package:flutter/material.dart';
import '../data/mock_data.dart';
import '../qr/qr_encoder.dart';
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

  final confirmed =
      await showDialog<
          ({PaymentMethodType method, double extraDisc, double? part})>(
    context: context,
    builder: (_) => _SettlePaymentDialog(order: order),
  );

  if (confirmed == null) return false;
  final part = confirmed.part;
  if (part != null) {
    final refused = await state.payPartOfDue(order, part, confirmed.method);
    showAppToastWithOverlay(
      overlay,
      refused ??
          '₹${part.toStringAsFixed(2)} taken for ${order.billNumber}, '
              '₹${(order.total - part).toStringAsFixed(2)} still due',
      isError: refused != null,
    );
    return refused == null;
  }
  // The dialog takes the discount off the total, the bill takes it off before the tax
  final extra = confirmed.extraDisc / (1 + state.taxRate);
  final refused = await state.settleOrder(
    order.id,
    paymentMethod: confirmed.method,
    discountAmount: extra > 0 ? order.typedDiscount + extra : null,
  );
  if (refused != null) return false;
  showAppToastWithOverlay(
    overlay,
    '${order.billNumber} settled via ${confirmed.method.label}',
  );
  return true;
}

class _SettlePaymentDialog extends StatefulWidget {
  const _SettlePaymentDialog({required this.order});

  final OrderRecord order;

  @override
  State<_SettlePaymentDialog> createState() => _SettlePaymentDialogState();
}

class _SettlePaymentDialogState extends State<_SettlePaymentDialog> {
  late PaymentMethodType _selectedMethod;
  bool _discIsPercent = true;
  late final TextEditingController _discCtrl;
  late final TextEditingController _recvCtrl;
  late final TextEditingController _tipCtrl;
  bool _showBreakdown = false;

  @override
  void initState() {
    super.initState();
    _selectedMethod = widget.order.paymentMethod == PaymentMethodType.due
        ? PaymentMethodType.upi
        : widget.order.paymentMethod;
    _discCtrl = TextEditingController();
    _recvCtrl =
        TextEditingController(text: widget.order.total.toStringAsFixed(2));
    _tipCtrl = TextEditingController(text: '0');
  }

  @override
  void dispose() {
    _discCtrl.dispose();
    _recvCtrl.dispose();
    _tipCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final order = widget.order;
    final rawDisc = double.tryParse(_discCtrl.text.trim()) ?? 0.0;
    final extraDisc = _discIsPercent
        ? (order.total * (rawDisc.clamp(0.0, 100.0) / 100.0))
        : rawDisc.clamp(0.0, order.total);
    final rawGrand = (order.total - extraDisc).clamp(0.0, order.total);
    final ro = BillMath.roundOffPaise(rawGrand);
    final grandTotal = ro.grandTotal;
    final received = double.tryParse(_recvCtrl.text.trim()) ?? grandTotal;
    // A due bill can be paid bit by bit; any other bill is closed by its payment
    final isPart = state.enableLiveSync &&
        order.bucket == BillBucket.hold &&
        order.billId != null &&
        _selectedMethod != PaymentMethodType.due &&
        extraDisc == 0 &&
        received > 0 &&
        received < grandTotal - 1;
    final tip =
        (double.tryParse(_tipCtrl.text.trim()) ?? 0.0).clamp(0.0, double.infinity);
    final totalRate = state.cgstRate + state.sgstRate;
    final cgst =
        totalRate > 0 ? order.tax * (state.cgstRate / totalRate) : order.tax / 2;
    final sgst = order.tax - cgst;

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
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
        width: 380,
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
                      state.formatCurrency(grandTotal, respectHide: false),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: AppTheme.primaryOrange,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Select Payment Mode',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              ...PaymentMethodType.values.map((method) {
                final isSelected = _selectedMethod == method;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _selectedMethod = method),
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
              const SizedBox(height: 6),
              Row(
                children: [
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: true, label: Text('%')),
                      ButtonSegment(value: false, label: Text('₹')),
                    ],
                    selected: {_discIsPercent},
                    onSelectionChanged: (s) => setState(() {
                      _discIsPercent = s.first;
                      _discCtrl.clear();
                    }),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _discCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {
                        final r = double.tryParse(_discCtrl.text.trim()) ?? 0.0;
                        final d = _discIsPercent
                            ? (order.total * (r.clamp(0.0, 100.0) / 100.0))
                            : r.clamp(0.0, order.total);
                        _recvCtrl.text = (order.total - d)
                            .clamp(0.0, order.total)
                            .toStringAsFixed(2);
                      }),
                      decoration: InputDecoration(
                        labelText: _discIsPercent
                            ? 'Extra Discount (%)'
                            : 'Extra Discount (₹)',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_selectedMethod == PaymentMethodType.upi)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF5FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE9D5FF)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        'Scan to Pay ₹${grandTotal.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: AppTheme.brandPlum,
                        ),
                      ),
                      if (ro.roundOff != 0)
                        Text(
                          'Includes paise roundoff (${ro.roundOff >= 0 ? '+' : '-'}₹${ro.roundOff.abs().toStringAsFixed(2)})',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      const SizedBox(height: 8),
                      if (state.merchantUpiId.trim().isNotEmpty) ...[
                        RealQrCodeWidget(
                          data: BillMath.buildUpiUri(
                            upiId: state.merchantUpiId,
                            merchantName: state.activeRestaurantName,
                            amount: grandTotal,
                            billNumber: order.billNumber,
                          ),
                          size: 162,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'UPI: ${state.merchantUpiId}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF374151),
                          ),
                        ),
                      ] else if (state.paymentQrBase64.trim().isNotEmpty) ...[
                        Image.memory(
                          base64Decode(state.paymentQrBase64),
                          width: 150,
                          height: 150,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Add UPI ID in Settings for auto exact-amount QR',
                          style: TextStyle(fontSize: 10.5, color: Color(0xFF6B7280)),
                        ),
                      ] else
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Enter your Merchant UPI ID in Admin Settings to auto-generate exact-amount UPI QR.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
                          ),
                        ),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _recvCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Amount Received (₹)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _tipCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Tip (₹)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              if (received + tip > grandTotal + 0.01) ...[
                const SizedBox(height: 4),
                Text(
                  'Change / Tip: ₹${(received + tip - grandTotal).toStringAsFixed(2)}',
                  style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF047857)),
                ),
              ],
              if (isPart) ...[
                const SizedBox(height: 4),
                Text(
                  'Part payment: ₹${(order.total - received).toStringAsFixed(2)} stays due',
                  style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB45309)),
                ),
              ],
              const SizedBox(height: 8),
              InkWell(
                onTap: () => setState(() => _showBreakdown = !_showBreakdown),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Tax & Charges Breakdown',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4B5563)),
                      ),
                    ),
                    Icon(
                      _showBreakdown
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 18,
                    ),
                  ],
                ),
              ),
              if (_showBreakdown) ...[
                const SizedBox(height: 6),
                Text(
                  'Subtotal: ₹${order.subtotal.toStringAsFixed(2)}  •  CGST (${state.cgstPercent.toStringAsFixed(1)}%): ₹${cgst.toStringAsFixed(2)}  •  SGST (${state.sgstPercent.toStringAsFixed(1)}%): ₹${sgst.toStringAsFixed(2)}',
                  style:
                      const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.primaryOrange,
          ),
          onPressed: () => Navigator.of(context).pop(
            (
              method: _selectedMethod,
              extraDisc: extraDisc,
              part: isPart ? received : null,
            ),
          ),
          child: Text(
            'Confirm (${state.formatCurrency(isPart ? received : grandTotal, respectHide: false)})',
          ),
        ),
      ],
    );
  }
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

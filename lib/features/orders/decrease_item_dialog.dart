import 'package:flutter/material.dart';

/// Prompts staff for a reason when decreasing or removing a KOT-sent / billed item.
Future<String?> showDecreaseItemDialog(
  BuildContext context, {
  required String itemName,
  required int oldQty,
  required int newQty,
  required double unitPrice,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _DecreaseItemDialog(
      itemName: itemName,
      oldQty: oldQty,
      newQty: newQty,
      unitPrice: unitPrice,
    ),
  );
}

class _DecreaseItemDialog extends StatefulWidget {
  const _DecreaseItemDialog({
    required this.itemName,
    required this.oldQty,
    required this.newQty,
    required this.unitPrice,
  });

  final String itemName;
  final int oldQty;
  final int newQty;
  final double unitPrice;

  @override
  State<_DecreaseItemDialog> createState() => _DecreaseItemDialogState();
}

class _DecreaseItemDialogState extends State<_DecreaseItemDialog> {
  static const List<String> _quickReasons = [
    'Wrong order',
    'Customer cancelled',
    'Out of stock',
    'Damaged/Spoilt',
  ];

  final TextEditingController _reasonCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reasonCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canConfirm = _reasonCtrl.text.trim().isNotEmpty;

    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
      title: Text(
        'Decrease Item: ${widget.itemName}',
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: Color(0xFF111827),
        ),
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
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.itemName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: Color(0xFF1F2937),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Decrease from ${widget.oldQty} to ${widget.newQty} • Unit price: ₹${widget.unitPrice.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text.rich(
                TextSpan(
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF374151),
                  ),
                  children: [
                    TextSpan(text: 'Reason for Decrease: '),
                    TextSpan(
                      text: '*',
                      style: TextStyle(
                        color: Color(0xFFDC2626),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _reasonCtrl,
                autofocus: true,
                maxLines: 3,
                minLines: 2,
                decoration: InputDecoration(
                  hintText: 'Type reason here...',
                  hintStyle: const TextStyle(color: Color(0xFF9CA3AF)),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
                  ),
                  contentPadding: const EdgeInsets.all(12),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Quick reasons:',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF4B5563),
                ),
              ),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, constraints) {
                  final pillW = (constraints.maxWidth - 8) / 2;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _quickReasons.map((reason) {
                      final selected = _reasonCtrl.text.trim() == reason;
                      return SizedBox(
                        width: pillW,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: selected
                                ? const Color(0xFFF3F4F6)
                                : const Color(0xFFF9FAFB),
                            side: BorderSide(
                              color: selected
                                  ? const Color(0xFF6B7280)
                                  : const Color(0xFFE5E7EB),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          onPressed: () {
                            _reasonCtrl.text = reason;
                            _reasonCtrl.selection = TextSelection.fromPosition(
                              TextPosition(offset: reason.length),
                            );
                          },
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              reason,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1F2937),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF5A6577),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFEF6B6B),
                        disabledBackgroundColor: const Color(0xFFFCA5A5),
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: canConfirm
                          ? () =>
                              Navigator.of(context).pop(_reasonCtrl.text.trim())
                          : null,
                      child: const Text(
                        'Confirm',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

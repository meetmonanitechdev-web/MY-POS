import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../admin/bogo_offers_screen.dart';

/// Shows the POS "BOGO Offer" modal matching the LiveRestro Web POS popup:
/// - Eligible offers show a green border & "-₹XX.XX" savings badge; tapping applies/removes.
/// - Ineligible offers show "⚠ Add N more <Item>" guidance.
Future<String?> showBogoOfferDialog(
  BuildContext context, {
  required List<OrderLineItem> cart,
  required String? selectedOfferId,
}) {
  return showDialog<String>(
    context: context,
    builder: (dCtx) {
      final state = AppStateScope.of(dCtx);
      final enabledRules =
          state.bogoOffers.where((r) => r.enabled && r.runningNow).toList();
      final menuNamesById = {for (final m in state.menuItems) m.id: m.name};

      return Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'BOGO Offer',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Configure BOGO Offers',
                      icon: const Icon(
                        Icons.settings_outlined,
                        size: 20,
                        color: Color(0xFF6B7280),
                      ),
                      onPressed: () {
                        Navigator.of(dCtx).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const BogoOffersScreen(),
                          ),
                        );
                      },
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(Icons.close, color: Color(0xFF4B5563)),
                      onPressed: () => Navigator.of(dCtx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (enabledRules.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'No BOGO offers configured yet.\nAdd items to a BOGO offer in Settings.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: Color(0xFF4B5563),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.of(dCtx).pop();
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const BogoOffersScreen(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.tune, size: 17),
                          label: const Text('Configure BOGO Offers'),
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: enabledRules.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, idx) {
                        final rule = enabledRules[idx];
                        final eval = rule.evaluateForCart(cart, menuNamesById);
                        final isSelected = selectedOfferId == rule.id;
                        final borderColor = eval.isEligible
                            ? (isSelected
                                ? const Color(0xFF16A34A)
                                : const Color(0xFF86EFAC))
                            : const Color(0xFFE5E7EB);
                        final bgColor = isSelected && eval.isEligible
                            ? const Color(0xFFF0FDF4)
                            : Colors.white;

                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: eval.isEligible
                              ? () => Navigator.of(dCtx).pop(
                                    isSelected ? '' : rule.id,
                                  )
                              : null,
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: bgColor,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: borderColor,
                                width: eval.isEligible ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        rule.name,
                                        style: const TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF111827),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${rule.subtitlePrefix} · ${eval.itemsSummary}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: Color(0xFF6B7280),
                                        ),
                                      ),
                                      if (!eval.isEligible) ...[
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            const Icon(
                                              Icons.warning_amber_rounded,
                                              size: 15,
                                              color: Color(0xFFD97706),
                                            ),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                eval.missingMessage,
                                                style: const TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFFD97706),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (eval.isEligible) ...[
                                  const SizedBox(width: 10),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        '-₹${eval.discount.toStringAsFixed(2)}',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF15803D),
                                        ),
                                      ),
                                      if (isSelected)
                                        const Padding(
                                          padding: EdgeInsets.only(top: 4),
                                          child: Text(
                                            'Applied',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF15803D),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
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
        ),
      );
    },
  );
}

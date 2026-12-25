import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';

class _ModPreset {
  const _ModPreset({
    required this.icon,
    required this.label,
  });

  final String icon;
  final String label;
}

const List<_ModPreset> _recipePresets = [
  _ModPreset(icon: '½', label: 'One by Two'),
  _ModPreset(icon: '🔹', label: 'Swaminarayan'),
  _ModPreset(icon: '🌶️', label: 'Extra Spicy'),
  _ModPreset(icon: '🤍', label: 'Non-Spicy'),
  _ModPreset(icon: '🌿', label: 'Jain Food'),
  _ModPreset(icon: '❌', label: 'No Onion'),
  _ModPreset(icon: '🧄', label: 'No Garlic'),
  _ModPreset(icon: '🚫', label: 'Low Oil'),
  _ModPreset(icon: '🔥', label: 'Extra Sauce'),
  _ModPreset(icon: '⚪', label: 'No Sauce'),
  _ModPreset(icon: '🧈', label: 'Extra Butter'),
  _ModPreset(icon: '🥗', label: 'Extra Fresh'),
  _ModPreset(icon: '😌', label: 'Mild'),
  _ModPreset(icon: '🍬', label: 'Sweet'),
];

/// Opens the "Modify Item" dialog for recipe modifications and special instructions.
Future<OrderLineItem?> showModifyItemDialog(
  BuildContext context,
  OrderLineItem item,
) {
  return showDialog<OrderLineItem>(
    context: context,
    builder: (_) => _ModifyItemDialog(item: item),
  );
}

class _ModifyItemDialog extends StatefulWidget {
  const _ModifyItemDialog({required this.item});

  final OrderLineItem item;

  @override
  State<_ModifyItemDialog> createState() => _ModifyItemDialogState();
}

class _ModifyItemDialogState extends State<_ModifyItemDialog> {
  late final Set<String> _selectedMods;
  late final TextEditingController _notesCtrl;

  @override
  void initState() {
    super.initState();
    _selectedMods = Set<String>.from(widget.item.modifications);
    _notesCtrl = TextEditingController(text: widget.item.specialInstructions);
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  void _toggleMod(String label) {
    setState(() {
      if (!_selectedMods.remove(label)) {
        _selectedMods.add(label);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.88;
    const headerBlue = Color(0xFF1D64F2);

    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Blue header
            Container(
              width: double.infinity,
              color: headerBlue,
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Modify Item',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFDBEAFE),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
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

            // Scrollable modifiers + instructions
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.build_outlined,
                          size: 16,
                          color: Color(0xFF4B5563),
                        ),
                        const SizedBox(width: 6),
                        const Flexible(
                          child: Text(
                            'Recipe Modifications',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDBEAFE),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'Select multiple',
                            style: TextStyle(
                              color: headerBlue,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cardWidth = (constraints.maxWidth - 10) / 2;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: _recipePresets.map((preset) {
                            final selected = _selectedMods.contains(preset.label);
                            return InkWell(
                              onTap: () => _toggleMod(preset.label),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                width: cardWidth,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? const Color(0xFFEFF6FF)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: selected
                                        ? headerBlue
                                        : const Color(0xFFD1D5DB),
                                    width: selected ? 1.6 : 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      preset.icon,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        preset.label,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                          color: selected
                                              ? const Color(0xFF1E40AF)
                                              : const Color(0xFF111827),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _notesCtrl,
                      builder: (context, val, _) => Row(
                        children: [
                          const Icon(
                            Icons.edit_note_rounded,
                            size: 18,
                            color: Color(0xFF4B5563),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Special Instructions (${val.text.length}/200)',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _notesCtrl,
                      maxLength: 200,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText:
                            'E.g., Make it hot, Extra cheese, Cut into pieces, etc.',
                        hintStyle: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF9CA3AF),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        counterText: '',
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Footer buttons
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: const BoxDecoration(
                color: Color(0xFFF9FAFB),
                border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: headerBlue,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () {
                        Navigator.of(context).pop(
                          widget.item.copyWith(
                            modifications: _selectedMods.toList(),
                            specialInstructions: _notesCtrl.text.trim(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text(
                        'Save Changes',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFE5E7EB),
                        foregroundColor: const Color(0xFF111827),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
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

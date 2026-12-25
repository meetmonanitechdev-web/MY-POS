import 'package:flutter/material.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';

/// Menu search bar, Hide/Show price toggle, and responsive POS item cards with steppers.
class PosMenuGrid extends StatelessWidget {
  const PosMenuGrid({
    super.key,
    required this.filteredMenu,
    required this.cart,
    required this.favoriteIds,
    required this.isWide,
    this.lockedDishCounts = const {},
    required this.onSearchChanged,
    required this.onToggleFavorite,
    required this.onIncrementItem,
    required this.onDecrementItem,
  });

  final List<MenuItemOption> filteredMenu;
  final List<OrderLineItem> cart;
  final Set<int> favoriteIds;
  final bool isWide;
  final Map<String, int> lockedDishCounts;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<int> onToggleFavorite;
  final ValueChanged<MenuItemOption> onIncrementItem;
  final ValueChanged<MenuItemOption> onDecrementItem;

  int _totalQtyFor(MenuItemOption item) {
    var total = 0;
    for (final c in cart) {
      if (c.itemId == item.id ||
          c.name == item.name ||
          c.name.startsWith('${item.name} (')) {
        total += c.quantity;
      }
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    return Container(
      color: AppTheme.background,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: 'Search items...',
                    prefixIcon: const Icon(Icons.search, size: 19),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFD1D5DB)),
                    ),
                  ),
                  onChanged: onSearchChanged,
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: state.toggleShowMenuPrices,
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                ),
                icon: Icon(
                  state.showMenuPrices
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 16,
                  color: AppTheme.brandPlum,
                ),
                label: Text(
                  state.showMenuPrices ? 'Hide' : 'Show',
                  style: const TextStyle(color: AppTheme.brandPlum),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: filteredMenu.isEmpty
                ? const Center(
                    child: Text(
                      'No menu items found',
                      style: TextStyle(color: Color(0xFF6B7280)),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = (constraints.maxWidth / (isWide ? 155 : 165))
                          .floor()
                          .clamp(2, 6);
                      final scale = MediaQuery.textScalerOf(context)
                          .scale(1.0)
                          .clamp(1.0, 1.35);
                      return GridView.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          mainAxisExtent: 122 * scale,
                        ),
                        itemCount: filteredMenu.length,
                        itemBuilder: (context, idx) {
                          final item = filteredMenu[idx];
                          final qty = _totalQtyFor(item);
                          final isFav = favoriteIds.contains(item.id);
                          return InkWell(
                            onTap: () => onIncrementItem(item),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: qty > 0
                                      ? const Color(0xFF16A34A)
                                      : (item.isVeg
                                          ? const Color(0xFF6EE7B7)
                                          : const Color(0xFFFCA5A5)),
                                  width: qty > 0 ? 1.8 : 1.1,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              item.name,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 15,
                                                height: 1.2,
                                                color: Color(0xFF1F2937),
                                              ),
                                            ),
                                            if (item.category.toLowerCase() ==
                                                    'combos' ||
                                                item.itemCode.startsWith('CMB'))
                                              Container(
                                                margin: const EdgeInsets.only(
                                                    top: 4),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFF7C3AED),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          999),
                                                ),
                                                child: const Text(
                                                  'Combo',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            if (item.variants.isNotEmpty ||
                                                item.addonIds.isNotEmpty)
                                              Container(
                                                margin: const EdgeInsets.only(
                                                    top: 5),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 11,
                                                        vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: AppTheme.brandPlum,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          999),
                                                ),
                                                child: const Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(Icons.tune,
                                                        size: 12,
                                                        color: Colors.white),
                                                    SizedBox(width: 4),
                                                    Text(
                                                      'Options',
                                                      style: TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      InkWell(
                                        onTap: () => onToggleFavorite(item.id),
                                        child: Icon(
                                          isFav
                                              ? Icons.star_rounded
                                              : Icons.star_border_rounded,
                                          size: 19,
                                          color: isFav
                                              ? const Color(0xFFF59E0B)
                                              : const Color(0xFF9CA3AF),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: state.showMenuPrices
                                            ? FittedBox(
                                                fit: BoxFit.scaleDown,
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  state.formatCurrency(
                                                    item.price,
                                                    respectHide: false,
                                                  ),
                                                  maxLines: 1,
                                                  style: const TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFF374151),
                                                  ),
                                                ),
                                              )
                                            : const SizedBox.shrink(),
                                      ),
                                      const SizedBox(width: 4),
                                      MenuCardStepper(
                                        quantity: qty,
                                        onDecrement: qty >
                                                (lockedDishCounts[
                                                        item.name.toLowerCase()] ??
                                                    0)
                                            ? () => onDecrementItem(item)
                                            : null,
                                        onIncrement: () =>
                                            onIncrementItem(item),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Compact inline -/+ quantity pill shown inside each menu card.
class MenuCardStepper extends StatelessWidget {
  const MenuCardStepper({
    super.key,
    required this.quantity,
    required this.onDecrement,
    required this.onIncrement,
  });

  final int quantity;
  final VoidCallback? onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    final active = quantity > 0;
    return Container(
      decoration: BoxDecoration(
        color: active ? const Color(0xFFF0FDF4) : const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: active ? const Color(0xFF16A34A) : const Color(0xFFD1D5DB),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onDecrement,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
              child: Icon(
                Icons.remove,
                size: 18,
                color: onDecrement != null
                    ? const Color(0xFFDC2626)
                    : const Color(0xFFD1D5DB),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '$quantity',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: active
                    ? const Color(0xFF15803D)
                    : const Color(0xFF6B7280),
              ),
            ),
          ),
          InkWell(
            onTap: onIncrement,
            borderRadius: BorderRadius.circular(6),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 7, vertical: 6),
              child: Icon(
                Icons.add,
                size: 18,
                color: Color(0xFF16A34A),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

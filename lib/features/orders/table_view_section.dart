import 'package:flutter/material.dart';
import '../../core/api/live_restro_api.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';

/// Displays all restaurant floor tables grouped by zone plus direct order actions.
class TableViewSection extends StatelessWidget {
  const TableViewSection({
    super.key,
    required this.tables,
    required this.onRefresh,
    required this.onOpenDirectOrder,
    required this.onAddTable,
    this.onMergeTables,
    required this.onOpenTable,
    this.onViewTable,
    this.onPrintTable,
    this.onSettleTable,
    this.onOpenHeldOrders,
    this.heldCount = 0,
  });

  final List<TableOption> tables;
  final VoidCallback onRefresh;
  final ValueChanged<OrderType> onOpenDirectOrder;
  final VoidCallback onAddTable;
  final VoidCallback? onMergeTables;
  final ValueChanged<TableOption> onOpenTable;
  final ValueChanged<TableOption>? onViewTable;
  final ValueChanged<TableOption>? onPrintTable;
  final ValueChanged<TableOption>? onSettleTable;
  final VoidCallback? onOpenHeldOrders;
  final int heldCount;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final grouped = <String, List<TableOption>>{};
    for (final t in tables) {
      grouped.putIfAbsent(t.zone, () => []).add(t);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              const Text(
                'Table View',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: onRefresh,
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: const Icon(Icons.refresh, size: 18),
                  ),
                  if (onOpenHeldOrders != null)
                    Badge.count(
                      count: heldCount,
                      isLabelVisible: heldCount > 0,
                      child: FilledButton.tonalIcon(
                        onPressed: onOpenHeldOrders,
                        style: FilledButton.styleFrom(
                          backgroundColor: heldCount > 0
                              ? const Color(0xFFFEF3C7)
                              : const Color(0xFFF3F4F6),
                          foregroundColor: const Color(0xFF1F2937),
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        icon: const Icon(Icons.pause_outlined, size: 16),
                        label: const Text('Hold'),
                      ),
                    ),
                  FilledButton.tonalIcon(
                    onPressed: () => onOpenDirectOrder(OrderType.delivery),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFF3F4F6),
                      foregroundColor: const Color(0xFF1F2937),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    icon: const Icon(Icons.inventory_2_outlined, size: 16),
                    label: const Text('Delivery'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => onOpenDirectOrder(OrderType.pickup),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFF3F4F6),
                      foregroundColor: const Color(0xFF1F2937),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                    label: const Text('Pickup'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: onAddTable,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFE5E7EB),
                      foregroundColor: const Color(0xFF111827),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Table'),
                  ),
                  if (onMergeTables != null)
                    FilledButton.tonalIcon(
                      onPressed: onMergeTables,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFEDE9FE),
                        foregroundColor: const Color(0xFF5B21B6),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.merge_type, size: 16),
                      label: const Text('Merge Table'),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (tables.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 44),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.table_restaurant_outlined,
                    size: 48,
                    color: Color(0xFF9CA3AF),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'No Tables Yet',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    state.isAdminUser
                        ? 'Create your first zone and tables in Admin → Zone & Tables, or tap Add Table below.'
                        : 'No tables have been created for this outlet yet. Ask your Admin to add zones & tables.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                  if (state.isAdminUser) ...[
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: onAddTable,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add Table'),
                    ),
                  ],
                ],
              ),
            )
          else
            LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 12.0;
              final maxW = constraints.maxWidth;
              final cols = maxW >= 900
                  ? 6
                  : (maxW >= 600 ? 4 : (maxW >= 460 ? 3 : 2));
              final tileWidth =
                  ((maxW - spacing * (cols - 1)) / cols).floorToDouble();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: grouped.entries.map((entry) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              entry.key,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                            if (entry.value.any((t) => !t.zoneActive)) ...[
                              const SizedBox(width: 8),
                              const Text(
                                'Zone inactive',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFB91C1C),
                                ),
                              ),
                            ],
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Divider(
                                height: 1,
                                thickness: 0.8,
                                color: Color(0xFFFCA5A5),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: spacing,
                          runSpacing: 26,
                          children: entry.value.map((table) {
                            final st = table.status.toLowerCase();
                            final isUnsentBlue =
                                st == 'unsent_kot' || st == 'saved';
                            final isGreen = st == 'bill_requested';
                            final isYellow = st == 'running_kot' ||
                                st == 'hold' ||
                                st == 'occupied';
                            final isReserved = st == 'reserved';
                            final isDirty = st == 'dirty';
                            final isAvailable = !isUnsentBlue &&
                                !isGreen &&
                                !isYellow &&
                                !isReserved &&
                                !isDirty;
                            final bgColor = isUnsentBlue
                                ? const Color(0xFFBFDBFE)
                                : (isGreen
                                    ? const Color(0xFFBBF7D0)
                                    : (isYellow
                                        ? const Color(0xFFFDE68A)
                                        : (isReserved
                                            ? const Color(0xFFBAE6FD)
                                            : (isDirty
                                                ? const Color(0xFFE2E8F0)
                                                : Colors.white))));
                            final priceText = table.runningBill ==
                                    table.runningBill.roundToDouble()
                                ? '₹${table.runningBill.round()}'
                                : state.formatCurrency(
                                    table.runningBill,
                                    respectHide: false,
                                  );

                            final tile = SizedBox(
                              width: tileWidth,
                              child: Stack(
                                alignment: Alignment.bottomCenter,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 15),
                                    child: InkWell(
                                      onTap: () => onOpenTable(table),
                                      borderRadius: BorderRadius.circular(8),
                                      child: CustomPaint(
                                        foregroundPainter: isAvailable
                                            ? const _DashedBorderPainter(
                                                color: Color(0xFFBBBBBB),
                                                strokeWidth: 1.5,
                                                radius: 8,
                                              )
                                            : null,
                                        child: Container(
                                          width: tileWidth,
                                          constraints: const BoxConstraints(
                                              minHeight: 112),
                                          padding: const EdgeInsets.fromLTRB(
                                              8, 12, 8, 18),
                                          decoration: BoxDecoration(
                                            color: bgColor,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: isAvailable
                                                ? null
                                                : Border.all(
                                                    color: const Color(
                                                        0xFF999999),
                                                    width: 1.5,
                                                  ),
                                          ),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              if (table.isOccupied &&
                                                  table.elapsedMinutes > 0) ...[
                                                Text(
                                                  table.elapsedMinutes >= 60
                                                      ? '${table.elapsedMinutes ~/ 60}h ${table.elapsedMinutes % 60}m'
                                                      : '${table.elapsedMinutes}m',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFF000000),
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                              ],
                                              Text(
                                                table.displayShortName,
                                                textAlign: TextAlign.center,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF000000),
                                                ),
                                              ),
                                              if (table.mergedIntoTable !=
                                                  null) ...[
                                                const SizedBox(height: 3),
                                                Text(
                                                  'With ${table.mergedIntoTable}',
                                                  textAlign: TextAlign.center,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFF6B21A8),
                                                  ),
                                                ),
                                              ],
                                              if (table.isOccupied &&
                                                  table.runningBill > 0) ...[
                                                const SizedBox(height: 3),
                                                Text(
                                                  priceText,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: Color(0xFF000000),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (table.isOccupied &&
                                      table.mergedIntoTable == null)
                                    Positioned(
                                      bottom: 0,
                                      child: isGreen
                                          ? _TableActionMiniBtn(
                                              tooltip: 'Settle Payment',
                                              icon: Icons.credit_card_outlined,
                                              onTap: () => (onSettleTable ??
                                                  onOpenTable)(table),
                                            )
                                          : Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                _TableActionMiniBtn(
                                                  tooltip: 'View order details',
                                                  icon: Icons
                                                      .visibility_outlined,
                                                  onTap: () => (onViewTable ??
                                                      onOpenTable)(table),
                                                ),
                                                const SizedBox(width: 10),
                                                _TableActionMiniBtn(
                                                  tooltip: 'Print bill',
                                                  icon: Icons.print_outlined,
                                                  onTap: () => (onPrintTable ??
                                                      onOpenTable)(table),
                                                ),
                                              ],
                                            ),
                                    ),
                                ],
                              ),
                            );
                            if (!table.zoneActive) {
                              return Opacity(opacity: 0.7, child: tile);
                            }
                            return tile;
                          }).toList(),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TableActionMiniBtn extends StatelessWidget {
  const _TableActionMiniBtn({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white,
        elevation: 1.0,
        shadowColor: const Color(0x22000000),
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            width: 34,
            height: 30,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFF000000), width: 1.0),
            ),
            child: Icon(
              icon,
              size: 18,
              color: const Color(0xFF000000),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({
    required this.color,
    this.strokeWidth = 1.5,
    this.radius = 8.0,
  });

  static const double _dashWidth = 5.0;
  static const double _dashGap = 3.5;

  final Color color;
  final double strokeWidth;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).deflate(strokeWidth / 2);
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = (distance + _dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += _dashWidth + _dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.radius != radius;
}

/// Modal dialog for adding a new floor table to an existing or custom zone.
Future<({String zone, String name, int capacity})?> showAddTableDialog(
  BuildContext context,
  List<String> zones,
) {
  return showDialog<({String zone, String name, int capacity})>(
    context: context,
    builder: (_) => _AddTableDialog(zones: zones),
  );
}

class _AddTableDialog extends StatefulWidget {
  const _AddTableDialog({required this.zones});

  final List<String> zones;

  @override
  State<_AddTableDialog> createState() => _AddTableDialogState();
}

class _AddTableDialogState extends State<_AddTableDialog> {
  late String _selectedZone;
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _capCtrl = TextEditingController(text: '4');

  @override
  void initState() {
    super.initState();
    _selectedZone = widget.zones.first;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _capCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add New Table'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _selectedZone,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Area / Zone',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: widget.zones
                .map(
                  (z) => DropdownMenuItem(
                    value: z,
                    child: Text(z, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _selectedZone = v);
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Table Name',
              hintText: 'e.g. Table 5',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _capCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Seating Capacity',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final cleanName = _nameCtrl.text.trim();
            if (cleanName.isEmpty) return;
            Navigator.of(context).pop((
              zone: _selectedZone,
              name: cleanName,
              capacity: int.tryParse(_capCtrl.text.trim()) ?? 4,
            ));
          },
          child: const Text('Add Table'),
        ),
      ],
    );
  }
}

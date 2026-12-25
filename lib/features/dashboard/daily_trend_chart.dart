import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';

/// Interactive trend chart for the Dashboard "Daily Trend (Filtered)" card.
class DailyTrendChartCard extends StatefulWidget {
  const DailyTrendChartCard({super.key});

  @override
  State<DailyTrendChartCard> createState() => _DailyTrendChartCardState();
}

class _DailyTrendChartCardState extends State<DailyTrendChartCard> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final points = state.trendPoints;
    final activeIndex = (_selectedIndex != null && _selectedIndex! < points.length)
        ? _selectedIndex!
        : (points.isNotEmpty ? points.length - 1 : 0);
    final activePoint = points.isNotEmpty ? points[activeIndex] : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.show_chart_rounded,
                  color: AppTheme.primaryOrange,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Daily Trend (Filtered)',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    state.selectedDateFilter,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF4B5563),
                    ),
                  ),
                ),
              ],
            ),
            if (activePoint != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF5EE),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.primaryOrange.withAlpha(70),
                  ),
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      activePoint.label,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primaryOrange,
                      ),
                    ),
                    Text(
                      'Revenue: ${state.formatCurrency(activePoint.revenue)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'Orders: ${activePoint.orders}',
                      style: TextStyle(color: Colors.grey.shade700),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 185,
              width: double.infinity,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return GestureDetector(
                    onTapDown: (details) {
                      if (points.isEmpty) return;
                      final step = constraints.maxWidth / points.length;
                      final tapped =
                          (details.localPosition.dx / step).floor().clamp(
                                0,
                                points.length - 1,
                              );
                      setState(() => _selectedIndex = tapped);
                    },
                    child: CustomPaint(
                      painter: _TrendChartPainter(
                        points: points,
                        selectedIndex: activeIndex,
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: points
                  .asMap()
                  .entries
                  .map(
                    (entry) => Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedIndex = entry.key),
                        child: Center(
                          child: Text(
                            entry.value.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: entry.key == activeIndex
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: entry.key == activeIndex
                                  ? AppTheme.primaryOrange
                                  : const Color(0xFF6B7280),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrendChartPainter extends CustomPainter {
  const _TrendChartPainter({
    required this.points,
    required this.selectedIndex,
  });

  final List<TrendPoint> points;
  final int selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    const topPad = 14.0;
    const bottomPad = 12.0;
    final chartHeight = size.height - topPad - bottomPad;
    final maxRevenue = points.map((p) => p.revenue).reduce(math.max);
    final safeMax = maxRevenue <= 0 ? 1.0 : maxRevenue;

    final gridPaint = Paint()
      ..color = const Color(0xFFE5E7EB)
      ..strokeWidth = 1;

    for (var i = 0; i <= 3; i++) {
      final y = topPad + (chartHeight / 3) * i;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final slotWidth = size.width / points.length;
    final barPaint = Paint()..color = const Color(0xFFE5E7EB);
    final activeBarPaint = Paint()
      ..color = AppTheme.primaryOrange.withAlpha(48);

    final offsets = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final x = slotWidth * i + slotWidth / 2;
      final ratio = points[i].revenue / safeMax;
      final y = topPad + chartHeight * (1 - ratio);
      offsets.add(Offset(x, y));

      final barWidth = math.min(22.0, slotWidth * 0.42);
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          x - barWidth / 2,
          y,
          x + barWidth / 2,
          topPad + chartHeight,
        ),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        barRect,
        i == selectedIndex ? activeBarPaint : barPaint,
      );
    }

    if (offsets.length > 1) {
      final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
      for (var i = 1; i < offsets.length; i++) {
        linePath.lineTo(offsets[i].dx, offsets[i].dy);
      }

      final linePaint = Paint()
        ..color = AppTheme.primaryOrange
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(linePath, linePaint);
    }

    final dotFill = Paint()..color = Colors.white;
    final dotStroke = Paint()
      ..color = AppTheme.primaryOrange
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final activeDot = Paint()..color = AppTheme.primaryOrange;

    for (var i = 0; i < offsets.length; i++) {
      final o = offsets[i];
      if (i == selectedIndex) {
        canvas.drawCircle(o, 6, activeDot);
        canvas.drawCircle(o, 2.5, dotFill);
      } else {
        canvas.drawCircle(o, 4, dotFill);
        canvas.drawCircle(o, 4, dotStroke);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendChartPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.selectedIndex != selectedIndex;
  }
}

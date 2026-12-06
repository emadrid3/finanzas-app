import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/year_month.dart';

class MonthPoint {
  const MonthPoint({required this.ym, required this.income, required this.committed, required this.available});

  final YearMonth ym;
  final int income;
  final int committed;
  final int available;
}

const double _perMonth = 30;

/// Contenedor desplazable horizontalmente que arranca mostrando los meses más recientes.
class _ScrollableChart extends StatelessWidget {
  const _ScrollableChart({required this.count, required this.height, required this.child});

  final int count;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final width = math.max(c.maxWidth, count * _perMonth + 64);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: SizedBox(width: width, height: height, child: child),
        );
      });
}

Widget _axisLabel(BuildContext context, String text) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(text, style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          )),
    );

FlTitlesData _titles(BuildContext context, List<MonthPoint> points) {
  final step = points.length > 24 ? 3 : (points.length > 12 ? 2 : 1);
  return FlTitlesData(
    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 64,
        getTitlesWidget: (value, meta) {
          if (value == meta.max || value == meta.min && value != 0) return const SizedBox.shrink();
          return Text(formatCompactMoney(value.round()),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant));
        },
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 28,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final i = value.toInt();
          if (i < 0 || i >= points.length) return const SizedBox.shrink();
          final fromEnd = points.length - 1 - i;
          if (fromEnd % step != 0) return const SizedBox.shrink();
          return _axisLabel(context, points[i].ym.shortLabel);
        },
      ),
    ),
  );
}

FlGridData _grid(BuildContext context) => FlGridData(
      drawVerticalLine: false,
      getDrawingHorizontalLine: (_) => FlLine(color: context.financeColors.gridLine, strokeWidth: 1),
    );

BarTouchTooltipData _tooltip(BuildContext context, String Function(int groupIndex) text) => BarTouchTooltipData(
      getTooltipColor: (_) => Theme.of(context).colorScheme.inverseSurface,
      tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      fitInsideHorizontally: true,
      fitInsideVertically: true,
      getTooltipItem: (group, groupIndex, rod, rodIndex) => BarTooltipItem(
        text(group.x),
        TextStyle(color: Theme.of(context).colorScheme.onInverseSurface, fontSize: 12, height: 1.4),
      ),
    );

/// Ingresos vs. gastos comprometidos por mes (barras agrupadas, un solo eje).
class IncomeVsCommittedChart extends StatelessWidget {
  const IncomeVsCommittedChart({super.key, required this.points});

  final List<MonthPoint> points;

  @override
  Widget build(BuildContext context) {
    final colors = context.financeColors;
    final maxY = points.fold<int>(0, (m, p) => math.max(m, math.max(p.income, p.committed)));
    return _ScrollableChart(
      count: points.length,
      height: 260,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 16, 16, 0),
        child: BarChart(
          BarChartData(
            maxY: maxY * 1.1,
            minY: 0,
            gridData: _grid(context),
            borderData: FlBorderData(show: false),
            titlesData: _titles(context, points),
            barTouchData: BarTouchData(
              touchTooltipData: _tooltip(context, (i) {
                final p = points[i];
                return '${p.ym.label}\nIngresos ${formatMoney(p.income)}\n'
                    'Comprometido ${formatMoney(p.committed)}\nRestante ${formatMoney(p.available)}';
              }),
            ),
            barGroups: [
              for (var i = 0; i < points.length; i++)
                BarChartGroupData(x: i, barsSpace: 2, barRods: [
                  BarChartRodData(
                    toY: points[i].income.toDouble(),
                    color: colors.series1,
                    width: 8,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                  BarChartRodData(
                    toY: points[i].committed.toDouble(),
                    color: colors.series2,
                    width: 8,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// Restante del mes (positivo azul / negativo rojo, eje en cero).
class RemainingChart extends StatelessWidget {
  const RemainingChart({super.key, required this.points});

  final List<MonthPoint> points;

  @override
  Widget build(BuildContext context) {
    final colors = context.financeColors;
    final maxY = points.fold<int>(0, (m, p) => math.max(m, p.available));
    final minY = points.fold<int>(0, (m, p) => math.min(m, p.available));
    final pad = (maxY - minY) * 0.1 + 1;
    return _ScrollableChart(
      count: points.length,
      height: 220,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 16, 16, 0),
        child: BarChart(
          BarChartData(
            maxY: maxY + pad,
            minY: minY < 0 ? minY - pad : 0,
            gridData: _grid(context),
            borderData: FlBorderData(show: false),
            titlesData: _titles(context, points),
            extraLinesData: ExtraLinesData(horizontalLines: [
              HorizontalLine(y: 0, color: Theme.of(context).colorScheme.outline, strokeWidth: 1),
            ]),
            barTouchData: BarTouchData(
              touchTooltipData: _tooltip(context, (i) => '${points[i].ym.label}\nRestante ${formatMoney(points[i].available)}'),
            ),
            barGroups: [
              for (var i = 0; i < points.length; i++)
                BarChartGroupData(x: i, barRods: [
                  BarChartRodData(
                    toY: points[i].available.toDouble(),
                    color: points[i].available < 0 ? colors.negative : colors.positive,
                    width: 10,
                    borderRadius: points[i].available < 0
                        ? const BorderRadius.vertical(bottom: Radius.circular(4))
                        : const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ]),
            ],
          ),
        ),
      ),
    );
  }
}

class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key, required this.entries});

  final List<(Color, String)> entries;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 16,
        runSpacing: 4,
        children: [
          for (final (color, label) in entries)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 6),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ]),
        ],
      );
}

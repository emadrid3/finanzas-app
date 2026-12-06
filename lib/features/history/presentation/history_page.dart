import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/year_month.dart';
import '../../../core/widgets/common.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/period_summary.dart';
import '../../budget/presentation/widgets.dart';
import 'history_charts.dart';

/// Historial consolidado: gráficas + tabla de todos los meses archivados.
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  /// Meses a mostrar en las gráficas; 0 = todos; [_currentMonth] = sólo el mes actual.
  int _range = 12;
  static const _currentMonth = -1;

  @override
  Widget build(BuildContext context) {
    final details = ref.watch(allDetailsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Historial'), actions: const [ThemeToggleButton()]),
      body: AsyncBody(value: details, builder: _content),
    );
  }

  Widget _content(List<PeriodDetail> all) {
    final real = all.where((d) => d.period.status == PeriodStatus.closed || d.period.status == PeriodStatus.open).toList();
    if (real.isEmpty) return const Center(child: Text('Aún no hay meses en el historial.'));

    final rows = [
      for (final d in real) (detail: d, summary: PeriodSummary.of(d)),
    ];
    final points = [
      for (final r in rows)
        MonthPoint(
          ym: r.detail.period.ym,
          income: r.summary.income,
          committed: r.summary.committed,
          available: r.summary.available,
        ),
    ];
    final rangeChips = Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text('Periodo:', style: Theme.of(context).textTheme.labelLarge),
      for (final (v, label) in [(_currentMonth, 'Mes actual'), (6, '6 meses'), (12, '12 meses'), (24, '24 meses'), (0, 'Todo')])
        ChoiceChip(label: Text(label), selected: _range == v, onSelected: (_) => setState(() => _range = v)),
    ]);
    if (_range == _currentMonth) return _currentMonthView(real, rangeChips);

    final shown = _range == 0 || points.length <= _range ? points : points.sublist(points.length - _range);
    final colors = context.financeColors;
    final t = Theme.of(context).textTheme;

    final totalIncome = shown.fold(0, (s, p) => s + p.income);
    final totalAvail = shown.fold(0, (s, p) => s + p.available);
    final negatives = shown.where((p) => p.available < 0).length;

    return PageBody(children: [
      rangeChips,
      const SizedBox(height: 12),
      TileGrid(children: [
        StatTile(label: 'Ingresos acumulados', value: totalIncome, caption: '${shown.length} meses'),
        StatTile(
          label: 'Ingreso promedio',
          value: shown.isEmpty ? 0 : totalIncome ~/ shown.length,
        ),
        StatTile(
          label: 'Restante promedio',
          value: shown.isEmpty ? 0 : totalAvail ~/ shown.length,
          caption: negatives == 0 ? 'Ningún mes en negativo' : '$negatives mes(es) en negativo',
        ),
      ]),
      SectionCard(
        title: 'Ingresos vs. gastos comprometidos',
        subtitle: 'Toca una barra para ver el detalle',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ChartLegend(entries: [(colors.series1, 'Ingresos'), (colors.series2, 'Comprometido')]),
            IncomeVsCommittedChart(points: shown),
          ]),
        ),
      ),
      SectionCard(
        title: 'Restante del mes',
        subtitle: 'Ingresos − (Fijos + Bolsas + Otros + Ahorros)',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ChartLegend(entries: [(colors.positive, 'Sobrante'), (colors.negative, 'Faltante')]),
            RemainingChart(points: shown),
          ]),
        ),
      ),
      SectionCard(
        title: 'Todos los meses',
        subtitle: '${rows.length} meses · los importados conservan los valores del Excel',
        child: Column(children: [
          for (final r in rows.reversed)
            ListTile(
              leading: Icon(r.detail.period.status == PeriodStatus.open ? Icons.play_circle_outline : Icons.lock_outline),
              title: Text(r.detail.period.label),
              subtitle: Text('Ingresos ${formatMoney(r.summary.income)} · Comprometido ${formatMoney(r.summary.committed)}'),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Restante', style: t.labelSmall),
                  MoneyText(r.summary.available, signed: true, style: t.titleSmall),
                ],
              ),
              onTap: () => context.push('/mes/${r.detail.period.id}'),
            ),
        ]),
      ),
    ]);
  }

  /// "Mes actual": el mes en curso (o, si no hay, el del calendario) frente al anterior.
  Widget _currentMonthView(List<PeriodDetail> real, Widget rangeChips) {
    final now = YearMonth.now();
    PeriodDetail? current;
    for (final d in real) {
      if (d.period.status == PeriodStatus.open) current = d;
    }
    current ??= real.where((d) => d.period.ym == now).firstOrNull;
    final t = Theme.of(context).textTheme;

    if (current == null) {
      return PageBody(children: [
        rangeChips,
        const SectionCard(
          title: 'Mes actual',
          child: EmptyHint('No hay un mes en curso. Inícialo desde el Resumen.'),
        ),
      ]);
    }
    final s = PeriodSummary.of(current);
    final idx = real.indexOf(current);
    final prev = idx > 0 ? real[idx - 1] : null;
    final ps = prev == null ? null : PeriodSummary.of(prev);

    String delta(int now, int before) {
      final d = now - before;
      if (d == 0) return 'Igual que ${prev!.period.label}';
      return '${d > 0 ? '+' : '−'}${formatMoney(d.abs())} vs. ${prev!.period.label}';
    }

    return PageBody(children: [
      rangeChips,
      const SizedBox(height: 12),
      Text(current.period.label, style: t.headlineSmall),
      const SizedBox(height: 12),
      TileGrid(children: [
        StatTile(label: 'Ingresos', value: s.income, caption: ps == null ? null : delta(s.income, ps.income)),
        StatTile(label: 'Comprometido', value: s.committed, caption: ps == null ? null : delta(s.committed, ps.committed)),
        StatTile(
          label: 'Disponible',
          value: s.available,
          emphasis: true,
          caption: ps == null ? null : delta(s.available, ps.available),
        ),
      ]),
      if (s.payableCount > 0) ...[const SizedBox(height: 12), PendingPaymentsCard(summary: s)],
      SectionCard(
        title: 'Composición del mes',
        child: Column(children: [
          for (final (label, value) in [
            ('Gastos fijos', s.fixed),
            ('Bolsas de gasto', s.envelopes),
            ('Otros gastos', s.subscriptions),
            ('Ahorros', s.savings),
          ])
            if (value > 0)
              ListTile(
                dense: true,
                title: Text(label),
                subtitle: Text(s.income > 0 ? '${(value * 100 / s.income).toStringAsFixed(1).replaceAll('.', ',')} % del ingreso' : ''),
                trailing: MoneyText(value),
              ),
          if (s.envelopeStatuses.isNotEmpty)
            ListTile(
              dense: true,
              title: const Text('Consumido de las bolsas'),
              subtitle: Text('Quedan ${formatMoney(s.envelopeRemaining)}'),
              trailing: MoneyText(s.envelopeSpent),
            ),
          const SizedBox(height: 8),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: () => context.push('/mes/${current!.period.id}'),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Abrir el detalle del mes'),
          ),
        ),
      ),
    ]);
  }
}

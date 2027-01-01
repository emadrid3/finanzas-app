import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/providers.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/common.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/period_summary.dart';
import 'month_actions.dart';

enum _Filter { all, active, closed }

/// Panel de meses: una línea por mes con su estado y totales, para abrir, reabrir,
/// cerrar o devolver a planeado.
class MonthsPage extends ConsumerStatefulWidget {
  const MonthsPage({super.key});

  @override
  ConsumerState<MonthsPage> createState() => _MonthsPageState();
}

class _MonthsPageState extends ConsumerState<MonthsPage> {
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    final details = ref.watch(allDetailsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Meses'), actions: const [ThemeToggleButton(), SizedBox(width: 8)]),
      body: AsyncBody(
        value: details,
        builder: (all) {
          final months = all.where((d) => d.period.status != PeriodStatus.template).toList()
            ..sort((a, b) => b.period.ym.compareTo(a.period.ym));
          final shown = switch (_filter) {
            _Filter.all => months,
            _Filter.active => months.where((d) => d.period.status != PeriodStatus.closed).toList(),
            _Filter.closed => months.where((d) => d.period.status == PeriodStatus.closed).toList(),
          };
          final open = months.where((d) => d.period.status == PeriodStatus.open).firstOrNull;
          final wide = MediaQuery.sizeOf(context).width >= 900;
          final t = Theme.of(context).textTheme;

          return PageBody(children: [
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: const Icon(Icons.event_repeat_outlined),
                title: const Text('Planificación'),
                subtitle: const Text('Ingresos y gastos que se repiten, y meses futuros'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go('/meses/planificacion'),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              open == null
                  ? 'No hay mes en curso. Abre un mes planeado o reabre uno cerrado.'
                  : 'Mes en curso: ${open.period.label}. Solo puede haber uno a la vez.',
              style: t.bodyMedium,
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (f, label) in [
                (_Filter.all, 'Todos (${months.length})'),
                (_Filter.active, 'En curso y planeados'),
                (_Filter.closed, 'Cerrados'),
              ])
                ChoiceChip(label: Text(label), selected: _filter == f, onSelected: (_) => setState(() => _filter = f)),
            ]),
            const SizedBox(height: 12),
            Card(
              clipBehavior: Clip.antiAlias,
              margin: EdgeInsets.zero,
              child: Column(children: [
                if (wide) const _HeaderRow(),
                if (shown.isEmpty) const EmptyHint('No hay meses con este filtro.'),
                for (final (i, d) in shown.indexed) ...[
                  if (i > 0 || wide) const Divider(height: 1),
                  wide ? _WideRow(d) : _CompactRow(d),
                ],
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

const _flex = [3, 3, 3, 3, 3, 3, 4];

class _HeaderRow extends StatelessWidget {
  const _HeaderRow();

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    const labels = ['Mes', 'Estado', 'Ingresos', 'Comprometido', 'Disponible', 'Por pagar', ''];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            flex: _flex[i],
            child: Text(labels[i], style: style, textAlign: i >= 2 && i <= 5 ? TextAlign.end : TextAlign.start),
          ),
      ]),
    );
  }
}

class _WideRow extends ConsumerWidget {
  const _WideRow(this.d);
  final PeriodDetail d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = d.period;
    final s = PeriodSummary.of(d);
    final t = Theme.of(context).textTheme;
    Widget money(int v, {bool signed = false}) =>
        Align(alignment: Alignment.centerRight, child: MoneyText(v, signed: signed, style: t.bodyMedium));
    return InkWell(
      onTap: () => context.push('/mes/${p.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          Expanded(flex: _flex[0], child: Text(p.label, style: t.titleSmall)),
          Expanded(flex: _flex[1], child: Align(alignment: Alignment.centerLeft, child: PeriodStatusChip(p.status))),
          Expanded(flex: _flex[2], child: money(s.income)),
          Expanded(flex: _flex[3], child: money(s.committed)),
          Expanded(flex: _flex[4], child: money(s.available, signed: true)),
          Expanded(
            flex: _flex[5],
            child: p.status == PeriodStatus.closed ? const SizedBox() : money(s.pendingToPay),
          ),
          Expanded(flex: _flex[6], child: Align(alignment: Alignment.centerRight, child: _Actions(p))),
        ]),
      ),
    );
  }
}

class _CompactRow extends ConsumerWidget {
  const _CompactRow(this.d);
  final PeriodDetail d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = d.period;
    final s = PeriodSummary.of(d);
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => context.push('/mes/${p.id}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(p.label, style: t.titleSmall)),
                const SizedBox(width: 8),
                PeriodStatusChip(p.status),
              ]),
              const SizedBox(height: 4),
              Text(
                'Ingresos ${formatMoney(s.income)} · Disponible ${formatMoney(s.available)}'
                '${p.status == PeriodStatus.closed ? '' : ' · Por pagar ${formatMoney(s.pendingToPay)}'}',
                style: t.bodySmall,
              ),
            ]),
          ),
          _Actions(p, compact: true),
        ]),
      ),
    );
  }
}

/// Acción principal visible + menú con el resto.
class _Actions extends ConsumerWidget {
  const _Actions(this.p, {this.compact = false});
  final Period p;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (label, icon, onPressed) = switch (p.status) {
      PeriodStatus.open => ('Cerrar', Icons.lock_outline, () => closeMonth(context, ref, p)),
      PeriodStatus.closed => ('Reabrir', Icons.lock_open, () => openMonth(context, ref, p)),
      _ => ('Abrir', Icons.play_arrow, () => openMonth(context, ref, p)),
    };
    final menu = PopupMenuButton<String>(
      tooltip: 'Más acciones',
      onSelected: (v) async {
        switch (v) {
          case 'see':
            context.push('/mes/${p.id}');
          case 'close':
            await closeMonth(context, ref, p);
          case 'postpone':
            await postponeMonth(context, ref, p);
          case 'open':
            await openMonth(context, ref, p);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'see', child: Text('Ver mes')),
        if (compact) PopupMenuItem(value: p.status == PeriodStatus.open ? 'close' : 'open', child: Text('$label mes')),
        if (p.status == PeriodStatus.open)
          const PopupMenuItem(value: 'postpone', child: Text('Devolver a planeado')),
      ],
    );
    if (compact) return menu;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      OutlinedButton.icon(onPressed: onPressed, icon: Icon(icon, size: 18), label: Text(label)),
      menu,
    ]);
  }
}

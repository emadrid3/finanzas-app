import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/di/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/common.dart';
import '../../accounts/domain/account.dart';
import '../domain/due_date.dart';
import '../domain/entities.dart';
import '../domain/income_percentage.dart';
import '../domain/period_summary.dart';
import 'forms.dart';

/// Tiles principales: Ingresos, Comprometido, Disponible (+ barra de compromiso).
class PeriodOverview extends StatelessWidget {
  const PeriodOverview({super.key, required this.summary, this.detail});

  final PeriodSummary summary;

  /// Si se da (mes en curso o planeado), muestra los próximos pagos.
  final PeriodDetail? detail;

  @override
  Widget build(BuildContext context) {
    final colors = context.financeColors;
    final scheme = Theme.of(context).colorScheme;
    final ratio = summary.committedRatio;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TileGrid(children: [
          StatTile(label: 'Ingresos', value: summary.income, icon: Icons.south_west),
          StatTile(
            label: 'Gastos comprometidos',
            value: summary.committed,
            icon: Icons.north_east,
            caption: 'Fijos ${formatMoney(summary.fixed)} · Bolsas ${formatMoney(summary.envelopes)}'
                '${summary.subscriptions > 0 ? ' · Otros ${formatMoney(summary.subscriptions)}' : ''}'
                '${summary.savings > 0 ? ' · Ahorro ${formatMoney(summary.savings)}' : ''}',
          ),
          StatTile(
            label: 'Disponible',
            value: summary.unallocated,
            icon: summary.unallocated < 0 ? Icons.warning_amber_rounded : Icons.account_balance_wallet_outlined,
            valueColor: summary.unallocated < 0 ? scheme.error : null,
            emphasis: true,
            caption: disponibleCaption(summary),
          ),
        ]),
        if (summary.payableCount > 0) ...[
          const SizedBox(height: 12),
          PendingPaymentsCard(summary: summary),
        ],
        if (detail != null && detail!.period.isEditable) ...[
          const SizedBox(height: 12),
          UpcomingPaymentsCard(detail: detail!),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio.clamp(0, 1).toDouble(),
                color: ratio > 1 ? colors.critical : scheme.primary,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text('${(ratio * 100).toStringAsFixed(0)} % del ingreso comprometido',
              style: Theme.of(context).textTheme.bodySmall),
        ]),
      ],
    );
  }
}

/// "Pendiente por pagar": baja a medida que se marcan rubros como pagados.
class PendingPaymentsCard extends StatelessWidget {
  const PendingPaymentsCard({super.key, required this.summary});

  final PeriodSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final colors = context.financeColors;
    final done = summary.pendingToPay == 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(done ? Icons.task_alt : Icons.pending_actions_outlined,
                size: 18, color: done ? colors.good : scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(
              child: Text(done ? 'Todo pagado' : 'Pendiente por pagar',
                  style: t.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
            ),
            Text('${summary.paidCount} de ${summary.payableCount} completos', style: t.labelMedium),
          ]),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatMoney(summary.pendingToPay),
              style: t.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: summary.paidRatio.clamp(0, 1).toDouble(),
              color: colors.good,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Pagado ${formatMoney(summary.paidTotal)} de ${formatMoney(summary.payableTotal)}. '
            'Baja al marcar un gasto como pagado, al registrar un abono o un consumo en una bolsa'
            '${summary.envelopeStatuses.isEmpty ? '' : ' (en bolsas quedan ${formatMoney(summary.envelopeRemaining < 0 ? 0 : summary.envelopeRemaining)} por gastar)'}.',
            style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ]),
      ),
    );
  }
}

/// Barra de progreso de una bolsa con su saldo.
class EnvelopeTile extends ConsumerWidget {
  const EnvelopeTile({
    super.key,
    required this.status,
    required this.periodId,
    this.accounts = const [],
    this.onAdjust,
  });

  final EnvelopeStatus status;
  final int periodId;
  final List<Account> accounts;

  /// Si no es nulo, muestra el botón "Ajustar tope".
  final VoidCallback? onAdjust;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.financeColors;
    final t = Theme.of(context).textTheme;
    final c = colors.forProgress(status.progress);
    final (icon, stateLabel) = status.isOverspent
        ? (Icons.error_outline, 'Sobregirada')
        : status.progress >= 0.85
            ? (Icons.warning_amber_rounded, 'Casi agotada')
            : (Icons.check_circle_outline, 'Disponible');
    return InkWell(
      onTap: () => context.push('/mes/$periodId/bolsa/${status.item.id}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: Text(status.item.name, style: t.titleSmall)),
              MoneyText(status.remaining, signed: true, style: t.titleSmall),
              if (onAdjust != null)
                IconButton(
                  tooltip: 'Ajustar tope',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.tune, size: 20),
                  onPressed: onAdjust,
                ),
            ]),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: status.progress.clamp(0, 1).toDouble(),
                color: c,
                backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Icon(icon, size: 14, color: c),
              const SizedBox(width: 4),
              Text(stateLabel, style: t.bodySmall),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Gastado ${formatMoney(status.spent)} de ${formatMoney(status.budget)}'
                  '${status.item.accountId != null ? ' · ${accounts.displayName(status.item.accountId)}' : ''}',
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Fila de un rubro (fijo, otro, ahorro) con check de pagado.
class ItemRow extends ConsumerWidget {
  const ItemRow({
    super.key,
    required this.item,
    required this.editable,
    this.accounts = const [],
    this.period,
    this.abonado = 0,
    this.outsideIncome = 0,
  });

  /// Suma de los abonos (pagos parciales) registrados a este gasto.
  final int abonado;

  /// Parte de los abonos que no salió del ingreso del mes.
  final int outsideIncome;

  final BudgetItem item;
  final bool editable;
  final List<Account> accounts;

  /// Para calcular el vencimiento (no se muestra en meses cerrados).
  final Period? period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final p = period;
    final due = p == null || p.status == PeriodStatus.closed ? null : DueInfo.of(item, p, todayOf(ref));
    final remaining = item.isPaid ? 0 : (item.plannedAmount - abonado).clamp(0, item.plannedAmount);
    final partial = !item.isPaid && abonado > 0 && remaining > 0;
    final t = Theme.of(context).textTheme;
    final urgent = due?.isUrgent ?? false;
    final details = [
      if (item.isPercentOfIncome) '${formatPercent(item.percentOfIncome!)} de los ingresos',
      ?installmentText(item, p),
      if (item.accountId != null) accounts.displayName(item.accountId),
      if (!item.countsInTotal) 'No sumado en el Excel',
      if (item.ruleId != null) 'Programado',
    ].join(' · ');
    // Una línea por idea: cuándo vence, cuánto va abonado y el resto.
    final lines = [
      if (due != null)
        Text.rich(
          TextSpan(children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(
                  due.state == DueState.paid
                      ? Icons.event_available
                      : urgent
                          ? Icons.error_outline
                          : Icons.event_outlined,
                  size: 14,
                  color: urgent ? scheme.error : scheme.onSurfaceVariant,
                ),
              ),
            ),
            TextSpan(
              text: due.state == DueState.paid
                  ? due.label
                  : '${due.relativeLabel} · ${DateFormat('d MMM', 'es').format(due.date)}',
            ),
          ]),
          style: urgent ? TextStyle(color: scheme.error, fontWeight: FontWeight.w600) : null,
        ),
      if (partial) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              minHeight: 6,
              value: abonado / item.plannedAmount,
              color: context.financeColors.good,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
        ),
        Text('Van ${formatMoney(abonado)} de ${formatMoney(item.plannedAmount)}'),
      ],
      if (outsideIncome > 0)
        Text(outsideIncome == abonado ? 'Por fuera de tu ingreso' : '${formatMoney(outsideIncome)} por fuera'),
      if (details.isNotEmpty) Text(details),
    ];
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: 4, right: 16),
      horizontalTitleGap: 4,
      leading: Checkbox(
        value: item.isPaid,
        onChanged: editable ? (v) => ref.read(budgetRepositoryProvider).setItemPaid(item.id, v ?? false) : null,
      ),
      title: Text(
        item.name,
        style: TextStyle(
          decoration: item.countsInTotal ? null : TextDecoration.lineThrough,
          color: item.isPaid ? scheme.onSurfaceVariant : null,
        ),
      ),
      subtitle: lines.isEmpty
          ? null
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: lines),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (editable && !item.isPaid && item.plannedAmount > 0 && p != null)
          IconButton(
            tooltip: 'Registrar abono',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add_card_outlined, size: 20),
            onPressed: () => registerPayment(context, ref, item: item, defaultDate: defaultDateIn(p)),
          ),
        // Lo que falta: baja con cada abono. Al quedar pagado muestra el valor completo.
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (partial) Text('Faltan', style: t.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
          MoneyText(
            item.isPaid ? item.plannedAmount : remaining,
            style: t.bodyLarge?.copyWith(color: urgent ? scheme.error : null),
          ),
        ]),
      ]),
      onTap: editable ? () => editItem(context, ref, periodId: item.periodId, item: item) : null,
    );
  }
}

/// Sección de quincenas: reparto del disponible entre Q1 y Q2 y por cuenta.
class FortnightSection extends ConsumerWidget {
  const FortnightSection({
    super.key,
    required this.detail,
    required this.summary,
    required this.editable,
    this.accounts = const [],
  });

  final PeriodDetail detail;
  final PeriodSummary summary;
  final bool editable;
  final List<Account> accounts;

  Future<void> _splitHalf(WidgetRef ref) async {
    final repo = ref.read(budgetRepositoryProvider);
    final free = summary.unallocated;
    if (free <= 0) return;
    final half = free ~/ 2;
    await repo.saveSplit(FortnightSplit(id: 0, periodId: detail.period.id, fortnight: 1, amount: free - half));
    await repo.saveSplit(FortnightSplit(id: 0, periodId: detail.period.id, fortnight: 2, amount: half));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    Widget column(int q, int total) {
      final splits = detail.splits.where((s) => s.fortnight == q).toList();
      return Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
            title: Text('Quincena $q', style: t.titleSmall),
            subtitle: Text(q == 1 ? 'Días 1–15' : 'Días 16–fin de mes'),
            trailing: MoneyText(total, style: t.titleMedium),
          ),
          for (final s in splits)
            ListTile(
              dense: true,
              leading: Icon(accounts.byId(s.accountId)?.type.icon ?? Icons.help_outline, size: 20),
              title: Text(accounts.displayName(s.accountId)),
              subtitle: s.note == null ? null : Text(s.note!),
              trailing: MoneyText(s.amount),
              onTap: editable ? () => editSplit(context, ref, periodId: detail.period.id, split: s) : null,
            ),
          if (editable)
            TextButton.icon(
              onPressed: () => editSplit(context, ref,
                  periodId: detail.period.id,
                  fortnight: q,
                  suggested: summary.unallocated > 0 ? summary.unallocated : null),
              icon: const Icon(Icons.add),
              label: const Text('Asignar'),
            ),
        ]),
      );
    }

    return SectionCard(
      title: 'Quincenas',
      subtitle: 'Reparte el disponible (${formatMoney(summary.available)}) entre Q1 y Q2 y dónde guardarlo',
      trailing: editable && summary.unallocated > 0 && detail.splits.isEmpty
          ? TextButton(onPressed: () => _splitHalf(ref), child: const Text('Dividir 50/50'))
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth > 560;
            final a = column(1, summary.fortnight1);
            final b = column(2, summary.fortnight2);
            return wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: a),
                    const SizedBox(width: 12),
                    Expanded(child: b),
                  ])
                : Column(children: [a, const SizedBox(height: 12), b]);
          }),
          const SizedBox(height: 8),
          Row(children: [
            Icon(
              summary.unallocated == 0 ? Icons.check_circle_outline : Icons.info_outline,
              size: 16,
              color: summary.unallocated < 0 ? Theme.of(context).colorScheme.error : null,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                summary.unallocated == 0
                    ? 'Todo el disponible está asignado.'
                    : summary.unallocated > 0
                        ? 'Sin asignar: ${formatMoney(summary.unallocated)}'
                        : 'Asignaste ${formatMoney(-summary.unallocated)} más de lo disponible.',
                style: t.bodySmall,
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// "Próximos pagos": gastos pendientes con fecha, contados desde hoy (reloj del
/// dispositivo). En rojo los que vencen en menos de 3 días o ya vencieron.
class UpcomingPaymentsCard extends ConsumerWidget {
  const UpcomingPaymentsCard({super.key, required this.detail});

  final PeriodDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = todayOf(ref);
    final due = upcomingPayments(detail, today);
    final pending = detail.items.where((i) => i.kind != ItemKind.envelope && i.countsInTotal && !i.isPaid);
    final undated = pending.where((i) => i.dueDay == null).length;
    if (pending.isEmpty) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final urgent = due.where((d) => d.isUrgent).toList();
    final todayLabel = DateFormat("EEEE d 'de' MMMM", 'es').format(today);

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: urgent.isEmpty ? BorderSide(color: scheme.outlineVariant) : BorderSide(color: scheme.error, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.event_note_outlined, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(child: Text('Próximos pagos', style: t.titleSmall)),
            Text('Hoy: ${todayLabel[0].toUpperCase()}${todayLabel.substring(1)}', style: t.labelMedium),
          ]),
          if (urgent.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (urgent.any((d) => d.state == DueState.overdue))
                  '${urgent.where((d) => d.state == DueState.overdue).length} vencido(s)',
                if (urgent.any((d) => d.state == DueState.soon))
                  '${urgent.where((d) => d.state == DueState.soon).length} vence(n) en menos de $urgentDays días',
              ].join(' · '),
              style: t.bodyMedium?.copyWith(color: scheme.error, fontWeight: FontWeight.w600),
            ),
          ],
          if (due.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Ponle fecha de pago a tus gastos (tócalos para editarlos) y aquí verás cuáles vencen pronto.',
                style: t.bodySmall,
              ),
            )
          else
            for (final d in due)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Checkbox(
                  value: false,
                  onChanged: (_) => ref.read(budgetRepositoryProvider).setItemPaid(d.item.id, true),
                ),
                title: Text(d.item.name),
                subtitle: Text(
                  '${d.relativeLabel} · ${d.dateLabel}'
                  '${detail.movementTotal(d.item.id) > 0 ? ' · abonado ${formatMoney(detail.paidOf(d.item))}' : ''}',
                  style: d.isUrgent ? TextStyle(color: scheme.error, fontWeight: FontWeight.w600) : null,
                ),
                trailing: MoneyText(
                  detail.remainingOf(d.item),
                  style: t.bodyLarge?.copyWith(color: d.isUrgent ? scheme.error : null),
                ),
              ),
          if (undated > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('$undated pendiente(s) sin fecha límite', style: t.bodySmall),
            ),
        ]),
      ),
    );
  }
}

/// Texto de una compra en cuotas: "Cuota 1/4 · termina en Marzo 2027", "Última cuota
/// (4/4)" o "Pagada por completo (iba en la cuota 1/4)".
String? installmentText(BudgetItem i, Period? period) {
  if (!i.hasInstallments) return null;
  final label = i.installmentLabel!;
  if (i.isSettled) return 'Pagada por completo (iba en la cuota $label)';
  if (i.installmentsLeft == 0) return 'Última cuota ($label)';
  final ends = period == null || period.status == PeriodStatus.template ? null : period.ym.plus(i.installmentsLeft);
  return 'Cuota $label${ends == null ? '' : ' · termina en ${ends.label}'}';
}

/// Explica el cuadro Disponible: Ingresos − Gastos comprometidos − lo ya asignado a quincenas.
String disponibleCaption(PeriodSummary s) {
  if (s.available < 0) return 'Gastos superan los ingresos';
  if (s.allocatedToFortnights == 0) return 'Ingresos − Gastos comprometidos';
  final base = '${formatMoney(s.available)} − ${formatMoney(s.allocatedToFortnights)} en quincenas';
  if (s.unallocated < 0) return '$base: asignaste de más';
  if (s.unallocated == 0) return '$base: todo asignado';
  return base;
}

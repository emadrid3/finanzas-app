import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/di/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/common.dart';
import '../../accounts/domain/account.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/period_summary.dart';
import '../../budget/presentation/forms.dart';

/// Bolsa de gasto: tope, saldo y consumos parciales con fecha.
class EnvelopePage extends ConsumerWidget {
  const EnvelopePage({super.key, required this.periodId, required this.itemId});

  final int periodId;
  final int itemId;

  /// Fecha por defecto de un consumo: hoy si cae en el mes, si no el día 1 del mes.
  static DateTime defaultDateFor(Period p) {
    final now = DateTime.now();
    return p.ym.contains(now) ? DateTime(now.year, now.month, now.day) : p.ym.firstDay;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(periodDetailProvider(periodId));
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final d = detail.value;
    final item = d?.item(itemId);
    final editable = d?.period.isEditable ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(item == null ? 'Bolsa' : '${item.name} · ${d!.period.label}'),
        actions: [
          if (item != null && editable)
            IconButton(
              tooltip: 'Editar bolsa',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => editItem(context, ref, periodId: periodId, item: item),
            ),
        ],
      ),
      floatingActionButton: item != null && editable
          ? FloatingActionButton.extended(
              onPressed: () => editMovement(context, ref, envelope: item, defaultDate: defaultDateFor(d!.period)),
              icon: const Icon(Icons.remove_circle_outline),
              label: const Text('Registrar consumo'),
            )
          : null,
      body: AsyncBody(
        value: detail,
        builder: (d) {
          if (d == null || item == null) return const Center(child: Text('La bolsa no existe.'));
          final status = EnvelopeStatus(item: item, spent: d.movementsOf(itemId).fold(0, (s, m) => s + m.amount));
          final movements = d.movementsOf(itemId);
          final colors = context.financeColors;
          final t = Theme.of(context).textTheme;

          var running = status.budget;
          final balances = <int, int>{};
          for (final m in movements.reversed) {
            running -= m.amount;
            balances[m.id] = running;
          }

          return PageBody(maxWidth: 760, children: [
            TileGrid(minTileWidth: 200, children: [
              StatTile(label: 'Tope del mes', value: status.budget, icon: Icons.flag_outlined),
              StatTile(label: 'Consumido', value: status.spent, icon: Icons.shopping_cart_outlined),
              StatTile(
                label: 'Saldo disponible',
                value: status.remaining,
                emphasis: true,
                valueColor: status.isOverspent ? Theme.of(context).colorScheme.error : null,
                caption: item.accountId == null ? 'Sin cuenta asignada' : 'Guardado en ${accounts.displayName(item.accountId)}',
              ),
            ]),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                minHeight: 12,
                value: status.progress.clamp(0, 1).toDouble(),
                color: colors.forProgress(status.progress),
                backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Text('${(status.progress * 100).toStringAsFixed(0)} % consumido', style: t.bodySmall)),
              if (editable)
                FilledButton.tonalIcon(
                  onPressed: () => adjustEnvelopeBudget(
                    context,
                    ref,
                    envelope: item,
                    spent: status.spent,
                    monthAvailable: PeriodSummary.of(d).available,
                  ),
                  icon: const Icon(Icons.tune),
                  label: const Text('Ajustar tope'),
                ),
            ]),
            SectionCard(
              title: 'Historial de consumos',
              subtitle: '${movements.length} movimiento(s)',
              child: movements.isEmpty
                  ? const EmptyHint('Aún no hay consumos. Usa "Registrar consumo" para descontar de esta bolsa.')
                  : Column(children: [
                      for (final m in movements)
                        ListTile(
                          leading: CircleAvatar(
                            child: Text(DateFormat('dd').format(m.date), style: t.labelLarge),
                          ),
                          title: Text(m.note ?? DateFormat.yMMMMd('es').format(m.date)),
                          subtitle: Text([
                            if (m.note != null) DateFormat.yMMMMd('es').format(m.date),
                            if (m.accountId != null) accounts.displayName(m.accountId),
                            'Saldo después: ${formatMoney(balances[m.id]!)}',
                          ].join(' · ')),
                          trailing: Text('−${formatMoney(m.amount)}',
                              style: t.bodyLarge?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                          onTap: editable
                              ? () => editMovement(context, ref, envelope: item, movement: m, defaultDate: m.date)
                              : null,
                        ),
                      const SizedBox(height: 8),
                    ]),
            ),
          ]);
        },
      ),
    );
  }
}

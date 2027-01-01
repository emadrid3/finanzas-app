import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/common.dart';
import '../../accounts/domain/account.dart';
import '../domain/due_date.dart';
import '../domain/entities.dart';
import 'widgets.dart';

/// Pagos del mes: primero los que tienen fecha (del más urgente al más lejano), luego los
/// que no, y al final los ya pagados. Las bolsas no van aquí: se gastan de a poco.
class PaymentsPage extends ConsumerWidget {
  const PaymentsPage({super.key, required this.periodId});

  final int periodId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(periodDetailProvider(periodId));
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final today = todayOf(ref);
    return Scaffold(
      appBar: AppBar(title: const Text('Pagos')),
      body: AsyncBody(
        value: detail,
        builder: (d) {
          if (d == null) return const Center(child: Text('El mes no existe.'));
          final all = d.items.where((i) => i.kind != ItemKind.envelope && i.countsInTotal).toList();
          final dated = [for (final due in upcomingPayments(d, today)) due.item];
          final undated = all.where((i) => !i.isPaid && i.dueDay == null).toList();
          final paid = all.where((i) => i.isPaid).toList();

          Widget section(String title, List<BudgetItem> items, {String? hint}) {
            if (items.isEmpty) return const SizedBox.shrink();
            final total = items.fold(0, (s, i) => s + (i.isPaid ? i.plannedAmount : d.remainingOf(i)));
            return SectionCard(
              title: title,
              subtitle: [formatMoney(total), ?hint].join(' · '),
              child: Column(children: [
                for (final i in items)
                  ItemRow(
                    item: i,
                    editable: d.period.isEditable,
                    accounts: accounts,
                    period: d.period,
                    abonado: d.movementTotal(i.id),
                    outsideIncome: d.outsideIncomeOf(i),
                  ),
                const SizedBox(height: 8),
              ]),
            );
          }

          return PageBody(maxWidth: 760, children: [
            if (all.isEmpty) const EmptyHint('Este mes no tiene pagos.'),
            section('Con fecha', dated),
            section('Sin fecha', undated, hint: 'tócalos para ponerles fecha y recibir avisos'),
            section('Pagados', paid),
          ]);
        },
      ),
    );
  }
}

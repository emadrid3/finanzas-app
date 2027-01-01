import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../budget/domain/due_date.dart';
import '../../budget/domain/entities.dart';

/// El pago más urgente, para marcarlo sin salir de Inicio, y cuántos más quedan.
class NextPayment extends ConsumerWidget {
  const NextPayment({super.key, required this.detail});

  final PeriodDetail detail;

  Future<void> _pay(BuildContext context, WidgetRef ref, BudgetItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(budgetRepositoryProvider);
    await repo.setItemPaid(item.id, true);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('${item.name} quedó pagado.'),
        action: SnackBarAction(label: 'Deshacer', onPressed: () => repo.setItemPaid(item.id, false)),
      ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = detail.items.where((i) => i.kind != ItemKind.envelope && i.countsInTotal && !i.isPaid).toList();
    if (pending.isEmpty) return const SizedBox.shrink();
    void seeAll() => context.push('/mes/${detail.period.id}/pagos');
    int total(Iterable<BudgetItem> items) => items.fold(0, (s, i) => s + detail.remainingOf(i));

    final next = upcomingPayments(detail, todayOf(ref)).firstOrNull;
    if (next == null) {
      return _Banner(
        title: pending.length == 1 ? '1 pago pendiente' : '${pending.length} pagos pendientes',
        subtitle: '${formatMoney(total(pending))} · sin fecha',
        button: 'Ver',
        onPressed: seeAll,
      );
    }
    final others = pending.where((i) => i.id != next.item.id).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Banner(
        title: '${next.item.name} ${next.relativeLabel.toLowerCase()}',
        subtitle: formatMoney(detail.remainingOf(next.item)),
        button: 'Pagar',
        onPressed: () => _pay(context, ref, next.item),
      ),
      if (others.isNotEmpty)
        InkWell(
          onTap: seeAll,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
            child: DefaultTextStyle.merge(
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              child: Row(children: [
                Expanded(child: Text(others.length == 1 ? '1 pago más este mes' : '${others.length} pagos más este mes')),
                Text(formatMoney(total(others))),
                const Icon(Icons.chevron_right, size: 20),
              ]),
            ),
          ),
        ),
    ]);
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.title, required this.subtitle, required this.button, required this.onPressed});

  final String title;
  final String subtitle;
  final String button;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: scheme.onInverseSurface)),
              Text(subtitle, style: const TextStyle(fontSize: 13, color: Color(0xFFC5CCDA))),
            ]),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.amber,
              foregroundColor: AppTheme.ink,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              textStyle: const TextStyle(
                  fontFamily: AppTheme.fontFamily, fontSize: 15, fontWeight: FontWeight.w700),
            ),
            child: Text(button),
          ),
        ]),
      ),
    );
  }
}

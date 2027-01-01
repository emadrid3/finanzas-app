import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/providers.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/common.dart';
import '../../accounts/domain/account.dart';
import '../../months/presentation/month_actions.dart';
import '../domain/entities.dart';
import '../domain/period_summary.dart';
import 'forms.dart';
import 'widgets.dart';

/// Detalle editable de un mes (o de la plantilla).
class PeriodPage extends ConsumerWidget {
  const PeriodPage({super.key, required this.periodId});

  final int periodId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(periodDetailProvider(periodId));
    return Scaffold(
      appBar: AppBar(
        title: Text(detail.value?.period.label ?? 'Mes'),
        actions: [
          if (detail.value != null) _PeriodActions(detail: detail.value!),
          const ThemeToggleButton(),
        ],
      ),
      body: AsyncBody(
        value: detail,
        builder: (d) => d == null ? const Center(child: Text('El mes no existe.')) : PeriodContent(detail: d),
      ),
    );
  }
}

/// Todo el contenido del mes: totales, ingresos, bolsas, gastos, quincenas y notas.
class PeriodContent extends ConsumerWidget {
  const PeriodContent({super.key, required this.detail});

  final PeriodDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = detail.period;
    final summary = PeriodSummary.of(detail);
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final editable = p.isEditable;
    final t = Theme.of(context).textTheme;

    Widget addButton(String tooltip, VoidCallback onPressed) =>
        editable ? IconButton(tooltip: tooltip, icon: const Icon(Icons.add_circle_outline), onPressed: onPressed) : const SizedBox();

    Widget itemSection(ItemKind kind, String emptyText) {
      final items = detail.itemsOf(kind);
      final counted = items.where((i) => i.countsInTotal);
      final total = counted.fold(0, (s, i) => s + i.plannedAmount);
      final pending = counted.fold(0, (s, i) => s + detail.remainingOf(i));
      final outside = counted.fold(0, (s, i) => s + detail.outsideIncomeOf(i));
      if (items.isEmpty && !editable) return const SizedBox.shrink();
      return SectionCard(
        title: kind.sectionLabel,
        subtitle: items.isEmpty
            ? null
            : 'Total ${formatMoney(total)}${pending == 0 ? ' · todo pagado' : ' · pendiente ${formatMoney(pending)}'}'
                '${outside == 0 ? '' : ' · ${formatMoney(outside)} no salen de tu ingreso'}',
        action: addButton('Agregar', () => editItem(context, ref, periodId: p.id, kind: kind)),
        child: items.isEmpty
            ? EmptyHint(emptyText)
            : Column(children: [
                for (final i in items)
                  ItemRow(
                    item: i,
                    editable: editable,
                    accounts: accounts,
                    period: p,
                    abonado: detail.movementTotal(i.id),
                    outsideIncome: detail.outsideIncomeOf(i),
                  ),
                const SizedBox(height: 8),
              ]),
      );
    }

    return PageBody(children: [
      _StatusBanner(period: p),
      const SizedBox(height: 12),
      PeriodOverview(summary: summary, detail: detail),
      SectionCard(
        title: 'Ingresos',
        subtitle: 'Total ${formatMoney(summary.income)}',
        action: addButton('Agregar ingreso', () => editIncome(context, ref, periodId: p.id)),
        child: detail.incomes.isEmpty
            ? const EmptyHint('Agrega tu salario u otros ingresos del mes.')
            : Column(children: [
                for (final i in detail.incomes)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.south_west),
                    title: Text(i.name),
                    subtitle: Text([
                      if (i.accountId != null) accounts.displayName(i.accountId),
                      if (i.ruleId != null) 'Programado',
                    ].join(' · ')),
                    trailing: MoneyText(i.amount, style: t.bodyLarge),
                    onTap: editable ? () => editIncome(context, ref, periodId: p.id, income: i) : null,
                  ),
                const SizedBox(height: 8),
              ]),
      ),
      SectionCard(
        title: ItemKind.envelope.sectionLabel,
        subtitle: summary.envelopeStatuses.isEmpty
            ? 'Topes por categoría con consumos parciales'
            : 'Quedan ${formatMoney(summary.envelopeRemaining)} de ${formatMoney(summary.envelopes)}',
        action: addButton('Nueva bolsa', () => editItem(context, ref, periodId: p.id, kind: ItemKind.envelope)),
        child: summary.envelopeStatuses.isEmpty
            ? const EmptyHint('Crea una bolsa (ej. Gasolina \$300.000) y registra consumos con fecha.')
            : Column(children: [
                for (final e in summary.envelopeStatuses)
                  EnvelopeTile(
                    status: e,
                    periodId: p.id,
                    accounts: accounts,
                    onAdjust: editable
                        ? () => adjustEnvelopeBudget(
                              context,
                              ref,
                              envelope: e.item,
                              spent: e.spent,
                              monthAvailable: summary.available,
                            )
                        : null,
                  ),
                const SizedBox(height: 4),
              ]),
      ),
      itemSection(ItemKind.fixed, 'Sin gastos fijos.'),
      itemSection(ItemKind.subscription, 'Suscripciones u otros gastos (Spotify, Disney…).'),
      itemSection(ItemKind.savings, 'Natilleras, AFC, ahorro programado…'),
      if (p.status != PeriodStatus.template)
        FortnightSection(detail: detail, summary: summary, editable: editable, accounts: accounts),
      _NotesCard(period: p),
    ]);
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.period});
  final Period period;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, text) = switch (period.status) {
      PeriodStatus.open => (Icons.play_circle_outline, 'Mes en curso'),
      PeriodStatus.closed => (Icons.lock_outline, 'Mes cerrado · sólo lectura'),
      PeriodStatus.planned => (Icons.event_outlined, 'Mes planeado · aún no inicia'),
      PeriodStatus.template => (Icons.content_copy_outlined, 'Plantilla reutilizable'),
    };
    return Wrap(spacing: 8, runSpacing: 8, children: [
      Chip(avatar: Icon(icon, size: 18), label: Text(text)),
      if (period.isImported && period.status != PeriodStatus.template)
        Chip(
          avatar: const Icon(Icons.table_chart_outlined, size: 18),
          label: Text('Importado de Excel · "${period.sheetName}"'),
          backgroundColor: scheme.surfaceContainerHighest,
        ),
    ]);
  }
}

class _NotesCard extends ConsumerWidget {
  const _NotesCard({required this.period});
  final Period period;

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController(text: period.notes);
    final saved = await showAdaptiveForm<String>(
      context,
      title: 'Notas del mes',
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: controller, maxLines: 10, minLines: 4, autofocus: true),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(onPressed: () => Navigator.pop(c, controller.text), child: const Text('Guardar')),
        ),
      ]),
    );
    if (saved != null) {
      await ref.read(budgetRepositoryProvider).updateNotes(period.id, saved.trim().isEmpty ? null : saved.trim());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (period.notes == null && !period.isEditable) return const SizedBox.shrink();
    return SectionCard(
      title: 'Notas',
      subtitle: period.isImported ? 'Anotaciones sueltas de la hoja de Excel (deudas, cuentas, pendientes)' : null,
      action: IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'Editar notas', onPressed: () => _edit(context, ref)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: SelectableText(period.notes ?? 'Sin notas.'),
      ),
    );
  }
}

class _PeriodActions extends ConsumerWidget {
  const _PeriodActions({required this.detail});
  final PeriodDetail detail;

  Future<void> _run(BuildContext context, Future<void> Function() action, String done) async {
    try {
      await action();
      if (context.mounted) showMessage(context, done);
    } on StateError catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  Future<void> _rulesFromHere(BuildContext context, WidgetRef ref) async {
    final service = ref.read(periodServiceProvider);
    final start = await service.suggestedNextMonth();
    if (!context.mounted) return;
    final months = await showDialog<int?>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Programar desde ${start.label}'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('Se crea una regla recurrente por cada ingreso y gasto de este mes. ¿Por cuánto tiempo?'),
          ),
          for (final m in [3, 6, 12])
            SimpleDialogOption(onPressed: () => Navigator.pop(c, m), child: Text('$m meses')),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 0), child: const Text('Indefinido')),
        ],
      ),
    );
    if (months == null || !context.mounted) return;
    await _run(context, () async {
      await service.createRulesFrom(detail.period.id, start: start, durationMonths: months == 0 ? null : months);
    }, 'Reglas creadas. Revísalas en Planificación.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = detail.period;
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      // En el celular no cabe junto al nombre del mes: va en el menú.
      if (p.status == PeriodStatus.open && !compact)
        FilledButton.tonalIcon(
          onPressed: () => context.push('/iniciar-mes?cerrar=${p.id}'),
          icon: const Icon(Icons.event_available),
          label: const Text('Cerrar mes'),
        ),
      PopupMenuButton<String>(
        onSelected: (v) async {
          switch (v) {
            case 'close':
              context.push('/iniciar-mes?cerrar=${p.id}');
            case 'reopen':
            case 'start':
              await openMonth(context, ref, p);
            case 'postpone':
              await postponeMonth(context, ref, p);
            case 'rules':
              await _rulesFromHere(context, ref);
            case 'delete':
              if (await confirm(context, 'Eliminar ${p.label}', 'Se borrará este mes planeado.', action: 'Eliminar')) {
                await ref.read(budgetRepositoryProvider).deletePeriod(p.id);
                if (context.mounted) context.pop();
              }
          }
        },
        itemBuilder: (_) => [
          if (p.status == PeriodStatus.open && compact)
            const PopupMenuItem(value: 'close', child: Text('Cerrar mes')),
          if (p.status == PeriodStatus.closed) const PopupMenuItem(value: 'reopen', child: Text('Reabrir mes')),
          if (p.status == PeriodStatus.planned) const PopupMenuItem(value: 'start', child: Text('Abrir este mes')),
          if (p.status == PeriodStatus.open) const PopupMenuItem(value: 'postpone', child: Text('Devolver a planeado')),
          const PopupMenuItem(value: 'rules', child: Text('Programar meses futuros con estos valores')),
          if (p.status == PeriodStatus.planned) const PopupMenuItem(value: 'delete', child: Text('Eliminar mes planeado')),
        ],
      ),
    ]);
  }
}

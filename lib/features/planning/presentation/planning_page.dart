import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/providers.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/year_month.dart';
import '../../../core/widgets/common.dart';
import '../../accounts/domain/account.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/income_percentage.dart';
import '../../budget/domain/period_summary.dart';
import '../domain/recurring_rule.dart';
import 'rule_form.dart';

/// Planificación de meses futuros: reglas recurrentes (sueldo base, gastos fijos, cuotas)
/// y meses planeados generados a partir de ellas.
class PlanningPage extends ConsumerWidget {
  const PlanningPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(rulesProvider);
    final details = ref.watch(allDetailsProvider).value ?? const <PeriodDetail>[];
    final periods = ref.watch(periodsProvider).value ?? const <Period>[];
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final planned = details.where((d) => d.period.status == PeriodStatus.planned).toList();
    final templates = periods.where((p) => p.status == PeriodStatus.template).toList();
    final t = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Planificación'), actions: const [ThemeToggleButton()]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _newRule(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Programar'),
      ),
      body: AsyncBody(
        value: rules,
        builder: (rules) {
          final incomes = rules.where((r) => r.target.isIncome).toList();
          final expenses = rules.where((r) => !r.target.isIncome).toList();
          final monthlyIncome = incomes.where((r) => r.active).fold(0, (s, r) => s + r.amount);
          final monthlyExpenses = expenses.where((r) => r.active).fold(
              0,
              (s, r) =>
                  s + (r.percentOfIncome == null ? r.amount : amountFromPercent(monthlyIncome, r.percentOfIncome!)));

          return PageBody(children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('¿Cómo funciona?', style: t.titleMedium),
                  const SizedBox(height: 6),
                  const Text(
                    '1. Programa tu ingreso base y tus gastos fijos (por 3 meses, 12 meses o indefinido; '
                    'las cuotas terminan solas).\n'
                    '2. Genera los meses planeados para ver cuánto te quedará libre cada mes.\n'
                    '3. Al cerrar un mes, el siguiente arranca con estos valores y los puedes ajustar.',
                  ),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(
                      onPressed: rules.isEmpty ? null : () => _generate(context, ref),
                      icon: const Icon(Icons.auto_awesome_motion_outlined),
                      label: const Text('Generar meses planeados'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _fromLastMonth(context, ref, details),
                      icon: const Icon(Icons.copy_all_outlined),
                      label: const Text('Programar desde el último mes'),
                    ),
                    for (final tp in templates)
                      OutlinedButton.icon(
                        onPressed: () => _fromPeriod(context, ref, tp),
                        icon: const Icon(Icons.content_copy_outlined),
                        label: Text('Usar plantilla "${tp.label}"'),
                      ),
                  ]),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            TileGrid(children: [
              StatTile(label: 'Ingreso programado / mes', value: monthlyIncome, icon: Icons.south_west),
              StatTile(label: 'Gastos programados / mes', value: monthlyExpenses, icon: Icons.north_east),
              StatTile(
                label: 'Libre estimado / mes',
                value: monthlyIncome - monthlyExpenses,
                emphasis: true,
                valueColor: monthlyIncome - monthlyExpenses < 0 ? Theme.of(context).colorScheme.error : null,
              ),
            ]),
            _RuleSection(
              title: 'Ingresos programados',
              rules: incomes,
              accounts: accounts,
              empty: 'Programa tu sueldo base, p. ej. \$3.700.000 por 3 meses.',
              onAdd: () => _newRule(context, ref, target: RuleTarget.income),
            ),
            _RuleSection(
              title: 'Gastos programados',
              rules: expenses,
              accounts: accounts,
              empty: 'Programa tus gastos fijos mes a mes (diezmo, créditos, cuotas, gasolina…).',
              onAdd: () => _newRule(context, ref),
            ),
            SectionCard(
              title: 'Meses planeados',
              subtitle: planned.isEmpty ? null : 'Toca un mes para ajustarlo',
              child: planned.isEmpty
                  ? const EmptyHint('Aún no hay meses planeados. Usa "Generar meses planeados".')
                  : Column(children: [
                      for (final d in planned)
                        Builder(builder: (context) {
                          final s = PeriodSummary.of(d);
                          return ListTile(
                            leading: const Icon(Icons.event_outlined),
                            title: Text(d.period.label),
                            subtitle: Text('Ingresos ${formatMoney(s.income)} · Comprometido ${formatMoney(s.committed)}'),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('Libre', style: t.labelSmall),
                                MoneyText(s.available, signed: true, style: t.titleSmall),
                              ],
                            ),
                            onTap: () => context.push('/mes/${d.period.id}'),
                          );
                        }),
                    ]),
            ),
            if (templates.isNotEmpty)
              SectionCard(
                title: 'Plantillas',
                child: Column(children: [
                  for (final tp in templates)
                    ListTile(
                      leading: const Icon(Icons.content_copy_outlined),
                      title: Text(tp.label),
                      subtitle: const Text('Importada del Excel · editable'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/mes/${tp.id}'),
                    ),
                ]),
              ),
          ]);
        },
      ),
    );
  }

  Future<void> _newRule(BuildContext context, WidgetRef ref, {RuleTarget target = RuleTarget.fixed}) async {
    final start = await ref.read(periodServiceProvider).suggestedNextMonth();
    if (context.mounted) await editRule(context, target: target, start: start);
  }

  Future<void> _generate(BuildContext context, WidgetRef ref) async {
    final service = ref.read(periodServiceProvider);
    final from = await service.suggestedNextMonth();
    if (!context.mounted) return;
    final months = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Generar desde ${from.label}'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('Los meses ya planeados se actualizan con las reglas; los abiertos o cerrados no se tocan.'),
          ),
          for (final m in [1, 3, 6, 12])
            SimpleDialogOption(onPressed: () => Navigator.pop(c, m), child: Text('Próximos $m ${m == 1 ? 'mes' : 'meses'}')),
        ],
      ),
    );
    if (months == null) return;
    final n = await service.planAhead(from: from, months: months);
    if (context.mounted) showMessage(context, '$n mes(es) planeados.');
  }

  Future<void> _fromLastMonth(BuildContext context, WidgetRef ref, List<PeriodDetail> details) async {
    final real = details
        .where((d) => d.period.status == PeriodStatus.open || d.period.status == PeriodStatus.closed)
        .toList();
    if (real.isEmpty) return;
    await _fromPeriod(context, ref, real.last.period);
  }

  Future<void> _fromPeriod(BuildContext context, WidgetRef ref, Period source) async {
    final service = ref.read(periodServiceProvider);
    final start = await service.suggestedNextMonth();
    if (!context.mounted) return;
    final months = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Programar con "${source.label}"'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('Se crea una regla por cada ingreso y gasto, desde ${start.label}. '
                'Las cuotas continúan donde iban. ¿Por cuánto tiempo?'),
          ),
          for (final m in [3, 6, 12])
            SimpleDialogOption(onPressed: () => Navigator.pop(c, m), child: Text('$m meses')),
          SimpleDialogOption(onPressed: () => Navigator.pop(c, 0), child: const Text('Indefinido')),
        ],
      ),
    );
    if (months == null) return;
    final n = await service.createRulesFrom(source.id, start: start, durationMonths: months == 0 ? null : months);
    if (context.mounted) showMessage(context, '$n reglas creadas. Ajusta las que necesites y genera los meses.');
  }
}

class _RuleSection extends StatelessWidget {
  const _RuleSection({
    required this.title,
    required this.rules,
    required this.accounts,
    required this.empty,
    required this.onAdd,
  });

  final String title;
  final List<RecurringRule> rules;
  final List<Account> accounts;
  final String empty;
  final VoidCallback onAdd;

  static String describe(RecurringRule r) {
    final end = r.end;
    final range = end == null
        ? 'Desde ${r.start.label} · indefinido'
        : r.start == end
            ? 'Sólo ${r.start.label}'
            : '${r.start.shortLabel} → ${end.shortLabel}';
    return [
      r.target.label,
      range,
      if (r.hasInstallments) 'Cuotas ${r.installmentStart ?? 1}→${r.installmentTotal}',
      if (!r.active) 'Pausada',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final total = rules.where((r) => r.active && r.percentOfIncome == null).fold(0, (s, r) => s + r.amount);
    return SectionCard(
      title: title,
      subtitle: rules.isEmpty ? null : '${rules.length} · ${formatMoney(total)} al mes',
      action: IconButton(icon: const Icon(Icons.add_circle_outline), tooltip: 'Agregar', onPressed: onAdd),
      child: rules.isEmpty
          ? EmptyHint(empty)
          : Column(children: [
              for (final r in rules)
                ListTile(
                  dense: true,
                  enabled: r.active && (r.end == null || r.end! >= YearMonth.now()),
                  title: Text(r.name),
                  subtitle: Text([
                    describe(r),
                    if (r.accountId != null) accounts.displayName(r.accountId),
                  ].join(' · ')),
                  trailing: r.percentOfIncome == null
                      ? MoneyText(r.amount)
                      : Text('${formatPercent(r.percentOfIncome!)} ingresos'),
                  onTap: () => editRule(context, rule: r),
                ),
              const SizedBox(height: 8),
            ]),
    );
  }
}

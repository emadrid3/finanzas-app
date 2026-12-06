import '../../../core/utils/year_month.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/income_percentage.dart';
import 'month_draft.dart';
import 'recurring_rule.dart';

/// Arma la propuesta de un mes a partir de las reglas recurrentes y/o del mes anterior.
///
/// Es lógica pura (sin base de datos) para poder probarla de forma aislada.
class MonthPlanner {
  const MonthPlanner();

  /// Líneas que generan las reglas activas para [ym].
  List<DraftLine> linesFromRules(List<RecurringRule> rules, YearMonth ym) => [
        for (final r in rules)
          if (r.appliesTo(ym))
            DraftLine(
              name: r.name,
              amount: r.amount,
              kind: r.target.itemKind,
              accountId: r.accountId,
              installmentCurrent: r.installmentFor(ym),
              installmentTotal: r.installmentTotal,
              ruleId: r.id,
              percentOfIncome: r.target.isIncome ? null : r.percentOfIncome,
              dueDay: r.target.isIncome ? null : r.dueDay,
            ),
      ];

  /// Propuesta para el mes siguiente al cerrar [previous]:
  ///
  /// * Clona ingresos y gastos del mes anterior ([cloneFromPrevious]).
  /// * Avanza las cuotas (11/24 → 12/24) y descarta las que ya terminaron.
  /// * Las bolsas mantienen su tope y arrancan sin consumos.
  /// * Lo que viene de una regla se reemplaza por la versión vigente de la regla
  ///   (y desaparece si la regla terminó); se agregan las reglas nuevas.
  MonthDraft draftNextMonth({
    required YearMonth ym,
    required List<RecurringRule> rules,
    PeriodDetail? previous,
    bool cloneFromPrevious = true,
  }) {
    final ruleIds = {for (final r in rules) r.id};
    final lines = <DraftLine>[];

    if (previous != null && cloneFromPrevious) {
      for (final i in previous.incomes) {
        if (i.ruleId != null && ruleIds.contains(i.ruleId)) continue;
        lines.add(DraftLine(name: i.name, amount: i.amount, accountId: i.accountId));
      }
      for (final item in previous.items) {
        if (item.ruleId != null && ruleIds.contains(item.ruleId)) continue;
        int? nextInstallment;
        if (item.hasInstallments) {
          nextInstallment = item.installmentCurrent! + 1;
          if (nextInstallment > item.installmentTotal!) continue; // ya se terminó de pagar
        }
        lines.add(DraftLine(
          name: item.name,
          amount: item.plannedAmount,
          kind: item.kind,
          accountId: item.accountId,
          installmentCurrent: nextInstallment,
          installmentTotal: item.installmentTotal,
          percentOfIncome: item.percentOfIncome ?? defaultPercentFor(item.name),
          dueDay: item.dueDay,
        ));
      }
    }

    lines.addAll(linesFromRules(rules, ym));
    return MonthDraft(ym: ym, lines: lines);
  }

  /// Propuesta para un mes que ya existe como "planeado": conserva sus líneas manuales y
  /// refresca las de reglas.
  MonthDraft refreshPlanned({
    required PeriodDetail planned,
    required List<RecurringRule> rules,
  }) {
    final ym = planned.period.ym;
    return MonthDraft(ym: ym, lines: [
      for (final i in planned.incomes)
        if (i.ruleId == null) DraftLine(name: i.name, amount: i.amount, accountId: i.accountId),
      for (final item in planned.items)
        if (item.ruleId == null)
          DraftLine(
            name: item.name,
            amount: item.plannedAmount,
            kind: item.kind,
            accountId: item.accountId,
            installmentCurrent: item.installmentCurrent,
            installmentTotal: item.installmentTotal,
            percentOfIncome: item.percentOfIncome,
            dueDay: item.dueDay,
          ),
      ...linesFromRules(rules, ym),
    ]);
  }

  /// Convierte las líneas de un mes (o de la plantilla) en reglas recurrentes.
  List<RecurringRule> rulesFromPeriod(
    PeriodDetail source, {
    required YearMonth start,
    int? durationMonths,
  }) {
    // Las cuotas avanzan un número por cada mes entre el origen y el inicio de la regla.
    final offset = source.period.status == PeriodStatus.template
        ? 0
        : source.period.ym.monthsUntil(start).clamp(0, 1200);
    bool finished(BudgetItem i) => i.hasInstallments && i.installmentCurrent! + offset > i.installmentTotal!;
    return [
      for (final i in source.incomes)
        RecurringRule(
          id: 0,
          target: RuleTarget.income,
          name: i.name,
          amount: i.amount,
          start: start,
          durationMonths: durationMonths,
          accountId: i.accountId,
        ),
      for (final item in source.items)
        if (item.plannedAmount > 0 && !finished(item))
          RecurringRule(
            id: 0,
            target: RuleTarget.fromKind(item.kind),
            name: item.name,
            amount: item.plannedAmount,
            start: start,
            durationMonths: durationMonths,
            installmentStart: item.hasInstallments ? item.installmentCurrent! + offset : null,
            installmentTotal: item.installmentTotal,
            accountId: item.accountId,
            percentOfIncome: item.percentOfIncome ?? defaultPercentFor(item.name),
            dueDay: item.dueDay,
          ),
    ];
  }
}

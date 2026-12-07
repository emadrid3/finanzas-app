import '../../../core/utils/year_month.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/income_percentage.dart';
import 'month_draft.dart';
import 'recurring_rule.dart';

/// Cambios para que un mes planeado siga las cuotas de un mes anterior (ver
/// [MonthPlanner.carryInstallments]).
class InstallmentCarry {
  const InstallmentCarry({this.add = const [], this.update = const {}, this.remove = const [], this.ended = const {}});

  /// Compras en cuotas que faltan en el mes planeado.
  final List<DraftLine> add;

  /// Rubros del mes planeado cuya cuota hay que corregir: id → (cuota, total).
  final Map<int, (int, int)> update;

  /// Rubros del mes planeado que ya no van: la compra terminó o se pagó por completo.
  final List<int> remove;

  /// Nombres (normalizados) de las compras que terminaron en el mes de origen: en la
  /// cadena diciembre → enero → febrero, febrero también debe quitarlas.
  final Set<String> ended;

  bool get isEmpty => add.isEmpty && update.isEmpty && remove.isEmpty;
}

/// Clave para emparejar una compra en cuotas entre meses (sin distinguir mayúsculas).
String installmentKey(String name) => name.trim().toLowerCase();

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
        if (item.isSettled) continue; // se pagó por completo: ya terminó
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
  /// refresca las de reglas. Con [previous] (el mes real anterior), además pone al día
  /// las compras en cuotas ([carryInstallments]).
  MonthDraft refreshPlanned({
    required PeriodDetail planned,
    required List<RecurringRule> rules,
    PeriodDetail? previous,
  }) {
    final ym = planned.period.ym;
    final carry = previous == null ? const InstallmentCarry() : carryInstallments(previous, planned);
    return MonthDraft(ym: ym, lines: [
      for (final i in planned.incomes)
        if (i.ruleId == null) DraftLine(name: i.name, amount: i.amount, accountId: i.accountId),
      for (final item in planned.items)
        if (item.ruleId == null && !carry.remove.contains(item.id))
          DraftLine(
            name: item.name,
            amount: item.plannedAmount,
            kind: item.kind,
            accountId: item.accountId,
            installmentCurrent: carry.update[item.id]?.$1 ?? item.installmentCurrent,
            installmentTotal: carry.update[item.id]?.$2 ?? item.installmentTotal,
            percentOfIncome: item.percentOfIncome,
            dueDay: item.dueDay,
          ),
      ...carry.add,
      ...linesFromRules(rules, ym),
    ]);
  }

  /// Pone al día las compras en cuotas de [target] (un mes planeado posterior) según
  /// [source]: si en diciembre va "Cuota Nequi 1/4", enero debe tener 2/4, febrero 3/4…
  /// Agrega la que falte, corrige el número de cuota y quita la que ya terminó o se pagó
  /// por completo. Se empareja por nombre (sin distinguir mayúsculas).
  ///
  /// [alsoEnded]: compras que terminaron en un mes anterior de la cadena; se quitan de
  /// [target] si [source] ya no las tiene.
  InstallmentCarry carryInstallments(PeriodDetail source, PeriodDetail target, {Set<String> alsoEnded = const {}}) {
    final offset = source.period.ym.monthsUntil(target.period.ym);
    if (offset <= 0) return const InstallmentCarry();
    final byName = {
      for (final i in target.items)
        if (i.kind != ItemKind.envelope && i.ruleId == null) installmentKey(i.name): i,
    };
    final add = <DraftLine>[];
    final update = <int, (int, int)>{};
    final remove = <int>[];
    final ended = <String>{};
    final inSource = <String>{};
    for (final s in source.items) {
      if (!s.hasInstallments || s.ruleId != null || s.kind == ItemKind.envelope) continue;
      inSource.add(installmentKey(s.name));
      final existing = byName[installmentKey(s.name)];
      final next = s.installmentCurrent! + offset;
      if (s.isSettled || next > s.installmentTotal!) {
        ended.add(installmentKey(s.name));
        if (existing != null && existing.hasInstallments) remove.add(existing.id);
        continue;
      }
      if (existing == null) {
        add.add(DraftLine(
          name: s.name,
          amount: s.plannedAmount,
          kind: s.kind,
          accountId: s.accountId,
          installmentCurrent: next,
          installmentTotal: s.installmentTotal,
          dueDay: s.dueDay,
        ));
      } else if (existing.installmentCurrent != next || existing.installmentTotal != s.installmentTotal) {
        update[existing.id] = (next, s.installmentTotal!);
      }
    }
    for (final k in alsoEnded) {
      final t = byName[k];
      if (t != null && t.hasInstallments && !inSource.contains(k) && !remove.contains(t.id)) remove.add(t.id);
    }
    return InstallmentCarry(add: add, update: update, remove: remove, ended: {...ended, ...alsoEnded});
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
    bool finished(BudgetItem i) =>
        i.isSettled || (i.hasInstallments && i.installmentCurrent! + offset > i.installmentTotal!);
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

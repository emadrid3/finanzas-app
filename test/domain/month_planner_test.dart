import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:finanzas_personales/features/planning/domain/month_planner.dart';
import 'package:finanzas_personales/features/planning/domain/recurring_rule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const planner = MonthPlanner();
  const jan27 = YearMonth(2027, 1);

  group('YearMonth', () {
    test('suma y resta meses cruzando años', () {
      expect(const YearMonth(2026, 11).plus(3), const YearMonth(2027, 2));
      expect(const YearMonth(2027, 1).previous, const YearMonth(2026, 12));
      expect(const YearMonth(2026, 12).monthsUntil(const YearMonth(2027, 3)), 3);
      expect(const YearMonth(2026, 2).lastDay.day, 28);
    });
  });

  group('RecurringRule', () {
    test('sueldo base por 3 meses aplica sólo a esos meses', () {
      const r = RecurringRule(id: 1, target: RuleTarget.income, name: 'Sueldo', amount: 3700000, start: jan27, durationMonths: 3);
      expect(r.appliesTo(const YearMonth(2026, 12)), isFalse);
      expect(r.appliesTo(jan27), isTrue);
      expect(r.appliesTo(const YearMonth(2027, 3)), isTrue);
      expect(r.appliesTo(const YearMonth(2027, 4)), isFalse);
      expect(r.end, const YearMonth(2027, 3));
    });

    test('las cuotas avanzan y la regla termina en la última', () {
      const r = RecurringRule(
        id: 2, target: RuleTarget.fixed, name: 'Computador', amount: 250000, start: jan27, //
        installmentStart: 23, installmentTotal: 24,
      );
      expect(r.installmentFor(jan27), 23);
      expect(r.installmentFor(const YearMonth(2027, 2)), 24);
      expect(r.appliesTo(const YearMonth(2027, 3)), isFalse);
    });
  });

  group('cierre de mes', () {
    final previous = PeriodDetail(
      period: const Period(id: 1, ym: YearMonth(2026, 12), status: PeriodStatus.open),
      incomes: const [Income(id: 1, periodId: 1, name: 'Sueldo', amount: 3700000)],
      items: const [
        BudgetItem(id: 1, periodId: 1, name: 'Diezmo', kind: ItemKind.fixed, plannedAmount: 370000, isPaid: true),
        BudgetItem(
            id: 2, periodId: 1, name: 'Natillera', kind: ItemKind.fixed, plannedAmount: 100000, //
            installmentCurrent: 2, installmentTotal: 12),
        BudgetItem(
            id: 3, periodId: 1, name: 'Audífonos', kind: ItemKind.fixed, plannedAmount: 80000, //
            installmentCurrent: 12, installmentTotal: 12),
        BudgetItem(id: 4, periodId: 1, name: 'Gasolina', kind: ItemKind.envelope, plannedAmount: 300000, accountId: 9),
      ],
      movements: [Movement(id: 1, itemId: 4, date: DateTime(2026, 12, 5), amount: 100000)],
      splits: const [],
    );

    test('clona fijos, avanza cuotas, quita las terminadas y conserva el tope de las bolsas', () {
      final draft = planner.draftNextMonth(ym: jan27, rules: const [], previous: previous);
      final names = draft.lines.map((l) => l.name).toList();
      expect(names, containsAll(['Sueldo', 'Diezmo', 'Natillera', 'Gasolina']));
      expect(names, isNot(contains('Audífonos')));
      expect(draft.lines.firstWhere((l) => l.name == 'Natillera').installmentCurrent, 3);
      final gas = draft.lines.firstWhere((l) => l.name == 'Gasolina');
      expect(gas.amount, 300000);
      expect(gas.accountId, 9);
      expect(draft.income, 3700000);
      expect(draft.committed, 370000 + 100000 + 300000);
    });

    test('sin clonar: sólo lo programado', () {
      const rule = RecurringRule(id: 5, target: RuleTarget.income, name: 'Sueldo B', amount: 2500000, start: jan27);
      final draft = planner.draftNextMonth(ym: jan27, rules: const [rule], previous: previous, cloneFromPrevious: false);
      expect(draft.lines.single.name, 'Sueldo B');
      expect(draft.lines.single.ruleId, 5);
    });

    test('lo que vino de una regla se reemplaza por su valor vigente', () {
      const rule = RecurringRule(id: 7, target: RuleTarget.fixed, name: 'Crédito estudio', amount: 450000, start: YearMonth(2026, 12));
      final prev = PeriodDetail(
        period: previous.period,
        incomes: const [],
        items: const [
          BudgetItem(id: 1, periodId: 1, name: 'Crédito estudio', kind: ItemKind.fixed, plannedAmount: 400000, ruleId: 7),
        ],
        movements: const [],
        splits: const [],
      );
      final draft = planner.draftNextMonth(ym: jan27, rules: const [rule], previous: prev);
      expect(draft.lines.length, 1);
      expect(draft.lines.single.amount, 450000);
    });
  });

  test('reglas desde un mes: las cuotas continúan donde iban', () {
    final source = const PeriodDetail(
      period: Period(id: 1, ym: YearMonth(2026, 11), status: PeriodStatus.closed),
      incomes: [Income(id: 1, periodId: 1, name: 'Sueldo', amount: 3100000)],
      items: [
        BudgetItem(
            id: 1, periodId: 1, name: 'Natillera', kind: ItemKind.fixed, plannedAmount: 100000, //
            installmentCurrent: 2, installmentTotal: 12),
        BudgetItem(
            id: 2, periodId: 1, name: 'Casi lista', kind: ItemKind.fixed, plannedAmount: 50000, //
            installmentCurrent: 12, installmentTotal: 12),
      ],
      movements: [],
      splits: [],
    );
    final rules = planner.rulesFromPeriod(source, start: jan27, durationMonths: 3);
    expect(rules.map((r) => r.name), ['Sueldo', 'Natillera']);
    expect(rules[1].installmentStart, 4); // nov=2 → dic=3 → ene=4
    expect(rules.every((r) => r.durationMonths == 3), isTrue);
  });
}

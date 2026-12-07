import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:finanzas_personales/features/budget/domain/period_summary.dart';
import 'package:finanzas_personales/features/budget/presentation/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

PeriodDetail _detail({
  List<Income> incomes = const [],
  List<BudgetItem> items = const [],
  List<Movement> movements = const [],
  List<FortnightSplit> splits = const [],
}) =>
    PeriodDetail(
      period: const Period(id: 1, ym: YearMonth(2026, 12), status: PeriodStatus.open),
      incomes: incomes,
      items: items,
      movements: movements,
      splits: splits,
    );

BudgetItem _item(int id, String name, ItemKind kind, int amount, {bool counts = true, bool paid = false}) =>
    BudgetItem(id: id, periodId: 1, name: name, kind: kind, plannedAmount: amount, countsInTotal: counts, isPaid: paid);

void main() {
  test('Restante = Ingresos − (Fijos + Bolsas + Otros + Ahorros), igual que el Excel', () {
    // 3.000.000 − (300.000 + 250.000 + 2.000.000 + 5.000 + 15.000 + 40.000) = 390.000
    final d = _detail(
      incomes: [const Income(id: 1, periodId: 1, name: 'Sueldo', amount: 3000000)],
      items: [
        _item(1, 'Diezmo', ItemKind.fixed, 300000),
        _item(2, 'Gasolina', ItemKind.envelope, 250000),
        _item(3, 'Resto fijos', ItemKind.fixed, 2000000),
        _item(4, 'Música', ItemKind.subscription, 5000),
        _item(5, 'Video', ItemKind.subscription, 15000),
        _item(6, 'Curso', ItemKind.subscription, 40000),
      ],
    );
    final s = PeriodSummary.of(d);
    expect(s.income, 3000000);
    expect(s.committed, 2610000);
    expect(s.available, 390000);
  });

  test('rubros que el Excel no sumaba no cuentan en el total', () {
    final s = PeriodSummary.of(_detail(
      incomes: [const Income(id: 1, periodId: 1, name: 'Sueldo', amount: 1000)],
      items: [_item(1, 'Cuota extra', ItemKind.fixed, 600, counts: false), _item(2, 'Fijo', ItemKind.fixed, 100)],
    ));
    expect(s.fixed, 100);
    expect(s.available, 900);
  });

  test('bolsa: cada consumo se descuenta del tope y deja el saldo', () {
    final s = PeriodSummary.of(_detail(
      items: [_item(7, 'Gasolina', ItemKind.envelope, 300000)],
      movements: [
        Movement(id: 1, itemId: 7, date: DateTime(2026, 12, 5), amount: 100000),
        Movement(id: 2, itemId: 7, date: DateTime(2026, 12, 12), amount: 50000),
      ],
    ));
    final gas = s.envelopeStatuses.single;
    expect(gas.spent, 150000);
    expect(gas.remaining, 150000);
    expect(gas.progress, 0.5);
    expect(gas.isOverspent, isFalse);
    // El tope completo sigue comprometido: consumir no cambia el disponible del mes.
    expect(s.committed, 300000);
  });

  test('quincenas: excedente asignado y sin asignar', () {
    final s = PeriodSummary.of(_detail(
      incomes: [const Income(id: 1, periodId: 1, name: 'Sueldo', amount: 2000000)],
      items: [_item(1, 'Fijos', ItemKind.fixed, 1500000)],
      splits: const [
        FortnightSplit(id: 1, periodId: 1, fortnight: 1, amount: 200000, accountId: 2),
        FortnightSplit(id: 2, periodId: 1, fortnight: 2, amount: 100000),
      ],
    ));
    expect(s.available, 500000);
    expect(s.fortnight1, 200000);
    expect(s.fortnight2, 100000);
    expect(s.unallocated, 200000);
  });

  group('cuadro Disponible descuenta lo asignado a quincenas', () {
    PeriodSummary summary(List<int> splits) => PeriodSummary.of(_detail(
          incomes: [const Income(id: 1, periodId: 1, name: 'Sueldo', amount: 3100000)],
          items: [_item(1, 'Fijos', ItemKind.fixed, 2875000)],
          splits: [
            for (final (i, a) in splits.indexed) FortnightSplit(id: i + 1, periodId: 1, fortnight: i + 1, amount: a),
          ],
        ));

    test('sin quincenas: Ingresos − Gastos', () {
      final s = summary([]);
      expect(s.unallocated, 225000);
      expect(disponibleCaption(s), 'Ingresos − Gastos comprometidos');
    });

    test('Q1 45.000 + Q2 180.000 de 225.000: queda en 0', () {
      final s = summary([45000, 180000]);
      expect(s.available, 225000);
      expect(s.unallocated, 0);
      expect(disponibleCaption(s), contains('todo asignado'));
    });

    test('asignación parcial y de más', () {
      expect(summary([100000]).unallocated, 125000);
      final over = summary([200000, 100000]);
      expect(over.unallocated, -75000);
      expect(disponibleCaption(over), contains('asignaste de más'));
    });
  });

  group('pendiente por pagar con bolsas', () {
    PeriodSummary summary({int budget = 300000, List<int> spent = const [], bool tithePaid = false}) =>
        PeriodSummary.of(_detail(
          incomes: [const Income(id: 1, periodId: 1, name: 'Sueldo', amount: 3100000)],
          items: [
            _item(1, 'Diezmo', ItemKind.fixed, 310000, paid: tithePaid),
            _item(7, 'Gasolina', ItemKind.envelope, budget),
          ],
          movements: [
            for (var i = 0; i < spent.length; i++)
              Movement(id: i + 1, itemId: 7, date: DateTime(2026, 12, i + 1), amount: spent[i]),
          ],
        ));

    test('el tope de la bolsa suma al pendiente y cada consumo lo descuenta', () {
      expect(summary().pendingToPay, 610000);
      final s = summary(spent: [100000]);
      expect(s.pendingToPay, 510000); // 310.000 diezmo + 200.000 que quedan de gasolina
      expect(s.paidTotal, 100000);
      expect(summary(spent: [100000], tithePaid: true).pendingToPay, 200000);
    });

    test('bolsa consumida completa cuenta como completa; sobregiro no deja pendiente negativo', () {
      final full = summary(spent: [300000], tithePaid: true);
      expect(full.pendingToPay, 0);
      expect(full.paidCount, full.payableCount);
      final over = summary(spent: [250000, 100000], tithePaid: true);
      expect(over.pendingToPay, 0);
      expect(over.paidTotal, 310000 + 350000);
    });

    test('subir el tope de 300.000 a 500.000 aumenta lo comprometido y el pendiente', () {
      final before = summary(spent: [100000]);
      final after = summary(budget: 500000, spent: [100000]);
      expect(after.committed - before.committed, 200000);
      expect(after.available, before.available - 200000);
      expect(after.envelopeStatuses.single.remaining, 400000);
      expect(after.pendingToPay, 310000 + 400000);
    });
  });
}

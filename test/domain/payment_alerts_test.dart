import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:finanzas_personales/features/budget/domain/payment_alerts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

BudgetItem _item(int id, String name, int amount, int? day, {bool paid = false, ItemKind kind = ItemKind.fixed}) =>
    BudgetItem(id: id, periodId: 1, name: name, kind: kind, plannedAmount: amount, dueDay: day, isPaid: paid);

PeriodDetail _detail(List<BudgetItem> items,
        {List<Movement> movements = const [], PeriodStatus status = PeriodStatus.open}) =>
    PeriodDetail(
      period: Period(id: 1, ym: const YearMonth(2026, 12), status: status),
      incomes: const [],
      items: items,
      movements: movements,
      splits: const [],
    );

void main() {
  setUpAll(() => initializeDateFormatting('es'));
  final today = DateTime(2026, 12, 6, 9, 30);

  test('ejemplo: la tarjeta vence mañana y ya tiene un abono', () {
    final alerts = paymentAlerts(
      _detail([_item(5, 'Tc (Nu y Bancolombia)', 350000, 7)],
          movements: [Movement(id: 1, itemId: 5, date: DateTime(2026, 12, 6), amount: 100000)]),
      today,
    );
    expect(alerts, hasLength(1));
    final n = alerts.single;
    // Así se ve la notificación en el celular o en el computador:
    //   Tc (Nu y Bancolombia) vence mañana
    //   Faltan $ 250.000 · 7 de diciembre
    expect(n.title, 'Tc (Nu y Bancolombia) vence mañana');
    expect(n.body, r'Faltan $ 250.000 · 7 de diciembre');
    expect(n.key, 'pago-1-5-2026-12-06');
  });

  test('solo avisa lo pendiente que vence en menos de 3 días o ya venció, del más urgente', () {
    final alerts = paymentAlerts(
      _detail([
        _item(1, 'Arriendo', 900000, 9), // faltan 3 días: todavía no
        _item(2, 'Internet', 80000, 8), // faltan 2
        _item(3, 'Luz', 120000, 6), // hoy
        _item(4, 'Agua', 60000, 3), // venció hace 3 días
        _item(5, 'Celular', 50000, 7, paid: true), // pagado
        _item(6, 'Spotify', 5000, null), // sin fecha límite
        _item(7, 'Gasolina', 300000, 7, kind: ItemKind.envelope), // bolsa
      ]),
      today,
    );
    expect(alerts.map((a) => a.title), [
      'Agua venció hace 3 días',
      'Luz vence hoy',
      'Internet vence en 2 días',
    ]);
    expect(alerts.first.body, r'Por pagar $ 60.000 · 3 de diciembre');
  });

  test('abonado completo, o mes que no está en curso: sin avisos', () {
    expect(
      paymentAlerts(
          _detail([_item(5, 'Tc', 350000, 7)],
              movements: [Movement(id: 1, itemId: 5, date: DateTime(2026, 12, 6), amount: 350000)]),
          today),
      isEmpty,
    );
    expect(paymentAlerts(_detail([_item(5, 'Tc', 350000, 7)], status: PeriodStatus.planned), today), isEmpty);
  });
}

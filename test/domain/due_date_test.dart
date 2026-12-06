import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/budget/domain/due_date.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

const dec = Period(id: 1, ym: YearMonth(2026, 12), status: PeriodStatus.open);

BudgetItem item(int? day, {bool paid = false, ItemKind kind = ItemKind.fixed, int id = 1}) => BudgetItem(
    id: id, periodId: 1, name: 'Arriendo', kind: kind, plannedAmount: 900000, dueDay: day, isPaid: paid);

void main() {
  setUpAll(() => initializeDateFormatting('es'));
  final today = DateTime(2026, 12, 6, 15, 40); // la hora no importa

  test('días que faltan y rojo cuando quedan menos de 3', () {
    DueInfo info(int day) => DueInfo.of(item(day), dec, today)!;
    expect(info(20).daysLeft, 14);
    expect(info(20).isUrgent, isFalse);
    expect(info(9).isUrgent, isFalse); // faltan 3: todavía no
    expect(info(8).isUrgent, isTrue); // faltan 2
    expect(info(8).relativeLabel, 'Vence en 2 días');
    expect(info(7).relativeLabel, 'Vence mañana');
    expect(info(6).relativeLabel, 'Vence hoy');
    expect(info(5).relativeLabel, 'Venció ayer');
    expect(info(1).relativeLabel, 'Venció hace 5 días');
    expect(info(1).state, DueState.overdue);
    expect(info(1).isUrgent, isTrue);
    expect(info(20).label, 'Vence en 14 días · 20 de diciembre');
  });

  test('pagado nunca es rojo; sin fecha límite o bolsa no tienen vencimiento', () {
    final paid = DueInfo.of(item(5, paid: true), dec, today)!;
    expect(paid.state, DueState.paid);
    expect(paid.isUrgent, isFalse);
    expect(DueInfo.of(item(null), dec, today), isNull);
    expect(DueInfo.of(item(5, kind: ItemKind.envelope), dec, today), isNull);
  });

  test('día 31 en febrero vence el último día; cambia de mes correctamente', () {
    const feb = Period(id: 2, ym: YearMonth(2027, 2), status: PeriodStatus.planned);
    final f = DueInfo.of(item(31), feb, DateTime(2027, 2, 27))!;
    expect(f.date, DateTime(2027, 2, 28));
    expect(f.daysLeft, 1);
    // Un mes futuro, visto desde diciembre: faltan semanas.
    expect(DueInfo.of(item(5), feb, today)!.daysLeft, 61);
  });

  test('próximos pagos: solo pendientes con fecha, ordenados', () {
    final d = PeriodDetail(period: dec, incomes: const [], movements: const [], splits: const [], items: [
      item(20, id: 1),
      item(2, id: 2),
      item(null, id: 3),
      item(4, id: 4, paid: true),
      item(10, id: 5, kind: ItemKind.envelope),
    ]);
    expect(upcomingPayments(d, today).map((e) => e.item.id), [2, 1]);
  });
}

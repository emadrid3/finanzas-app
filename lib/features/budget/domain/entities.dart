import '../../../core/utils/year_month.dart';

/// Estado de un periodo mensual.
///
/// * [planned]: mes futuro, generado desde reglas o del Excel; editable.
/// * [open]: el mes en curso; sólo puede haber uno.
/// * [closed]: archivado en el historial (sólo lectura salvo reapertura).
/// * [template]: plantilla reutilizable (p. ej. "Gastos Minimo Mes").
enum PeriodStatus {
  planned('Planeado'),
  open('En curso'),
  closed('Cerrado'),
  template('Plantilla');

  const PeriodStatus(this.label);
  final String label;
}

/// Tipo de rubro de gasto, con la misma lógica de bloques del Excel.
enum ItemKind {
  fixed('Gastos fijos', 'Gasto fijo'),
  envelope('Bolsas de gasto', 'Bolsa de gasto'),
  subscription('Otros gastos', 'Otro gasto / suscripción'),
  savings('Ahorros', 'Ahorro');

  const ItemKind(this.sectionLabel, this.singularLabel);
  final String sectionLabel;
  final String singularLabel;
}

class Period {
  const Period({
    required this.id,
    required this.ym,
    required this.status,
    this.title,
    this.sheetName,
    this.notes,
    this.closedAt,
  });

  final int id;
  final YearMonth ym;
  final PeriodStatus status;

  /// Nombre propio (sólo plantillas); los meses usan [YearMonth.label].
  final String? title;

  /// Pestaña del Excel de la que proviene, si es histórico importado.
  final String? sheetName;
  final String? notes;
  final DateTime? closedAt;

  String get label => title ?? ym.label;
  bool get isEditable => status != PeriodStatus.closed;
  bool get isImported => sheetName != null;
}

class Income {
  const Income({
    required this.id,
    required this.periodId,
    required this.name,
    required this.amount,
    this.accountId,
    this.countsInTotal = true,
    this.ruleId,
  });

  final int id;
  final int periodId;
  final String name;
  final int amount;
  final int? accountId;
  final bool countsInTotal;
  final int? ruleId;
}

class BudgetItem {
  const BudgetItem({
    required this.id,
    required this.periodId,
    required this.name,
    required this.kind,
    required this.plannedAmount,
    this.accountId,
    this.isPaid = false,
    this.installmentCurrent,
    this.installmentTotal,
    this.countsInTotal = true,
    this.sortOrder = 0,
    this.ruleId,
    this.percentOfIncome,
    this.dueDay,
    this.settledFromAmount,
  });

  final int id;
  final int periodId;
  final String name;
  final ItemKind kind;

  /// Si no es nulo, la compra en cuotas se pagó por completo en este mes: es el valor que
  /// tenía la cuota antes (para poder deshacerlo).
  final int? settledFromAmount;

  /// Pagada por completo antes de la última cuota: ya no pasa a los meses siguientes.
  bool get isSettled => settledFromAmount != null;

  /// Cuotas que quedan después de esta (0 en la última).
  int get installmentsLeft => hasInstallments ? (installmentTotal! - installmentCurrent!).clamp(0, 1200) : 0;

  /// Lo que falta de la deuda contando esta cuota: valor × cuotas restantes.
  int get remainingDebt => plannedAmount * (installmentsLeft + 1);

  /// Día del mes en que vence el pago (1–31); `null` = sin fecha límite.
  final int? dueDay;

  /// Si no es nulo, [plannedAmount] se recalcula como este % de los ingresos del mes.
  final double? percentOfIncome;

  bool get isPercentOfIncome => percentOfIncome != null;

  /// Valor comprometido; en una bolsa es el tope mensual.
  final int plannedAmount;
  final int? accountId;
  final bool isPaid;
  final int? installmentCurrent;
  final int? installmentTotal;

  /// `false` si el Excel no lo sumaba en el total (respeta el histórico).
  final bool countsInTotal;
  final int sortOrder;
  final int? ruleId;

  bool get hasInstallments => installmentTotal != null && installmentCurrent != null;

  /// "11/24".
  String? get installmentLabel => hasInstallments ? '$installmentCurrent/$installmentTotal' : null;
}

/// Consumo parcial con fecha dentro de una bolsa de gasto.
class Movement {
  const Movement({
    required this.id,
    required this.itemId,
    required this.date,
    required this.amount,
    this.accountId,
    this.note,
    this.outsideIncome = false,
  });

  final int id;
  final int itemId;
  final DateTime date;

  /// Valor consumido (positivo = gasto; negativo = reintegro).
  final int amount;
  final int? accountId;
  final String? note;

  /// Abono que no salió del ingreso del mes (ej. lo puso otra persona): baja lo que falta
  /// del gasto, pero no descuenta del disponible.
  final bool outsideIncome;
}

/// Parte del dinero libre asignada a una quincena y, opcionalmente, a una cuenta.
class FortnightSplit {
  const FortnightSplit({
    required this.id,
    required this.periodId,
    required this.fortnight,
    required this.amount,
    this.accountId,
    this.note,
  });

  final int id;
  final int periodId;

  /// 1 o 2.
  final int fortnight;
  final int amount;
  final int? accountId;
  final String? note;
}

/// Todo lo que pertenece a un periodo.
class PeriodDetail {
  const PeriodDetail({
    required this.period,
    required this.incomes,
    required this.items,
    required this.movements,
    required this.splits,
  });

  final Period period;
  final List<Income> incomes;
  final List<BudgetItem> items;
  final List<Movement> movements;
  final List<FortnightSplit> splits;

  List<BudgetItem> itemsOf(ItemKind kind) => items.where((i) => i.kind == kind).toList();

  List<Movement> movementsOf(int itemId) =>
      movements.where((m) => m.itemId == itemId).toList()..sort((a, b) => b.date.compareTo(a.date));

  /// Suma de los movimientos de un rubro: consumos en una bolsa, abonos en un gasto.
  int movementTotal(int itemId) => movements.where((m) => m.itemId == itemId).fold(0, (s, m) => s + m.amount);

  /// Cuánto se ha pagado de un gasto (no bolsa): todo si está marcado como pagado; si
  /// no, lo abonado (sin pasar del valor del gasto).
  int paidOf(BudgetItem i) => i.isPaid ? i.plannedAmount : movementTotal(i.id).clamp(0, i.plannedAmount);

  /// Parte de un gasto (no bolsa) que se abonó con plata de fuera del ingreso del mes.
  int outsideIncomeOf(BudgetItem i) => i.kind == ItemKind.envelope
      ? 0
      : movements
          .where((m) => m.itemId == i.id && m.outsideIncome)
          .fold(0, (s, m) => s + m.amount)
          .clamp(0, i.plannedAmount);

  /// Lo que falta por pagar de un gasto (no bolsa).
  int remainingOf(BudgetItem i) => i.plannedAmount - paidOf(i);

  BudgetItem? item(int id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }
}

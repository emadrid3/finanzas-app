import 'entities.dart';

/// Estado de una bolsa de gasto: tope, consumido y saldo.
class EnvelopeStatus {
  const EnvelopeStatus({required this.item, required this.spent});

  final BudgetItem item;
  final int spent;

  int get budget => item.plannedAmount;
  int get remaining => budget - spent;
  bool get isOverspent => remaining < 0;

  /// 0..1 (puede superar 1 si hay sobregiro).
  double get progress => budget <= 0 ? (spent > 0 ? 1 : 0) : spent / budget;
}

/// Totales de un mes, con la misma fórmula del Excel:
///
///     Restante = Ingresos − (Gastos fijos + Otros gastos + Ahorros)
///
/// a la que se suman las bolsas de gasto (su tope cuenta como dinero comprometido).
///
/// De cada gasto solo cuenta lo que sale del ingreso del mes: los abonos hechos con otra
/// plata ([Movement.outsideIncome]) no comprometen nada.
class PeriodSummary {
  PeriodSummary._({
    required this.income,
    required this.fixed,
    required this.envelopes,
    required this.subscriptions,
    required this.savings,
    required this.envelopeStatuses,
    required this.fortnight1,
    required this.fortnight2,
    required this.payableTotal,
    required this.paidTotal,
    required this.payableCount,
    required this.paidCount,
  });

  factory PeriodSummary.of(PeriodDetail d) {
    int fromIncome(BudgetItem i) => i.plannedAmount - d.outsideIncomeOf(i);
    int sumKind(ItemKind kind) =>
        d.items.where((i) => i.kind == kind && i.countsInTotal).fold(0, (s, i) => s + fromIncome(i));

    final spentByItem = <int, int>{};
    for (final m in d.movements) {
      spentByItem[m.itemId] = (spentByItem[m.itemId] ?? 0) + m.amount;
    }
    final envelopes = d.items
        .where((i) => i.kind == ItemKind.envelope)
        .map((i) => EnvelopeStatus(item: i, spent: spentByItem[i.id] ?? 0))
        .toList();
    // "Pendiente por pagar" = rubros con checklist sin marcar + lo que queda por gastar de
    // cada bolsa. En las bolsas cada consumo cuenta como pagado; si se sobregira, el total
    // crece con lo realmente gastado (nunca queda pendiente negativo).
    // En los gastos, los abonos parciales también descuentan del pendiente.
    final payable = d.items.where((i) => i.kind != ItemKind.envelope && i.countsInTotal).toList();
    final paid = payable.where((i) => i.isPaid);
    final envelopeTotal = envelopes.fold(0, (s, e) => s + (e.spent > e.budget ? e.spent : e.budget));
    final envelopePaid = envelopes.fold(0, (s, e) => s + (e.spent < 0 ? 0 : e.spent));

    int splitSum(int q) => d.splits.where((s) => s.fortnight == q).fold(0, (a, s) => a + s.amount);

    return PeriodSummary._(
      income: d.incomes.where((i) => i.countsInTotal).fold(0, (s, i) => s + i.amount),
      fixed: sumKind(ItemKind.fixed),
      envelopes: sumKind(ItemKind.envelope),
      subscriptions: sumKind(ItemKind.subscription),
      savings: sumKind(ItemKind.savings),
      envelopeStatuses: envelopes,
      fortnight1: splitSum(1),
      fortnight2: splitSum(2),
      payableTotal: payable.fold(0, (s, i) => s + fromIncome(i)) + envelopeTotal,
      paidTotal: payable.fold(0, (s, i) => s + d.paidOf(i) - d.outsideIncomeOf(i)) + envelopePaid,
      payableCount: payable.length + envelopes.length,
      // Una bolsa cuenta como "pagada" cuando ya se consumió completa.
      paidCount: paid.length + envelopes.where((e) => e.remaining <= 0 && e.budget > 0).length,
    );
  }

  final int income;
  final int fixed;

  /// Suma de los topes de las bolsas.
  final int envelopes;
  final int subscriptions;
  final int savings;
  final List<EnvelopeStatus> envelopeStatuses;
  final int fortnight1;
  final int fortnight2;

  /// Suma de los rubros con checklist (fijos, otros gastos, ahorros) más el tope de las
  /// bolsas (o lo gastado, si se sobregiraron).
  final int payableTotal;

  /// Lo ya marcado como pagado más lo consumido de las bolsas.
  final int paidTotal;
  final int payableCount;
  final int paidCount;

  /// Lo que falta por pagar en el mes; baja cada vez que se marca un rubro como pagado.
  int get pendingToPay => payableTotal - paidTotal;
  int get pendingCount => payableCount - paidCount;

  /// 0..1: proporción ya pagada.
  double get paidRatio => payableTotal <= 0 ? 1 : paidTotal / payableTotal;

  /// Gastos comprometidos: todo lo presupuestado en el mes.
  int get committed => fixed + envelopes + subscriptions + savings;

  /// Saldo disponible = Ingresos − Gastos comprometidos ("Restante Mes" del Excel).
  int get available => income - committed;

  /// Lo consumido de las bolsas hasta ahora.
  int get envelopeSpent => envelopeStatuses.fold(0, (s, e) => s + e.spent);

  /// Lo que queda en las bolsas.
  int get envelopeRemaining => envelopes - envelopeSpent;

  /// Excedente ya repartido entre quincenas.
  int get allocatedToFortnights => fortnight1 + fortnight2;

  /// Excedente aún sin asignar a quincena.
  int get unallocated => available - allocatedToFortnights;

  /// Proporción del ingreso comprometida (0..1+).
  double get committedRatio => income <= 0 ? 0 : committed / income;
}

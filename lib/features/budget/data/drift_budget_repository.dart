import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/watch.dart';
import '../../../core/utils/year_month.dart';
import '../../planning/domain/month_draft.dart';
import '../domain/budget_repository.dart';
import '../domain/entities.dart';
import '../domain/income_percentage.dart';

class DriftBudgetRepository implements BudgetRepository {
  DriftBudgetRepository(this._db);

  final AppDatabase _db;

  // ---------------------------------------------------------------- mapeos

  static Period _period(PeriodRow r) => Period(
        id: r.id,
        ym: YearMonth(r.year < 1 ? 1 : r.year, r.month),
        status: PeriodStatus.values.byName(r.status),
        title: r.title,
        sheetName: r.sheetName,
        notes: r.notes,
        closedAt: r.closedAt,
      );

  static Income _income(IncomeRow r) => Income(
        id: r.id,
        periodId: r.periodId,
        name: r.name,
        amount: r.amount,
        accountId: r.accountId,
        countsInTotal: r.countsInTotal,
        ruleId: r.ruleId,
      );

  static BudgetItem _item(BudgetItemRow r) => BudgetItem(
        id: r.id,
        periodId: r.periodId,
        name: r.name,
        kind: ItemKind.values.byName(r.kind),
        plannedAmount: r.plannedAmount,
        accountId: r.accountId,
        isPaid: r.isPaid,
        installmentCurrent: r.installmentCurrent,
        installmentTotal: r.installmentTotal,
        countsInTotal: r.countsInTotal,
        sortOrder: r.sortOrder,
        ruleId: r.ruleId,
        percentOfIncome: r.percentOfIncome,
        dueDay: r.dueDay,
        settledFromAmount: r.settledFromAmount,
      );

  static Movement _movement(MovementRow r) => Movement(
        id: r.id,
        itemId: r.itemId,
        date: r.date,
        amount: r.amount,
        accountId: r.accountId,
        note: r.note,
        outsideIncome: r.outsideIncome,
      );

  static FortnightSplit _split(FortnightSplitRow r) => FortnightSplit(
        id: r.id,
        periodId: r.periodId,
        fortnight: r.fortnight,
        amount: r.amount,
        accountId: r.accountId,
        note: r.note,
      );

  List<TableInfo> get _detailTables =>
      [_db.periods, _db.incomes, _db.budgetItems, _db.movements, _db.fortnightSplits];

  // ---------------------------------------------------------------- lectura

  @override
  Stream<List<Period>> watchPeriods() {
    final q = _db.select(_db.periods)
      ..orderBy([(p) => OrderingTerm.asc(p.year), (p) => OrderingTerm.asc(p.month)]);
    return q.watch().map((rows) => rows.map(_period).toList());
  }

  @override
  Future<List<Period>> getPeriods() async {
    final q = _db.select(_db.periods)
      ..orderBy([(p) => OrderingTerm.asc(p.year), (p) => OrderingTerm.asc(p.month)]);
    return (await q.get()).map(_period).toList();
  }

  @override
  Future<PeriodDetail?> getPeriodDetail(int periodId) async {
    final p = await (_db.select(_db.periods)..where((t) => t.id.equals(periodId))).getSingleOrNull();
    if (p == null) return null;
    final incomes = await (_db.select(_db.incomes)
          ..where((t) => t.periodId.equals(periodId))
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
    final items = await (_db.select(_db.budgetItems)
          ..where((t) => t.periodId.equals(periodId))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder), (t) => OrderingTerm.asc(t.id)]))
        .get();
    final itemIds = items.map((i) => i.id).toList();
    final movements = itemIds.isEmpty
        ? <MovementRow>[]
        : await (_db.select(_db.movements)..where((t) => t.itemId.isIn(itemIds))).get();
    final splits = await (_db.select(_db.fortnightSplits)..where((t) => t.periodId.equals(periodId))).get();
    return PeriodDetail(
      period: _period(p),
      incomes: incomes.map(_income).toList(),
      items: items.map(_item).toList(),
      movements: movements.map(_movement).toList(),
      splits: splits.map(_split).toList(),
    );
  }

  @override
  Stream<PeriodDetail?> watchPeriodDetail(int periodId) =>
      watchTables(_db, _detailTables, () => getPeriodDetail(periodId));

  @override
  Stream<List<PeriodDetail>> watchAllDetails() => watchTables(_db, _detailTables, _loadAllDetails);

  Future<List<PeriodDetail>> _loadAllDetails() async {
    final periods = await (_db.select(_db.periods)
          ..where((p) => p.status.equals(PeriodStatus.template.name).not())
          ..orderBy([(p) => OrderingTerm.asc(p.year), (p) => OrderingTerm.asc(p.month)]))
        .get();
    final incomes = await _db.select(_db.incomes).get();
    final items = await (_db.select(_db.budgetItems)
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder), (t) => OrderingTerm.asc(t.id)]))
        .get();
    final movements = await _db.select(_db.movements).get();
    final splits = await _db.select(_db.fortnightSplits).get();

    final itemPeriod = {for (final i in items) i.id: i.periodId};
    Map<int, List<T>> group<T>(Iterable<T> xs, int? Function(T) key) {
      final map = <int, List<T>>{};
      for (final x in xs) {
        final k = key(x);
        if (k != null) (map[k] ??= []).add(x);
      }
      return map;
    }

    final incByP = group(incomes.map(_income), (i) => i.periodId);
    final itemsByP = group(items.map(_item), (i) => i.periodId);
    final movByP = group(movements.map(_movement), (m) => itemPeriod[m.itemId]);
    final splitByP = group(splits.map(_split), (s) => s.periodId);

    return [
      for (final p in periods)
        PeriodDetail(
          period: _period(p),
          incomes: incByP[p.id] ?? const [],
          items: itemsByP[p.id] ?? const [],
          movements: movByP[p.id] ?? const [],
          splits: splitByP[p.id] ?? const [],
        ),
    ];
  }

  @override
  Future<Period?> findPeriod(YearMonth ym) async {
    final row = await (_db.select(_db.periods)
          ..where((p) => p.year.equals(ym.year) & p.month.equals(ym.month)))
        .getSingleOrNull();
    return row == null ? null : _period(row);
  }

  // ---------------------------------------------------------------- escritura

  @override
  Future<void> saveIncome(Income i) async {
    final c = IncomesCompanion(
      periodId: Value(i.periodId),
      name: Value(i.name),
      amount: Value(i.amount),
      accountId: Value(i.accountId),
      countsInTotal: Value(i.countsInTotal),
      ruleId: Value(i.ruleId),
    );
    await _db.transaction(() async {
      if (i.id == 0) {
        await _db.into(_db.incomes).insert(c);
      } else {
        await (_db.update(_db.incomes)..where((t) => t.id.equals(i.id))).write(c);
      }
      await recalculatePercentItems(i.periodId);
    });
  }

  @override
  Future<void> deleteIncome(int id) => _db.transaction(() async {
        final row = await (_db.select(_db.incomes)..where((t) => t.id.equals(id))).getSingleOrNull();
        await (_db.delete(_db.incomes)..where((t) => t.id.equals(id))).go();
        if (row != null) await recalculatePercentItems(row.periodId);
      });

  /// Recalcula los rubros "% de ingresos" (diezmo) de un mes que aún se edita.
  /// Los meses cerrados conservan el valor con que se archivaron.
  Future<void> recalculatePercentItems(int periodId) async {
    final period = await (_db.select(_db.periods)..where((t) => t.id.equals(periodId))).getSingleOrNull();
    if (period == null || period.status == PeriodStatus.closed.name) return;
    final incomes = await (_db.select(_db.incomes)
          ..where((t) => t.periodId.equals(periodId) & t.countsInTotal.equals(true)))
        .get();
    final total = incomes.fold<int>(0, (s, r) => s + r.amount);
    final items = await (_db.select(_db.budgetItems)
          ..where((t) => t.periodId.equals(periodId) & t.percentOfIncome.isNotNull()))
        .get();
    for (final it in items) {
      final amount = amountFromPercent(total, it.percentOfIncome!);
      if (amount != it.plannedAmount) {
        await (_db.update(_db.budgetItems)..where((t) => t.id.equals(it.id)))
            .write(BudgetItemsCompanion(plannedAmount: Value(amount)));
      }
    }
  }

  @override
  Future<void> saveItem(BudgetItem i) async {
    final c = BudgetItemsCompanion(
      periodId: Value(i.periodId),
      name: Value(i.name),
      kind: Value(i.kind.name),
      plannedAmount: Value(i.plannedAmount),
      accountId: Value(i.accountId),
      isPaid: Value(i.isPaid),
      installmentCurrent: Value(i.installmentCurrent),
      installmentTotal: Value(i.installmentTotal),
      countsInTotal: Value(i.countsInTotal),
      sortOrder: Value(i.sortOrder),
      ruleId: Value(i.ruleId),
      percentOfIncome: Value(i.percentOfIncome),
      dueDay: Value(i.dueDay),
    );
    await _db.transaction(() async {
      if (i.id == 0) {
        await _db.into(_db.budgetItems).insert(c);
      } else {
        final before = await (_db.select(_db.budgetItems)..where((t) => t.id.equals(i.id))).getSingleOrNull();
        await (_db.update(_db.budgetItems)..where((t) => t.id.equals(i.id))).write(c);
        // Si cambió el valor, los abonos vuelven a decidir si quedó pagado.
        if (before != null && before.plannedAmount != i.plannedAmount) await _syncPaidFromPayments(i.id);
      }
      if (i.isPercentOfIncome) await recalculatePercentItems(i.periodId);
    });
  }

  @override
  Future<void> deleteItem(int id) => (_db.delete(_db.budgetItems)..where((t) => t.id.equals(id))).go();

  @override
  Future<void> setItemPaid(int id, bool paid) =>
      (_db.update(_db.budgetItems)..where((t) => t.id.equals(id))).write(BudgetItemsCompanion(isPaid: Value(paid)));

  @override
  Future<void> settleItem(int id, int totalPaid) => _db.transaction(() async {
        final row = await (_db.select(_db.budgetItems)..where((t) => t.id.equals(id))).getSingle();
        await (_db.update(_db.budgetItems)..where((t) => t.id.equals(id))).write(BudgetItemsCompanion(
          settledFromAmount: Value(row.settledFromAmount ?? row.plannedAmount),
          plannedAmount: Value(totalPaid),
          isPaid: const Value(true),
        ));
      });

  @override
  Future<void> unsettleItem(int id) => _db.transaction(() async {
        final row = await (_db.select(_db.budgetItems)..where((t) => t.id.equals(id))).getSingle();
        if (row.settledFromAmount == null) return;
        await (_db.update(_db.budgetItems)..where((t) => t.id.equals(id))).write(BudgetItemsCompanion(
          plannedAmount: Value(row.settledFromAmount!),
          settledFromAmount: const Value(null),
          isPaid: const Value(false),
        ));
        await _syncPaidFromPayments(id); // si los abonos cubren la cuota, sigue pagada
      });

  @override
  Future<void> saveMovement(Movement m) async {
    final c = MovementsCompanion(
      itemId: Value(m.itemId),
      date: Value(m.date),
      amount: Value(m.amount),
      accountId: Value(m.accountId),
      note: Value(m.note),
      outsideIncome: Value(m.outsideIncome),
    );
    await _db.transaction(() async {
      final previousItem = m.id == 0
          ? null
          : (await (_db.select(_db.movements)..where((t) => t.id.equals(m.id))).getSingleOrNull())?.itemId;
      if (m.id == 0) {
        await _db.into(_db.movements).insert(c);
      } else {
        await (_db.update(_db.movements)..where((t) => t.id.equals(m.id))).write(c);
      }
      await _syncPaidFromPayments(m.itemId);
      if (previousItem != null && previousItem != m.itemId) await _syncPaidFromPayments(previousItem);
    });
  }

  @override
  Future<void> deleteMovement(int id) => _db.transaction(() async {
        final row = await (_db.select(_db.movements)..where((t) => t.id.equals(id))).getSingleOrNull();
        await (_db.delete(_db.movements)..where((t) => t.id.equals(id))).go();
        if (row != null) await _syncPaidFromPayments(row.itemId);
      });

  /// En un gasto (no bolsa), los abonos deciden si está pagado: queda pagado cuando lo
  /// abonado cubre el valor, y vuelve a pendiente si se borra un abono.
  Future<void> _syncPaidFromPayments(int itemId) async {
    final item = await (_db.select(_db.budgetItems)..where((t) => t.id.equals(itemId))).getSingleOrNull();
    if (item == null || item.kind == ItemKind.envelope.name) return;
    final rows = await (_db.select(_db.movements)..where((t) => t.itemId.equals(itemId))).get();
    if (rows.isEmpty) return; // sin abonos: manda el check manual
    final total = rows.fold(0, (s, r) => s + r.amount);
    final paid = total >= item.plannedAmount;
    if (paid != item.isPaid) await setItemPaid(itemId, paid);
  }

  @override
  Future<void> saveSplit(FortnightSplit s) async {
    final c = FortnightSplitsCompanion(
      periodId: Value(s.periodId),
      fortnight: Value(s.fortnight),
      amount: Value(s.amount),
      accountId: Value(s.accountId),
      note: Value(s.note),
    );
    if (s.id == 0) {
      await _db.into(_db.fortnightSplits).insert(c);
    } else {
      await (_db.update(_db.fortnightSplits)..where((t) => t.id.equals(s.id))).write(c);
    }
  }

  @override
  Future<void> deleteSplit(int id) => (_db.delete(_db.fortnightSplits)..where((t) => t.id.equals(id))).go();

  @override
  Future<void> updateNotes(int periodId, String? notes) =>
      (_db.update(_db.periods)..where((t) => t.id.equals(periodId))).write(PeriodsCompanion(notes: Value(notes)));

  @override
  Future<int> upsertPeriodFromDraft(MonthDraft draft, PeriodStatus status) {
    return _db.transaction(() async {
      final existing = await findPeriod(draft.ym);
      final int periodId;
      if (existing == null) {
        periodId = await _db.into(_db.periods).insert(PeriodsCompanion.insert(
              year: draft.ym.year,
              month: draft.ym.month,
              status: status.name,
            ));
      } else {
        periodId = existing.id;
        await (_db.update(_db.periods)..where((t) => t.id.equals(periodId)))
            .write(PeriodsCompanion(status: Value(status.name), closedAt: const Value(null)));
        await (_db.delete(_db.incomes)..where((t) => t.periodId.equals(periodId))).go();
        await (_db.delete(_db.budgetItems)..where((t) => t.periodId.equals(periodId))).go();
      }
      var order = 0;
      await _db.batch((b) {
        for (final l in draft.included) {
          if (l.isIncome) {
            b.insert(
              _db.incomes,
              IncomesCompanion.insert(
                periodId: periodId,
                name: l.name,
                amount: l.amount,
                accountId: Value(l.accountId),
                ruleId: Value(l.ruleId),
              ),
            );
          } else {
            b.insert(
              _db.budgetItems,
              BudgetItemsCompanion.insert(
                periodId: periodId,
                name: l.name,
                kind: l.kind!.name,
                plannedAmount: draft.amountOf(l),
                accountId: Value(l.accountId),
                installmentCurrent: Value(l.installmentCurrent),
                installmentTotal: Value(l.installmentTotal),
                sortOrder: Value(order++),
                ruleId: Value(l.ruleId),
                percentOfIncome: Value(l.percentOfIncome),
                dueDay: Value(l.dueDay),
              ),
            );
          }
        }
      });
      return periodId;
    });
  }

  @override
  Future<void> setStatus(int periodId, PeriodStatus status) =>
      (_db.update(_db.periods)..where((t) => t.id.equals(periodId))).write(PeriodsCompanion(
        status: Value(status.name),
        closedAt: Value(status == PeriodStatus.closed ? DateTime.now() : null),
      ));

  @override
  Future<void> deletePeriod(int periodId) => (_db.delete(_db.periods)..where((t) => t.id.equals(periodId))).go();
}

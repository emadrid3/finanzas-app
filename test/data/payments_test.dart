import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzas_personales/core/backup/backup_service.dart';
import 'package:finanzas_personales/core/database/app_database.dart';
import 'package:finanzas_personales/core/seed/seed_loader.dart';
import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/budget/data/drift_budget_repository.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:finanzas_personales/features/budget/domain/period_summary.dart';
import 'package:finanzas_personales/features/planning/application/period_service.dart';
import 'package:finanzas_personales/features/planning/data/drift_planning_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/sample_seed.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late DriftBudgetRepository budget;
  late int dec;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await SeedLoader(db).importJson(sampleSeed());
    budget = DriftBudgetRepository(db);
    final service = PeriodService(budget, DriftPlanningRepository(db));
    dec = await service.startMonth(await service.draftFor(const YearMonth(2026, 12)));
  });
  tearDown(() => db.close());

  Future<PeriodDetail> detail() async => (await budget.getPeriodDetail(dec))!;
  Future<BudgetItem> rent() async => (await detail()).items.firstWhere((i) => i.name == 'Arriendo'); // 900.000

  test('un abono baja el pendiente; al completar el valor queda pagado solo', () async {
    final before = PeriodSummary.of(await detail()).pendingToPay;
    final r = await rent();
    await budget.saveMovement(Movement(id: 0, itemId: r.id, date: DateTime(2026, 12, 6), amount: 100000));

    var d = await detail();
    expect(d.paidOf(await rent()), 100000);
    expect(d.remainingOf(await rent()), 800000);
    expect((await rent()).isPaid, isFalse);
    expect(PeriodSummary.of(d).pendingToPay, before - 100000);

    await budget.saveMovement(Movement(id: 0, itemId: r.id, date: DateTime(2026, 12, 20), amount: 800000));
    d = await detail();
    expect((await rent()).isPaid, isTrue);
    expect(PeriodSummary.of(d).pendingToPay, before - 900000);

    // Borrar un abono lo devuelve a pendiente con lo que falta.
    await budget.deleteMovement(d.movementsOf(r.id).first.id);
    d = await detail();
    expect((await rent()).isPaid, isFalse);
    expect(d.remainingOf(await rent()), 800000);
  });

  test('marcar pagado a mano con abonos parciales cuenta el valor completo', () async {
    final r = await rent();
    await budget.saveMovement(Movement(id: 0, itemId: r.id, date: DateTime(2026, 12, 6), amount: 100000));
    await budget.setItemPaid(r.id, true);
    final d = await detail();
    expect(d.remainingOf(await rent()), 0);
  });

  test('si sube el valor del gasto, deja de estar pagado', () async {
    final r = await rent();
    await budget.saveMovement(Movement(id: 0, itemId: r.id, date: DateTime(2026, 12, 6), amount: 900000));
    expect((await rent()).isPaid, isTrue);
    final x = await rent();
    await budget.saveItem(BudgetItem(
        id: x.id, periodId: x.periodId, name: x.name, kind: x.kind, plannedAmount: 1000000, isPaid: true));
    expect((await rent()).isPaid, isFalse);
    expect((await detail()).remainingOf(await rent()), 100000);
  });

  test('abonos que no salen del ingreso: bajan la deuda y liberan el disponible', () async {
    final r = await rent();
    final before = PeriodSummary.of(await detail());
    Future<void> pay(int amount, {required bool outside}) => budget.saveMovement(Movement(
        id: 0, itemId: r.id, date: DateTime(2026, 12, 6), amount: amount, outsideIncome: outside));

    await pay(500000, outside: true);
    await pay(200000, outside: true);
    final d = await detail();
    final s = PeriodSummary.of(d);
    expect(d.remainingOf(await rent()), 200000);
    expect(s.available, before.available + 700000);
    expect(s.pendingToPay, before.pendingToPay - 700000);
    expect(s.paidTotal, before.paidTotal); // no lo pagó mi ingreso
    expect(s.paidTotal + s.pendingToPay + s.available, s.income);

    // Lo que falta sí sale de mi ingreso.
    await pay(200000, outside: false);
    final after = PeriodSummary.of(await detail());
    expect((await rent()).isPaid, isTrue);
    expect(after.available, s.available);
    expect(after.paidTotal, before.paidTotal + 200000);
  });

  test('una base y una copia de la versión anterior se abren con todos los abonos contando', () async {
    final r = await rent();
    await budget.saveMovement(Movement(id: 0, itemId: r.id, date: DateTime(2026, 12, 6), amount: 100000));
    final backup = BackupService(db);
    final old = await backup.exportJson();
    old['schemaVersion'] = 4;
    for (final m in (old['tables'] as Map)['movements'] as List) {
      (m as Map).remove('outsideIncome');
    }
    await backup.importJson(backup.decode(utf8.encode(jsonEncode(old))));
    expect((await detail()).movements.single.outsideIncome, isFalse);

    await db.customStatement('ALTER TABLE movements DROP COLUMN outside_income');
    await db.migration.onUpgrade(db.createMigrator(), 4, 5);
    expect((await detail()).movements.single.outsideIncome, isFalse);
  });
}

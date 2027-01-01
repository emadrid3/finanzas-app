import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzas_personales/core/database/app_database.dart';
import 'package:finanzas_personales/core/seed/seed_loader.dart';
import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/budget/data/drift_budget_repository.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:finanzas_personales/features/planning/application/period_service.dart';
import 'package:finanzas_personales/features/planning/data/drift_planning_repository.dart';
import 'package:finanzas_personales/features/planning/domain/recurring_rule.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/sample_seed.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('el día de pago se guarda y pasa al mes siguiente (y desde una regla)', () async {
    final db = AppDatabase(NativeDatabase.memory());
    await SeedLoader(db).importJson(sampleSeed());
    final budget = DriftBudgetRepository(db);
    final planning = DriftPlanningRepository(db);
    final service = PeriodService(budget, planning);

    final dec = await service.startMonth(await service.draftFor(const YearMonth(2026, 12)));
    final rent = (await budget.getPeriodDetail(dec))!.items.firstWhere((i) => i.name == 'Arriendo');
    await budget.saveItem(BudgetItem(
        id: rent.id, periodId: rent.periodId, name: rent.name, kind: rent.kind,
        plannedAmount: rent.plannedAmount, dueDay: 5));
    expect((await budget.getPeriodDetail(dec))!.items.firstWhere((i) => i.name == 'Arriendo').dueDay, 5);

    await planning.saveRule(const RecurringRule(
        id: 0, target: RuleTarget.fixed, name: 'Internet', amount: 90000, start: YearMonth(2027, 2), dueDay: 18));
    final feb = await service.draftFor(const YearMonth(2027, 2));
    expect(feb.lines.firstWhere((l) => l.name == 'Internet').dueDay, 18);

    final next = await service.draftFor(const YearMonth(2027, 1));
    expect(next.lines.firstWhere((l) => l.name == 'Arriendo').dueDay, isNull,
        reason: 'enero ya estaba planeado: conserva sus propias líneas');
    final jan = await service.closeAndStartNext(dec, await service.draftFor(const YearMonth(2027, 3)));
    final mar = (await budget.getPeriodDetail(jan))!;
    expect(mar.items.firstWhere((i) => i.name == 'Arriendo').dueDay, 5);
    await db.close();
  });

  test('migración v2 → v3: agrega la fecha de pago sin perder datos', () async {
    final dir = Directory.systemTemp.createTempSync('finanzas_v3');
    final file = File('${dir.path}/db.sqlite');
    final v2 = AppDatabase(NativeDatabase(file));
    await SeedLoader(v2).importJson(sampleSeed());
    await v2.customStatement('ALTER TABLE budget_items DROP COLUMN due_day');
    await v2.customStatement('ALTER TABLE budget_items DROP COLUMN settled_from_amount');
    await v2.customStatement('ALTER TABLE recurring_rules DROP COLUMN due_day');
    await v2.customStatement('ALTER TABLE movements DROP COLUMN outside_income');
    await v2.customStatement('PRAGMA user_version = 2');
    final before = (await v2.select(v2.budgetItems).get()).length;
    await v2.close();

    final v3 = AppDatabase(NativeDatabase(file));
    final items = await v3.select(v3.budgetItems).get();
    expect(items, hasLength(before));
    expect(items.every((i) => i.dueDay == null), isTrue);
    await v3.close();
    dir.deleteSync(recursive: true);
  });

  test('migración v3 → v4: agrega "pagada por completo" sin perder datos', () async {
    final dir = Directory.systemTemp.createTempSync('finanzas_v4');
    final file = File('${dir.path}/db.sqlite');
    final v3 = AppDatabase(NativeDatabase(file));
    await SeedLoader(v3).importJson(sampleSeed());
    await v3.customStatement('ALTER TABLE budget_items DROP COLUMN settled_from_amount');
    await v3.customStatement('ALTER TABLE movements DROP COLUMN outside_income');
    await v3.customStatement('PRAGMA user_version = 3');
    final before = (await v3.select(v3.budgetItems).get()).length;
    await v3.close();

    final v4 = AppDatabase(NativeDatabase(file));
    final items = await v4.select(v4.budgetItems).get();
    expect(items, hasLength(before));
    expect(items.every((i) => i.settledFromAmount == null), isTrue);
    await v4.close();
    dir.deleteSync(recursive: true);
  });
}

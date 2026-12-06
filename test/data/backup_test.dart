import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzas_personales/core/backup/backup_service.dart';
import 'package:finanzas_personales/core/database/app_database.dart';
import 'package:finanzas_personales/core/seed/seed_loader.dart';
import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/accounts/data/drift_accounts_repository.dart';
import 'package:finanzas_personales/features/accounts/domain/account.dart';
import 'package:finanzas_personales/features/budget/data/drift_budget_repository.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:finanzas_personales/features/planning/application/period_service.dart';
import 'package:finanzas_personales/features/planning/data/drift_planning_repository.dart';
import 'package:finanzas_personales/features/planning/domain/recurring_rule.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/sample_seed.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final seed = sampleSeed();
  final fixedNow = DateTime(2026, 12, 6, 10);

  /// Base con historial + uso real del mes: mes abierto, consumo, quincena, bolsillo y regla.
  Future<AppDatabase> usedDatabase() async {
    final db = AppDatabase(NativeDatabase.memory());
    await SeedLoader(db).importJson(seed);
    final budget = DriftBudgetRepository(db);
    final service = PeriodService(budget, DriftPlanningRepository(db));
    final accounts = DriftAccountsRepository(db);

    // Bolsillo cuyo padre tiene id mayor: prueba que las llaves foráneas se validen al final.
    await accounts.saveAccount(const Account(id: 0, name: 'Gasolina', type: AccountType.pocket, parentId: 1));
    final pocketId = (await db.select(db.accounts).get()).last.id;
    await accounts.saveAccount(const Account(id: 0, name: 'Davivienda', type: AccountType.bank));
    final pocketParent = (await db.select(db.accounts).get()).last.id;
    await db.customStatement('UPDATE accounts SET parent_id = $pocketParent WHERE id = $pocketId');
    expect(pocketParent, greaterThan(pocketId));

    final id = await service.startMonth(await service.draftFor(const YearMonth(2026, 12)));
    final d = (await budget.getPeriodDetail(id))!;
    final gas = d.items.firstWhere((i) => i.kind == ItemKind.envelope);
    await budget.saveMovement(Movement(id: 0, itemId: gas.id, date: DateTime(2026, 12, 5), amount: 100000, note: 'Tanqueo'));
    await budget.saveSplit(FortnightSplit(id: 0, periodId: id, fortnight: 1, amount: 50000, accountId: pocketParent));
    await budget.setItemPaid(d.items.first.id, true);
    await DriftPlanningRepository(db).saveRule(const RecurringRule(
        id: 0, target: RuleTarget.fixed, name: 'Diezmo', amount: 0, start: YearMonth(2027, 2), percentOfIncome: 10));
    await db.setSetting('theme.mode', 'dark');
    return db;
  }

  test('exportar → importar en otro dispositivo reproduce exactamente los datos', () async {
    final source = await usedDatabase();
    final exported = await BackupService(source).exportJson(now: fixedNow);
    final bytes = utf8.encode(jsonEncode(exported));

    final target = AppDatabase(NativeDatabase.memory()); // "otro dispositivo", vacío
    await target.setSetting('theme.mode', 'light');
    final svc = BackupService(target);
    await svc.importJson(svc.decode(bytes));

    final reExported = await svc.exportJson(now: fixedNow);
    expect(reExported, exported);
    // La preferencia de tema es del dispositivo: no se sobrescribe.
    expect(await target.getSetting('theme.mode'), 'light');
    // Al reabrir, no se vuelve a cargar el Excel encima.
    expect(await SeedLoader(target).seedIfNeeded(), isFalse);

    final info = svc.inspect(exported);
    expect(info.months, 4); // 3 de ejemplo + diciembre abierto
    expect(info.firstPeriod, const YearMonth(2026, 10));
    expect(info.lastPeriod, const YearMonth(2027, 1));
    expect(info.movements, 1);
    await source.close();
    await target.close();
  });

  test('rechaza archivos que no son copias o de una versión más nueva', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final svc = BackupService(db);
    expect(() => svc.decode(utf8.encode('hola')), throwsFormatException);
    expect(() => svc.decode(utf8.encode('{"format":"otra-app","tables":{}}')), throwsFormatException);
    expect(
      () => svc.decode(utf8.encode(jsonEncode({'format': BackupService.format, 'schemaVersion': 99, 'tables': {}}))),
      throwsFormatException,
    );
    await db.close();
  });

  test('una copia dañada no borra nada (transacción)', () async {
    final db = await usedDatabase();
    final svc = BackupService(db);
    final before = await svc.exportJson(now: fixedNow);

    final broken = jsonDecode(jsonEncode(before)) as Map<String, dynamic>;
    // Un rubro sin nombre (columna obligatoria) a mitad de la importación.
    ((broken['tables'] as Map)['budget_items'] as List).first.remove('name');
    await expectLater(svc.importJson(broken), throwsFormatException);

    expect(await svc.exportJson(now: fixedNow), before);
    await db.close();
  });
}

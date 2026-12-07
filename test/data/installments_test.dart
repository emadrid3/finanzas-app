import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzas_personales/core/database/app_database.dart';
import 'package:finanzas_personales/core/seed/seed_loader.dart';
import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/budget/data/drift_budget_repository.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:finanzas_personales/features/planning/application/period_service.dart';
import 'package:finanzas_personales/features/planning/data/drift_planning_repository.dart';
import 'package:finanzas_personales/features/planning/domain/month_draft.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/sample_seed.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late DriftBudgetRepository budget;
  late PeriodService service;
  late int dec;

  const jan = YearMonth(2027, 1);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await SeedLoader(db).importJson(sampleSeed());
    budget = DriftBudgetRepository(db);
    service = PeriodService(budget, DriftPlanningRepository(db));
    dec = await service.startMonth(await service.draftFor(const YearMonth(2026, 12)));
    // Enero ya planeado, como en los datos reales: Natillera atrasada en 2/12 y una
    // compra que solo existe en enero.
    await budget.upsertPeriodFromDraft(
      const MonthDraft(
        ym: jan,
        lines: [
          DraftLine(
            name: 'Natillera personal',
            amount: 100000,
            kind: ItemKind.fixed,
            installmentCurrent: 2,
            installmentTotal: 12,
          ),
          DraftLine(
            name: 'Cuota play (Jireh)',
            amount: 800000,
            kind: ItemKind.fixed,
            installmentCurrent: 1,
            installmentTotal: 2,
          ),
        ],
      ),
      PeriodStatus.planned,
    );
    for (var m = 1; m <= 3; m++) {
      await budget.upsertPeriodFromDraft(MonthDraft(ym: jan.plus(m), lines: const []), PeriodStatus.planned);
    }
  });
  tearDown(() => db.close());

  Future<int> addToDec(String name, int amount, int cur, int total) async {
    await budget.saveItem(
      BudgetItem(
        id: 0,
        periodId: dec,
        name: name,
        kind: ItemKind.fixed,
        plannedAmount: amount,
        installmentCurrent: cur,
        installmentTotal: total,
      ),
    );
    return (await budget.getPeriodDetail(dec))!.items.firstWhere((i) => i.name == name).id;
  }

  /// "Nombre cuota/total" de las compras en cuotas de cada mes planeado.
  Future<List<String>> installments(YearMonth ym) async {
    final p = (await budget.findPeriod(ym))!;
    return [
      for (final i in (await budget.getPeriodDetail(p.id))!.items)
        if (i.hasInstallments) '${i.name} ${i.installmentLabel}',
    ]..sort();
  }

  test('una compra 1/4 en diciembre sigue sola: enero 2/4, febrero 3/4, marzo 4/4, abril ya no', () async {
    await addToDec('CUOTA NEQUI', 800000, 1, 4);
    await addToDec('Natillera Personal', 100000, 3, 12);
    await service.syncInstallmentsForward(dec);

    // (Los datos de ejemplo ya traen su propia "Natillera 3/12", que también sigue.)
    expect(await installments(jan), [
      'CUOTA NEQUI 2/4',
      'Cuota play (Jireh) 1/2', // la de enero se conserva
      'Natillera 4/12',
      'Natillera personal 4/12', // se corrigió (estaba en 2/12)
    ]);
    expect(await installments(jan.plus(1)), [
      'CUOTA NEQUI 3/4',
      'Cuota play (Jireh) 2/2',
      'Natillera 5/12',
      'Natillera personal 5/12',
    ]);
    expect(await installments(jan.plus(2)), ['CUOTA NEQUI 4/4', 'Natillera 6/12', 'Natillera personal 6/12']);
    expect(await installments(jan.plus(3)), ['Natillera 7/12', 'Natillera personal 7/12']);
  });

  test('pagar por completo: termina en diciembre, sale de los meses siguientes y se puede deshacer', () async {
    final id = await addToDec('CUOTA NEQUI', 800000, 1, 4);
    await service.syncInstallmentsForward(dec);
    final item = (await budget.getPeriodDetail(dec))!.item(id)!;
    expect(item.remainingDebt, 3200000); // esta cuota + 3 que faltan

    await service.settleInstallments(item, 3200000);
    var nequi = (await budget.getPeriodDetail(dec))!.item(id)!;
    expect(nequi.isSettled, isTrue);
    expect(nequi.isPaid, isTrue);
    expect(nequi.plannedAmount, 3200000);
    expect(nequi.installmentLabel, '1/4'); // se ve en qué cuota iba
    for (var m = 0; m < 3; m++) {
      expect(await installments(jan.plus(m)), isNot(contains(startsWith('CUOTA NEQUI'))));
    }

    await service.unsettleInstallments(nequi);
    nequi = (await budget.getPeriodDetail(dec))!.item(id)!;
    expect(nequi.isSettled, isFalse);
    expect(nequi.isPaid, isFalse);
    expect(nequi.plannedAmount, 800000);
    expect(await installments(jan), contains('CUOTA NEQUI 2/4'));
  });

  test('al cerrar diciembre e iniciar enero (planeado), enero llega con las cuotas al día', () async {
    await addToDec('CUOTA NEQUI', 800000, 1, 4); // sin sincronizar a propósito
    final draft = await service.draftFor(jan);
    final names = [
      for (final l in draft.lines)
        if (l.installmentTotal != null) '${l.name} ${l.installmentCurrent}/${l.installmentTotal}',
    ];
    expect(names, containsAll(['CUOTA NEQUI 2/4', 'Cuota play (Jireh) 1/2']));
  });

  test('abrir enero desde la pestaña Meses también trae las cuotas de diciembre', () async {
    await addToDec('CUOTA NEQUI', 800000, 1, 4); // sin sincronizar a propósito
    final janId = (await budget.findPeriod(jan))!.id;
    await service.activate(janId, currentOpenBecomes: PeriodStatus.closed);
    expect(await installments(jan), contains('CUOTA NEQUI 2/4'));
  });

  test('una compra pagada por completo no pasa al mes siguiente al cerrar', () async {
    final id = await addToDec('CUOTA NEQUI', 800000, 1, 4);
    await budget.settleItem(id, 3200000);
    await budget.deletePeriod((await budget.findPeriod(jan))!.id); // enero aún no existe
    final draft = await service.draftFor(jan);
    expect(draft.lines.map((l) => l.name), isNot(contains('CUOTA NEQUI')));
  });
}

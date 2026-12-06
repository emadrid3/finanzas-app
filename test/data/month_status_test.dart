import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzas_personales/core/database/app_database.dart';
import 'package:finanzas_personales/core/seed/seed_loader.dart';
import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/budget/data/drift_budget_repository.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:finanzas_personales/features/planning/application/period_service.dart';
import 'package:finanzas_personales/features/planning/data/drift_planning_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/sample_seed.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final seed = sampleSeed();

  late AppDatabase db;
  late DriftBudgetRepository budget;
  late PeriodService service;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await SeedLoader(db).importJson(seed);
    budget = DriftBudgetRepository(db);
    service = PeriodService(budget, DriftPlanningRepository(db));
  });
  tearDown(() => db.close());

  Future<PeriodStatus> statusOf(YearMonth ym) async => (await budget.findPeriod(ym))!.status;

  test('cerré diciembre por error y abrí enero: reabrir diciembre y devolver enero a planeado', () async {
    final dec = await service.startMonth(await service.draftFor(const YearMonth(2026, 12)));
    final gas = (await budget.getPeriodDetail(dec))!.items.firstWhere((i) => i.kind == ItemKind.envelope);
    await budget.saveMovement(Movement(id: 0, itemId: gas.id, date: DateTime(2026, 12, 5), amount: 100000));
    final jan = await service.closeAndStartNext(dec, await service.draftFor(const YearMonth(2027, 1)));
    await budget.setItemPaid((await budget.getPeriodDetail(jan))!.items.first.id, true);

    // Sin decir qué hacer con enero, no se puede.
    expect(() => service.activate(dec), throwsStateError);

    await service.activate(dec, currentOpenBecomes: PeriodStatus.planned);
    expect(await statusOf(const YearMonth(2026, 12)), PeriodStatus.open);
    expect(await statusOf(const YearMonth(2027, 1)), PeriodStatus.planned);
    // No se pierde nada: el consumo de diciembre ni el pago marcado de enero.
    expect((await budget.getPeriodDetail(dec))!.movements, hasLength(1));
    expect((await budget.getPeriodDetail(jan))!.items.first.isPaid, isTrue);
    expect((await budget.getPeriodDetail(dec))!.period.closedAt, isNull);

    // Más adelante: cerrar diciembre y abrir enero desde el panel, conservando lo marcado.
    await service.activate(jan, currentOpenBecomes: PeriodStatus.closed);
    expect(await statusOf(const YearMonth(2026, 12)), PeriodStatus.closed);
    expect(await statusOf(const YearMonth(2027, 1)), PeriodStatus.open);
    expect((await budget.getPeriodDetail(jan))!.items.first.isPaid, isTrue);
  });

  test('devolver a planeado deja la app sin mes en curso', () async {
    final dec = await service.startMonth(await service.draftFor(const YearMonth(2026, 12)));
    await service.postpone(dec);
    expect(await service.openPeriod(), isNull);
    expect(await statusOf(const YearMonth(2026, 12)), PeriodStatus.planned);
  });
}

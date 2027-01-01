import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzas_personales/app.dart';
import 'package:finanzas_personales/core/database/app_database.dart';
import 'package:finanzas_personales/core/di/providers.dart';
import 'package:finanzas_personales/core/router/app_router.dart';
import 'package:finanzas_personales/core/sync/auto_sync.dart';
import 'package:finanzas_personales/core/sync/github_sync_section.dart';
import 'package:finanzas_personales/core/sync/github_sync_service.dart';
import 'package:finanzas_personales/core/theme/theme_mode_controller.dart';
import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/accounts/domain/account.dart';
import 'package:finanzas_personales/features/budget/domain/budget_repository.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Anota lo que la interfaz pide guardar, sin base de datos.
class FakeBudget implements BudgetRepository {
  final saved = <Movement>[];
  final paid = <int, bool>{};

  @override
  Future<void> saveMovement(Movement movement) async => saved.add(movement);

  @override
  Future<void> setItemPaid(int id, bool paid) async => this.paid[id] = paid;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixedTheme extends ThemeModeController {
  _FixedTheme(this._mode);
  final ThemeMode _mode;
  @override
  ThemeMode build() => _mode;
}

const _january = Period(id: 1, ym: YearMonth(2027, 1), status: PeriodStatus.open);

BudgetItem _item(int id, String name, ItemKind kind, int amount, {bool paid = false, int? day, int? account}) =>
    BudgetItem(
      id: id,
      periodId: 1,
      name: name,
      kind: kind,
      plannedAmount: amount,
      isPaid: paid,
      dueDay: day,
      accountId: account,
    );

Movement _spent(int id, int item, int amount) =>
    Movement(id: id, itemId: item, date: DateTime(2027, 1, 10), amount: amount);

/// Mes de ejemplo (montos inventados), visto el 12 de enero de 2027.
PeriodDetail sampleMonth({List<FortnightSplit> splits = const []}) => PeriodDetail(
      period: _january,
      incomes: const [Income(id: 1, periodId: 1, name: 'Sueldo', amount: 3800000)],
      items: [
        _item(1, 'Mercado', ItemKind.envelope, 500000),
        _item(2, 'Gasolina', ItemKind.envelope, 250000, account: 1),
        _item(3, 'Salidas', ItemKind.envelope, 150000),
        _item(4, 'Arriendo', ItemKind.fixed, 950000, paid: true, day: 5),
        _item(5, 'Diezmo', ItemKind.fixed, 380000, paid: true),
        _item(6, 'Internet', ItemKind.fixed, 85000, day: 13),
        _item(7, 'Tarjeta', ItemKind.fixed, 350000, day: 14),
        _item(8, 'Computador', ItemKind.fixed, 145000, day: 20),
        _item(9, 'Gimnasio', ItemKind.subscription, 90000),
        _item(10, 'Natillera', ItemKind.savings, 300000, day: 25),
      ],
      movements: [_spent(1, 1, 215000), _spent(2, 2, 140000), _spent(3, 3, 132000), _spent(4, 7, 100000)],
      splits: splits,
    );

/// Abre la app completa con [month] como mes en curso y devuelve el repositorio falso.
Future<FakeBudget> pumpApp(
  WidgetTester tester, {
  PeriodDetail? month,
  Size size = const Size(390, 844),
  ThemeMode theme = ThemeMode.light,
}) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final budget = FakeBudget();
  final detail = month ?? sampleMonth();
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  appRouter.go('/');
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      budgetRepositoryProvider.overrideWithValue(budget),
      periodsProvider.overrideWith((ref) => Stream.value([detail.period])),
      periodDetailProvider.overrideWith((ref, id) => Stream.value(detail)),
      allDetailsProvider.overrideWith((ref) => Stream.value([detail])),
      accountsProvider.overrideWith(
          (ref) => Stream.value(const [Account(id: 1, name: 'Nequi', type: AccountType.wallet)])),
      rulesProvider.overrideWith((ref) => Stream.value(const [])),
      todayProvider.overrideWith((ref) => Stream.value(DateTime(2027, 1, 12))),
      themeModeProvider.overrideWith(() => _FixedTheme(theme)),
      autoSyncProvider.overrideWithValue(AutoSync(
        changes: const Stream.empty(),
        connected: () async => false,
        hasPending: () async => false,
        sync: () async => true,
      )),
      githubStatusProvider.overrideWith((ref) async => LocalSyncStatus(
            config: const GithubConfig(repo: 'yo/datos', branch: 'main', path: 'datos.json', token: 't'),
            syncedAt: DateTime(2027, 1, 12),
            version: 7,
          )),
    ],
    child: const FinanzasApp(),
  ));
  await tester.pumpAndSettle();
  return budget;
}

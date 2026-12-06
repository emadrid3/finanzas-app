import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/accounts/data/drift_accounts_repository.dart';
import '../../features/accounts/domain/account.dart';
import '../../features/accounts/domain/accounts_repository.dart';
import '../../features/budget/data/drift_budget_repository.dart';
import '../../features/budget/domain/budget_repository.dart';
import '../../features/budget/domain/entities.dart';
import '../../features/planning/application/period_service.dart';
import '../../features/planning/data/drift_planning_repository.dart';
import '../../features/planning/domain/planning_repository.dart';
import '../../features/planning/domain/recurring_rule.dart';
import '../database/app_database.dart';
import '../seed/seed_loader.dart';

/// Se sobrescribe en `main.dart` con la base ya abierta y sembrada.
final databaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError('databaseProvider'));

final budgetRepositoryProvider =
    Provider<BudgetRepository>((ref) => DriftBudgetRepository(ref.watch(databaseProvider)));

final accountsRepositoryProvider =
    Provider<AccountsRepository>((ref) => DriftAccountsRepository(ref.watch(databaseProvider)));

final planningRepositoryProvider =
    Provider<PlanningRepository>((ref) => DriftPlanningRepository(ref.watch(databaseProvider)));

final periodServiceProvider = Provider<PeriodService>(
  (ref) => PeriodService(ref.watch(budgetRepositoryProvider), ref.watch(planningRepositoryProvider)),
);

final seedLoaderProvider = Provider<SeedLoader>((ref) => SeedLoader(ref.watch(databaseProvider)));

// ----------------------------------------------------------------- lecturas reactivas

final periodsProvider = StreamProvider<List<Period>>((ref) => ref.watch(budgetRepositoryProvider).watchPeriods());

final allDetailsProvider =
    StreamProvider<List<PeriodDetail>>((ref) => ref.watch(budgetRepositoryProvider).watchAllDetails());

final periodDetailProvider = StreamProvider.family<PeriodDetail?, int>(
  (ref, id) => ref.watch(budgetRepositoryProvider).watchPeriodDetail(id),
);

final accountsProvider = StreamProvider<List<Account>>((ref) => ref.watch(accountsRepositoryProvider).watchAccounts());

final rulesProvider = StreamProvider<List<RecurringRule>>((ref) => ref.watch(planningRepositoryProvider).watchRules());

/// El mes en curso, si lo hay.
final openPeriodProvider = Provider<AsyncValue<Period?>>((ref) {
  return ref.watch(periodsProvider).whenData((periods) {
    for (final p in periods) {
      if (p.status == PeriodStatus.open) return p;
    }
    return null;
  });
});

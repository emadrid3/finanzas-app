import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/year_month.dart';
import '../domain/planning_repository.dart';
import '../domain/recurring_rule.dart';

class DriftPlanningRepository implements PlanningRepository {
  DriftPlanningRepository(this._db);

  final AppDatabase _db;

  static RecurringRule _map(RecurringRuleRow r) => RecurringRule(
        id: r.id,
        target: RuleTarget.values.byName(r.target),
        name: r.name,
        amount: r.amount,
        start: YearMonth(r.startYear, r.startMonth),
        durationMonths: r.durationMonths,
        installmentStart: r.installmentStart,
        installmentTotal: r.installmentTotal,
        accountId: r.accountId,
        active: r.active,
        percentOfIncome: r.percentOfIncome,
        dueDay: r.dueDay,
      );

  static RecurringRulesCompanion _companion(RecurringRule r) => RecurringRulesCompanion(
        target: Value(r.target.name),
        name: Value(r.name),
        amount: Value(r.amount),
        startYear: Value(r.start.year),
        startMonth: Value(r.start.month),
        durationMonths: Value(r.durationMonths),
        installmentStart: Value(r.installmentStart),
        installmentTotal: Value(r.installmentTotal),
        accountId: Value(r.accountId),
        active: Value(r.active),
        percentOfIncome: Value(r.percentOfIncome),
        dueDay: Value(r.dueDay),
      );

  SimpleSelectStatement<$RecurringRulesTable, RecurringRuleRow> get _query =>
      _db.select(_db.recurringRules)..orderBy([(r) => OrderingTerm.asc(r.target), (r) => OrderingTerm.asc(r.id)]);

  @override
  Stream<List<RecurringRule>> watchRules() => _query.watch().map((rows) => rows.map(_map).toList());

  @override
  Future<List<RecurringRule>> getRules() async => (await _query.get()).map(_map).toList();

  @override
  Future<void> saveRule(RecurringRule rule) async {
    if (rule.id == 0) {
      await _db.into(_db.recurringRules).insert(_companion(rule));
    } else {
      await (_db.update(_db.recurringRules)..where((t) => t.id.equals(rule.id))).write(_companion(rule));
    }
  }

  @override
  Future<void> saveRules(List<RecurringRule> rules) => _db.transaction(() async {
        for (final r in rules) {
          await saveRule(r);
        }
      });

  @override
  Future<void> deleteRule(int id) => (_db.delete(_db.recurringRules)..where((t) => t.id.equals(id))).go();
}

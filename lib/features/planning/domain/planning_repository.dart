import 'recurring_rule.dart';

abstract interface class PlanningRepository {
  Stream<List<RecurringRule>> watchRules();
  Future<List<RecurringRule>> getRules();
  Future<void> saveRule(RecurringRule rule);
  Future<void> saveRules(List<RecurringRule> rules);
  Future<void> deleteRule(int id);
}

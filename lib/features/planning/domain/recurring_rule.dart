import '../../../core/utils/year_month.dart';
import '../../budget/domain/entities.dart';

/// Qué genera una regla: un ingreso o un rubro de gasto de cierto tipo.
enum RuleTarget {
  income('Ingreso'),
  fixed('Gasto fijo'),
  envelope('Bolsa de gasto'),
  subscription('Otro gasto / suscripción'),
  savings('Ahorro');

  const RuleTarget(this.label);
  final String label;

  bool get isIncome => this == RuleTarget.income;

  ItemKind? get itemKind => switch (this) {
        RuleTarget.income => null,
        RuleTarget.fixed => ItemKind.fixed,
        RuleTarget.envelope => ItemKind.envelope,
        RuleTarget.subscription => ItemKind.subscription,
        RuleTarget.savings => ItemKind.savings,
      };

  static RuleTarget fromKind(ItemKind kind) => switch (kind) {
        ItemKind.fixed => RuleTarget.fixed,
        ItemKind.envelope => RuleTarget.envelope,
        ItemKind.subscription => RuleTarget.subscription,
        ItemKind.savings => RuleTarget.savings,
      };
}

/// Ingreso o gasto programado que se repite mes a mes.
///
/// Ejemplos: "Sueldo base $3.700.000 durante 3 meses desde enero 2027",
/// "Cuota computador $250.000, cuota 12 de 24" (termina sola al llegar a 24/24).
class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.target,
    required this.name,
    required this.amount,
    required this.start,
    this.durationMonths,
    this.installmentStart,
    this.installmentTotal,
    this.accountId,
    this.active = true,
    this.percentOfIncome,
    this.dueDay,
  });

  /// Día del mes en que vence el pago; `null` = sin fecha límite.
  final int? dueDay;

  final int id;
  final RuleTarget target;
  final String name;
  final int amount;
  final YearMonth start;

  /// Número de meses que dura; `null` = indefinida.
  final int? durationMonths;

  /// Cuota con la que arranca en [start] (por defecto 1).
  final int? installmentStart;
  final int? installmentTotal;
  final int? accountId;
  final bool active;

  /// Si no es nulo, el gasto es este % de los ingresos de cada mes (ej. Diezmo 10 %).
  final double? percentOfIncome;

  bool get hasInstallments => installmentTotal != null;

  /// Último mes en que aplica, o `null` si es indefinida.
  YearMonth? get end {
    final byDuration = durationMonths == null ? null : start.plus(durationMonths! - 1);
    final byInstallments =
        installmentTotal == null ? null : start.plus(installmentTotal! - (installmentStart ?? 1));
    if (byDuration == null) return byInstallments;
    if (byInstallments == null) return byDuration;
    return byDuration < byInstallments ? byDuration : byInstallments;
  }

  bool appliesTo(YearMonth ym) {
    if (!active || ym < start) return false;
    final last = end;
    return last == null || ym <= last;
  }

  int? installmentFor(YearMonth ym) =>
      installmentTotal == null ? null : (installmentStart ?? 1) + start.monthsUntil(ym);
}

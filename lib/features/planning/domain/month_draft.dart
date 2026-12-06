import '../../../core/utils/year_month.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/income_percentage.dart';

/// Una línea propuesta para un mes nuevo (ingreso si [kind] es `null`).
class DraftLine {
  const DraftLine({
    required this.name,
    required this.amount,
    this.kind,
    this.accountId,
    this.installmentCurrent,
    this.installmentTotal,
    this.ruleId,
    this.include = true,
    this.percentOfIncome,
    this.dueDay,
  });

  /// Día de pago (1–31) o `null` = sin fecha límite.
  final int? dueDay;

  final String name;
  final int amount;

  /// `null` para ingresos.
  final ItemKind? kind;
  final int? accountId;
  final int? installmentCurrent;
  final int? installmentTotal;
  final int? ruleId;

  /// El usuario puede desmarcar líneas antes de confirmar.
  final bool include;

  /// Si no es nulo, el valor es este % de los ingresos incluidos del borrador.
  final double? percentOfIncome;

  bool get isIncome => kind == null;

  /// [clearPercent] convierte la línea en un valor fijo (al editar el monto a mano).
  DraftLine copyWith({String? name, int? amount, bool? include, int? accountId, bool clearPercent = false}) =>
      DraftLine(
        name: name ?? this.name,
        amount: amount ?? this.amount,
        percentOfIncome: clearPercent ? null : percentOfIncome,
        kind: kind,
        accountId: accountId ?? this.accountId,
        installmentCurrent: installmentCurrent,
        installmentTotal: installmentTotal,
        ruleId: ruleId,
        include: include ?? this.include,
        dueDay: dueDay,
      );
}

/// Propuesta completa de un mes antes de guardarse.
class MonthDraft {
  const MonthDraft({required this.ym, required this.lines});

  final YearMonth ym;
  final List<DraftLine> lines;

  Iterable<DraftLine> get included => lines.where((l) => l.include);
  int get income => included.where((l) => l.isIncome).fold(0, (s, l) => s + l.amount);

  /// Valor efectivo de una línea: las de porcentaje se calculan sobre [income].
  int amountOf(DraftLine l) =>
      l.percentOfIncome == null || l.isIncome ? l.amount : amountFromPercent(income, l.percentOfIncome!);

  int get committed => included.where((l) => !l.isIncome).fold(0, (s, l) => s + amountOf(l));
  int get available => income - committed;
}

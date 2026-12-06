/// Un mes calendario (año + mes), la unidad con la que se organizan los periodos.
class YearMonth implements Comparable<YearMonth> {
  const YearMonth(this.year, this.month) : assert(month >= 1 && month <= 12);

  factory YearMonth.fromDate(DateTime date) => YearMonth(date.year, date.month);

  factory YearMonth.now() => YearMonth.fromDate(DateTime.now());

  final int year;
  final int month;

  static const monthNames = [
    'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', //
    'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
  ];

  /// Índice absoluto del mes; facilita comparar y restar meses.
  int get index => year * 12 + (month - 1);

  YearMonth plus(int months) {
    final i = index + months;
    return YearMonth(i ~/ 12, i % 12 + 1);
  }

  YearMonth get next => plus(1);
  YearMonth get previous => plus(-1);

  /// Meses desde `this` hasta [other] (negativo si [other] es anterior).
  int monthsUntil(YearMonth other) => other.index - index;

  DateTime get firstDay => DateTime(year, month);
  DateTime get lastDay => DateTime(year, month + 1, 0);

  bool contains(DateTime date) => date.year == year && date.month == month;

  String get label => '${monthNames[month - 1]} $year';
  String get shortLabel => '${monthNames[month - 1].substring(0, 3)} ${year % 100}';

  bool operator <(YearMonth other) => index < other.index;
  bool operator >(YearMonth other) => index > other.index;
  bool operator <=(YearMonth other) => index <= other.index;
  bool operator >=(YearMonth other) => index >= other.index;

  @override
  int compareTo(YearMonth other) => index.compareTo(other.index);

  @override
  bool operator ==(Object other) => other is YearMonth && other.index == index;

  @override
  int get hashCode => index.hashCode;

  @override
  String toString() => '$year-${month.toString().padLeft(2, '0')}';
}

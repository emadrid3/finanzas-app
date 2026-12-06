import 'package:intl/intl.dart';

import 'entities.dart';

/// Con menos de estos días para vencer (o ya vencido), un pago pendiente se marca en rojo.
const urgentDays = 3;

enum DueState {
  /// Ya pagado.
  paid,

  /// Pendiente, con tiempo.
  upcoming,

  /// Pendiente y vence en menos de [urgentDays] días (incluye hoy).
  soon,

  /// Pendiente y la fecha ya pasó.
  overdue,
}

/// Vencimiento de un gasto en un mes concreto, calculado contra [today].
class DueInfo {
  DueInfo._(this.item, this.date, this.daysLeft);

  final BudgetItem item;

  /// Fecha de pago en el mes del periodo (el día se ajusta al último día del mes si hace
  /// falta: "día 31" en febrero vence el 28/29).
  final DateTime date;

  /// Días que faltan (0 = hoy, negativo = vencido).
  final int daysLeft;

  /// `null` si el gasto no tiene fecha límite o es una bolsa.
  static DueInfo? of(BudgetItem item, Period period, DateTime today) {
    final day = item.dueDay;
    if (day == null || item.kind == ItemKind.envelope || period.status == PeriodStatus.template) return null;
    final last = period.ym.lastDay.day;
    final date = DateTime(period.ym.year, period.ym.month, day.clamp(1, last));
    final t = DateTime(today.year, today.month, today.day);
    // Diferencia en días de calendario (inmune a cambios de horario).
    final daysLeft = DateTime.utc(date.year, date.month, date.day)
        .difference(DateTime.utc(t.year, t.month, t.day))
        .inDays;
    return DueInfo._(item, date, daysLeft);
  }

  DueState get state {
    if (item.isPaid) return DueState.paid;
    if (daysLeft < 0) return DueState.overdue;
    if (daysLeft < urgentDays) return DueState.soon;
    return DueState.upcoming;
  }

  /// Rojo: pendiente y vence en menos de 3 días o ya venció.
  bool get isUrgent => state == DueState.soon || state == DueState.overdue;

  String get dateLabel => DateFormat("d 'de' MMMM", 'es').format(date);

  /// "Vence hoy", "Vence mañana", "Vence en 5 días", "Venció hace 2 días"…
  String get relativeLabel {
    if (daysLeft < 0) {
      final n = -daysLeft;
      return n == 1 ? 'Venció ayer' : 'Venció hace $n días';
    }
    return switch (daysLeft) {
      0 => 'Vence hoy',
      1 => 'Vence mañana',
      _ => 'Vence en $daysLeft días',
    };
  }

  /// Texto para la fila del gasto.
  String get label => switch (state) {
        DueState.paid => 'Pagado · vencía el $dateLabel',
        _ => '$relativeLabel · $dateLabel',
      };
}

/// Pagos pendientes con fecha, del más urgente al más lejano.
List<DueInfo> upcomingPayments(PeriodDetail d, DateTime today) => [
      for (final i in d.items)
        if (i.countsInTotal && !i.isPaid) ?DueInfo.of(i, d.period, today),
    ]..sort((a, b) => a.date.compareTo(b.date));

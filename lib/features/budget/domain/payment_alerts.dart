import '../../../core/utils/money.dart';
import 'due_date.dart';
import 'entities.dart';

/// Una notificación de pago: un gasto pendiente que vence en menos de [urgentDays] días
/// o que ya venció.
class PaymentAlert {
  const PaymentAlert({required this.key, required this.title, required this.body});

  /// Identifica el aviso de un gasto en un día concreto: se envía una sola vez por día.
  final String key;
  final String title;
  final String body;

  static String _dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Texto del aviso, ej. "Tc vence mañana" / "Faltan $ 250.000 · 7 de diciembre".
  factory PaymentAlert.of(DueInfo due, {required int remaining, required DateTime today}) {
    final i = due.item;
    final when = switch (due.daysLeft) {
      0 => 'vence hoy',
      1 => 'vence mañana',
      -1 => 'venció ayer',
      < 0 => 'venció hace ${-due.daysLeft} días',
      _ => 'vence en ${due.daysLeft} días',
    };
    return PaymentAlert(
      key: 'pago-${i.periodId}-${i.id}-${_dayKey(today)}',
      title: '${i.name} $when',
      body: '${remaining == i.plannedAmount ? 'Por pagar' : 'Faltan'} ${formatMoney(remaining)} · ${due.dateLabel}',
    );
  }

  /// Aviso de ejemplo para probar que las notificaciones llegan.
  static const example = PaymentAlert(
    key: 'prueba',
    title: 'Prueba · Tarjeta de crédito vence mañana',
    body: r'Faltan $ 250.000 · Así se verán los avisos de pagos que vencen en menos de 3 días.',
  );
}

/// Avisos para hoy: pagos pendientes del mes que vencen en menos de 3 días o ya vencieron,
/// del más urgente al menos urgente. Los abonos se descuentan de lo que falta.
List<PaymentAlert> paymentAlerts(PeriodDetail d, DateTime today) => [
      if (d.period.status == PeriodStatus.open)
        for (final due in upcomingPayments(d, today))
          if (due.isUrgent && d.remainingOf(due.item) > 0)
            PaymentAlert.of(due, remaining: d.remainingOf(due.item), today: today),
    ];

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/budget/domain/payment_alerts.dart';
import '../di/providers.dart';
import '../widgets/common.dart';
import 'notification_access.dart';
import 'notifications_platform.dart' as platform;

const _enabledKey = 'notif.enabled';
const _sentKey = 'notif.sent';

/// Permiso de notificaciones de este navegador.
final notificationAccessProvider =
    NotifierProvider<NotificationAccessNotifier, NotificationAccess>(NotificationAccessNotifier.new);

class NotificationAccessNotifier extends Notifier<NotificationAccess> {
  @override
  NotificationAccess build() => platform.notificationAccess();

  /// Llamar directo desde el toque del botón (el navegador lo exige).
  Future<void> request() async => state = await platform.requestNotificationAccess();

  void refresh() => state = platform.notificationAccess();
}

/// "Avisarme de pagos" encendido/apagado en este dispositivo (encendido por defecto).
final paymentAlertsEnabledProvider =
    NotifierProvider<PaymentAlertsEnabledNotifier, bool>(PaymentAlertsEnabledNotifier.new);

class PaymentAlertsEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => platform.readLocal(_enabledKey) != 'false';

  void set(bool v) {
    platform.writeLocal(_enabledKey, '$v');
    state = v;
  }
}

/// Avisos de hoy para el mes en curso (vacío si no hay mes en curso).
final todayAlertsProvider = Provider<List<PaymentAlert>>((ref) {
  final open = ref.watch(openPeriodProvider).value;
  if (open == null) return const [];
  final detail = ref.watch(periodDetailProvider(open.id)).value;
  final now = DateTime.now();
  final today = ref.watch(todayProvider).value ?? DateTime(now.year, now.month, now.day);
  return detail == null ? const [] : paymentAlerts(detail, today);
});

/// Envía los avisos que aún no se han mostrado hoy (uno por pago y por día). Devuelve
/// cuántos envió. Entre pestañas se coordina por localStorage, y el `tag` evita duplicados.
Future<int> deliverPending(List<PaymentAlert> alerts, DateTime today) async {
  final day = '${today.year}-${today.month}-${today.day}';
  final stored = (platform.readLocal(_sentKey) ?? '').split('|');
  final sent = stored.first == day && stored.length > 1 ? stored[1].split(',').toSet() : <String>{};
  var count = 0;
  for (final a in alerts) {
    if (sent.contains(a.key)) continue;
    sent.add(a.key);
    platform.writeLocal(_sentKey, '$day|${sent.join(',')}');
    await platform.showNotification(title: a.title, body: a.body, tag: a.key);
    count++;
  }
  return count;
}

/// Invisible: vigila los pagos del mes y avisa los que vencen en menos de 3 días. Revisa
/// al abrir la app, al volver a ella, cuando cambian los datos y al cambiar el día.
class PaymentNotifier extends ConsumerStatefulWidget {
  const PaymentNotifier({super.key});

  @override
  ConsumerState<PaymentNotifier> createState() => _PaymentNotifierState();
}

class _PaymentNotifierState extends ConsumerState<PaymentNotifier> {
  late final _lifecycle = AppLifecycleListener(onResume: () {
    ref.read(notificationAccessProvider.notifier).refresh();
    _check();
  });

  void _check() {
    if (!ref.read(paymentAlertsEnabledProvider)) return;
    if (ref.read(notificationAccessProvider) != NotificationAccess.granted) return;
    final alerts = ref.read(todayAlertsProvider);
    if (alerts.isEmpty) return;
    final n = DateTime.now();
    deliverPending(alerts, DateTime(n.year, n.month, n.day));
  }

  @override
  void initState() {
    super.initState();
    _lifecycle; // registrar el listener
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(todayAlertsProvider, (_, _) => _check());
    ref.listen(notificationAccessProvider, (_, _) => _check());
    ref.listen(paymentAlertsEnabledProvider, (_, _) => _check());
    return const SizedBox.shrink();
  }
}

/// Ajustes de notificaciones (pantalla Cuentas).
class NotificationsSection extends ConsumerWidget {
  const NotificationsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!kIsWeb) return const SizedBox.shrink();
    final access = ref.watch(notificationAccessProvider);
    final enabled = ref.watch(paymentAlertsEnabledProvider);
    final alerts = ref.watch(todayAlertsProvider);
    final t = Theme.of(context).textTheme;

    Widget note(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(text, style: t.bodyMedium),
        );

    final body = <Widget>[
      switch (access) {
        NotificationAccess.unsupported => note('Este navegador no permite notificaciones.'),
        NotificationAccess.needsInstall => note(
            'En iPhone las notificaciones solo funcionan con la app abierta desde su ícono en la pantalla '
            'de inicio (iOS 16.4 o superior). Agrégala con Compartir → "Agregar a inicio", ábrela desde '
            'ese ícono y vuelve aquí.'),
        NotificationAccess.denied => note(
            'Las notificaciones están bloqueadas para este sitio. Actívalas en los ajustes del navegador '
            '(en iPhone: Ajustes → Notificaciones → Finanzas) y vuelve a abrir la app.'),
        NotificationAccess.ask => note(
            'Te avisa de los pagos pendientes que vencen en menos de 3 días o ya vencieron, '
            'con lo que falta por pagar.'),
        NotificationAccess.granted => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Avisarme de pagos que vencen en menos de 3 días'),
            subtitle: Text(alerts.isEmpty
                ? 'Hoy no hay pagos por avisar.'
                : 'Hoy: ${alerts.length} pago(s) por avisar (${alerts.map((a) => a.title).join(', ')}).'),
            value: enabled,
            onChanged: ref.read(paymentAlertsEnabledProvider.notifier).set,
          ),
      },
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (access == NotificationAccess.ask)
          FilledButton.icon(
            onPressed: () => ref.read(notificationAccessProvider.notifier).request(),
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Activar notificaciones'),
          ),
        if (access == NotificationAccess.granted)
          OutlinedButton.icon(
            onPressed: () async {
              await platform.showNotification(
                title: PaymentAlert.example.title,
                body: PaymentAlert.example.body,
                tag: 'prueba-${DateTime.now().millisecondsSinceEpoch}',
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content: Text('Notificación de prueba enviada. Si no la ves, revisa que el sistema permita '
                      'notificaciones del navegador (en Mac: Ajustes → Notificaciones → Google Chrome).'),
                ));
              }
            },
            icon: const Icon(Icons.notification_add_outlined),
            label: const Text('Enviar notificación de prueba'),
          ),
      ]),
      if (access == NotificationAccess.granted)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            'Se revisa al abrir la app, al volver a ella y al cambiar el día; cada pago se avisa una vez por día. '
            'Con la app completamente cerrada no llegan avisos.',
            style: t.bodySmall,
          ),
        ),
      const SizedBox(height: 8),
    ];

    return SectionCard(
      title: 'Notificaciones de pagos',
      subtitle: 'Avisos de pagos que vencen en menos de 3 días',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: body),
      ),
    );
  }
}

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/budget/domain/payment_alerts.dart';
import '../di/providers.dart';
import '../sync/github_sync_section.dart';
import '../sync/github_sync_service.dart';
import '../widgets/common.dart';
import 'notification_access.dart';
import 'notifications_platform.dart' as platform;
import 'push_config.dart';

const _enabledKey = 'notif.enabled';
const _sentKey = 'notif.sent';
const _pushKey = 'push.endpoint'; // endpoint ya registrado en GitHub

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
      if (access == NotificationAccess.granted && platform.pushSupported) const _ClosedAppPush(),
      if (access == NotificationAccess.granted)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            'Con la app abierta se revisa al abrirla, al volver a ella y al cambiar el día; '
            'cada pago se avisa una vez por día.',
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

/// ¿Este dispositivo recibe avisos con la app cerrada? (suscrito y registrado en GitHub)
final closedAppPushProvider = AsyncNotifierProvider<ClosedAppPushNotifier, bool>(ClosedAppPushNotifier.new);

class ClosedAppPushNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    final sub = await platform.currentPushSubscription();
    return sub != null && sub['endpoint'] == platform.readLocal(_pushKey);
  }

  Future<void> enable() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final sub = await platform.subscribePush(vapidPublicKey);
      await ref.read(githubSyncProvider).saveSubscription(sub, device: platform.deviceLabel());
      platform.writeLocal(_pushKey, sub['endpoint'] as String);
      return true;
    });
  }

  Future<void> disable() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final sub = await platform.currentPushSubscription();
      if (sub != null) {
        await ref.read(githubSyncProvider).removeSubscription(sub['endpoint'] as String, device: platform.deviceLabel());
      }
      await platform.unsubscribePush();
      platform.writeLocal(_pushKey, '');
      return false;
    });
  }
}

class _ClosedAppPush extends ConsumerWidget {
  const _ClosedAppPush();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(githubStatusProvider).value;
    final push = ref.watch(closedAppPushProvider);
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final connected = status?.connected ?? false;
    final on = push.value ?? false;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Divider(),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Avisos con la app cerrada'),
          subtitle: Text(connected
              ? 'Cada mañana (7:00 a. m.) GitHub revisa lo último que guardaste y te avisa en este dispositivo.'
              : 'Primero conecta "Guardar en GitHub" (abajo): desde ahí se envían los avisos.'),
          value: on,
          onChanged: !connected || push.isLoading
              ? null
              : (v) async {
                  final n = ref.read(closedAppPushProvider.notifier);
                  await (v ? n.enable() : n.disable());
                  final r = ref.read(closedAppPushProvider);
                  if (!context.mounted) return;
                  final msg = r.hasError
                      ? 'No se pudo: ${r.error is GithubException ? (r.error! as GithubException).message : r.error}'
                      : v
                          ? 'Listo. En uno o dos minutos te llega un aviso de confirmación (puedes cerrar la app).'
                          : 'Avisos con la app cerrada desactivados en este dispositivo.';
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                },
        ),
        if (push.isLoading) const LinearProgressIndicator(),
        if (on && (status?.hasLocalChanges ?? false))
          Row(children: [
            Icon(Icons.cloud_upload_outlined, size: 18, color: scheme.error),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Tienes cambios sin guardar en GitHub: el aviso de la mañana no los verá '
                '(por ejemplo, un pago ya hecho). Toca la nube de arriba para guardar.',
                style: t.bodySmall?.copyWith(color: scheme.error),
              ),
            ),
          ]),
      ]),
    );
  }
}

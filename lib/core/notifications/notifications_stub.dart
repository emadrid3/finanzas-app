import 'notification_access.dart';

// En iOS/Android nativos las notificaciones no están implementadas (la app se usa en Web).
NotificationAccess notificationAccess() => NotificationAccess.unsupported;

Future<NotificationAccess> requestNotificationAccess() async => NotificationAccess.unsupported;

Future<void> showNotification({required String title, required String body, required String tag}) async {}

String? readLocal(String key) => null;

void writeLocal(String key, String value) {}

bool get pushSupported => false;

Future<Map<String, dynamic>?> currentPushSubscription() async => null;

Future<Map<String, dynamic>> subscribePush(String vapidPublicKey) => throw UnsupportedError('push');

Future<void> unsubscribePush() async {}

String deviceLabel() => 'Dispositivo';

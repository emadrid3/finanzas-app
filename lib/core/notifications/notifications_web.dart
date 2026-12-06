import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'notification_access.dart';

bool get _isIos {
  final ua = web.window.navigator.userAgent;
  // iPadOS se presenta como Mac, pero con pantalla táctil.
  return RegExp('iPhone|iPad|iPod').hasMatch(ua) ||
      (ua.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1);
}

bool get _isInstalled => web.window.matchMedia('(display-mode: standalone)').matches;

NotificationAccess notificationAccess() {
  if (!globalContext.has('Notification')) {
    return _isIos && !_isInstalled ? NotificationAccess.needsInstall : NotificationAccess.unsupported;
  }
  return switch (web.Notification.permission) {
    'granted' => NotificationAccess.granted,
    'denied' => NotificationAccess.denied,
    _ => NotificationAccess.ask,
  };
}

/// Pide el permiso. Debe llamarse directamente desde un toque del usuario.
Future<NotificationAccess> requestNotificationAccess() async {
  if (!globalContext.has('Notification')) return notificationAccess();
  await web.Notification.requestPermission().toDart;
  return notificationAccess();
}

Future<web.ServiceWorkerRegistration?> _registration() async {
  if (!globalContext.has('navigator') || !web.window.navigator.has('serviceWorker')) return null;
  // Relativo al <base href>: /finanzas-app/notificaciones/sw.js en GitHub Pages.
  final reg = await web.window.navigator.serviceWorker.register('notificaciones/sw.js'.toJS).toDart;
  for (var i = 0; i < 50 && reg.active == null; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return reg.active == null ? null : reg;
}

Future<void> showNotification({required String title, required String body, required String tag}) async {
  if (notificationAccess() != NotificationAccess.granted) return;
  final options = web.NotificationOptions(body: body, tag: tag, icon: 'icons/Icon-192.png');
  final reg = await _registration();
  if (reg != null) {
    await reg.showNotification(title, options).toDart;
  } else {
    web.Notification(title, options); // navegadores sin service worker
  }
}

String? readLocal(String key) => web.window.localStorage.getItem(key);

void writeLocal(String key, String value) => web.window.localStorage.setItem(key, value);

bool get pushSupported =>
    globalContext.has('PushManager') && web.window.navigator.has('serviceWorker') && !(_isIos && !_isInstalled);

/// Suscripción Web Push de este navegador (JSON con endpoint y claves), o `null`.
Future<Map<String, dynamic>?> currentPushSubscription() async {
  if (!pushSupported) return null;
  final reg = await _registration();
  final sub = await reg?.pushManager.getSubscription().toDart;
  return sub == null ? null : _toJson(sub);
}

Future<Map<String, dynamic>> subscribePush(String vapidPublicKey) async {
  final reg = await _registration();
  if (reg == null) throw StateError('Este navegador no permite avisos con la app cerrada.');
  final key = base64Url.decode(base64Url.normalize(vapidPublicKey));
  final sub = await reg.pushManager
      .subscribe(web.PushSubscriptionOptionsInit(userVisibleOnly: true, applicationServerKey: key.toJS))
      .toDart;
  return _toJson(sub);
}

Future<void> unsubscribePush() async {
  final reg = await _registration();
  final sub = await reg?.pushManager.getSubscription().toDart;
  await sub?.unsubscribe().toDart;
}

Map<String, dynamic> _toJson(web.PushSubscription sub) {
  final json = (globalContext['JSON']! as JSObject).callMethod<JSString>('stringify'.toJS, sub).toDart;
  return jsonDecode(json) as Map<String, dynamic>;
}

/// Nombre corto del dispositivo para la lista de suscripciones ("iPhone", "Mac · Chrome").
String deviceLabel() {
  final ua = web.window.navigator.userAgent;
  final os = RegExp('iPhone').hasMatch(ua)
      ? 'iPhone'
      : _isIos
          ? 'iPad'
          : ua.contains('Android')
              ? 'Android'
              : ua.contains('Windows')
                  ? 'Windows'
                  : ua.contains('Mac')
                      ? 'Mac'
                      : 'Navegador';
  final browser = ua.contains('Edg/')
      ? 'Edge'
      : ua.contains('Firefox')
          ? 'Firefox'
          : ua.contains('Chrome') || ua.contains('CriOS')
              ? 'Chrome'
              : 'Safari';
  return _isInstalled ? '$os · app' : '$os · $browser';
}

// Service worker solo para notificaciones de pagos. Vive en su propia carpeta para no
// controlar la app (no cachea nada ni intercepta peticiones).
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

// Al tocar la notificación: traer la app al frente, o abrirla.
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const appUrl = new URL('../', self.registration.scope).href;
  event.waitUntil((async () => {
    const all = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of all) {
      if (client.url.startsWith(appUrl) && 'focus' in client) return client.focus();
    }
    return self.clients.openWindow(appUrl);
  })());
});

// Preparado para avisos enviados desde un servidor (Web Push), si algún día se agregan.
self.addEventListener('push', (event) => {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (_) { data = { body: event.data && event.data.text() }; }
  event.waitUntil(self.registration.showNotification(data.title || 'Finanzas', {
    body: data.body || '',
    tag: data.tag,
    icon: new URL('../icons/Icon-192.png', self.registration.scope).href,
  }));
});

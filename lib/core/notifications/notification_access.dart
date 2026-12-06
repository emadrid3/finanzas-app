/// Estado del permiso de notificaciones en este dispositivo/navegador.
enum NotificationAccess {
  /// El navegador no tiene notificaciones.
  unsupported,

  /// iPhone/iPad en Safari o Chrome normal: solo funcionan con la app abierta desde el
  /// ícono de la pantalla de inicio (iOS 16.4+).
  needsInstall,

  /// El usuario las bloqueó para este sitio.
  denied,

  /// Aún no se ha preguntado.
  ask,

  granted,
}

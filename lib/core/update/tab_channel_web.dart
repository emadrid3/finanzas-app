import 'dart:js_interop';

import 'package:web/web.dart' as web;

web.BroadcastChannel? _channel;

/// Anuncia la versión de esta pestaña a las demás pestañas de la app y avisa (con
/// [onOther]) la versión de cada otra pestaña que responda o se abra después.
void announceBuild(int build, void Function(int otherBuild) onOther) {
  final channel = _channel ??= web.BroadcastChannel('finanzas-app-tabs');
  channel.onmessage = (web.MessageEvent e) {
    final data = e.data.dartify();
    if (data is! Map) return;
    final other = (data['build'] as num?)?.toInt();
    if (other == null) return;
    onOther(other);
    // Responder a quien acaba de abrir, para que también sepa de esta pestaña.
    if (data['type'] == 'hello') channel.postMessage({'type': 'here', 'build': build}.jsify());
  }.toJS;
  channel.postMessage({'type': 'hello', 'build': build}.jsify());
}

void reloadApp() => web.window.location.reload();

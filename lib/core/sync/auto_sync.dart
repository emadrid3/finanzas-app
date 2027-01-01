import 'dart:async';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../di/providers.dart';
import 'github_sync_section.dart';
import 'sync_task.dart';

/// Decide **cuándo** sincronizar con GitHub, sin que haya que tocar ningún botón:
///
/// * [delay] después del último cambio (varios cambios seguidos hacen un solo guardado);
/// * al abrir la app, al volver a ella y cada [poll], para traer lo de otros dispositivos;
/// * al salir de la app, si quedó algo por guardar;
/// * cada [retry] mientras no haya internet y queden cambios por subir.
///
/// El **cómo** está en `GithubSyncService.sync`.
class AutoSync {
  AutoSync({
    required this.changes,
    required this.connected,
    required this.hasPending,
    required this.sync,
    this.delay = const Duration(seconds: 4),
    this.retry = const Duration(seconds: 30),
    this.poll = const Duration(minutes: 5),
  });

  /// Emite cada vez que cambian los datos.
  final Stream<void> changes;
  final Future<bool> Function() connected;

  /// ¿Hay cambios que GitHub no tiene?
  final Future<bool> Function() hasPending;

  /// Sincroniza; devuelve `false` si no hubo conexión.
  final Future<bool> Function() sync;

  final Duration delay;
  final Duration retry;
  final Duration poll;

  StreamSubscription<void>? _sub;
  Timer? _poll;
  Timer? _next;
  bool _running = false;
  bool _again = false;
  bool _disposed = false;

  void start() {
    _sub = changes.listen((_) => _schedule(delay));
    _poll = Timer.periodic(poll, (_) => syncNow());
    Timer.run(syncNow);
  }

  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _poll?.cancel();
    _next?.cancel();
  }

  void _schedule(Duration wait) {
    if (_disposed) return;
    _next?.cancel();
    _next = Timer(wait, flush);
  }

  /// Sincroniza solo si hay cambios por guardar. Traer datos también cambia las tablas:
  /// esta revisión evita que eso dispare otra sincronización.
  Future<void> flush() async {
    if (!_disposed && await hasPending()) await syncNow();
  }

  Future<void> syncNow() async {
    if (_disposed) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _next?.cancel();
    var online = true;
    try {
      if (await connected()) online = await sync();
    } finally {
      _running = false;
    }
    if (!online) {
      _schedule(retry);
    } else if (_again) {
      _schedule(delay);
    }
    _again = false;
  }
}

/// Sincronización automática de la app; vive mientras la app esté abierta (ver `app.dart`).
final autoSyncProvider = Provider<AutoSync>((ref) {
  final db = ref.watch(databaseProvider);
  final auto = AutoSync(
    // Los ajustes no cuentan: ahí se anota el estado de la propia sincronización.
    changes: db.tableUpdates(TableUpdateQuery.onAllTables([
      for (final t in db.allTables)
        if (t.actualTableName != db.settings.actualTableName) t,
    ])),
    connected: () async => await ref.read(githubSyncProvider).config() != null,
    hasPending: () async => (await ref.read(githubSyncProvider).localStatus()).hasLocalChanges,
    sync: () async {
      await ref.read(syncTaskProvider.notifier).sync(silent: true);
      return !(ref.read(syncTaskProvider)?.offline ?? false);
    },
  )..start();
  final lifecycle = AppLifecycleListener(onResume: auto.syncNow, onHide: auto.flush);
  ref.onDispose(() {
    lifecycle.dispose();
    auto.dispose();
  });
  return auto;
});

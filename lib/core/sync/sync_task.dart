import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../router/app_router.dart';
import 'github_sync_section.dart';
import 'github_sync_service.dart';

/// [sync] es lo normal (en ambos sentidos); [pull] y [overwrite] resuelven un conflicto.
enum SyncKind { sync, pull, overwrite }

enum SyncPhase { running, done, conflict, error }

class SyncLog {
  const SyncLog(this.time, this.text, {this.isError = false});
  final DateTime time;
  final String text;
  final bool isError;
}

/// Guardar/traer en curso (o el último que terminó), con su avance y sus registros.
class SyncTask {
  const SyncTask({
    required this.kind,
    required this.phase,
    required this.progress,
    required this.logs,
    this.message,
    this.remote,
    this.silent = false,
    this.offline = false,
  });

  final SyncKind kind;
  final SyncPhase phase;

  /// 0..1
  final double progress;
  final List<SyncLog> logs;

  /// Resultado o error para mostrar.
  final String? message;

  /// Versión de GitHub en conflicto, si la hay.
  final RemoteFile? remote;

  /// Automática: no abre ventanas ni mensajes, solo se ve en la nube y el pie de página.
  final bool silent;

  /// Falló por falta de internet (se reintenta sola).
  final bool offline;

  bool get running => phase == SyncPhase.running;
  int get percent => (progress * 100).floor().clamp(0, 100);

  SyncTask copyWith({
    SyncPhase? phase,
    double? progress,
    List<SyncLog>? logs,
    String? message,
    RemoteFile? remote,
    bool? offline,
  }) =>
      SyncTask(
        kind: kind,
        phase: phase ?? this.phase,
        progress: progress ?? this.progress,
        logs: logs ?? this.logs,
        message: message ?? this.message,
        remote: remote ?? this.remote,
        silent: silent,
        offline: offline ?? this.offline,
      );
}

final syncTaskProvider = NotifierProvider<SyncTaskNotifier, SyncTask?>(SyncTaskNotifier.new);

/// Corre guardar/traer independiente de la pantalla: el modal se puede cerrar y la
/// operación sigue en segundo plano.
class SyncTaskNotifier extends Notifier<SyncTask?> {
  Future<void>? _current;
  Timer? _creep;
  double _target = 0;

  @override
  SyncTask? build() {
    ref.onDispose(() => _creep?.cancel());
    return null;
  }

  /// Guarda lo de aquí y trae lo de otros dispositivos. [silent] para la automática.
  Future<void> sync({bool silent = false}) => _run(SyncKind.sync, silent: silent, (progress) async {
        return switch (await ref.read(githubSyncProvider).sync(progress: progress)) {
          SyncOutcome.unchanged => 'Todo está al día.',
          SyncOutcome.saved => 'Guardado en GitHub.',
          SyncOutcome.updated => 'Datos actualizados desde otro dispositivo.',
          SyncOutcome.merged => 'Se mezclaron los cambios de tus dispositivos.',
        };
      });

  /// Conserva lo de este dispositivo y reemplaza lo de GitHub.
  Future<void> overwrite() => _run(SyncKind.overwrite, (progress) async {
        await ref.read(githubSyncProvider).overwrite(progress: progress);
        return 'Guardado en GitHub.';
      });

  Future<void> pull() => _run(SyncKind.pull, (progress) async {
        final info = await ref.read(githubSyncProvider).pull(progress: progress);
        return 'Datos traídos de GitHub: ${info.months} meses.';
      });

  void _progress(double from, double to, String log) {
    final s = state;
    if (s == null) return;
    _target = to;
    state = s.copyWith(
      progress: from > s.progress ? from : s.progress,
      logs: [...s.logs, SyncLog(DateTime.now(), log)],
    );
  }

  Future<void> _run(SyncKind kind, Future<String> Function(SyncProgress) op, {bool silent = false}) {
    if (state?.running ?? false) return _current!;
    state = SyncTask(kind: kind, phase: SyncPhase.running, progress: 0, logs: const [], silent: silent);
    _target = 0;
    // Mientras un paso tarda (subir/bajar el archivo), el porcentaje avanza despacio hacia
    // el final de ese paso sin pasarlo.
    _creep = Timer.periodic(const Duration(milliseconds: 150), (_) {
      final s = state;
      if (s == null || !s.running || s.progress >= _target - 0.005) return;
      state = s.copyWith(progress: s.progress + (_target - s.progress) * 0.025);
    });
    return _current = () async {
      try {
        final message = await op(_progress);
        state = state!.copyWith(phase: SyncPhase.done, progress: 1, message: message);
      } on GithubConflict catch (e) {
        _fail(SyncPhase.conflict, 'GitHub tiene otra versión', remote: e.remote);
      } on GithubException catch (e) {
        _fail(SyncPhase.error, e.message, offline: e is GithubOffline);
      } on FormatException catch (e) {
        _fail(SyncPhase.error, e.message);
      } on Object catch (e) {
        _fail(SyncPhase.error, 'Error inesperado: $e');
      } finally {
        _creep?.cancel();
        ref.invalidate(githubStatusProvider);
      }
      _announce();
    }();
  }

  void _fail(SyncPhase phase, String message, {RemoteFile? remote, bool offline = false}) {
    final s = state!;
    state = s.copyWith(
      phase: phase,
      message: message,
      remote: remote,
      offline: offline,
      logs: [...s.logs, SyncLog(DateTime.now(), message, isError: true)],
    );
  }

  /// Si el modal está cerrado: avisa con un mensaje al terminar, o lo vuelve a abrir
  /// cuando hace falta decidir algo (conflicto) o hubo un error.
  void _announce() {
    final s = state!;
    if (s.silent || SyncProgressDialog.openCount > 0) return;
    if (s.phase == SyncPhase.done) {
      rootMessengerKey.currentState?.showSnackBar(SnackBar(
        content: Text(s.logs.isEmpty ? s.message! : s.logs.last.text),
        action: const SnackBarAction(label: 'Ver detalle', onPressed: showSyncProgress),
      ));
    } else {
      showSyncProgress();
    }
  }
}

/// Abre el modal de avance (si no está abierto ya).
void showSyncProgress() {
  final context = rootNavigatorKey.currentContext;
  if (context == null || SyncProgressDialog.openCount > 0) return;
  showDialog<void>(context: context, builder: (_) => const SyncProgressDialog());
}

String _date(DateTime d) => DateFormat.yMMMMd('es').add_jm().format(d.toLocal());

/// Modal: porcentaje, estado y un cuadro pequeño con los registros. Cerrarlo no detiene
/// la operación.
class SyncProgressDialog extends ConsumerStatefulWidget {
  const SyncProgressDialog({super.key});

  static int openCount = 0;

  @override
  ConsumerState<SyncProgressDialog> createState() => _SyncProgressDialogState();
}

class _SyncProgressDialogState extends ConsumerState<SyncProgressDialog> {
  @override
  void initState() {
    super.initState();
    SyncProgressDialog.openCount++;
  }

  @override
  void dispose() {
    SyncProgressDialog.openCount--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final task = ref.watch(syncTaskProvider);
    if (task == null) return const SizedBox.shrink();
    final notifier = ref.read(syncTaskProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final save = task.kind != SyncKind.pull;

    final (IconData icon, Color color, String title) = switch (task.phase) {
      SyncPhase.running => (
          save ? Icons.cloud_upload_outlined : Icons.cloud_download_outlined,
          scheme.primary,
          save ? 'Guardando en GitHub' : 'Trayendo de GitHub'
        ),
      SyncPhase.done => (Icons.cloud_done_outlined, scheme.primary, save ? 'Guardado' : 'Datos traídos'),
      SyncPhase.conflict => (Icons.sync_problem, scheme.tertiary, 'GitHub tiene otra versión'),
      SyncPhase.error => (Icons.error_outline, scheme.error, save ? 'No se pudo guardar' : 'No se pudo traer'),
    };

    final status = switch (task.phase) {
      SyncPhase.running => task.logs.isEmpty ? 'Empezando…' : task.logs.last.text,
      SyncPhase.conflict => 'En GitHub hay datos que no están en este dispositivo'
          '${task.remote?.info.exportedAt == null ? '' : ' (guardados el ${_date(task.remote!.info.exportedAt!)})'}'
          ', probablemente desde otro dispositivo.\n\n'
          '• Traer de GitHub: reemplaza lo de aquí por lo de GitHub.\n'
          '• Sobrescribir: guarda lo de aquí encima; la versión anterior queda en el historial.',
      _ => task.message ?? '',
    };

    return AlertDialog(
      icon: Icon(icon, color: color),
      title: Text(title),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  minHeight: 10,
                  value: task.progress,
                  color: task.phase == SyncPhase.error
                      ? scheme.error
                      : task.phase == SyncPhase.conflict
                          ? scheme.tertiary
                          : null,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 52,
              child: Text('${task.percent} %',
                  textAlign: TextAlign.end,
                  style: t.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ]),
          const SizedBox(height: 12),
          Text(status, style: t.bodyMedium?.copyWith(color: task.phase == SyncPhase.error ? scheme.error : null)),
          const SizedBox(height: 12),
          _LogBox(logs: task.logs),
          if (task.running)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Puedes cerrar esta ventana: sigue en segundo plano y verás el avance abajo.',
                  style: t.bodySmall),
            ),
        ]),
      ),
      actions: switch (task.phase) {
        SyncPhase.running => [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Seguir en segundo plano')),
          ],
        SyncPhase.done => [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Listo'))],
        SyncPhase.error => [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar')),
            FilledButton(
              onPressed: switch (task.kind) {
                SyncKind.sync => notifier.sync,
                SyncKind.pull => notifier.pull,
                SyncKind.overwrite => notifier.overwrite,
              },
              child: const Text('Reintentar'),
            ),
          ],
        SyncPhase.conflict => [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            TextButton(onPressed: notifier.overwrite, child: const Text('Sobrescribir GitHub')),
            FilledButton(onPressed: notifier.pull, child: const Text('Traer de GitHub')),
          ],
      },
    );
  }
}

/// Cuadro pequeño con los registros, el más reciente abajo.
class _LogBox extends StatelessWidget {
  const _LogBox({required this.logs});
  final List<SyncLog> logs;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(fontFamily: 'monospace', fontSize: 11, height: 1.35);
    final time = DateFormat('HH:mm:ss');
    return Container(
      height: 112,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: logs.isEmpty
          ? Center(child: Text('Sin registros aún', style: style))
          : ListView.builder(
              reverse: true, // se queda pegado al último registro
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              itemCount: logs.length,
              itemBuilder: (_, i) {
                final l = logs[logs.length - 1 - i];
                return Text(
                  '${time.format(l.time)}  ${l.text}',
                  style: l.isError ? style?.copyWith(color: scheme.error) : style,
                );
              },
            ),
    );
  }
}

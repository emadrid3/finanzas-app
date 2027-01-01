import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../backup/backup_section.dart';
import '../di/providers.dart';
import '../widgets/common.dart';
import 'github_sync_service.dart';
import 'sync_task.dart';

final githubSyncProvider = Provider<GithubSyncService>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return GithubSyncService(ref.watch(databaseProvider), ref.watch(backupServiceProvider), client);
});

/// Conexión y "¿hay cambios sin guardar?". Se recalcula cada vez que cambian los datos.
final githubStatusProvider = FutureProvider<LocalSyncStatus>((ref) async {
  ref.watch(allDetailsProvider);
  ref.watch(accountsProvider);
  ref.watch(rulesProvider);
  return ref.watch(githubSyncProvider).localStatus();
});

String _date(DateTime d) => DateFormat.yMMMMd('es').add_jm().format(d.toLocal());

/// Reemplaza los datos de este dispositivo por los de GitHub (con el mismo modal).
Future<void> githubPull(BuildContext context, WidgetRef ref, {bool confirmed = false}) async {
  if (!confirmed) {
    final status = await ref.read(githubSyncProvider).localStatus();
    if (!context.mounted) return;
    final ok = await confirm(
      context,
      'Traer de GitHub',
      status.hasLocalChanges && status.syncedAt != null
          ? 'Tienes cambios en este dispositivo que no has guardado en GitHub y se perderán. ¿Continuar?'
          : 'Se reemplazan los datos de este dispositivo por los guardados en GitHub.',
      action: 'Traer',
    );
    if (!ok || !context.mounted) return;
  }
  final done = ref.read(syncTaskProvider.notifier).pull();
  showSyncProgress();
  return done;
}

/// Tarjeta "Guardar en GitHub" de la pestaña Cuentas.
class GithubSyncSection extends ConsumerStatefulWidget {
  const GithubSyncSection({super.key});

  @override
  ConsumerState<GithubSyncSection> createState() => _GithubSyncSectionState();
}

class _GithubSyncSectionState extends ConsumerState<GithubSyncSection> {
  bool _busy = false;

  Future<void> _wrap(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect(GithubConfig? current) async {
    final repo = TextEditingController(text: current?.repo ?? '');
    final token = TextEditingController();
    final ok = await showAdaptiveForm<bool>(
      context,
      title: 'Conectar con GitHub',
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          '1. Crea un repositorio PRIVADO (ej. finanzas-datos).\n'
          '2. Crea un token en github.com/settings/personal-access-tokens/new con acceso solo a ese '
          'repositorio y permiso "Contents: Read and write".\n'
          '3. Pégalo aquí. Queda guardado solo en este dispositivo.',
          style: Theme.of(c).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: repo,
          decoration: const InputDecoration(labelText: 'Repositorio', hintText: 'usuario/finanzas-datos'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: token,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Token de acceso', hintText: 'github_pat_…'),
        ),
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          const SizedBox(width: 8),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Conectar')),
        ]),
      ]),
    );
    if (ok != true || !mounted) return;

    await _wrap(() async {
      final sync = ref.read(githubSyncProvider);
      try {
        await sync.connect(repo: repo.text, token: token.text);
      } on GithubException catch (e) {
        if (mounted) showMessage(context, e.message);
        return;
      } finally {
        ref.invalidate(githubStatusProvider);
      }
      // Sube lo de aquí si el repositorio está vacío. Si ya tiene otros datos, no mezcla
      // nada: abre la ventana para elegir con cuáles seguir.
      await ref.read(syncTaskProvider.notifier).sync();
    });
  }

  Future<void> _disconnect() async {
    final ok = await confirm(
      context,
      'Desconectar GitHub',
      'Se borra el token de este dispositivo. Tus datos se quedan aquí y en GitHub.',
      action: 'Desconectar',
    );
    if (!ok) return;
    await ref.read(githubSyncProvider).disconnect();
    ref.invalidate(syncTaskProvider); // sin avisos de la conexión anterior
    ref.invalidate(githubStatusProvider);
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(githubStatusProvider).value;
    final scheme = Theme.of(context).colorScheme;
    final cfg = status?.config;
    final task = ref.watch(syncTaskProvider);
    final busy = _busy || (task?.running ?? false);

    final Widget state;
    if (cfg == null) {
      state = const Text('No conectado. Guarda tus datos en un repositorio privado de GitHub y '
          'úsalos desde cualquier dispositivo.');
    } else {
      final (icon, color, text) = task?.phase == SyncPhase.error
          ? (Icons.cloud_off_outlined, scheme.error, task!.message!)
          : status!.syncedAt == null
              ? (Icons.cloud_off_outlined, scheme.error, 'Aún no has guardado ni traído datos.')
              : status.hasLocalChanges
                  ? (Icons.cloud_upload_outlined, scheme.onSurfaceVariant, 'Hay cambios por guardar.')
                  : (Icons.cloud_done_outlined, scheme.primary, 'Todo guardado en GitHub.');
      state = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.lock_outline, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(child: Text('${cfg.repo} (privado) · ${cfg.path}')),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(text)),
        ]),
        if (status?.syncedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 24),
            child: Text(
                'Última sincronización: ${_date(status!.syncedAt!)}'
                '${status.version == null ? '' : ' · versión ${versionLabel(status.version!)}'}',
                style: Theme.of(context).textTheme.bodySmall),
          ),
      ]);
    }

    return SectionCard(
      title: 'Guardar en GitHub',
      subtitle: 'Cada cambio se guarda solo en tu repositorio privado y aparece en tus otros dispositivos.',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          state,
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (cfg == null)
              FilledButton.icon(
                onPressed: busy ? null : () => _connect(null),
                icon: const Icon(Icons.link),
                label: const Text('Conectar repositorio'),
              )
            else ...[
              FilledButton.icon(
                onPressed: busy ? null : ref.read(syncTaskProvider.notifier).sync,
                icon: const Icon(Icons.sync),
                label: const Text('Sincronizar ahora'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => githubPull(context, ref),
                icon: const Icon(Icons.cloud_download_outlined),
                label: const Text('Traer de GitHub'),
              ),
              PopupMenuButton<String>(
                tooltip: 'Más opciones',
                enabled: !busy,
                onSelected: (v) => v == 'token' ? _connect(cfg) : _disconnect(),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'token', child: Text('Cambiar repositorio o token')),
                  PopupMenuItem(value: 'off', child: Text('Desconectar')),
                ],
              ),
            ],
            if (task?.running ?? false)
              TextButton.icon(
                onPressed: showSyncProgress,
                icon: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, value: task!.progress),
                ),
                label: Text('${task.percent} % · ver avance'),
              )
            else if (_busy)
              const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
        ]),
      ),
    );
  }
}

/// Nube de la barra superior: muestra si todo está guardado y, al tocarla, sincroniza de
/// una vez. Un punto avisa si hay cambios por guardar. No aparece si GitHub no está conectado.
class GithubSaveButton extends ConsumerStatefulWidget {
  const GithubSaveButton({super.key, this.showLabel = false});

  /// Muestra también el estado en palabras ("Guardado").
  final bool showLabel;

  @override
  ConsumerState<GithubSaveButton> createState() => _GithubSaveButtonState();
}

class _GithubSaveButtonState extends ConsumerState<GithubSaveButton> {
  @override
  Widget build(BuildContext context) {
    final status = ref.watch(githubStatusProvider).value;
    final task = ref.watch(syncTaskProvider);
    if (status == null || !status.connected) return const SizedBox.shrink();
    if (task?.running ?? false) {
      return IconButton(
        tooltip: task!.silent ? 'Sincronizando…' : 'Sincronizando: ${task.percent} % (ver avance)',
        onPressed: showSyncProgress,
        icon: SizedBox(
          width: 26,
          height: 26,
          child: Stack(alignment: Alignment.center, children: [
            CircularProgressIndicator(strokeWidth: 2.5, value: task.silent ? null : task.progress),
            if (!task.silent) Text('${task.percent}', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
    }
    final pending = status.hasLocalChanges || status.syncedAt == null;
    if (widget.showLabel) {
      return TextButton.icon(
        onPressed: ref.read(syncTaskProvider.notifier).sync,
        style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant),
        icon: Icon(pending ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined, size: 20),
        label: Text(pending ? 'Por guardar' : 'Guardado'),
      );
    }
    return IconButton(
      tooltip: pending ? 'Hay cambios por guardar (toca para guardar ya)' : 'Todo guardado en GitHub',
      icon: Badge(
        isLabelVisible: pending,
        smallSize: 8,
        child: Icon(pending ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined),
      ),
      onPressed: ref.read(syncTaskProvider.notifier).sync,
    );
  }
}

/// Aviso cuando este dispositivo y GitHub tienen datos distintos sin una versión en común:
/// la app no puede mezclarlos y hay que elegir con cuáles seguir.
class SyncConflictBanner extends ConsumerWidget {
  const SyncConflictBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conflict = ref.watch(syncTaskProvider.select((t) => t?.phase == SyncPhase.conflict));
    if (!conflict) return const SizedBox.shrink();
    return const MaterialBanner(
      leading: Icon(Icons.sync_problem),
      content: Text('GitHub tiene otros datos. Elige con cuáles seguir; mientras tanto no se guarda nada allá.'),
      actions: [FilledButton(onPressed: showSyncProgress, child: Text('Elegir'))],
    );
  }
}

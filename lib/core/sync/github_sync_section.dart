import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../backup/backup_section.dart';
import '../backup/backup_service.dart';
import '../di/providers.dart';
import '../widgets/common.dart';
import 'github_sync_service.dart';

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

/// `true` si en GitHub hay una versión guardada desde otro dispositivo.
final githubRemoteNewerProvider = FutureProvider<bool>((ref) async {
  final status = await ref.watch(githubStatusProvider.selectAsync((s) => s.config?.repo));
  if (status == null) return false;
  try {
    return await ref.read(githubSyncProvider).remoteIsNewer();
  } on Object {
    return false; // Sin internet: no molestar.
  }
});

String _date(DateTime d) => DateFormat.yMMMMd('es').add_jm().format(d.toLocal());

String _remoteSummary(BackupInfo info) => [
      if (info.exportedAt != null) 'guardada el ${_date(info.exportedAt!)}',
      '${info.months} meses',
    ].join(' · ');

void _refresh(WidgetRef ref) {
  ref.invalidate(githubStatusProvider);
  ref.invalidate(githubRemoteNewerProvider);
}

/// Guarda en GitHub (un commit). Si GitHub tiene una versión de otro dispositivo,
/// pregunta qué hacer en vez de pisarla.
Future<void> githubSave(BuildContext context, WidgetRef ref) async {
  final sync = ref.read(githubSyncProvider);
  try {
    final r = await sync.save();
    if (context.mounted) {
      showMessage(context, r == SaveResult.saved ? 'Guardado en GitHub.' : 'No hay cambios nuevos: GitHub ya está al día.');
    }
  } on GithubConflict catch (e) {
    if (!context.mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.sync_problem),
        title: const Text('GitHub tiene otra versión'),
        content: Text(
          'En GitHub hay datos que no están en este dispositivo'
          '${e.remote == null ? '' : ' (${_remoteSummary(e.remote!.info)})'}, '
          'probablemente guardados desde otro dispositivo.\n\n'
          '• Traer de GitHub: reemplaza lo de aquí por lo de GitHub.\n'
          '• Sobrescribir: guarda lo de aquí encima. La versión anterior queda en el historial de commits.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(c, 'overwrite'), child: const Text('Sobrescribir GitHub')),
          FilledButton(onPressed: () => Navigator.pop(c, 'pull'), child: const Text('Traer de GitHub')),
        ],
      ),
    );
    if (!context.mounted) return;
    if (choice == 'pull') return githubPull(context, ref, confirmed: true);
    if (choice == 'overwrite') {
      try {
        await sync.save(overwrite: true);
        if (context.mounted) showMessage(context, 'Guardado en GitHub.');
      } on GithubException catch (e) {
        if (context.mounted) showMessage(context, e.message);
      }
    }
  } on GithubException catch (e) {
    if (context.mounted) showMessage(context, e.message);
  } finally {
    _refresh(ref);
  }
}

/// Reemplaza los datos de este dispositivo por los de GitHub.
Future<void> githubPull(BuildContext context, WidgetRef ref, {bool confirmed = false}) async {
  final sync = ref.read(githubSyncProvider);
  if (!confirmed) {
    final status = await sync.localStatus();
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
  try {
    final info = await sync.pull();
    if (context.mounted) showMessage(context, 'Datos traídos de GitHub: ${info.months} meses.');
  } on GithubException catch (e) {
    if (context.mounted) showMessage(context, e.message);
  } on FormatException catch (e) {
    if (context.mounted) showMessage(context, e.message);
  } finally {
    _refresh(ref);
  }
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
      final RemoteFile? remote;
      try {
        remote = await sync.connect(repo: repo.text, token: token.text);
      } on GithubException catch (e) {
        if (mounted) showMessage(context, e.message);
        return;
      } finally {
        _refresh(ref);
      }
      if (!mounted) return;
      final cfg = await sync.config();
      if (!mounted) return;
      if (remote == null) {
        final save = await confirm(
          context,
          'Conectado a ${cfg!.repo}',
          'El repositorio aún no tiene datos. ¿Guardar ahora lo que hay en este dispositivo?',
          action: 'Guardar ahora',
        );
        if (save && mounted) await githubSave(context, ref);
      } else {
        final pull = await confirm(
          context,
          'Ya hay datos en GitHub',
          'Encontré una versión ${_remoteSummary(remote.info)}. '
              '¿Traerla a este dispositivo? (Reemplaza lo que haya aquí.)',
          action: 'Traer',
        );
        if (pull && mounted) await githubPull(context, ref, confirmed: true);
      }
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
    _refresh(ref);
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(githubStatusProvider).value;
    final remoteNewer = ref.watch(githubRemoteNewerProvider).value ?? false;
    final scheme = Theme.of(context).colorScheme;
    final cfg = status?.config;

    final Widget state;
    if (cfg == null) {
      state = const Text('No conectado. Guarda tus datos en un repositorio privado de GitHub y '
          'úsalos desde cualquier dispositivo.');
    } else {
      final (icon, color, text) = remoteNewer
          ? (Icons.cloud_download_outlined, scheme.tertiary, 'GitHub tiene una versión más nueva (de otro dispositivo).')
          : status!.syncedAt == null
              ? (Icons.cloud_off_outlined, scheme.error, 'Aún no has guardado ni traído datos.')
              : status.hasLocalChanges
                  ? (Icons.cloud_upload_outlined, scheme.error, 'Tienes cambios sin guardar en GitHub.')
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
            child: Text('Última sincronización: ${_date(status!.syncedAt!)}',
                style: Theme.of(context).textTheme.bodySmall),
          ),
      ]);
    }

    return SectionCard(
      title: 'Guardar en GitHub',
      subtitle: 'Cada vez que guardas se hace un commit con tus datos en tu repositorio privado.',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          state,
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (cfg == null)
              FilledButton.icon(
                onPressed: _busy ? null : () => _connect(null),
                icon: const Icon(Icons.link),
                label: const Text('Conectar repositorio'),
              )
            else ...[
              FilledButton.icon(
                onPressed: _busy ? null : () => _wrap(() => githubSave(context, ref)),
                icon: const Icon(Icons.cloud_upload_outlined),
                label: const Text('Guardar en GitHub'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _wrap(() => githubPull(context, ref)),
                icon: const Icon(Icons.cloud_download_outlined),
                label: const Text('Traer de GitHub'),
              ),
              PopupMenuButton<String>(
                tooltip: 'Más opciones',
                enabled: !_busy,
                onSelected: (v) => v == 'token' ? _connect(cfg) : _disconnect(),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'token', child: Text('Cambiar repositorio o token')),
                  PopupMenuItem(value: 'off', child: Text('Desconectar')),
                ],
              ),
            ],
            if (_busy) const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
        ]),
      ),
    );
  }
}

/// Botón de la barra superior: guarda en GitHub con un toque. Un punto avisa si hay
/// cambios sin guardar. No aparece si GitHub no está conectado.
class GithubSaveButton extends ConsumerStatefulWidget {
  const GithubSaveButton({super.key});

  @override
  ConsumerState<GithubSaveButton> createState() => _GithubSaveButtonState();
}

class _GithubSaveButtonState extends ConsumerState<GithubSaveButton> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(githubStatusProvider).value;
    if (status == null || !status.connected) return const SizedBox.shrink();
    final pending = status.hasLocalChanges || status.syncedAt == null;
    if (_busy) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    return IconButton(
      tooltip: pending ? 'Guardar en GitHub (hay cambios sin guardar)' : 'Todo guardado en GitHub',
      icon: Badge(
        isLabelVisible: pending,
        smallSize: 8,
        child: Icon(pending ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined),
      ),
      onPressed: () async {
        setState(() => _busy = true);
        try {
          await githubSave(context, ref);
        } finally {
          if (mounted) setState(() => _busy = false);
        }
      },
    );
  }
}

/// Aviso cuando en GitHub hay datos más nuevos (guardados desde otro dispositivo).
class GithubRemoteBanner extends ConsumerWidget {
  const GithubRemoteBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!(ref.watch(githubRemoteNewerProvider).value ?? false)) return const SizedBox.shrink();
    return MaterialBanner(
      leading: const Icon(Icons.cloud_download_outlined),
      content: const Text('Hay datos más nuevos en GitHub, guardados desde otro dispositivo.'),
      actions: [
        TextButton(onPressed: () => ref.invalidate(githubRemoteNewerProvider), child: const Text('Revisar de nuevo')),
        FilledButton(onPressed: () => githubPull(context, ref), child: const Text('Traer de GitHub')),
      ],
    );
  }
}

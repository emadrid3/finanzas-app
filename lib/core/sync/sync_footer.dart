import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'github_sync_section.dart';
import 'github_sync_service.dart';
import 'sync_task.dart';

/// Última versión de los datos en GitHub. Se vuelve a consultar al guardar/traer, al
/// volver a la app y cada 5 minutos (ver [SyncFooter]).
final githubVersionProvider = FutureProvider<DataVersion?>((ref) async {
  final key = await ref.watch(
    githubStatusProvider.selectAsync((s) => (s.config?.repo, s.syncedAt)),
  );
  if (key.$1 == null) return null;
  return ref.read(githubSyncProvider).latestVersion();
});

/// Fecha corta y fácil de leer: "hoy 15:40", "ayer 08:05", "6 dic 15:40", "6 dic 2025 15:40".
String shortDateTime(DateTime d, {DateTime? now}) {
  final l = d.toLocal();
  final n = now ?? DateTime.now();
  final day = DateTime(l.year, l.month, l.day);
  final today = DateTime(n.year, n.month, n.day);
  final time = DateFormat('HH:mm').format(l);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'hoy $time';
  if (diff == 1) return 'ayer $time';
  final date = DateFormat(
    l.year == n.year ? 'd MMM' : 'd MMM y',
    'es',
  ).format(l).replaceAll('.', '');
  return '$date $time';
}

/// Pie de página fijo: versión de los datos en GitHub y último guardado desde aquí.
class SyncFooter extends ConsumerStatefulWidget {
  const SyncFooter({super.key});

  @override
  ConsumerState<SyncFooter> createState() => _SyncFooterState();
}

class _SyncFooterState extends ConsumerState<SyncFooter> {
  late final AppLifecycleListener _lifecycle;
  late final Timer _timer;

  void _refresh() {
    ref.invalidate(githubVersionProvider);
    ref.invalidate(githubRemoteNewerProvider);
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(githubStatusProvider).value;
    final version = ref.watch(githubVersionProvider);
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);
    final warn = style?.copyWith(
      color: scheme.error,
      fontWeight: FontWeight.w600,
    );

    Widget item(IconData icon, String text, {TextStyle? s, String? tooltip}) =>
        Tooltip(
          message: tooltip ?? '',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: (s ?? style)?.color),
              const SizedBox(width: 4),
              Text(text, style: s ?? style),
            ],
          ),
        );

    final List<Widget> items;
    if (status == null) {
      items = const [];
    } else if (!status.connected) {
      items = [
        item(
          Icons.cloud_off_outlined,
          'Sin GitHub: los datos están solo en este dispositivo',
        ),
      ];
    } else {
      final v = version.value;
      final mine = status.version;
      final task = ref.watch(syncTaskProvider);
      items = [
        if (task?.running ?? false)
          InkWell(
            onTap: showSyncProgress,
            child: item(Icons.sync, '${task!.kind == SyncKind.save ? 'Guardando en GitHub' : 'Trayendo de GitHub'}… ${task.percent} % · ver',
                s: style?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600)),
          ),
        if (version.isLoading && v == null)
          item(Icons.cloud_outlined, 'Consultando versión…')
        else if (version.hasError && v == null)
          item(Icons.cloud_off_outlined, 'Versión: sin conexión')
        else if (v == null)
          item(Icons.cloud_outlined, 'Aún no hay versiones en GitHub')
        else
          item(
            Icons.cloud_done_outlined,
            'Versión ${v.label} · ${shortDateTime(v.date)}',
            tooltip:
                'Última versión de tus datos en GitHub (1.N = N guardados)',
          ),
        item(
          Icons.save_outlined,
          status.savedAt == null
              ? 'Aún no guardas desde aquí'
              : 'Guardado aquí: ${shortDateTime(status.savedAt!)}',
          tooltip: 'Última vez que este dispositivo guardó en GitHub',
        ),
        if (v != null && mine != null && mine < v.number)
          item(
            Icons.sync_problem_outlined,
            'Aquí tienes la ${versionLabel(mine)}: trae la nueva',
            s: warn,
          )
        else if (status.hasLocalChanges)
          item(Icons.cloud_upload_outlined, 'Cambios sin guardar', s: warn),
      ];
    }
    if (items.isEmpty) return const SizedBox.shrink();

    return Material(
      color: scheme.surfaceContainerLow,
      child: SafeArea(
        top: false,
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 16,
            runSpacing: 2,
            children: items,
          ),
        ),
      ),
    );
  }
}

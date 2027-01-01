import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'github_sync_section.dart';
import 'github_sync_service.dart';
import 'sync_task.dart';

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

/// Pie de página fijo: estado del guardado automático y versión de los datos.
class SyncFooter extends ConsumerWidget {
  const SyncFooter({super.key, this.onlyProblems = false});

  /// En el celular solo aparece si algo necesita atención; lo demás ya lo dice la nube.
  final bool onlyProblems;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(githubStatusProvider).value;
    final task = ref.watch(syncTaskProvider);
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
              Flexible(child: Text(text, style: s ?? style)),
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
      // Lo que necesita atención se puede tocar para ver el detalle.
      Widget tappable(Widget child) => InkWell(onTap: showSyncProgress, child: child);
      items = [
        if (task?.running ?? false)
          tappable(item(Icons.sync, 'Guardando…', s: style?.copyWith(color: scheme.primary)))
        else if (task?.phase == SyncPhase.conflict)
          tappable(item(Icons.sync_problem_outlined, 'Elige con qué datos seguir', s: warn))
        else if (task?.phase == SyncPhase.error)
          tappable(item(Icons.cloud_off_outlined, task!.message!, s: warn))
        else if (status.hasLocalChanges || status.syncedAt == null)
          item(Icons.cloud_upload_outlined, 'Hay cambios por guardar')
        else
          item(
            Icons.cloud_done_outlined,
            'Guardado ${shortDateTime(status.syncedAt!)}',
            tooltip: 'Última vez que este dispositivo guardó o recibió cambios',
          ),
        if (status.version != null)
          item(
            Icons.history,
            'Versión ${versionLabel(status.version!)}',
            tooltip: 'Versión de tus datos en este dispositivo (1.N = N guardados en GitHub)',
          ),
      ];
    }
    final problem = status != null &&
        (!status.connected || task?.phase == SyncPhase.conflict || task?.phase == SyncPhase.error);
    if (onlyProblems && !problem) return const SizedBox.shrink();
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

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../di/providers.dart';
import '../widgets/common.dart';
import 'backup_service.dart';

final backupServiceProvider = Provider<BackupService>((ref) => BackupService(ref.watch(databaseProvider)));

final lastExportProvider = FutureProvider<DateTime?>((ref) => ref.watch(backupServiceProvider).lastExport());

/// Tarjeta "Copia de seguridad": exportar / importar todos los datos.
class BackupSection extends ConsumerStatefulWidget {
  const BackupSection({super.key});

  @override
  ConsumerState<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends ConsumerState<BackupSection> {
  bool _busy = false;

  static String _date(DateTime d) => DateFormat.yMMMMd('es').add_jm().format(d.toLocal());

  Future<bool> _export() async {
    final service = ref.read(backupServiceProvider);
    setState(() => _busy = true);
    try {
      final now = DateTime.now();
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Guardar copia de seguridad',
        fileName: BackupService.fileNameFor(now),
        bytes: await service.exportBytes(),
        mimeType: 'application/json',
      );
      // En Web el archivo se descarga directamente (no hay ruta de vuelta).
      if (saved == null && !kIsWeb) return false;
      await service.markExported(now);
      ref.invalidate(lastExportProvider);
      if (mounted) {
        showMessage(context, kIsWeb ? 'Copia descargada (revisa tu carpeta de Descargas).' : 'Copia guardada.');
      }
      return true;
    } catch (e) {
      if (mounted) showMessage(context, 'No se pudo guardar la copia: $e');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final service = ref.read(backupServiceProvider);
    final file = await FilePicker.pickFile(
      dialogTitle: 'Elegir copia de seguridad',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (file == null || !mounted) return;

    final Map<String, dynamic> json;
    try {
      json = service.decode(await file.readAsBytes());
    } on FormatException catch (e) {
      if (mounted) showMessage(context, e.message);
      return;
    }
    final info = service.inspect(json);
    if (!mounted) return;

    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.restore),
        title: const Text('¿Restaurar esta copia?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Archivo: ${file.name}'),
          if (info.exportedAt != null) Text('Creada: ${_date(info.exportedAt!)}'),
          Text('${info.months} meses'
              '${info.firstPeriod != null ? ' (${info.firstPeriod!.label} → ${info.lastPeriod!.label})' : ''}, '
              '${info.movements} consumos'),
          const SizedBox(height: 12),
          Text(
            'Se reemplazarán TODOS los datos de este dispositivo por los de la copia. '
            'Si no estás seguro, exporta primero lo que tienes ahora.',
            style: TextStyle(color: Theme.of(c).colorScheme.error),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(c, 'export-first'), child: const Text('Exportar actual primero')),
          FilledButton(onPressed: () => Navigator.pop(c, 'import'), child: const Text('Restaurar')),
        ],
      ),
    );
    if (choice == null) return;
    if (choice == 'export-first' && !await _export()) return;

    setState(() => _busy = true);
    try {
      await service.importJson(json);
      ref.invalidate(lastExportProvider);
      if (mounted) showMessage(context, 'Copia restaurada: ${info.months} meses.');
    } on FormatException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = ref.watch(lastExportProvider).value;
    final stale = last == null || DateTime.now().difference(last).inDays >= 30;
    final scheme = Theme.of(context).colorScheme;
    return SectionCard(
      title: 'Copia de seguridad',
      subtitle: 'Tus datos viven sólo en este dispositivo. Exporta un archivo para no perderlos '
          'o para pasarlos a otro (del computador al celular, por ejemplo).',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(stale ? Icons.warning_amber_rounded : Icons.check_circle_outline,
                size: 18, color: stale ? scheme.error : null),
            const SizedBox(width: 6),
            Expanded(
              child: Text(last == null
                  ? 'Aún no has hecho ninguna copia.'
                  : 'Última copia: ${_date(last)}${stale ? ' · hace más de un mes' : ''}'),
            ),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 12, children: [
            FilledButton.icon(
              onPressed: _busy ? null : _export,
              icon: const Icon(Icons.download),
              label: const Text('Exportar copia'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _import,
              icon: const Icon(Icons.upload_file),
              label: const Text('Importar copia'),
            ),
            if (_busy) const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
        ]),
      ),
    );
  }
}

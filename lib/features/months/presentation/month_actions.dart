import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/widgets/common.dart';
import '../../budget/domain/entities.dart';

/// Etiqueta, ícono y colores de cada estado de mes (nunca solo color).
({String label, IconData icon, Color bg, Color fg}) statusStyle(BuildContext context, PeriodStatus s) {
  final c = Theme.of(context).colorScheme;
  return switch (s) {
    PeriodStatus.open => (label: 'En curso', icon: Icons.play_circle_outline, bg: c.primaryContainer, fg: c.onPrimaryContainer),
    PeriodStatus.planned => (label: 'Planeado', icon: Icons.schedule, bg: c.tertiaryContainer, fg: c.onTertiaryContainer),
    PeriodStatus.closed => (label: 'Cerrado', icon: Icons.lock_outline, bg: c.surfaceContainerHighest, fg: c.onSurfaceVariant),
    PeriodStatus.template => (label: 'Plantilla', icon: Icons.copy_all_outlined, bg: c.surfaceContainerHighest, fg: c.onSurfaceVariant),
  };
}

class PeriodStatusChip extends StatelessWidget {
  const PeriodStatusChip(this.status, {super.key});
  final PeriodStatus status;

  @override
  Widget build(BuildContext context) {
    final s = statusStyle(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: s.bg, borderRadius: BorderRadius.circular(16)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(s.icon, size: 16, color: s.fg),
        const SizedBox(width: 4),
        Text(s.label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: s.fg)),
      ]),
    );
  }
}

Future<void> _run(BuildContext context, Future<void> Function() action, String done) async {
  try {
    await action();
    if (context.mounted) showMessage(context, done);
  } catch (e) {
    if (context.mounted) showMessage(context, e is StateError ? e.message : '$e');
  }
}

/// Abre (o reabre) [p]. Si ya hay otro mes en curso, pregunta si cerrarlo o devolverlo
/// a planeado. No borra nada de ninguno de los dos meses.
Future<void> openMonth(BuildContext context, WidgetRef ref, Period p) async {
  final service = ref.read(periodServiceProvider);
  final current = await service.openPeriod();
  if (!context.mounted) return;
  final verb = p.status == PeriodStatus.closed ? 'Reabrir' : 'Abrir';

  if (current == null || current.id == p.id) {
    final ok = await confirm(
      context,
      '$verb ${p.label}',
      '${p.label} quedará como mes en curso y se podrá editar. No se borra nada.',
      action: verb,
    );
    if (ok && context.mounted) await _run(context, () => service.activate(p.id), '${p.label} está en curso.');
    return;
  }

  final choice = await showDialog<PeriodStatus>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.swap_horiz),
      title: Text('$verb ${p.label}'),
      content: Text(
        'Solo puede haber un mes en curso y ahora es ${current.label}. ¿Qué hacemos con ${current.label}?\n\n'
        '• Devolver a planeado: queda pendiente para abrirlo cuando llegue su momento.\n'
        '• Cerrar: se archiva en el historial.\n\n'
        'En ambos casos se conserva todo lo que registraste.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        TextButton(
          onPressed: () => Navigator.pop(c, PeriodStatus.closed),
          child: Text('Cerrar ${current.label}'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, PeriodStatus.planned),
          child: Text('Devolver ${current.label} a planeado'),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  await _run(
    context,
    () => service.activate(p.id, currentOpenBecomes: choice),
    '${p.label} en curso · ${current.label} ${choice == PeriodStatus.closed ? 'cerrado' : 'vuelve a planeado'}.',
  );
}

Future<void> closeMonth(BuildContext context, WidgetRef ref, Period p) async {
  final ok = await confirm(
    context,
    'Cerrar ${p.label}',
    'Se archiva en el historial y deja de ser editable. Puedes reabrirlo desde la pestaña Meses cuando quieras.',
    action: 'Cerrar mes',
  );
  if (ok && context.mounted) {
    await _run(context, () => ref.read(periodServiceProvider).closeOnly(p.id), '${p.label} cerrado.');
  }
}

Future<void> postponeMonth(BuildContext context, WidgetRef ref, Period p) async {
  final ok = await confirm(
    context,
    'Devolver ${p.label} a planeado',
    'Deja de estar en curso pero conserva todo lo registrado. Ábrelo de nuevo cuando llegue su momento.',
    action: 'Devolver a planeado',
  );
  if (ok && context.mounted) {
    await _run(context, () => ref.read(periodServiceProvider).postpone(p.id), '${p.label} vuelve a planeado.');
  }
}

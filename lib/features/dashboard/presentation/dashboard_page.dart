import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/providers.dart';
import '../../../core/sync/github_sync_section.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/year_month.dart';
import '../../../core/widgets/common.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/period_summary.dart';
import '../../budget/presentation/period_page.dart';

/// Resumen: el mes en curso con todos sus controles.
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(openPeriodProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(open.value?.label ?? 'Finanzas personales'),
        actions: [
          if (open.value != null) ...[
            IconButton(
              tooltip: 'Abrir detalle',
              icon: const Icon(Icons.open_in_full),
              onPressed: () => context.push('/mes/${open.value!.id}'),
            ),
            if (MediaQuery.sizeOf(context).width < 600)
              IconButton.filledTonal(
                tooltip: 'Cerrar mes',
                onPressed: () => context.push('/iniciar-mes?cerrar=${open.value!.id}'),
                icon: const Icon(Icons.event_available),
              )
            else
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: FilledButton.tonalIcon(
                  onPressed: () => context.push('/iniciar-mes?cerrar=${open.value!.id}'),
                  icon: const Icon(Icons.event_available),
                  label: const Text('Cerrar mes'),
                ),
              ),
          ],
          const GithubSaveButton(),
          const ThemeToggleButton(),
        ],
      ),
      body: Column(children: [
        const GithubRemoteBanner(),
        Expanded(
          child: AsyncBody(
            value: open,
            builder: (period) => period == null ? const _NoOpenMonth() : _OpenMonth(periodId: period.id),
          ),
        ),
      ]),
    );
  }
}

class _OpenMonth extends ConsumerWidget {
  const _OpenMonth({required this.periodId});
  final int periodId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(periodDetailProvider(periodId));
    return AsyncBody(
      value: detail,
      builder: (d) {
        if (d == null) return const SizedBox();
        final ended = d.period.ym < YearMonth.now();
        return PeriodContent(
          detail: d,
          header: ended
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: MaterialBanner(
                    leading: const Icon(Icons.event_busy),
                    content: Text('${d.period.label} ya terminó. Ciérralo para archivarlo e iniciar '
                        '${d.period.ym.next.label}.'),
                    actions: [
                      FilledButton(
                        onPressed: () => context.push('/iniciar-mes?cerrar=${d.period.id}'),
                        child: const Text('Cerrar e iniciar'),
                      ),
                    ],
                  ),
                )
              : null,
        );
      },
    );
  }
}

class _NoOpenMonth extends ConsumerWidget {
  const _NoOpenMonth();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref.watch(allDetailsProvider).value ?? const <PeriodDetail>[];
    final closed = details.where((d) => d.period.status == PeriodStatus.closed).toList();
    final last = closed.isEmpty ? null : closed.last;
    final lastSummary = last == null ? null : PeriodSummary.of(last);
    final t = Theme.of(context).textTheme;

    return PageBody(maxWidth: 760, children: [
      const SizedBox(height: 24),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.event_note, size: 40, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text('No hay un mes en curso', style: t.headlineSmall),
            const SizedBox(height: 8),
            Text(
              details.isEmpty
                  ? 'Aún no hay datos en este dispositivo. Si ya los guardaste en GitHub, conéctalo en '
                      'Cuentas y tráelos. Si empiezas de cero, inicia el mes actual.'
                  : 'Tienes ${closed.length} meses en el historial. '
                      'Inicia el mes actual: se proponen los gastos fijos del último mes (con las cuotas '
                      'avanzadas) más lo que tengas programado en Planificación, y puedes editar todo antes de confirmar.',
            ),
            if (last != null) ...[
              const SizedBox(height: 16),
              Text('Último mes cerrado: ${last.period.label} · Restante ${formatMoney(lastSummary!.available)}',
                  style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 20),
            Wrap(spacing: 12, runSpacing: 12, children: [
              if (details.isEmpty)
                FilledButton.tonalIcon(
                  onPressed: () => context.go('/cuentas'),
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: const Text('Traer mis datos de GitHub'),
                ),
              FilledButton.icon(
                onPressed: () => context.push('/iniciar-mes'),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Iniciar mes'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/planificacion'),
                icon: const Icon(Icons.event_repeat),
                label: const Text('Programar ingresos y gastos'),
              ),
            ]),
          ]),
        ),
      ),
    ]);
  }
}

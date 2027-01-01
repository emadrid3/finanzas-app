import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/providers.dart';
import '../../../core/sync/github_sync_section.dart';
import '../../../core/theme/theme_mode_controller.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/year_month.dart';
import '../../../core/widgets/common.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/period_summary.dart';
import '../../budget/presentation/forms.dart';
import 'envelope_grid.dart';
import 'month_bar.dart';
import 'next_payment.dart';

/// Inicio: el mes en curso de un vistazo y las acciones de todos los días (gastar de una
/// bolsa y marcar un pago). El resto del mes está en `PeriodPage`.
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(openPeriodProvider);
    final period = open.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(period == null ? 'Finanzas personales' : YearMonth.monthNames[period.ym.month - 1]),
        actions: [
          GithubSaveButton(showLabel: period != null),
          if (period == null) const ThemeToggleButton() else _MonthMenu(period: period),
        ],
      ),
      body: Column(children: [
        const SyncConflictBanner(),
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

class _MonthMenu extends ConsumerWidget {
  const _MonthMenu({required this.period});
  final Period period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = switch (ref.watch(themeModeProvider)) {
      ThemeMode.system => 'el del sistema',
      ThemeMode.light => 'claro',
      ThemeMode.dark => 'oscuro',
    };
    return PopupMenuButton<String>(
      tooltip: 'Más opciones',
      onSelected: (v) => switch (v) {
        'detail' => context.push('/mes/${period.id}'),
        'close' => context.push('/iniciar-mes?cerrar=${period.id}'),
        _ => ref.read(themeModeProvider.notifier).cycle(),
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'detail', child: Text('Ver todo el mes')),
        const PopupMenuItem(value: 'close', child: Text('Cerrar mes')),
        PopupMenuItem(value: 'theme', child: Text('Cambiar tema (ahora: $theme)')),
      ],
    );
  }
}

class _OpenMonth extends ConsumerWidget {
  const _OpenMonth({required this.periodId});
  final int periodId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncBody(
        value: ref.watch(periodDetailProvider(periodId)),
        builder: (d) {
          if (d == null) return const SizedBox();
          final summary = PeriodSummary.of(d);
          final ended = d.period.ym < YearMonth.fromDate(todayOf(ref));
          return PageBody(maxWidth: 760, children: [
            if (ended) _MonthEnded(period: d.period),
            MonthBar(summary: summary),
            const SizedBox(height: 24),
            Text(
              summary.envelopeStatuses.isEmpty ? 'Crea una bolsa para tus gastos' : 'Toca una bolsa para gastar',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            EnvelopeGrid(
              envelopes: summary.envelopeStatuses,
              onTap: (item) => context.push('/mes/$periodId/gastar?bolsa=${item.id}'),
              onAdd: () => editItem(context, ref, periodId: periodId, kind: ItemKind.envelope),
            ),
            const SizedBox(height: 20),
            NextPayment(detail: d),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => context.push('/mes/$periodId'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: const Text('Ver todo el mes'),
            ),
          ]);
        },
      );
}

class _MonthEnded extends StatelessWidget {
  const _MonthEnded({required this.period});
  final Period period;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: MaterialBanner(
          leading: const Icon(Icons.event_busy),
          content: Text('${period.label} ya terminó. Ciérralo para archivarlo e iniciar ${period.ym.next.label}.'),
          actions: [
            FilledButton(
              onPressed: () => context.push('/iniciar-mes?cerrar=${period.id}'),
              child: const Text('Cerrar e iniciar'),
            ),
          ],
        ),
      );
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
                onPressed: () => context.go('/meses/planificacion'),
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../di/providers.dart';
import '../notifications/payment_notifications.dart';
import '../sync/sync_footer.dart';
import '../theme/app_theme.dart';
import '../update/tab_guard.dart';
import 'common.dart';

typedef _Destination = ({IconData icon, IconData selected, String label});

const List<_Destination> _destinations = [
  (icon: Icons.home_outlined, selected: Icons.home, label: 'Inicio'),
  (icon: Icons.calendar_month_outlined, selected: Icons.calendar_month, label: 'Meses'),
  (icon: Icons.bar_chart_outlined, selected: Icons.bar_chart, label: 'Historial'),
  (icon: Icons.account_balance_wallet_outlined, selected: Icons.account_balance_wallet, label: 'Cuentas'),
];

/// Menú de íconos abajo en móvil; riel lateral en tablet / escritorio / web ancha.
class ResponsiveShell extends ConsumerWidget {
  const ResponsiveShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  void _go(int index) =>
      shell.goBranch(index, initialLocation: index == shell.currentIndex);

  /// Botón "+": registrar un gasto del mes en curso.
  void _spend(BuildContext context, WidgetRef ref) {
    final open = ref.read(openPeriodProvider).value;
    if (open == null) {
      showMessage(context, 'Primero inicia el mes para registrar gastos.');
      _go(0);
      return;
    }
    context.push('/mes/${open.id}/gastar');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 760) {
      return Scaffold(
        body: Column(
          children: [
            const TabConflictBanner(),
            const PaymentNotifier(),
            Expanded(child: shell),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SyncFooter(onlyProblems: true),
            _BottomBar(current: shell.currentIndex, onSelect: _go, onSpend: () => _spend(context, ref)),
          ],
        ),
      );
    }
    final extended = width >= 1100;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: extended,
            selectedIndex: shell.currentIndex,
            onDestinationSelected: _go,
            labelType: extended
                ? NavigationRailLabelType.none
                : NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  Tooltip(
                    message: 'Finanzas personales',
                    child: Image.asset(
                      'assets/brand/logo.png',
                      width: 40,
                      height: 40,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FloatingActionButton(
                    elevation: 0,
                    highlightElevation: 0,
                    backgroundColor: AppTheme.amber,
                    foregroundColor: AppTheme.ink,
                    tooltip: 'Registrar gasto',
                    onPressed: () => _spend(context, ref),
                    child: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
            destinations: [
              for (final d in _destinations)
                NavigationRailDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selected),
                  label: Text(d.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: Column(
              children: [
                const TabConflictBanner(),
                const PaymentNotifier(),
                Expanded(child: shell),
                const SyncFooter(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cuatro secciones con ícono y, en el centro, el botón para registrar un gasto.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.current, required this.onSelect, required this.onSpend});

  final int current;
  final ValueChanged<int> onSelect;
  final VoidCallback onSpend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget item(int i) => Expanded(
          child: _BottomItem(destination: _destinations[i], selected: i == current, onTap: () => onSelect(i)),
        );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              item(0),
              item(1),
              Expanded(
                child: Center(
                  child: SizedBox.square(
                    dimension: 60,
                    child: IconButton.filled(
                      tooltip: 'Registrar gasto',
                      onPressed: onSpend,
                      style: IconButton.styleFrom(
                        backgroundColor: AppTheme.amber,
                        foregroundColor: AppTheme.ink,
                      ),
                      icon: const Icon(Icons.add, size: 32),
                    ),
                  ),
                ),
              ),
              item(2),
              item(3),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomItem extends StatelessWidget {
  const _BottomItem({required this.destination, required this.selected, required this.onTap});

  final _Destination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      child: InkResponse(
        onTap: onTap,
        radius: 40,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(selected ? destination.selected : destination.icon, size: 26, color: color),
              const SizedBox(height: 2),
              Text(
                destination.label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

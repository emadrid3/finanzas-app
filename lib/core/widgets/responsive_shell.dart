import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../notifications/payment_notifications.dart';
import '../sync/sync_footer.dart';
import '../update/tab_guard.dart';

/// Barra inferior en móvil; riel lateral en tablet / escritorio / web ancha.
class ResponsiveShell extends StatelessWidget {
  const ResponsiveShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const _destinations = [
    (
      icon: Icons.dashboard_outlined,
      selected: Icons.dashboard,
      label: 'Resumen',
    ),
    (
      icon: Icons.calendar_view_month_outlined,
      selected: Icons.calendar_view_month,
      label: 'Meses',
    ),
    (
      icon: Icons.insights_outlined,
      selected: Icons.insights,
      label: 'Historial',
    ),
    (
      icon: Icons.event_repeat_outlined,
      selected: Icons.event_repeat,
      label: 'Planificación',
    ),
    (
      icon: Icons.account_balance_wallet_outlined,
      selected: Icons.account_balance_wallet,
      label: 'Cuentas',
    ),
  ];

  void _go(int index) =>
      shell.goBranch(index, initialLocation: index == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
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
            const SyncFooter(),
            NavigationBar(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: _go,
              destinations: [
                for (final d in _destinations)
                  NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selected),
                    label: d.label,
                  ),
              ],
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: width >= 1100,
            selectedIndex: shell.currentIndex,
            onDestinationSelected: _go,
            labelType: width >= 1100
                ? NavigationRailLabelType.none
                : NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Tooltip(
                message: 'Finanzas personales',
                child: Image.asset(
                  'assets/brand/logo.png',
                  width: 40,
                  height: 40,
                  filterQuality: FilterQuality.medium,
                ),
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

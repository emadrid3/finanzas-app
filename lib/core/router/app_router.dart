import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/accounts/presentation/accounts_page.dart';
import '../../features/budget/presentation/payments_page.dart';
import '../../features/budget/presentation/period_page.dart';
import '../../features/dashboard/presentation/dashboard_page.dart';
import '../../features/history/presentation/history_page.dart';
import '../../features/months/presentation/months_page.dart';
import '../../features/movements/presentation/envelope_page.dart';
import '../../features/movements/presentation/spend_page.dart';
import '../../features/period_close/presentation/start_month_page.dart';
import '../../features/planning/presentation/planning_page.dart';
import '../widgets/responsive_shell.dart';

/// Rutas de la app. En Web se usa la estrategia por hash (`/#/historial`), que funciona en
/// GitHub Pages y Vercel sin reglas de reescritura.
/// Para abrir diálogos y mensajes sin depender de la pantalla actual (ej. al terminar
/// de guardar en segundo plano).
final rootNavigatorKey = GlobalKey<NavigatorState>();
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => ResponsiveShell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, _) => const DashboardPage())]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/meses',
            builder: (_, _) => const MonthsPage(),
            routes: [GoRoute(path: 'planificacion', builder: (_, _) => const PlanningPage())],
          ),
        ]),
        StatefulShellBranch(routes: [GoRoute(path: '/historial', builder: (_, _) => const HistoryPage())]),
        StatefulShellBranch(routes: [GoRoute(path: '/cuentas', builder: (_, _) => const AccountsPage())]),
      ],
    ),
    // Dirección anterior de Planificación, por si quedó guardada en el navegador.
    GoRoute(path: '/planificacion', redirect: (_, _) => '/meses/planificacion'),
    GoRoute(
      path: '/mes/:id',
      builder: (_, state) => PeriodPage(periodId: int.parse(state.pathParameters['id']!)),
      routes: [
        GoRoute(
          path: 'pagos',
          builder: (_, state) => PaymentsPage(periodId: int.parse(state.pathParameters['id']!)),
        ),
        GoRoute(
          path: 'gastar',
          builder: (_, state) => SpendPage(
            periodId: int.parse(state.pathParameters['id']!),
            itemId: int.tryParse(state.uri.queryParameters['bolsa'] ?? ''),
          ),
        ),
        GoRoute(
          path: 'bolsa/:itemId',
          builder: (_, state) => EnvelopePage(
            periodId: int.parse(state.pathParameters['id']!),
            itemId: int.parse(state.pathParameters['itemId']!),
          ),
        ),
      ],
    ),
    GoRoute(
      path: '/iniciar-mes',
      builder: (_, state) => StartMonthPage(
        closingPeriodId: int.tryParse(state.uri.queryParameters['cerrar'] ?? ''),
      ),
    ),
  ],
  errorBuilder: (context, state) => Scaffold(
    appBar: AppBar(),
    body: Center(child: Text('Página no encontrada: ${state.uri}')),
  ),
);

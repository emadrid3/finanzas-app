import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_build.dart';
import 'tab_channel.dart';

enum TabConflict {
  /// Otra pestaña tiene una versión más nueva: esta debe recargarse.
  thisIsOld,

  /// Otra pestaña tiene una versión anterior: hay que cerrarla.
  otherIsOld,
}

/// Escucha a las otras pestañas de la app (solo Web).
final tabConflictProvider = NotifierProvider<TabConflictNotifier, TabConflict?>(TabConflictNotifier.new);

class TabConflictNotifier extends Notifier<TabConflict?> {
  @override
  TabConflict? build() {
    if (appBuild == 0) return null; // desarrollo
    announceBuild(appBuild, (other) {
      if (other > appBuild) {
        state = TabConflict.thisIsOld;
      } else if (other < appBuild && state == null) {
        state = TabConflict.otherIsOld;
      }
    });
    return null;
  }
}

/// Aviso cuando hay pestañas de la app con versiones distintas.
class TabConflictBanner extends ConsumerWidget {
  const TabConflictBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conflict = ref.watch(tabConflictProvider);
    if (conflict == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return MaterialBanner(
      backgroundColor: scheme.errorContainer,
      leading: Icon(Icons.system_update_alt, color: scheme.onErrorContainer),
      content: Text(
        conflict == TabConflict.thisIsOld
            ? 'Hay una versión nueva de la app abierta en otra pestaña. Recarga esta para seguir usando la nueva.'
            : 'Otra pestaña tiene abierta una versión anterior de la app. Ciérrala y recarga esta; '
                'si no, algunos cambios podrían no guardarse.',
        style: TextStyle(color: scheme.onErrorContainer),
      ),
      actions: [const FilledButton(onPressed: reloadApp, child: Text('Recargar'))],
    );
  }
}

/// Pantalla completa cuando la base quedó a medio actualizar por una pestaña vieja.
class OutdatedDatabaseApp extends StatelessWidget {
  const OutdatedDatabaseApp({super.key, required this.missing});
  final List<String> missing;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1F6F5C), useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF1F6F5C), brightness: Brightness.dark, useMaterial3: true),
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Card(
              margin: const EdgeInsets.all(24),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.system_update_alt, size: 40),
                  const SizedBox(height: 12),
                  Text('La app se actualizó', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  const Text(
                    'Hay otra pestaña con la versión anterior abierta, y eso impide terminar la actualización.\n\n'
                    '1. Cierra todas las pestañas de Finanzas personales (también en otras ventanas).\n'
                    '2. Vuelve a abrir la app.\n\n'
                    'Tus datos están a salvo: no se borró nada.',
                  ),
                  const SizedBox(height: 20),
                  const FilledButton(onPressed: reloadApp, child: Text('Ya las cerré, recargar')),
                  const SizedBox(height: 12),
                  Text('Detalle: faltan ${missing.join(', ')}', style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

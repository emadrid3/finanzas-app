import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/database/schema_check.dart';
import 'core/di/providers.dart';
import 'core/seed/seed_loader.dart';
import 'core/update/tab_guard.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');
  await initializeDateFormatting('es_CO');

  final db = AppDatabase();
  // Si otra pestaña con una versión anterior tiene la base abierta, la migración no
  // corrió: avisar en vez de fallar al guardar.
  final missing = await missingColumns(db);
  if (missing.isNotEmpty) {
    runApp(OutdatedDatabaseApp(missing: missing));
    return;
  }
  // Primer arranque: carga el historial importado de Finanzas.xlsx.
  await SeedLoader(db).seedIfNeeded();

  runApp(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: const FinanzasApp(),
  ));
}

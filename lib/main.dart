import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/di/providers.dart';
import 'core/seed/seed_loader.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');
  await initializeDateFormatting('es_CO');

  final db = AppDatabase();
  // Primer arranque: carga el historial importado de Finanzas.xlsx.
  await SeedLoader(db).seedIfNeeded();

  runApp(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: const FinanzasApp(),
  ));
}

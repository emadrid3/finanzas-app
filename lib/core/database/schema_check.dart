import 'app_database.dart';

/// Columnas que la app espera y la base abierta no tiene ("tabla.columna").
///
/// En Web todas las pestañas comparten la misma base. Si una pestaña con una versión
/// anterior la abrió primero, la versión nueva no alcanza a migrarla: leer funciona,
/// pero guardar falla. Detectarlo al arrancar permite explicarlo en vez de fallar.
Future<List<String>> missingColumns(AppDatabase db) async {
  final missing = <String>[];
  for (final t in db.allTables) {
    final rows = await db.customSelect('PRAGMA table_info("${t.actualTableName}")').get();
    final present = {for (final r in rows) r.read<String>('name')};
    for (final c in t.$columns) {
      if (!present.contains(c.name)) missing.add('${t.actualTableName}.${c.name}');
    }
  }
  return missing;
}

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Abre la base de datos local.
///
/// * iOS / Android / escritorio: SQLite nativo en el directorio de la app.
/// * Web: SQLite compilado a WebAssembly (`web/sqlite3.wasm` + `web/drift_worker.js`),
///   persistido en OPFS o IndexedDB según lo que soporte el navegador.
QueryExecutor openConnection() => driftDatabase(
      name: 'finanzas_personales',
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
      ),
    );

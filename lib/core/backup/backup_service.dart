import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../utils/year_month.dart';

/// Lo que contiene un archivo de copia de seguridad (para confirmar antes de importar).
class BackupInfo {
  const BackupInfo({
    required this.exportedAt,
    required this.schemaVersion,
    required this.counts,
    this.firstPeriod,
    this.lastPeriod,
  });

  final DateTime? exportedAt;
  final int schemaVersion;

  /// Filas por tabla.
  final Map<String, int> counts;

  /// Primer y último mes (sin plantillas).
  final YearMonth? firstPeriod;
  final YearMonth? lastPeriod;

  int get months => counts['periods'] ?? 0;
  int get movements => counts['movements'] ?? 0;
}

/// Exporta e importa TODOS los datos de la app como un JSON portable entre dispositivos
/// (celular ↔ computador ↔ navegador).
///
/// La importación reemplaza todo dentro de una transacción: si el archivo está dañado no
/// se cambia nada.
class BackupService {
  BackupService(this._db);

  final AppDatabase _db;

  static const format = 'finanzas-personales-backup';

  /// Preferencias propias de cada dispositivo: no viajan en la copia ni se sobrescriben.
  /// (tema, fecha de la última copia y la conexión con GitHub, que incluye el token).
  static bool isDeviceSetting(String key) =>
      key == 'theme.mode' || key == lastExportKey || key.startsWith('github.');
  static const lastExportKey = 'backup.lastExport';

  /// Orden de inserción (respeta llaves foráneas); se borra en orden inverso.
  List<TableInfo<Table, dynamic>> get _tables => [
        _db.accounts,
        _db.recurringRules,
        _db.periods,
        _db.incomes,
        _db.budgetItems,
        _db.movements,
        _db.fortnightSplits,
        _db.settings,
      ];

  /// Constructores `fromJson` generados por drift (inverso exacto de `toJson`).
  late final Map<TableInfo<Table, dynamic>, Insertable Function(Map<String, dynamic>)> _fromJson = {
    _db.accounts: AccountRow.fromJson,
    _db.recurringRules: RecurringRuleRow.fromJson,
    _db.periods: PeriodRow.fromJson,
    _db.incomes: IncomeRow.fromJson,
    _db.budgetItems: BudgetItemRow.fromJson,
    _db.movements: MovementRow.fromJson,
    _db.fortnightSplits: FortnightSplitRow.fromJson,
    _db.settings: SettingRow.fromJson,
  };

  // ---------------------------------------------------------------- exportar

  Future<Map<String, dynamic>> exportJson({DateTime? now}) async {
    final tables = <String, List<Map<String, dynamic>>>{};
    for (final t in _tables) {
      final rows = await _db.select(t).get();
      tables[t.actualTableName] = [
        for (final r in rows)
          if (r is! SettingRow || !isDeviceSetting(r.key)) (r as DataClass).toJson(),
      ];
    }
    return {
      'format': format,
      'schemaVersion': _db.schemaVersion,
      'exportedAt': (now ?? DateTime.now()).toIso8601String(),
      'tables': tables,
    };
  }

  Future<Uint8List> exportBytes() async =>
      Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent(' ').convert(await exportJson())));

  Future<void> markExported(DateTime when) => _db.setSetting(lastExportKey, when.toIso8601String());

  Future<DateTime?> lastExport() async {
    final v = await _db.getSetting(lastExportKey);
    return v == null ? null : DateTime.tryParse(v);
  }

  static String fileNameFor(DateTime d) =>
      'finanzas-respaldo-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.json';

  // ---------------------------------------------------------------- leer / validar

  /// Decodifica y valida un archivo. Lanza [FormatException] con un mensaje para el usuario.
  Map<String, dynamic> decode(List<int> bytes) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on Object {
      throw const FormatException('El archivo no es una copia de seguridad válida (no es JSON).');
    }
    if (json is! Map<String, dynamic> || json['format'] != format || json['tables'] is! Map) {
      throw const FormatException('El archivo no es una copia de seguridad de Finanzas Personales.');
    }
    final version = json['schemaVersion'];
    if (version is! int) throw const FormatException('La copia no indica su versión.');
    if (version > _db.schemaVersion) {
      throw const FormatException('La copia se hizo con una versión más nueva de la app. Actualiza la app primero.');
    }
    if (version < 5) _addOutsideIncome(json['tables'] as Map);
    return json;
  }

  /// Antes del esquema v5 los abonos no decían si salieron del ingreso: todos contaban.
  static void _addOutsideIncome(Map tables) {
    for (final m in ((tables['movements'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      m.putIfAbsent('outsideIncome', () => false);
    }
  }

  BackupInfo inspect(Map<String, dynamic> json) {
    final tables = (json['tables'] as Map).cast<String, dynamic>();
    final periods = ((tables['periods'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .where((p) => p['status'] != 'template')
        .map((p) => YearMonth(p['year'] as int, p['month'] as int))
        .toList()
      ..sort();
    return BackupInfo(
      exportedAt: DateTime.tryParse(json['exportedAt'] as String? ?? ''),
      schemaVersion: json['schemaVersion'] as int,
      counts: {
        for (final e in tables.entries) e.key: (e.value as List).length,
        'periods': periods.length,
      },
      firstPeriod: periods.isEmpty ? null : periods.first,
      lastPeriod: periods.isEmpty ? null : periods.last,
    );
  }

  /// Tablas de [json] con la misma forma que [exportJson] en esta versión de la app: las
  /// columnas que una copia anterior no traía quedan vacías. Sirve para comparar versiones.
  Map<String, List<Map<String, dynamic>>> normalizedTables(Map<String, dynamic> json) {
    final tables = (json['tables'] as Map).cast<String, dynamic>();
    try {
      return {
        for (final t in _tables)
          t.actualTableName: [
            for (final r in ((tables[t.actualTableName] as List?) ?? const []).cast<Map<String, dynamic>>())
              if (t != _db.settings || !isDeviceSetting(r['key'] as String))
                (_fromJson[t]!(r) as DataClass).toJson(),
          ],
      };
    } on Object {
      throw const FormatException('La copia está dañada o incompleta; no se cambió nada.');
    }
  }

  // ---------------------------------------------------------------- importar

  /// Reemplaza todos los datos por los de [json] (ya validado con [decode]).
  ///
  /// [onlyIf] y [after] corren en la misma transacción: si [onlyIf] da `false` no se cambia
  /// nada y devuelve `false`. Así una sincronización en segundo plano no borra algo que se
  /// registró mientras descargaba.
  Future<bool> importJson(
    Map<String, dynamic> json, {
    Future<bool> Function()? onlyIf,
    Future<void> Function()? after,
  }) async {
    final tables = (json['tables'] as Map).cast<String, dynamic>();
    // Conserva las preferencias del dispositivo.
    final keep = {
      for (final r in await _db.select(_db.settings).get())
        if (isDeviceSetting(r.key)) r.key: r.value,
    };

    try {
      return await _db.transaction(() async {
        if (onlyIf != null && !await onlyIf()) return false;
        // Los bolsillos referencian a su cuenta padre: se validan las llaves al final.
        await _db.customStatement('PRAGMA defer_foreign_keys = ON');
        for (final t in _tables.reversed) {
          await _db.delete(t).go();
        }
        for (final t in _tables) {
          final rows = ((tables[t.actualTableName] as List?) ?? const []).cast<Map<String, dynamic>>();
          await _db.batch((b) {
            for (final r in rows) {
              if (t == _db.settings && isDeviceSetting(r['key'] as String)) continue;
              b.insert(t, _fromJson[t]!(r), mode: InsertMode.insertOrReplace);
            }
          });
        }
        for (final e in keep.entries) {
          await _db.setSetting(e.key, e.value);
        }
        // Una copia nunca debe volver a disparar la carga inicial del Excel.
        if (await _db.getSetting('seed.version') == null) await _db.setSetting('seed.version', '1');
        await after?.call();
        return true;
      });
    } on FormatException {
      rethrow;
    } on Object {
      throw const FormatException('La copia está dañada o incompleta; no se cambió nada.');
    }
  }
}

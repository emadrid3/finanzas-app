import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';

import '../../features/budget/domain/income_percentage.dart';
import '../database/app_database.dart';

/// Carga el historial importado de Finanzas.xlsx (`assets/seed/historico.json`, generado
/// por `tool/import_excel.py`) la primera vez que se abre la app.
///
/// El archivo es opcional: contiene datos personales, por eso no se sube al repositorio
/// ni va en la versión publicada. Sin él, la app arranca vacía (y los datos se traen de
/// GitHub o de una copia de seguridad).
class SeedLoader {
  SeedLoader(this._db, {AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static const assetPath = 'assets/seed/historico.json';
  static const _seededKey = 'seed.version';

  final AppDatabase _db;
  final AssetBundle _bundle;

  Future<bool> seedIfNeeded() async {
    if (await _db.getSetting(_seededKey) != null) return false;
    final String raw;
    try {
      raw = await _bundle.loadString(assetPath);
    } on Object {
      return false; // Versión publicada: sin historial incluido.
    }
    await importJson(jsonDecode(raw) as Map<String, dynamic>);
    return true;
  }

  /// Borra todo y vuelve a cargar el historial del Excel.
  Future<void> reset() async {
    await _db.transaction(() async {
      for (final t in _db.allTables.toList().reversed) {
        await _db.delete(t).go();
      }
    });
    final json = jsonDecode(await _bundle.loadString(assetPath)) as Map<String, dynamic>;
    await importJson(json);
  }

  Future<void> importJson(Map<String, dynamic> json) => _db.transaction(() async {
        for (final a in (json['accounts'] as List).cast<Map<String, dynamic>>()) {
          await _db.into(_db.accounts).insert(AccountsCompanion.insert(name: a['name'] as String, type: a['type'] as String));
        }
        for (final p in (json['periods'] as List).cast<Map<String, dynamic>>()) {
          await _insertPeriod(
            p,
            year: p['year'] as int,
            month: p['month'] as int,
            status: p['status'] as String,
            title: null,
          );
        }
        var templateIndex = 0;
        for (final t in (json['templates'] as List).cast<Map<String, dynamic>>()) {
          templateIndex++;
          // Las plantillas no son meses: se guardan con año 0.
          await _insertPeriod(t, year: 0, month: templateIndex, status: 'template', title: t['name'] as String);
        }
        await _db.setSetting(_seededKey, '${json['version']}');
      });

  Future<void> _insertPeriod(
    Map<String, dynamic> p, {
    required int year,
    required int month,
    required String status,
    required String? title,
  }) async {
    final periodId = await _db.into(_db.periods).insert(PeriodsCompanion.insert(
          year: year,
          month: month,
          status: status,
          title: Value(title),
          sheetName: Value(p['sheetName'] as String? ?? p['name'] as String?),
          notes: Value(p['notes'] as String?),
          closedAt: Value(status == 'closed' ? DateTime(year, month + 1, 0) : null),
        ));
    final incomeTotal = (p['incomes'] as List)
        .cast<Map<String, dynamic>>()
        .where((i) => i['countsInTotal'] as bool? ?? true)
        .fold<int>(0, (s, i) => s + (i['amount'] as int));
    await _db.batch((b) {
      for (final i in (p['incomes'] as List).cast<Map<String, dynamic>>()) {
        b.insert(
          _db.incomes,
          IncomesCompanion.insert(
            periodId: periodId,
            name: i['name'] as String,
            amount: i['amount'] as int,
            countsInTotal: Value(i['countsInTotal'] as bool? ?? true),
          ),
        );
      }
      var order = 0;
      for (final i in (p['items'] as List).cast<Map<String, dynamic>>()) {
        // En los meses que aún se editan (planeados, plantilla) el diezmo pasa a ser el
        // 10 % de los ingresos; el historial cerrado conserva el valor del Excel.
        final percent = status == 'closed' ? null : defaultPercentFor(i['name'] as String);
        b.insert(
          _db.budgetItems,
          BudgetItemsCompanion.insert(
            periodId: periodId,
            name: i['name'] as String,
            kind: i['kind'] as String,
            plannedAmount: percent == null ? i['amount'] as int : amountFromPercent(incomeTotal, percent),
            percentOfIncome: Value(percent),
            // En el historial todo se da por pagado salvo que el Excel marque "x".
            isPaid: Value(status == 'closed' ? (i['isPaid'] as bool? ?? true) : (i['isPaid'] as bool? ?? false)),
            installmentCurrent: Value(i['installmentCurrent'] as int?),
            installmentTotal: Value(i['installmentTotal'] as int?),
            countsInTotal: Value(i['countsInTotal'] as bool? ?? true),
            sortOrder: Value(order++),
          ),
        );
      }
    });
  }
}

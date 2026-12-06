import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzas_personales/core/database/app_database.dart';
import 'package:finanzas_personales/core/database/schema_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('detecta columnas que faltan (base a medio actualizar por una pestaña vieja)', () async {
    final db = AppDatabase(NativeDatabase.memory());
    expect(await missingColumns(db), isEmpty);
    await db.customStatement('ALTER TABLE budget_items DROP COLUMN due_day');
    expect(await missingColumns(db), ['budget_items.due_day']);
    await db.close();
  });
}

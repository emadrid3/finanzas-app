import 'package:drift/drift.dart';

import 'connection.dart';

part 'app_database.g.dart';

// Montos: enteros en pesos (COP). Enums: texto con el `name` del enum de dominio.

@DataClassName('AccountRow')
class Accounts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 80)();
  TextColumn get type => text()();
  IntColumn get parentId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get color => integer().withDefault(const Constant(0xFF2E7D6B))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

@DataClassName('PeriodRow')
class Periods extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get year => integer()();
  IntColumn get month => integer()();
  TextColumn get status => text()();
  TextColumn get title => text().nullable()();
  TextColumn get sheetName => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get closedAt => dateTime().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {year, month},
  ];
}

@DataClassName('IncomeRow')
class Incomes extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get periodId =>
      integer().references(Periods, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  IntColumn get amount => integer()();
  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();
  BoolColumn get countsInTotal => boolean().withDefault(const Constant(true))();
  IntColumn get ruleId => integer().nullable().references(
    RecurringRules,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

@DataClassName('BudgetItemRow')
class BudgetItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get periodId =>
      integer().references(Periods, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get kind => text()();
  IntColumn get plannedAmount => integer()();
  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();
  BoolColumn get isPaid => boolean().withDefault(const Constant(false))();
  IntColumn get installmentCurrent => integer().nullable()();
  IntColumn get installmentTotal => integer().nullable()();
  BoolColumn get countsInTotal => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// Si no es nulo, el valor se calcula como este % del total de ingresos del mes
  /// (ej. Diezmo = 10). Añadida en el esquema v2.
  RealColumn get percentOfIncome => real().nullable()();

  /// Día del mes en que vence el pago (1–31); `null` = sin fecha límite. Esquema v3.
  /// Compra en cuotas pagada por completo antes de terminar: guarda el valor de la cuota
  /// (el rubro queda con lo pagado ese mes) y deja de pasar a los meses siguientes.
  /// `null` = no se ha liquidado. Esquema v4.
  IntColumn get settledFromAmount => integer().nullable()();
  IntColumn get dueDay => integer().nullable()();
  IntColumn get ruleId => integer().nullable().references(
    RecurringRules,
    #id,
    onDelete: KeyAction.setNull,
  )();
}

@DataClassName('MovementRow')
class Movements extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get itemId =>
      integer().references(BudgetItems, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get date => dateTime()();
  IntColumn get amount => integer()();
  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get note => text().nullable()();

  /// Abono que no salió del ingreso del mes (lo puso otra persona, o salió de otra plata):
  /// baja la deuda, pero no descuenta del disponible. Esquema v5.
  BoolColumn get outsideIncome => boolean().withDefault(const Constant(false))();
}

@DataClassName('FortnightSplitRow')
class FortnightSplits extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get periodId =>
      integer().references(Periods, #id, onDelete: KeyAction.cascade)();
  // ignore: recursive_getters (patrón de drift: la restricción CHECK referencia la propia columna)
  IntColumn get fortnight => integer().check(fortnight.isIn(const [1, 2]))();
  IntColumn get amount => integer()();
  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get note => text().nullable()();
}

@DataClassName('RecurringRuleRow')
class RecurringRules extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get target => text()();
  TextColumn get name => text()();
  IntColumn get amount => integer()();
  IntColumn get startYear => integer()();
  IntColumn get startMonth => integer()();
  IntColumn get durationMonths => integer().nullable()();
  IntColumn get installmentStart => integer().nullable()();
  IntColumn get installmentTotal => integer().nullable()();
  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();
  BoolColumn get active => boolean().withDefault(const Constant(true))();

  /// Ver [BudgetItems.percentOfIncome]. Esquema v2.
  RealColumn get percentOfIncome => real().nullable()();

  /// Ver [BudgetItems.dueDay]. Esquema v3.
  IntColumn get dueDay => integer().nullable()();
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    Accounts,
    Periods,
    Incomes,
    BudgetItems,
    Movements,
    FortnightSplits,
    RecurringRules,
    Settings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? openConnection());

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(budgetItems, budgetItems.percentOfIncome);
        await m.addColumn(recurringRules, recurringRules.percentOfIncome);
        await migrateTitheToPercent();
      }
      if (from < 3) {
        await m.addColumn(budgetItems, budgetItems.dueDay);
        await m.addColumn(recurringRules, recurringRules.dueDay);
      }
      if (from < 4) {
        await m.addColumn(budgetItems, budgetItems.settledFromAmount);
      }
      if (from < 5) {
        await m.addColumn(movements, movements.outsideIncome);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Paso de datos de la migración v1 → v2: el diezmo pasa a ser el 10 % de los ingresos
  /// en los meses que aún se editan; los meses cerrados conservan el valor histórico.
  Future<void> migrateTitheToPercent() async {
    await customStatement('''
              UPDATE budget_items SET percent_of_income = 10
              WHERE lower(trim(name)) = 'diezmo'
                AND period_id IN (SELECT id FROM periods WHERE status <> 'closed')
            ''');
    await customStatement('''
              UPDATE budget_items SET planned_amount = CAST(round((
                SELECT COALESCE(SUM(i.amount), 0) FROM incomes i
                WHERE i.period_id = budget_items.period_id AND i.counts_in_total = 1
              ) * percent_of_income / 100.0) AS INTEGER)
              WHERE percent_of_income IS NOT NULL
            ''');
    await customStatement('''
              UPDATE recurring_rules SET percent_of_income = 10 WHERE lower(trim(name)) = 'diezmo'
            ''');
  }

  Future<String?> getSetting(String key) async => (await (select(
    settings,
  )..where((s) => s.key.equals(key))).getSingleOrNull())?.value;

  Future<void> deleteSetting(String key) => (delete(settings)..where((t) => t.key.equals(key))).go();

  Future<void> setSetting(String key, String value) => into(settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
}

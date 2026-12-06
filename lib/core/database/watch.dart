import 'package:drift/drift.dart';

/// Emite [load] al suscribirse y de nuevo cada vez que cambia alguna de [tables].
///
/// Permite componer consultas de varias tablas en un solo stream reactivo sin rxdart.
Stream<T> watchTables<T>(
  GeneratedDatabase db,
  List<TableInfo> tables,
  Future<T> Function() load,
) async* {
  yield await load();
  await for (final _ in db.tableUpdates(TableUpdateQuery.onAllTables(tables))) {
    yield await load();
  }
}

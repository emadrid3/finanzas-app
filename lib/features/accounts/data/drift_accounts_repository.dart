import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/account.dart';
import '../domain/accounts_repository.dart';

class DriftAccountsRepository implements AccountsRepository {
  DriftAccountsRepository(this._db);

  final AppDatabase _db;

  static Account _map(AccountRow r) => Account(
        id: r.id,
        name: r.name,
        type: AccountType.values.byName(r.type),
        parentId: r.parentId,
        color: r.color,
        archived: r.archived,
      );

  @override
  Stream<List<Account>> watchAccounts() =>
      (_db.select(_db.accounts)..orderBy([(a) => OrderingTerm.asc(a.id)])).watch().map((rows) => rows.map(_map).toList());

  @override
  Future<void> saveAccount(Account a) async {
    final c = AccountsCompanion(
      name: Value(a.name),
      type: Value(a.type.name),
      parentId: Value(a.parentId),
      color: Value(a.color),
      archived: Value(a.archived),
    );
    if (a.id == 0) {
      await _db.into(_db.accounts).insert(c);
    } else {
      await (_db.update(_db.accounts)..where((t) => t.id.equals(a.id))).write(c);
    }
  }

  @override
  Future<void> deleteAccount(int id) => (_db.delete(_db.accounts)..where((t) => t.id.equals(id))).go();
}

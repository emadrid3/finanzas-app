import 'account.dart';

abstract interface class AccountsRepository {
  Stream<List<Account>> watchAccounts();
  Future<void> saveAccount(Account account);
  Future<void> deleteAccount(int id);
}

import '../../budget/domain/entities.dart';
import '../../budget/domain/period_summary.dart';
import 'account.dart';

/// Cuánto dinero del mes está en una cuenta y para qué.
class MoneyLocation {
  MoneyLocation({required this.account});

  /// `null` = rubros sin cuenta asignada.
  final Account? account;

  /// Saldo de bolsas de gasto guardado aquí.
  int envelopes = 0;

  /// Gastos fijos aún sin pagar que salen de aquí.
  int pendingPayments = 0;

  /// Dinero libre asignado a quincenas en esta cuenta.
  int free = 0;

  final List<({String label, int amount})> lines = [];

  int get total => envelopes + pendingPayments + free;
}

/// Responde "¿dónde está el dinero?" para un mes.
class MoneyLocator {
  const MoneyLocator();

  List<MoneyLocation> locate(PeriodDetail detail, List<Account> accounts) {
    final summary = PeriodSummary.of(detail);
    final byAccount = <int?, MoneyLocation>{};
    MoneyLocation at(int? id) =>
        byAccount.putIfAbsent(id, () => MoneyLocation(account: accounts.byId(id)));

    for (final e in summary.envelopeStatuses) {
      if (e.remaining == 0) continue;
      final loc = at(e.item.accountId);
      loc.envelopes += e.remaining;
      loc.lines.add((label: 'Bolsa · ${e.item.name}', amount: e.remaining));
    }
    for (final item in detail.items) {
      if (item.kind == ItemKind.envelope || item.isPaid || !item.countsInTotal) continue;
      final remaining = detail.remainingOf(item);
      if (remaining == 0) continue;
      final loc = at(item.accountId);
      loc.pendingPayments += remaining;
      loc.lines.add((label: 'Por pagar · ${item.name}', amount: remaining));
    }
    for (final s in detail.splits) {
      final loc = at(s.accountId);
      loc.free += s.amount;
      loc.lines.add((label: 'Libre · Quincena ${s.fortnight}${s.note == null ? '' : ' (${s.note})'}', amount: s.amount));
    }
    final unallocated = summary.unallocated;
    if (unallocated != 0) {
      final loc = at(null);
      loc.free += unallocated;
      loc.lines.add((label: 'Libre sin asignar a quincena', amount: unallocated));
    }

    final result = byAccount.values.toList()
      ..sort((a, b) {
        if (a.account == null) return 1;
        if (b.account == null) return -1;
        return b.total.compareTo(a.total);
      });
    return result;
  }
}

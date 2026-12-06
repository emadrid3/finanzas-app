import 'package:flutter/material.dart';

enum AccountType {
  cash('Efectivo', Icons.payments_outlined),
  bank('Banco', Icons.account_balance_outlined),
  wallet('Billetera digital', Icons.phone_iphone_outlined),
  pocket('Bolsillo', Icons.savings_outlined);

  const AccountType(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Cuenta financiera o bolsillo (un bolsillo cuelga de una cuenta padre:
/// "Bancolombia › Gasolina").
class Account {
  const Account({
    required this.id,
    required this.name,
    required this.type,
    this.parentId,
    this.color = 0xFF2E7D6B,
    this.archived = false,
  });

  final int id;
  final String name;
  final AccountType type;
  final int? parentId;
  final int color;
  final bool archived;

  bool get isPocket => parentId != null;
}

extension AccountListX on List<Account> {
  Account? byId(int? id) {
    if (id == null) return null;
    for (final a in this) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// "Bancolombia › Gasolina" para bolsillos, el nombre para cuentas.
  String displayName(int? id) {
    final a = byId(id);
    if (a == null) return 'Sin cuenta';
    final parent = byId(a.parentId);
    return parent == null ? a.name : '${parent.name} › ${a.name}';
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/backup/backup_section.dart';
import '../../../core/di/providers.dart';
import '../../../core/notifications/payment_notifications.dart';
import '../../../core/sync/github_sync_section.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/common.dart';
import '../domain/account.dart';
import '../domain/money_location.dart';

/// Cuentas, bolsillos y "¿Dónde está el dinero?" del mes en curso.
class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    final open = ref.watch(openPeriodProvider).value;
    final detail = open == null ? null : ref.watch(periodDetailProvider(open.id)).value;
    final t = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Cuentas y respaldo'), actions: const [ThemeToggleButton()]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editAccount(context, ref, accounts.value ?? const []),
        icon: const Icon(Icons.add),
        label: const Text('Cuenta o bolsillo'),
      ),
      body: AsyncBody(
        value: accounts,
        builder: (list) {
          final roots = list.where((a) => a.parentId == null).toList();
          final locations = detail == null ? const <MoneyLocation>[] : const MoneyLocator().locate(detail, list);
          return PageBody(children: [
            SectionCard(
              title: '¿Dónde está el dinero?',
              subtitle: open == null
                  ? 'Inicia un mes para ver la distribución'
                  : '${open.label} · saldo de bolsas, pagos pendientes y dinero libre por cuenta',
              child: locations.isEmpty
                  ? const EmptyHint('Asigna una cuenta a tus bolsas, gastos y quincenas para verlos aquí.')
                  : Column(children: [
                      for (final loc in locations)
                        ExpansionTile(
                          leading: Icon(loc.account?.type.icon ?? Icons.help_outline),
                          title: Text(loc.account == null ? 'Sin cuenta asignada' : list.displayName(loc.account!.id)),
                          subtitle: Text([
                            if (loc.envelopes != 0) 'Bolsas ${formatMoney(loc.envelopes)}',
                            if (loc.pendingPayments != 0) 'Por pagar ${formatMoney(loc.pendingPayments)}',
                            if (loc.free != 0) 'Libre ${formatMoney(loc.free)}',
                          ].join(' · ')),
                          trailing: MoneyText(loc.total, signed: true, style: t.titleSmall),
                          children: [
                            for (final line in loc.lines)
                              ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.only(left: 72, right: 16),
                                title: Text(line.label),
                                trailing: MoneyText(line.amount, signed: true),
                              ),
                          ],
                        ),
                    ]),
            ),
            SectionCard(
              title: 'Mis cuentas',
              subtitle: 'Los bolsillos cuelgan de una cuenta (ej. Bancolombia › Gasolina)',
              child: Column(children: [
                for (final root in roots) ...[
                  _AccountTile(account: root, accounts: list),
                  for (final child in list.where((a) => a.parentId == root.id))
                    _AccountTile(account: child, accounts: list, indent: true),
                ],
                const SizedBox(height: 8),
              ]),
            ),
            const NotificationsSection(),
            const GithubSyncSection(),
            const BackupSection(),
          ]);
        },
      ),
    );
  }
}

class _AccountTile extends ConsumerWidget {
  const _AccountTile({required this.account, required this.accounts, this.indent = false});

  final Account account;
  final List<Account> accounts;
  final bool indent;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
        contentPadding: EdgeInsets.only(left: indent ? 48 : 16, right: 16),
        leading: Icon(account.type.icon),
        title: Text(account.name, style: TextStyle(decoration: account.archived ? TextDecoration.lineThrough : null)),
        subtitle: Text(account.type.label),
        trailing: const Icon(Icons.edit_outlined, size: 18),
        onTap: () => _editAccount(context, ref, accounts, account: account),
      );
}

Future<void> _editAccount(BuildContext context, WidgetRef ref, List<Account> accounts, {Account? account}) {
  return showAdaptiveForm<void>(
    context,
    title: account == null ? 'Nueva cuenta o bolsillo' : 'Editar ${account.name}',
    builder: (_) => _AccountForm(account: account, accounts: accounts),
  );
}

class _AccountForm extends ConsumerStatefulWidget {
  const _AccountForm({required this.accounts, this.account});
  final Account? account;
  final List<Account> accounts;

  @override
  ConsumerState<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends ConsumerState<_AccountForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.account?.name);
  late AccountType _type = widget.account?.type ?? AccountType.bank;
  late int? _parent = widget.account?.parentId;
  late bool _archived = widget.account?.archived ?? false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await ref.read(accountsRepositoryProvider).saveAccount(Account(
          id: widget.account?.id ?? 0,
          name: _name.text.trim(),
          type: _type,
          parentId: _type == AccountType.pocket ? _parent : null,
          archived: _archived,
        ));
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await confirm(context, 'Eliminar cuenta',
        'Los rubros que la usaban quedarán "sin cuenta". Si prefieres conservar el historial, archívala.',
        action: 'Eliminar');
    if (!ok) return;
    await ref.read(accountsRepositoryProvider).deleteAccount(widget.account!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final parents = widget.accounts.where((a) => a.parentId == null && a.id != widget.account?.id).toList();
    return Form(
      key: _form,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(
          controller: _name,
          autofocus: widget.account == null,
          decoration: const InputDecoration(labelText: 'Nombre (ej. Nequi, Bolsillo Gasolina)'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Requerido' : null,
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<AccountType>(
          initialValue: _type,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: [
            for (final t in AccountType.values)
              DropdownMenuItem(value: t, child: Row(children: [Icon(t.icon, size: 18), const SizedBox(width: 8), Text(t.label)])),
          ],
          onChanged: (v) => setState(() => _type = v!),
        ),
        if (_type == AccountType.pocket) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int?>(
            initialValue: _parent,
            decoration: const InputDecoration(labelText: 'Cuenta a la que pertenece'),
            items: [for (final p in parents) DropdownMenuItem<int?>(value: p.id, child: Text(p.name))],
            validator: (v) => v == null ? 'Elige la cuenta' : null,
            onChanged: (v) => setState(() => _parent = v),
          ),
        ],
        if (widget.account != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Archivada'),
            value: _archived,
            onChanged: (v) => setState(() => _archived = v),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(children: [
            if (widget.account != null)
              TextButton.icon(
                onPressed: _delete,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Eliminar'),
                style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
              ),
            const Spacer(),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            const SizedBox(width: 8),
            FilledButton(onPressed: _save, child: const Text('Guardar')),
          ]),
        ),
      ]),
    );
  }
}

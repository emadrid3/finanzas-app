import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/di/providers.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/common.dart';
import '../domain/entities.dart';
import '../domain/income_percentage.dart';

/// Formularios de alta/edición de ingresos, rubros, consumos y quincenas.
/// Todos se abren con [showAdaptiveForm] y guardan directamente en el repositorio.

Future<void> editIncome(BuildContext context, WidgetRef ref, {required int periodId, Income? income}) {
  return showAdaptiveForm<void>(
    context,
    title: income == null ? 'Nuevo ingreso' : 'Editar ingreso',
    builder: (c) => _IncomeForm(periodId: periodId, income: income),
  );
}

Future<void> editItem(BuildContext context, WidgetRef ref,
    {required int periodId, BudgetItem? item, ItemKind kind = ItemKind.fixed}) {
  return showAdaptiveForm<void>(
    context,
    title: item == null ? 'Nuevo: ${kind.singularLabel.toLowerCase()}' : 'Editar rubro',
    builder: (c) => _ItemForm(periodId: periodId, item: item, kind: item?.kind ?? kind),
  );
}

/// Abono (pago parcial) a un gasto: ej. pagar $ 100.000 de los $ 350.000 de la tarjeta.
Future<void> registerPayment(BuildContext context, WidgetRef ref,
    {required BudgetItem item, required DateTime defaultDate, Movement? movement}) {
  return showAdaptiveForm<void>(
    context,
    title: movement == null ? 'Registrar abono · ${item.name}' : 'Editar abono · ${item.name}',
    builder: (c) => _MovementForm(envelope: item, movement: movement, defaultDate: defaultDate, payment: true),
  );
}

/// Fecha por defecto de un consumo o abono: hoy si cae en el mes, si no el día 1.
DateTime defaultDateIn(Period p) {
  final now = DateTime.now();
  return p.ym.contains(now) ? DateTime(now.year, now.month, now.day) : p.ym.firstDay;
}

Future<void> editMovement(BuildContext context, WidgetRef ref,
    {required BudgetItem envelope, required DateTime defaultDate, Movement? movement}) {
  return showAdaptiveForm<void>(
    context,
    title: movement == null ? 'Registrar consumo · ${envelope.name}' : 'Editar consumo',
    builder: (c) => _MovementForm(envelope: envelope, movement: movement, defaultDate: defaultDate),
  );
}

Future<void> editSplit(BuildContext context, WidgetRef ref,
    {required int periodId, FortnightSplit? split, int fortnight = 1, int? suggested}) {
  return showAdaptiveForm<void>(
    context,
    title: split == null ? 'Asignar a quincena' : 'Editar asignación',
    builder: (c) => _SplitForm(periodId: periodId, split: split, fortnight: fortnight, suggested: suggested),
  );
}

// ---------------------------------------------------------------------------

class _FormActions extends StatelessWidget {
  const _FormActions({required this.onSave, this.onDelete});

  final VoidCallback onSave;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Row(
          children: [
            if (onDelete != null)
              TextButton.icon(
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Eliminar'),
                style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
              ),
            const Spacer(),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            const SizedBox(width: 8),
            FilledButton(onPressed: onSave, child: const Text('Guardar')),
          ],
        ),
      );
}

String _amountText(int? v) => v == null ? '' : formatPlain(v);

class _IncomeForm extends ConsumerStatefulWidget {
  const _IncomeForm({required this.periodId, this.income});
  final int periodId;
  final Income? income;

  @override
  ConsumerState<_IncomeForm> createState() => _IncomeFormState();
}

class _IncomeFormState extends ConsumerState<_IncomeForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.income?.name ?? 'Sueldo');
  late final _amount = TextEditingController(text: _amountText(widget.income?.amount));
  late int? _account = widget.income?.accountId;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final i = widget.income;
    await ref.read(budgetRepositoryProvider).saveIncome(Income(
          id: i?.id ?? 0,
          periodId: widget.periodId,
          name: _name.text.trim(),
          amount: parseMoney(_amount.text)!,
          accountId: _account,
          countsInTotal: i?.countsInTotal ?? true,
          ruleId: i?.ruleId,
        ));
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    await ref.read(budgetRepositoryProvider).deleteIncome(widget.income!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const [];
    return Form(
      key: _form,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Descripción'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Requerido' : null,
        ),
        const SizedBox(height: 12),
        MoneyField(controller: _amount, autofocus: widget.income == null),
        const SizedBox(height: 12),
        AccountDropdown(
          accounts: accounts,
          value: _account,
          label: '¿A qué cuenta llega?',
          onChanged: (v) => setState(() => _account = v),
        ),
        _FormActions(onSave: _save, onDelete: widget.income == null ? null : _delete),
      ]),
    );
  }
}

class _ItemForm extends ConsumerStatefulWidget {
  const _ItemForm({required this.periodId, required this.kind, this.item});
  final int periodId;
  final ItemKind kind;
  final BudgetItem? item;

  @override
  ConsumerState<_ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends ConsumerState<_ItemForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name);
  late final _amount = TextEditingController(text: _amountText(widget.item?.plannedAmount));
  late final _instCur = TextEditingController(text: widget.item?.installmentCurrent?.toString() ?? '');
  late final _instTot = TextEditingController(text: widget.item?.installmentTotal?.toString() ?? '');
  late ItemKind _kind = widget.kind;
  late int? _account = widget.item?.accountId;
  late bool _paid = widget.item?.isPaid ?? false;
  late bool _usePercent = widget.item?.isPercentOfIncome ?? false;
  late int? _dueDay = widget.item?.dueDay;
  late final _percent = TextEditingController(
      text: (widget.item?.percentOfIncome ?? tithePercent).toString().replaceAll(RegExp(r'\.0$'), ''));

  double? get _percentValue => double.tryParse(_percent.text.replaceAll(',', '.'));

  @override
  void initState() {
    super.initState();
    // Al escribir "Diezmo" en un rubro nuevo se activa el 10 % automáticamente.
    _name.addListener(() {
      if (widget.item == null && !_usePercent && defaultPercentFor(_name.text) != null) {
        setState(() => _usePercent = true);
      }
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final i = widget.item;
    final cur = int.tryParse(_instCur.text);
    final tot = int.tryParse(_instTot.text);
    final percent = _usePercent && _kind != ItemKind.envelope ? _percentValue : null;
    await ref.read(budgetRepositoryProvider).saveItem(BudgetItem(
          id: i?.id ?? 0,
          periodId: widget.periodId,
          name: _name.text.trim(),
          kind: _kind,
          plannedAmount: percent != null ? 0 : parseMoney(_amount.text)!,
          percentOfIncome: percent,
          accountId: _account,
          isPaid: _kind == ItemKind.envelope ? false : _paid,
          installmentCurrent: tot == null ? null : (cur ?? 1),
          installmentTotal: tot,
          countsInTotal: i?.countsInTotal ?? true,
          sortOrder: i?.sortOrder ?? 999,
          ruleId: i?.ruleId,
          dueDay: _kind == ItemKind.envelope ? null : _dueDay,
        ));
    await _syncForward();
    if (mounted) Navigator.pop(context);
  }

  /// Las compras en cuotas pasan solas a los meses planeados siguientes (2/4, 3/4…).
  Future<void> _syncForward() async {
    if ((widget.item?.hasInstallments ?? false) || _instTot.text.isNotEmpty) {
      await ref.read(periodServiceProvider).syncInstallmentsForward(widget.periodId);
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(context, 'Eliminar rubro', 'Se eliminará "${widget.item!.name}" y sus consumos.',
        action: 'Eliminar');
    if (!ok) return;
    await ref.read(budgetRepositoryProvider).deleteItem(widget.item!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final isEnvelope = _kind == ItemKind.envelope;
    return Form(
      key: _form,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SegmentedButton<ItemKind>(
          segments: const [
            ButtonSegment(value: ItemKind.fixed, label: Text('Fijo')),
            ButtonSegment(value: ItemKind.envelope, label: Text('Bolsa')),
            ButtonSegment(value: ItemKind.subscription, label: Text('Otro')),
            ButtonSegment(value: ItemKind.savings, label: Text('Ahorro')),
          ],
          selected: {_kind},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _kind = s.first),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _name,
          autofocus: widget.item == null,
          decoration: InputDecoration(labelText: isEnvelope ? 'Categoría (ej. Gasolina)' : 'Descripción'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Requerido' : null,
        ),
        const SizedBox(height: 12),
        if (!isEnvelope)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Calcular como % de los ingresos'),
            subtitle: const Text('Se actualiza solo cuando cambian los ingresos del mes (ej. Diezmo 10 %)'),
            value: _usePercent,
            onChanged: (v) => setState(() => _usePercent = v),
          ),
        if (_usePercent && !isEnvelope)
          TextFormField(
            controller: _percent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Porcentaje', suffixText: '%'),
            validator: (v) {
              final p = double.tryParse((v ?? '').replaceAll(',', '.'));
              return p == null || p <= 0 || p > 100 ? 'Entre 0 y 100' : null;
            },
          )
        else
          MoneyField(controller: _amount, label: isEnvelope ? 'Tope mensual' : 'Valor'),
        const SizedBox(height: 12),
        AccountDropdown(
          accounts: accounts,
          value: _account,
          label: isEnvelope ? '¿Dónde está guardada la plata?' : '¿De qué cuenta sale?',
          onChanged: (v) => setState(() => _account = v),
        ),
        if (!isEnvelope) ...[
          const SizedBox(height: 12),
          DueDayDropdown(value: _dueDay, onChanged: (v) => setState(() => _dueDay = v)),
          const SizedBox(height: 12),
          InstallmentFields(current: _instCur, total: _instTot),
          if (widget.item?.hasInstallments ?? false) _SettleInstallments(item: widget.item!),
          if (widget.item != null) _PaymentsList(item: widget.item!),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Pagado'),
            value: _paid,
            onChanged: (v) => setState(() => _paid = v),
          ),
        ],
        _FormActions(onSave: _save, onDelete: widget.item == null ? null : _delete),
      ]),
    );
  }
}

class _MovementForm extends ConsumerStatefulWidget {
  const _MovementForm({required this.envelope, required this.defaultDate, this.movement, this.payment = false});
  final BudgetItem envelope;
  final DateTime defaultDate;
  final Movement? movement;

  /// `true`: abono a un gasto; `false`: consumo de una bolsa.
  final bool payment;

  @override
  ConsumerState<_MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends ConsumerState<_MovementForm> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: _amountText(widget.movement?.amount));
  late final _note = TextEditingController(text: widget.movement?.note);
  late DateTime _date = widget.movement?.date ?? widget.defaultDate;
  late int? _account = widget.movement?.accountId ?? widget.envelope.accountId;

  /// Un abono nuevo arranca igual que el último de este gasto: suelen venir del mismo lado.
  late bool _outsideIncome = widget.movement?.outsideIncome ??
      (widget.payment &&
          (ref
                  .read(periodDetailProvider(widget.envelope.periodId))
                  .value
                  ?.movementsOf(widget.envelope.id)
                  .firstOrNull
                  ?.outsideIncome ??
              false));

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await ref.read(budgetRepositoryProvider).saveMovement(Movement(
          id: widget.movement?.id ?? 0,
          itemId: widget.envelope.id,
          date: _date,
          amount: parseMoney(_amount.text)!,
          accountId: _account,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          outsideIncome: widget.payment && _outsideIncome,
        ));
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    await ref.read(budgetRepositoryProvider).deleteMovement(widget.movement!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final detail = ref.watch(periodDetailProvider(widget.envelope.periodId)).value;
    final item = detail?.item(widget.envelope.id) ?? widget.envelope;
    // Lo que falta sin contar este abono (si se está editando).
    final remaining = detail == null
        ? null
        : item.plannedAmount - (detail.movementTotal(item.id) - (widget.movement?.amount ?? 0));
    return Form(
      key: _form,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.payment && remaining != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Valor ${formatMoney(item.plannedAmount)} · faltan ${formatMoney(remaining < 0 ? 0 : remaining)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        MoneyField(
          controller: _amount,
          label: widget.payment ? 'Valor del abono' : 'Valor consumido',
          autofocus: widget.movement == null,
        ),
        if (widget.payment)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('No sale de mi ingreso'),
            subtitle: const Text('Lo puso otra persona o salió de otra plata. Baja la deuda, '
                'pero no descuenta de tu Disponible.'),
            value: _outsideIncome,
            onChanged: (v) => setState(() => _outsideIncome = v),
          ),
        const SizedBox(height: 12),
        InkWell(
          onTap: _pickDate,
          child: InputDecorator(
            decoration: const InputDecoration(labelText: 'Fecha', suffixIcon: Icon(Icons.calendar_today_outlined)),
            child: Text(DateFormat.yMMMMd('es').format(_date)),
          ),
        ),
        const SizedBox(height: 12),
        AccountDropdown(
          accounts: accounts,
          value: _account,
          label: widget.payment ? '¿De qué cuenta salió?' : '¿De dónde salió?',
          onChanged: (v) => setState(() => _account = v),
        ),
        const SizedBox(height: 12),
        TextFormField(controller: _note, decoration: const InputDecoration(labelText: 'Nota (opcional)')),
        _FormActions(onSave: _save, onDelete: widget.movement == null ? null : _delete),
      ]),
    );
  }
}

class _SplitForm extends ConsumerStatefulWidget {
  const _SplitForm({required this.periodId, required this.fortnight, this.split, this.suggested});
  final int periodId;
  final int fortnight;
  final FortnightSplit? split;
  final int? suggested;

  @override
  ConsumerState<_SplitForm> createState() => _SplitFormState();
}

class _SplitFormState extends ConsumerState<_SplitForm> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: _amountText(widget.split?.amount ?? widget.suggested));
  late final _note = TextEditingController(text: widget.split?.note);
  late int _fortnight = widget.split?.fortnight ?? widget.fortnight;
  late int? _account = widget.split?.accountId;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await ref.read(budgetRepositoryProvider).saveSplit(FortnightSplit(
          id: widget.split?.id ?? 0,
          periodId: widget.periodId,
          fortnight: _fortnight,
          amount: parseMoney(_amount.text)!,
          accountId: _account,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        ));
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    await ref.read(budgetRepositoryProvider).deleteSplit(widget.split!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const [];
    return Form(
      key: _form,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 1, label: Text('Quincena 1')),
            ButtonSegment(value: 2, label: Text('Quincena 2')),
          ],
          selected: {_fortnight},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _fortnight = s.first),
        ),
        const SizedBox(height: 16),
        MoneyField(controller: _amount, autofocus: true),
        const SizedBox(height: 12),
        AccountDropdown(
          accounts: accounts,
          value: _account,
          label: '¿Dónde está esta plata?',
          onChanged: (v) => setState(() => _account = v),
        ),
        const SizedBox(height: 12),
        TextFormField(controller: _note, decoration: const InputDecoration(labelText: 'Nota (opcional)')),
        _FormActions(onSave: _save, onDelete: widget.split == null ? null : _delete),
      ]),
    );
  }
}

/// Ajusta el tope de una bolsa: fijar un tope nuevo (300.000 → 500.000) o sumarle un monto.
Future<void> adjustEnvelopeBudget(
  BuildContext context,
  WidgetRef ref, {
  required BudgetItem envelope,
  required int spent,
  required int monthAvailable,
}) {
  return showAdaptiveForm<void>(
    context,
    title: 'Ajustar tope · ${envelope.name}',
    builder: (_) => _EnvelopeBudgetForm(envelope: envelope, spent: spent, monthAvailable: monthAvailable),
  );
}

class _EnvelopeBudgetForm extends ConsumerStatefulWidget {
  const _EnvelopeBudgetForm({required this.envelope, required this.spent, required this.monthAvailable});
  final BudgetItem envelope;
  final int spent;
  final int monthAvailable;

  @override
  ConsumerState<_EnvelopeBudgetForm> createState() => _EnvelopeBudgetFormState();
}

class _EnvelopeBudgetFormState extends ConsumerState<_EnvelopeBudgetForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  bool _add = true;

  int get _current => widget.envelope.plannedAmount;
  int? get _newBudget {
    final v = parseMoney(_amount.text);
    if (v == null) return null;
    return _add ? _current + v : v;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final e = widget.envelope;
    await ref.read(budgetRepositoryProvider).saveItem(BudgetItem(
          id: e.id,
          periodId: e.periodId,
          name: e.name,
          kind: e.kind,
          plannedAmount: _newBudget!,
          accountId: e.accountId,
          isPaid: e.isPaid,
          installmentCurrent: e.installmentCurrent,
          installmentTotal: e.installmentTotal,
          countsInTotal: e.countsInTotal,
          sortOrder: e.sortOrder,
          ruleId: e.ruleId,
          percentOfIncome: e.percentOfIncome,
          dueDay: e.dueDay,
        ));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final next = _newBudget;
    final diff = next == null ? 0 : next - _current;
    return Form(
      key: _form,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Tope actual ${formatMoney(_current)} · gastado ${formatMoney(widget.spent)}', style: t.bodyMedium),
        const SizedBox(height: 16),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Agregar'), icon: Icon(Icons.add)),
            ButtonSegment(value: false, label: Text('Nuevo tope'), icon: Icon(Icons.edit_outlined)),
          ],
          selected: {_add},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _add = s.first),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _amount,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [MoneyInputFormatter()],
          decoration: InputDecoration(
            labelText: _add ? '¿Cuánto más necesitas?' : 'Nuevo tope del mes',
            prefixText: r'$ ',
          ),
          onChanged: (_) => setState(() {}),
          validator: (v) {
            final n = _newBudget;
            if (parseMoney(v ?? '') == null || n == null) return 'Ingresa un valor';
            if (n < 0) return 'El tope no puede ser negativo';
            return null;
          },
        ),
        if (next != null && diff != 0) ...[
          const SizedBox(height: 16),
          Card(
            color: scheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Tope: ${formatMoney(_current)} → ${formatMoney(next)}', style: t.bodyMedium),
                Text('Saldo de la bolsa: ${formatMoney(next - widget.spent)}', style: t.bodyMedium),
                Text(
                  'Disponible del mes: ${formatMoney(widget.monthAvailable)} → ${formatMoney(widget.monthAvailable - diff)}',
                  style: t.bodyMedium?.copyWith(
                    color: widget.monthAvailable - diff < 0 ? scheme.error : null,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ]),
            ),
          ),
        ],
        _FormActions(onSave: _save),
      ]),
    );
  }
}

/// Abonos de un gasto dentro de su formulario: lista, total y "Registrar abono".
class _PaymentsList extends ConsumerWidget {
  const _PaymentsList({required this.item});
  final BudgetItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(periodDetailProvider(item.periodId)).value;
    if (d == null || !d.period.isEditable) return const SizedBox.shrink();
    final current = d.item(item.id) ?? item;
    final payments = d.movementsOf(item.id);
    final t = Theme.of(context).textTheme;
    final paid = d.movementTotal(item.id);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(
              payments.isEmpty
                  ? 'Abonos'
                  : 'Abonos · ${formatMoney(paid)} de ${formatMoney(current.plannedAmount)}',
              style: t.titleSmall,
            ),
          ),
          TextButton.icon(
            onPressed: () => registerPayment(context, ref, item: current, defaultDate: defaultDateIn(d.period)),
            icon: const Icon(Icons.add_card_outlined, size: 18),
            label: const Text('Registrar abono'),
          ),
        ]),
        for (final m in payments)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.payments_outlined, size: 20),
            title: Text(formatMoney(m.amount)),
            subtitle: Text([
              DateFormat.yMMMMd('es').format(m.date),
              if (m.outsideIncome) 'no sale de tu ingreso',
              ?m.note,
            ].join(' · ')),
            trailing: const Icon(Icons.edit_outlined, size: 18),
            onTap: () => registerPayment(context, ref, item: current, defaultDate: m.date, movement: m),
          ),
      ]),
    );
  }
}

/// "Pagar todo lo que falta" de una compra en cuotas (o deshacerlo).
class _SettleInstallments extends ConsumerWidget {
  const _SettleInstallments({required this.item});
  final BudgetItem item;

  Future<void> _settle(BuildContext context, WidgetRef ref, BudgetItem i, Period p) async {
    final amount = TextEditingController(text: _amountText(i.remainingDebt));
    final left = i.installmentsLeft;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.task_alt),
        title: const Text('Pagar todo lo que falta'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${i.name}: vas en la cuota ${i.installmentLabel} de ${formatMoney(i.plannedAmount)}. '
              'Con esta, faltan ${left + 1} cuota(s): ${formatMoney(i.remainingDebt)}.\n\n'
              'Queda pagada y terminada en ${p.label}, y ya no pasa a ${p.ym.next.label}.'),
          const SizedBox(height: 16),
          MoneyField(controller: amount, label: '¿Cuánto pagaste en total este mes?'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Pagada por completo')),
        ],
      ),
    );
    final total = parseMoney(amount.text);
    if (ok != true || total == null) return;
    await ref.read(periodServiceProvider).settleInstallments(i, total);
    if (context.mounted) Navigator.pop(context); // el formulario quedó desactualizado
  }

  Future<void> _undo(BuildContext context, WidgetRef ref, BudgetItem i) async {
    await ref.read(periodServiceProvider).unsettleInstallments(i);
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(periodDetailProvider(item.periodId)).value;
    final i = d?.item(item.id) ?? item;
    if (d == null || !d.period.isEditable || !i.hasInstallments) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: i.isSettled
          ? Row(children: [
              Icon(Icons.task_alt, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Pagada por completo en ${d.period.label} (iba en la cuota ${i.installmentLabel}). '
                    'Ya no pasa a los meses siguientes.'),
              ),
              TextButton(onPressed: () => _undo(context, ref, i), child: const Text('Deshacer')),
            ])
          : Row(children: [
              Expanded(
                child: Text(
                  i.installmentsLeft == 0
                      ? 'Es la última cuota: al pagarla, la compra termina.'
                      : 'Después de esta faltan ${i.installmentsLeft} cuota(s). '
                          'Con esta: ${formatMoney(i.remainingDebt)}.',
                  style: t.bodySmall,
                ),
              ),
              if (i.installmentsLeft > 0)
                OutlinedButton.icon(
                  onPressed: () => _settle(context, ref, i, d.period),
                  icon: const Icon(Icons.task_alt, size: 18),
                  label: const Text('Pagar todo lo que falta'),
                ),
            ]),
    );
  }
}

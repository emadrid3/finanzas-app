import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/year_month.dart';
import '../../../core/widgets/common.dart';
import '../../budget/domain/income_percentage.dart';
import '../domain/recurring_rule.dart';

Future<void> editRule(BuildContext context, {RecurringRule? rule, RuleTarget target = RuleTarget.fixed, YearMonth? start}) {
  return showAdaptiveForm<void>(
    context,
    title: rule == null ? 'Programar ingreso o gasto' : 'Editar programación',
    builder: (_) => _RuleForm(rule: rule, target: target, start: start ?? YearMonth.now()),
  );
}

class _RuleForm extends ConsumerStatefulWidget {
  const _RuleForm({required this.target, required this.start, this.rule});
  final RecurringRule? rule;
  final RuleTarget target;
  final YearMonth start;

  @override
  ConsumerState<_RuleForm> createState() => _RuleFormState();
}

class _RuleFormState extends ConsumerState<_RuleForm> {
  final _form = GlobalKey<FormState>();
  late RuleTarget _target = widget.rule?.target ?? widget.target;
  late final _name = TextEditingController(text: widget.rule?.name ?? (_target.isIncome ? 'Sueldo base' : ''));
  late final _amount = TextEditingController(text: widget.rule == null ? '' : formatPlain(widget.rule!.amount));
  late final _instCur = TextEditingController(text: widget.rule?.installmentStart?.toString() ?? '');
  late final _instTot = TextEditingController(text: widget.rule?.installmentTotal?.toString() ?? '');
  late YearMonth _start = widget.rule?.start ?? widget.start;
  late int? _duration = widget.rule == null ? 3 : widget.rule!.durationMonths;
  late int? _account = widget.rule?.accountId;
  late bool _active = widget.rule?.active ?? true;
  late bool _usePercent = widget.rule?.percentOfIncome != null;
  late int? _dueDay = widget.rule?.dueDay;
  late final _percent = TextEditingController(
      text: (widget.rule?.percentOfIncome ?? tithePercent).toString().replaceAll(RegExp(r'\.0$'), ''));

  bool get _percentAllowed => !_target.isIncome && _target != RuleTarget.envelope;

  @override
  void initState() {
    super.initState();
    _name.addListener(() {
      if (widget.rule == null && !_usePercent && defaultPercentFor(_name.text) != null) {
        setState(() => _usePercent = true);
      }
    });
  }

  List<YearMonth> get _startOptions {
    final base = YearMonth.now().plus(-2);
    final opts = [for (var i = 0; i < 27; i++) base.plus(i)];
    if (!opts.contains(_start)) opts.insert(0, _start);
    return opts;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final tot = int.tryParse(_instTot.text);
    final percent = _usePercent && _percentAllowed ? double.tryParse(_percent.text.replaceAll(',', '.')) : null;
    await ref.read(planningRepositoryProvider).saveRule(RecurringRule(
          id: widget.rule?.id ?? 0,
          target: _target,
          name: _name.text.trim(),
          amount: percent != null ? 0 : parseMoney(_amount.text)!,
          percentOfIncome: percent,
          start: _start,
          durationMonths: _duration,
          installmentStart: tot == null ? null : (int.tryParse(_instCur.text) ?? 1),
          installmentTotal: tot,
          accountId: _account,
          active: _active,
          dueDay: _target.isIncome || _target == RuleTarget.envelope ? null : _dueDay,
        ));
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    await ref.read(planningRepositoryProvider).deleteRule(widget.rule!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const [];
    return Form(
      key: _form,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<RuleTarget>(
          initialValue: _target,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: [for (final t in RuleTarget.values) DropdownMenuItem(value: t, child: Text(t.label))],
          onChanged: (v) => setState(() => _target = v!),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Descripción'),
          validator: (v) => (v ?? '').trim().isEmpty ? 'Requerido' : null,
        ),
        const SizedBox(height: 12),
        if (_percentAllowed)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Calcular como % de los ingresos'),
            subtitle: const Text('Cada mes se calcula sobre los ingresos de ese mes (ej. Diezmo 10 %)'),
            value: _usePercent,
            onChanged: (v) => setState(() => _usePercent = v),
          ),
        if (_usePercent && _percentAllowed)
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
          MoneyField(controller: _amount, label: _target == RuleTarget.envelope ? 'Tope mensual' : 'Valor mensual'),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<YearMonth>(
              initialValue: _start,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Desde'),
              items: [for (final ym in _startOptions) DropdownMenuItem(value: ym, child: Text(ym.label))],
              onChanged: (v) => setState(() => _start = v!),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<int?>(
              initialValue: _duration,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Duración'),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('Indefinida')),
                for (final m in {1, 2, 3, 4, 6, 9, 12, 18, 24, ?_duration}.toList()..sort())
                  DropdownMenuItem<int?>(value: m, child: Text('$m ${m == 1 ? 'mes' : 'meses'}')),
              ],
              onChanged: (v) => setState(() => _duration = v),
            ),
          ),
        ]),
        if (!_target.isIncome && _target != RuleTarget.envelope) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextFormField(
                controller: _instCur,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Cuota inicial', hintText: 'ej. 12'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _instTot,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Total cuotas', hintText: 'ej. 24', helperText: 'Termina sola'),
              ),
            ),
          ]),
        ],
        const SizedBox(height: 12),
        AccountDropdown(accounts: accounts, value: _account, onChanged: (v) => setState(() => _account = v)),
        if (!_target.isIncome && _target != RuleTarget.envelope) ...[
          const SizedBox(height: 12),
          DueDayDropdown(value: _dueDay, onChanged: (v) => setState(() => _dueDay = v)),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Activa'),
          value: _active,
          onChanged: (v) => setState(() => _active = v),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(children: [
            if (widget.rule != null)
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

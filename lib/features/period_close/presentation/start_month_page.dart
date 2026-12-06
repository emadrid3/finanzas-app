import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/providers.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/year_month.dart';
import '../../../core/widgets/common.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/income_percentage.dart';
import '../../planning/domain/month_draft.dart';

/// Cierre de mes y transición de ciclo.
///
/// Archiva el mes en curso (si [closingPeriodId] no es nulo) y abre el siguiente con un
/// borrador editable: gastos fijos clonados del mes anterior (cuotas avanzadas), bolsas
/// con su tope y consumos en cero, más lo programado en Planificación.
class StartMonthPage extends ConsumerStatefulWidget {
  const StartMonthPage({super.key, this.closingPeriodId});

  final int? closingPeriodId;

  @override
  ConsumerState<StartMonthPage> createState() => _StartMonthPageState();
}

class _StartMonthPageState extends ConsumerState<StartMonthPage> {
  Period? _closing;
  YearMonth? _target;
  List<DraftLine>? _lines;
  bool _clone = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = ref.read(periodServiceProvider);
    final repo = ref.read(budgetRepositoryProvider);
    try {
      if (widget.closingPeriodId != null) {
        _closing = (await repo.getPeriodDetail(widget.closingPeriodId!))?.period;
      }
      _target ??= _closing?.ym.next ?? await service.suggestedNextMonth();
      final draft = await service.draftFor(_target!, cloneFromPrevious: _clone);
      setState(() => _lines = draft.lines);
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  MonthDraft get _draft => MonthDraft(ym: _target!, lines: _lines!);

  Future<void> _editLine(int index) async {
    final line = _lines![index];
    final name = TextEditingController(text: line.name);
    final amount = TextEditingController(text: formatPlain(_draft.amountOf(line)));
    final ok = await showAdaptiveForm<bool>(
      context,
      title: line.isIncome ? 'Ingreso' : line.kind!.singularLabel,
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Descripción')),
        const SizedBox(height: 12),
        MoneyField(controller: amount, autofocus: true),
        if (line.percentOfIncome != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Se calcula como ${formatPercent(line.percentOfIncome!)} de los ingresos. '
              'Si cambias el valor, queda fijo.',
              style: Theme.of(c).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Aplicar')),
        ),
      ]),
    );
    if (ok == true) {
      final newAmount = parseMoney(amount.text);
      setState(() {
        _lines![index] = line.copyWith(
          name: name.text.trim(),
          amount: newAmount ?? line.amount,
          clearPercent: newAmount != null && newAmount != _draft.amountOf(line),
        );
      });
    }
  }

  Future<void> _confirm() async {
    setState(() => _saving = true);
    final service = ref.read(periodServiceProvider);
    try {
      final int id;
      if (_closing != null && _closing!.status == PeriodStatus.open) {
        id = await service.closeAndStartNext(_closing!.id, _draft);
      } else {
        id = await service.startMonth(_draft);
      }
      if (!mounted) return;
      showMessage(context, '${_target!.label} iniciado.');
      context.go('/');
      context.push('/mes/$id');
    } on StateError catch (e) {
      setState(() => _saving = false);
      if (mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _closing != null ? 'Cerrar ${_closing!.label}' : 'Iniciar mes';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _error != null
          ? Center(child: Text(_error!))
          : _lines == null
              ? const Center(child: CircularProgressIndicator())
              : _body(context),
      bottomNavigationBar: _lines == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: _saving ? null : _confirm,
                  icon: const Icon(Icons.check),
                  label: Text(_closing != null
                      ? 'Archivar ${_closing!.label} e iniciar ${_target!.label}'
                      : 'Iniciar ${_target!.label}'),
                ),
              ),
            ),
    );
  }

  Widget _body(BuildContext context) {
    final draft = _draft;
    final t = Theme.of(context).textTheme;
    final groups = <String, List<int>>{};
    for (var i = 0; i < _lines!.length; i++) {
      final l = _lines![i];
      (groups[l.isIncome ? 'Ingresos' : l.kind!.sectionLabel] ??= []).add(i);
    }

    return PageBody(maxWidth: 820, children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Nuevo periodo: ${_target!.label}', style: t.titleLarge),
            const SizedBox(height: 4),
            Text(
              _closing != null
                  ? '${_closing!.label} pasará al historial. Revisa y ajusta los valores del nuevo mes; '
                      'las bolsas arrancan sin consumos.'
                  : 'Revisa y ajusta los valores; las bolsas arrancan sin consumos.',
              style: t.bodyMedium,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Mantener gastos fijos del mes anterior'),
              subtitle: const Text('Desactívalo para usar sólo lo programado en Planificación'),
              value: _clone,
              onChanged: (v) {
                setState(() {
                  _clone = v;
                  _lines = null;
                });
                _load();
              },
            ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      TileGrid(children: [
        StatTile(label: 'Ingresos', value: draft.income),
        StatTile(label: 'Comprometido', value: draft.committed),
        StatTile(
          label: 'Disponible',
          value: draft.available,
          emphasis: true,
          valueColor: draft.available < 0 ? Theme.of(context).colorScheme.error : null,
        ),
      ]),
      if (_lines!.isEmpty)
        const SectionCard(
          title: 'Sin líneas',
          child: EmptyHint('No hay mes anterior ni reglas programadas. Inicia el mes y agrega los valores después.'),
        ),
      for (final entry in groups.entries)
        SectionCard(
          title: entry.key,
          child: Column(children: [
            for (final i in entry.value)
              CheckboxListTile(
                value: _lines![i].include,
                onChanged: (v) => setState(() => _lines![i] = _lines![i].copyWith(include: v)),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(_lines![i].name),
                subtitle: Text([
                  if (_lines![i].percentOfIncome != null && !_lines![i].isIncome)
                    '${formatPercent(_lines![i].percentOfIncome!)} de los ingresos',
                  if (_lines![i].installmentTotal != null)
                    'Cuota ${_lines![i].installmentCurrent}/${_lines![i].installmentTotal}',
                  if (_lines![i].dueDay != null) 'Paga el día ${_lines![i].dueDay}',
                  if (_lines![i].ruleId != null) 'Programado',
                ].join(' · ')),
                secondary: TextButton(
                  onPressed: () => _editLine(i),
                  child: Text(formatMoney(_draft.amountOf(_lines![i]))),
                ),
              ),
          ]),
        ),
    ]);
  }
}

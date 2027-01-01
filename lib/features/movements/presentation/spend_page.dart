import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/di/providers.dart';
import '../../../core/theme/envelope_palette.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/common.dart';
import '../../accounts/domain/account.dart';
import '../../budget/domain/entities.dart';
import '../../budget/domain/period_summary.dart';
import '../../budget/presentation/forms.dart';
import '../../dashboard/presentation/envelope_grid.dart';

/// Registrar un gasto en segundos. El fondo es la bolsa: su nivel baja con cada número.
///
/// Con [itemId] se gasta de esa bolsa; sin él (botón "+") se puede elegir arriba.
class SpendPage extends ConsumerStatefulWidget {
  const SpendPage({super.key, required this.periodId, this.itemId});

  final int periodId;
  final int? itemId;

  @override
  ConsumerState<SpendPage> createState() => _SpendPageState();
}

class _SpendPageState extends ConsumerState<SpendPage> {
  static const _max = 99999999;
  static const _quick = [5000, 10000, 20000, 50000];

  int _amount = 0;
  bool _saving = false;
  String? _note;

  /// Mientras sean nulos se usan los valores por defecto del mes y de la bolsa.
  int? _envelopeId;
  DateTime? _date;
  ({int? id})? _account;

  void _set(int value) {
    if (value >= 0 && value <= _max) setState(() => _amount = value);
  }

  void _press(String key) => _set(key == '⌫' ? _amount ~/ 10 : int.parse('$_amount$key'));

  void _close() => context.canPop() ? context.pop() : context.go('/');

  /// En el computador también se puede escribir con el teclado.
  KeyEventResult _onKey(KeyEvent event, VoidCallback? save) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final digit = event.character;
    if (digit != null && RegExp(r'^\d$').hasMatch(digit)) {
      _press(digit);
    } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _press('⌫');
    } else if (event.logicalKey == LogicalKeyboardKey.enter && event is KeyDownEvent && save != null) {
      save();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Future<void> _save(BudgetItem item, DateTime date, int? accountId) async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(budgetRepositoryProvider).saveMovement(Movement(
            id: 0,
            itemId: item.id,
            date: date,
            amount: _amount,
            accountId: accountId,
            note: _note,
          ));
    } on Object {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(const SnackBar(content: Text('No se pudo guardar el gasto. Intenta de nuevo.')));
      return;
    }
    if (!mounted) return;
    _close();
    messenger.showSnackBar(SnackBar(content: Text('${formatMoney(_amount)} en ${item.name}')));
  }

  Future<void> _pickDate(DateTime current) async {
    final d = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _pickAccount(List<Account> accounts, int? current) async {
    Widget option(BuildContext c, int? id, IconData icon) => ListTile(
          leading: Icon(icon),
          title: Text(id == null ? 'Sin cuenta' : accounts.displayName(id)),
          trailing: id == current ? const Icon(Icons.check) : null,
          onTap: () => Navigator.pop(c, (id: id)),
        );
    final picked = await showAdaptiveForm<({int? id})>(
      context,
      title: '¿De dónde salió?',
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, children: [
        for (final a in accounts.where((a) => !a.archived)) option(c, a.id, a.type.icon),
        option(c, null, Icons.help_outline),
      ]),
    );
    if (picked != null) setState(() => _account = picked);
  }

  Future<void> _editNote() async {
    final controller = TextEditingController(text: _note);
    final note = await showAdaptiveForm<String>(
      context,
      title: 'Nota',
      builder: (c) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'ej. Almuerzo con el equipo'),
            onSubmitted: (v) => Navigator.pop(c, v),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text), child: const Text('Listo')),
        ],
      ),
    );
    if (note != null) setState(() => _note = note.trim().isEmpty ? null : note.trim());
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(periodDetailProvider(widget.periodId));
    final d = detail.value;
    final envelopes = d == null ? const <EnvelopeStatus>[] : PeriodSummary.of(d).envelopeStatuses;
    final wanted = _envelopeId ?? widget.itemId;
    var index = envelopes.indexWhere((e) => e.item.id == wanted);
    if (index < 0 && widget.itemId == null && envelopes.isNotEmpty) index = 0;
    if (d == null || index < 0 || !d.period.isEditable) {
      return Scaffold(
        appBar: AppBar(title: const Text('Registrar gasto')),
        body: AsyncBody(
          value: detail,
          builder: (d) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: d == null || !d.period.isEditable || widget.itemId != null
                  ? const Text('No se pueden registrar gastos aquí.')
                  : Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text('Para registrar gastos necesitas una bolsa, por ejemplo Mercado o Gasolina.',
                          textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () =>
                            editItem(context, ref, periodId: widget.periodId, kind: ItemKind.envelope),
                        child: const Text('Crear bolsa'),
                      ),
                    ]),
            ),
          ),
        ),
      );
    }

    final e = envelopes[index];
    final color = EnvelopeColor.of(context, index);
    final scheme = Theme.of(context).colorScheme;
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final today = todayOf(ref);
    final date = _date ?? (d.period.ym.contains(today) ? today : d.period.ym.firstDay);
    final accountId = _account == null ? e.item.accountId : _account!.id;
    final rest = e.remaining - _amount;
    final save = _amount == 0 || _saving ? null : () => _save(e.item, date, accountId);

    return Scaffold(
      backgroundColor: color.background,
      body: Focus(
        autofocus: true,
        onKeyEvent: (_, event) => _onKey(event, save),
        child: Stack(fit: StackFit.expand, children: [
          EnvelopeLevel(level: e.budget <= 0 ? 0 : rest / e.budget, color: color.fill),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: _FillOrScroll(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        IconButton(tooltip: 'Cerrar', onPressed: _close, icon: const Icon(Icons.close)),
                        Expanded(
                          child: Text(
                            e.item.name,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Ver consumos de ${e.item.name}',
                          onPressed: () => context.push('/mes/${widget.periodId}/bolsa/${e.item.id}'),
                          icon: const Icon(Icons.receipt_long_outlined),
                        ),
                      ]),
                      if (widget.itemId == null && envelopes.length > 1)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(children: [
                            for (final o in envelopes)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(o.item.name),
                                  selected: o.item.id == e.item.id,
                                  showCheckmark: false,
                                  onSelected: (_) => setState(() {
                                    _envelopeId = o.item.id;
                                    _account = null; // la cuenta por defecto es la de la bolsa
                                  }),
                                ),
                              ),
                          ]),
                        ),
                      const SizedBox(height: 12),
                      const Text('Voy a gastar', textAlign: TextAlign.center, style: TextStyle(fontSize: 15)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatMoney(_amount),
                          style: const TextStyle(
                            fontSize: 60,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.5,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Text(
                        rest < 0
                            ? 'Te pasas por ${formatMoney(-rest)}'
                            : 'Quedarán ${formatMoney(rest)} de ${formatMoney(e.budget)}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: rest < 0 ? scheme.error : null,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(spacing: 8, children: [
                        for (final q in _quick)
                          Expanded(child: _Option('+${formatPlain(q)}', onTap: () => _set(_amount + q))),
                      ]),
                      const SizedBox(height: 8),
                      Row(spacing: 8, children: [
                        Expanded(
                          child: _Option(
                            date == today ? 'Hoy' : DateFormat('d MMM', 'es').format(date),
                            hint: 'Fecha',
                            onTap: () => _pickDate(date),
                          ),
                        ),
                        Expanded(
                          child: _Option(
                            accountId == null ? 'Cuenta' : accounts.byId(accountId)?.name ?? 'Cuenta',
                            hint: 'Cuenta',
                            onTap: () => _pickAccount(accounts, accountId),
                          ),
                        ),
                        Expanded(child: _Option(_note ?? 'Nota', hint: 'Nota', onTap: _editNote)),
                      ]),
                      const SizedBox(height: 8),
                      for (final row in const [
                        ['1', '2', '3'],
                        ['4', '5', '6'],
                        ['7', '8', '9'],
                        ['000', '0', '⌫'],
                      ])
                        Expanded(
                          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            for (final k in row) Expanded(child: _Key(k, onTap: () => _press(k))),
                          ]),
                        ),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: save,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(58),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                          disabledBackgroundColor: scheme.onSurface.withValues(alpha: 0.18),
                          disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.7),
                        ),
                        child: const Text('Guardar gasto',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Ocupa todo el alto disponible; si no cabe (pantalla baja o letra grande), se desliza.
class _FillOrScroll extends StatelessWidget {
  const _FillOrScroll({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight),
            child: IntrinsicHeight(child: child),
          ),
        ),
      );
}

class _Option extends StatelessWidget {
  const _Option(this.text, {required this.onTap, this.hint});

  final String text;
  final VoidCallback onTap;

  /// Qué es, para lectores de pantalla, cuando [text] solo muestra el valor.
  final String? hint;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: hint == null || hint == text ? null : hint,
        child: Material(
          color: Theme.of(context).cardTheme.color,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _Key extends StatelessWidget {
  const _Key(this.label, {required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Center(
                child: label == '⌫'
                    ? const Icon(Icons.backspace_outlined, size: 26, semanticLabel: 'Borrar')
                    : Text(label, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ),
      );
}

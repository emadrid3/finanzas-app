import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/accounts/domain/account.dart';
import '../theme/theme_mode_controller.dart';
import '../utils/money.dart';

/// Contenido con ancho máximo legible y padding consistente.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 1100});

  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return ListView(
      padding: EdgeInsets.fromLTRB(compact ? 12 : 24, 8, compact ? 12 : 24, 96),
      children: [
        for (final c in children)
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              // Lo que no ocupa todo el ancho (títulos, filtros) va a la izquierda.
              child: Align(alignment: Alignment.topLeft, heightFactor: 1, child: c),
            ),
          ),
      ],
    );
  }
}

/// Muestra datos, cargando o error para un [AsyncValue].
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.builder});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) => value.when(
        data: builder,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) => Center(
          child: Padding(padding: const EdgeInsets.all(24), child: Text('Error: $e', textAlign: TextAlign.center)),
        ),
      );
}

/// Número protagonista: etiqueta + valor grande.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.icon,
    this.valueColor,
    this.emphasis = false,
  });

  final String label;
  final int value;
  final String? caption;
  final IconData? icon;
  final Color? valueColor;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    // Un número protagonista negativo cambia todo el tile a "error" para no depender
    // de texto rojo sobre fondo verde (bajo contraste).
    final negative = emphasis && value < 0;
    final onColor = negative ? scheme.onErrorContainer : (emphasis ? scheme.onPrimaryContainer : null);
    return Card(
      color: negative ? scheme.errorContainer : (emphasis ? scheme.primaryContainer : null),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              if (icon != null) ...[Icon(icon, size: 18, color: onColor ?? scheme.onSurfaceVariant), const SizedBox(width: 6)],
              Expanded(child: Text(label, style: t.labelLarge?.copyWith(color: onColor ?? scheme.onSurfaceVariant))),
            ]),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatMoney(value),
                style: (emphasis ? t.headlineMedium : t.headlineSmall)?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: emphasis ? onColor : valueColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (caption != null) ...[
              const SizedBox(height: 4),
              Text(caption!, style: t.bodySmall?.copyWith(color: onColor ?? scheme.onSurfaceVariant)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Cuadrícula responsiva de tiles.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children, this.minTileWidth = 220});

  final List<Widget> children;
  final double minTileWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = (c.maxWidth / minTileWidth).floor().clamp(1, children.length);
        const gap = 12.0;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final child in children) SizedBox(width: w, child: child)],
        );
      });
}

/// Tarjeta con título de sección y acción opcional.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
    this.action,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                        if (subtitle != null)
                          Text(subtitle!, style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  ?trailing,
                  ?action,
                ],
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

class EmptyHint extends StatelessWidget {
  const EmptyHint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

/// Texto de dinero con cifras tabulares; rojo si es negativo y [signed].
class MoneyText extends StatelessWidget {
  const MoneyText(this.value, {super.key, this.style, this.signed = false});

  final int value;
  final TextStyle? style;
  final bool signed;

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.bodyLarge;
    final color = signed && value < 0 ? Theme.of(context).colorScheme.error : base?.color;
    return Text(
      formatMoney(value),
      style: base?.copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()]),
    );
  }
}

class ThemeToggleButton extends ConsumerWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final (icon, tip) = switch (mode) {
      ThemeMode.system => (Icons.brightness_auto_outlined, 'Tema: sistema'),
      ThemeMode.light => (Icons.light_mode_outlined, 'Tema: claro'),
      ThemeMode.dark => (Icons.dark_mode_outlined, 'Tema: oscuro'),
    };
    return IconButton(
      tooltip: tip,
      icon: Icon(icon),
      onPressed: () => ref.read(themeModeProvider.notifier).cycle(),
    );
  }
}

/// Campo de dinero con separador de miles.
class MoneyField extends StatelessWidget {
  const MoneyField({super.key, required this.controller, this.label = 'Valor', this.autofocus = false});

  final TextEditingController controller;
  final String label;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: const TextInputType.numberWithOptions(signed: true),
        inputFormatters: [MoneyInputFormatter()],
        decoration: InputDecoration(labelText: label, prefixText: r'$ '),
        validator: (v) => parseMoney(v ?? '') == null ? 'Ingresa un valor' : null,
      );
}

/// Selector de cuenta / bolsillo (opcional).
class AccountDropdown extends StatelessWidget {
  const AccountDropdown({
    super.key,
    required this.accounts,
    required this.value,
    required this.onChanged,
    this.label = 'Cuenta o bolsillo',
  });

  final List<Account> accounts;
  final int? value;
  final ValueChanged<int?> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    final active = accounts.where((a) => !a.archived || a.id == value).toList();
    return DropdownButtonFormField<int?>(
      initialValue: active.any((a) => a.id == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        const DropdownMenuItem<int?>(value: null, child: Text('Sin asignar')),
        for (final a in active)
          DropdownMenuItem<int?>(
            value: a.id,
            child: Row(children: [
              Icon(a.type.icon, size: 18),
              const SizedBox(width: 8),
              Flexible(child: Text(accounts.displayName(a.id), overflow: TextOverflow.ellipsis)),
            ]),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

Future<bool> confirm(BuildContext context, String title, String message, {String action = 'Confirmar'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
      ],
    ),
  );
  return ok ?? false;
}

void showMessage(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

/// Muestra un formulario como diálogo en pantallas anchas y como hoja inferior en móvil.
Future<T?> showAdaptiveForm<T>(BuildContext context, {required String title, required Widget Function(BuildContext) builder}) {
  final wide = MediaQuery.sizeOf(context).width >= 600;
  if (wide) {
    return showDialog<T>(
      context: context,
      builder: (c) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(c).textTheme.titleLarge),
                const SizedBox(height: 16),
                Flexible(child: SingleChildScrollView(child: builder(c))),
              ],
            ),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(c).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 16),
            builder(c),
          ],
        ),
      ),
    ),
  );
}

/// Día del mes en que vence un pago, o "Sin fecha límite".
class DueDayDropdown extends StatelessWidget {
  const DueDayDropdown({super.key, required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<int?>(
      initialValue: value,
      isExpanded: true,
      menuMaxHeight: 360,
      decoration: const InputDecoration(
        labelText: 'Fecha de pago',
        prefixIcon: Icon(Icons.event_outlined),
        helperText: 'Se repite cada mes. Si el mes es más corto, vence el último día.',
      ),
      items: [
        const DropdownMenuItem<int?>(value: null, child: Text('Sin fecha límite')),
        for (var d = 1; d <= 31; d++) DropdownMenuItem<int?>(value: d, child: Text('Día $d de cada mes')),
      ],
      onChanged: onChanged,
    );
  }
}

/// Cuotas de una compra o crédito (ej. 3 de 12). Son números de cuota, no pesos.
class InstallmentFields extends StatelessWidget {
  const InstallmentFields({
    super.key,
    required this.current,
    required this.total,
    this.currentLabel = 'Vas en la cuota n.º',
  });

  final TextEditingController current;
  final TextEditingController total;
  final String currentLabel;

  static const maxInstallments = 360;

  static String? _range(String? v) {
    if ((v ?? '').isEmpty) return null;
    final n = int.tryParse(v!);
    return n == null || n < 1 || n > maxInstallments ? 'Entre 1 y $maxInstallments' : null;
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextFormField(
            controller: current,
            keyboardType: TextInputType.number,
            inputFormatters: digits,
            decoration: InputDecoration(labelText: currentLabel, hintText: 'ej. 3'),
            validator: _range,
          ),
        ),
        const Padding(padding: EdgeInsets.fromLTRB(10, 18, 10, 0), child: Text('de')),
        Expanded(
          child: TextFormField(
            controller: total,
            keyboardType: TextInputType.number,
            inputFormatters: digits,
            decoration: const InputDecoration(labelText: 'Total de cuotas', hintText: 'ej. 12'),
            validator: (v) {
              final r = _range(v);
              if (r != null) return r;
              final tot = int.tryParse(v ?? '');
              final cur = int.tryParse(current.text);
              if (tot == null && cur != null) return 'Falta el total';
              if (tot != null && cur != null && cur > tot) return 'Mayor que el total';
              return null;
            },
          ),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.only(top: 6, left: 4),
        child: Text(
          'Solo para compras o créditos a cuotas (ej. 3 de 12): son números de cuota, no pesos. '
          'Avanza sola cada mes. Para pagar una parte del valor usa "Registrar abono".',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ]);
  }
}

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Todos los montos se manejan como enteros en pesos colombianos (COP), sin decimales.
final NumberFormat _plain = NumberFormat.decimalPattern('es_CO');
final NumberFormat _oneDecimal = NumberFormat('#,##0.#', 'es_CO');

/// Convención colombiana: "$ 3.350.000" y "-$ 405.000".
String formatMoney(int value) => '${value < 0 ? '-' : ''}\$ ${_plain.format(value.abs())}';

/// Formato corto para ejes de gráficas: "$ 3,4 M", "$ 500 mil".
String formatCompactMoney(int value) {
  final sign = value < 0 ? '-' : '';
  final v = value.abs();
  if (v >= 1000000) return '$sign\$ ${_oneDecimal.format(v / 1000000)} M';
  if (v >= 1000) return '$sign\$ ${_oneDecimal.format(v / 1000)} mil';
  return '$sign\$ $v';
}

String formatPlain(int value) => _plain.format(value);

/// Convierte "3.350.000", "$ 3.350.000" o "-100000" en entero.
int? parseMoney(String text) {
  final negative = text.trim().startsWith('-');
  final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  final value = int.tryParse(digits);
  if (value == null) return null;
  return negative ? -value : value;
}

/// Escribe separadores de miles mientras el usuario teclea ("3350000" → "3.350.000").
class MoneyInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final value = parseMoney(newValue.text);
    if (value == null) return newValue.copyWith(text: '');
    final text = formatPlain(value);
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

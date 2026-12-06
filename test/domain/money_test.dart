import 'package:finanzas_personales/core/utils/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formato COP colombiano', () {
    expect(formatMoney(3350000), r'$ 3.350.000');
    expect(formatMoney(-405000), r'-$ 405.000');
    expect(formatCompactMoney(3400000), r'$ 3,4 M');
    expect(formatCompactMoney(-500000), r'-$ 500 mil');
  });

  test('parseMoney acepta separadores y signo', () {
    expect(parseMoney(r'$ 3.350.000'), 3350000);
    expect(parseMoney('-100000'), -100000);
    expect(parseMoney('abc'), isNull);
  });
}

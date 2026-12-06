import 'package:finanzas_personales/core/sync/sync_footer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es'));
  final now = DateTime(2026, 12, 6, 18, 0);

  test('fechas cortas y fáciles de leer', () {
    expect(shortDateTime(DateTime(2026, 12, 6, 15, 40), now: now), 'hoy 15:40');
    expect(shortDateTime(DateTime(2026, 12, 5, 8, 5), now: now), 'ayer 08:05');
    expect(shortDateTime(DateTime(2026, 11, 28, 21, 0), now: now), '28 nov 21:00');
    expect(shortDateTime(DateTime(2025, 3, 2, 9, 30), now: now), '2 mar 2025 09:30');
  });
}

import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/app_harness.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  Future<void> type(WidgetTester tester, List<String> keys) async {
    for (final k in keys) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
  }

  testWidgets('tocar una bolsa, escribir el monto y guardar', (tester) async {
    final budget = await pumpApp(tester);
    await tester.tap(find.text('Gasolina'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Quedarán'), findsOneWidget);

    await type(tester, ['1', '8', '000']);
    expect(find.text(r'$ 18.000'), findsOneWidget);
    expect(find.text(r'Quedarán $ 92.000 de $ 250.000'), findsOneWidget);

    await tester.tap(find.text('Guardar gasto'));
    await tester.pumpAndSettle();
    final m = budget.saved.single;
    expect((m.itemId, m.amount, m.accountId, m.date), (2, 18000, 1, DateTime(2027, 1, 12)));
    expect(find.text('Toca una bolsa para gastar'), findsOneWidget); // volvió a Inicio
  });

  testWidgets('el botón + deja elegir la bolsa; no guarda un gasto en cero', (tester) async {
    final budget = await pumpApp(tester);
    await tester.tap(find.byTooltip('Registrar gasto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar gasto'));
    await tester.pumpAndSettle();
    expect(budget.saved, isEmpty);

    final salidas = find.widgetWithText(ChoiceChip, 'Salidas');
    await tester.ensureVisible(salidas);
    await tester.pumpAndSettle();
    await tester.tap(salidas);
    await tester.pumpAndSettle();
    await tester.tap(find.text('+20.000'));
    await tester.pumpAndSettle();
    expect(find.text(r'Te pasas por $ 2.000'), findsOneWidget);
    await tester.tap(find.text('Guardar gasto'));
    await tester.pumpAndSettle();
    expect((budget.saved.single.itemId, budget.saved.single.amount), (3, 20000));
  });

  testWidgets('en el computador se escribe con el teclado', (tester) async {
    final budget = await pumpApp(tester, size: const Size(1200, 700));
    await tester.tap(find.text('Mercado'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5, character: '5');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit7, character: '7');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(budget.saved.single.amount, 5);
  });

  testWidgets('el pago más urgente se marca desde Inicio y se puede deshacer', (tester) async {
    final budget = await pumpApp(tester);
    expect(find.text('Internet vence mañana'), findsOneWidget);
    expect(find.text('4 pagos más este mes'), findsOneWidget);
    await tester.ensureVisible(find.text('Pagar'));
    await tester.tap(find.text('Pagar'));
    await tester.pumpAndSettle();
    expect(budget.paid, {6: true});
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(budget.paid, {6: false});
  });

  testWidgets('la barra descuenta de lo libre lo asignado a quincenas', (tester) async {
    await pumpApp(tester,
        month: sampleMonth(splits: const [FortnightSplit(id: 1, periodId: 1, fortnight: 1, amount: 200000)]));
    expect(find.text('En quincenas'), findsOneWidget);
    expect(find.text(r'$ 400.000'), findsOneWidget);
  });

  testWidgets('el menú lleva a cada sección, y Planificación está en Meses', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Meses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Planificación'));
    await tester.pumpAndSettle();
    expect(find.text('¿Cómo funciona?'), findsOneWidget);
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(find.text('12 meses'), findsOneWidget);
  });

  testWidgets('cabe en un celular pequeño y con letra grande', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, size: const Size(320, 568));
    await tester.tap(find.byTooltip('Registrar gasto'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('la fila de un gasto con abonos muestra lo que falta', (tester) async {
    await pumpApp(tester);
    await tester.ensureVisible(find.text('4 pagos más este mes'));
    await tester.tap(find.text('4 pagos más este mes'));
    await tester.pumpAndSettle();
    expect(find.text(r'Abonado $ 100.000 de $ 350.000'), findsOneWidget);
    expect(find.text(r'$ 250.000'), findsOneWidget);
    expect(find.text(r'$ 350.000'), findsNothing);
  });

  testWidgets('un abono se puede marcar como "No sale de mi ingreso"', (tester) async {
    final budget = await pumpApp(tester);
    await tester.ensureVisible(find.text('4 pagos más este mes'));
    await tester.tap(find.text('4 pagos más este mes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Registrar abono').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '50000');
    await tester.ensureVisible(find.text('No sale de mi ingreso'));
    await tester.tap(find.text('No sale de mi ingreso'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect((budget.saved.single.amount, budget.saved.single.outsideIncome), (50000, true));
  });
}

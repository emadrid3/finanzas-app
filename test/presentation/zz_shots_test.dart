import 'dart:convert';
import 'dart:ui' as ui;

import 'package:finanzas_personales/core/router/app_router.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/app_harness.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    final f = FontLoader('Bricolage Grotesque');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      f.addFont(rootBundle.load('assets/fonts/BricolageGrotesque-$w.ttf'));
    }
    await f.load();
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final view = tester.binding.renderViews.first;
      final img = await (view.debugLayer! as OffsetLayer).toImage(view.paintBounds);
      final b = base64Encode((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      for (var i = 0; i < b.length; i += 4000) {
        // ignore: avoid_print
        print('SHOT|$name|${b.substring(i, i + 4000 > b.length ? b.length : i + 4000)}');
      }
    });
  }

  testWidgets('capturas', (tester) async {
    final m = sampleMonth();
    final month = PeriodDetail(
      period: m.period,
      incomes: m.incomes,
      items: [
        ...m.items,
        const BudgetItem(
            id: 20, periodId: 1, name: 'Cuota consola', kind: ItemKind.fixed, plannedAmount: 800000,
            dueDay: 24, installmentCurrent: 1, installmentTotal: 2),
      ],
      movements: [
        ...m.movements,
        Movement(id: 30, itemId: 20, date: DateTime(2027, 1, 2), amount: 500000, outsideIncome: true),
        Movement(id: 31, itemId: 20, date: DateTime(2027, 1, 3), amount: 200000, outsideIncome: true),
      ],
      splits: const [],
    );
    await pumpApp(tester, month: month);
    await shot(tester, 'n-inicio');
    appRouter.go('/mes/1/pagos');
    await tester.pumpAndSettle();
    await shot(tester, 'n-pagos');
    await tester.tap(find.byTooltip('Registrar abono').at(3));
    await tester.pumpAndSettle();
    await shot(tester, 'n-abono');
  });
}

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:finanzas_personales/core/router/app_router.dart';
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
      final layer = view.debugLayer! as OffsetLayer;
      final img = await layer.toImage(view.paintBounds);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final b = base64Encode(png!.buffer.asUint8List());
      for (var i = 0; i < b.length; i += 4000) {
        // ignore: avoid_print
        print('SHOT|$name|${b.substring(i, i + 4000 > b.length ? b.length : i + 4000)}');
      }
    });
  }

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('capturas ${mode.name}', (tester) async {
      await pumpApp(tester, theme: mode);
      await shot(tester, '${mode.name}-inicio');
      for (final (n, path) in [('gastar', '/mes/1/gastar'), ('pagos', '/mes/1/pagos'), ('mes', '/mes/1'), ('meses', '/meses'), ('cuentas', '/cuentas')]) {
        appRouter.go(path);
        await tester.pumpAndSettle();
        if (n == 'gastar') {
          await tester.tap(find.text('+20.000'));
          await tester.pumpAndSettle();
        }
        await shot(tester, '${mode.name}-$n');
      }
    });
  }
  testWidgets('captura escritorio', (tester) async {
    await pumpApp(tester, size: const Size(1200, 800));
    await shot(tester, 'pc-inicio');
  });
}

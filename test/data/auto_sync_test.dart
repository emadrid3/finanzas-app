import 'dart:async';

import 'package:finanzas_personales/core/sync/auto_sync.dart';
import 'package:flutter_test/flutter_test.dart';

/// `testWidgets` se usa solo por su reloj simulado: `pump` adelanta los temporizadores.
void main() {
  late StreamController<void> changes;
  late bool connected, pending, online;
  late int syncs;
  late AutoSync auto;

  setUp(() {
    changes = StreamController<void>.broadcast();
    connected = online = true;
    pending = false;
    syncs = 0;
    auto = AutoSync(
      changes: changes.stream,
      connected: () async => connected,
      hasPending: () async => pending,
      sync: () async {
        syncs++;
        if (online) pending = false;
        return online;
      },
    );
  });

  void edit() {
    pending = true;
    changes.add(null);
  }

  testWidgets('sincroniza al abrir; varios cambios seguidos hacen un solo guardado', (tester) async {
    auto.start();
    await tester.pump(const Duration(milliseconds: 1));
    expect(syncs, 1);
    for (var i = 0; i < 5; i++) {
      edit();
      await tester.pump(const Duration(seconds: 2));
    }
    expect(syncs, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(syncs, 2);
    auto.dispose();
  });

  testWidgets('recibir datos no dispara otra sincronización', (tester) async {
    auto.start();
    await tester.pump(const Duration(milliseconds: 1));
    changes.add(null); // cambiaron las tablas, pero no queda nada por guardar
    await tester.pump(const Duration(seconds: 10));
    expect(syncs, 1);
    auto.dispose();
  });

  testWidgets('sin internet reintenta hasta guardar, y luego deja de insistir', (tester) async {
    auto.start();
    await tester.pump(const Duration(milliseconds: 1));
    online = false;
    edit();
    await tester.pump(const Duration(seconds: 4));
    expect(syncs, 2);
    online = true;
    await tester.pump(const Duration(seconds: 30));
    expect(syncs, 3);
    await tester.pump(const Duration(minutes: 2));
    expect(syncs, 3);
    auto.dispose();
  });

  testWidgets('sin repositorio conectado no hace nada', (tester) async {
    connected = false;
    auto.start();
    await tester.pump(const Duration(minutes: 6));
    expect(syncs, 0);
    auto.dispose();
  });
}

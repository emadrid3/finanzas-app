import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finanzas_personales/core/backup/backup_service.dart';
import 'package:finanzas_personales/core/database/app_database.dart';
import 'package:finanzas_personales/core/seed/seed_loader.dart';
import 'package:finanzas_personales/core/sync/github_sync_service.dart';
import 'package:finanzas_personales/core/utils/year_month.dart';
import 'package:finanzas_personales/features/budget/data/drift_budget_repository.dart';
import 'package:finanzas_personales/features/budget/domain/entities.dart';
import 'package:finanzas_personales/features/planning/application/period_service.dart';
import 'package:finanzas_personales/features/planning/data/drift_planning_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/sample_seed.dart';

/// GitHub de mentira: un repositorio con un archivo, que respeta el `sha` como el real.
class FakeGithub {
  FakeGithub({this.private = true});
  bool private;
  String? content; // base64
  String? sha;
  final commits = <String>[];
  final tokensSeen = <String>{};

  late final client = MockClient((req) async {
    tokensSeen.add(req.headers['Authorization'] ?? '');
    if (req.headers['Authorization'] != 'Bearer tok') return http.Response('{"message":"Bad credentials"}', 401);
    final path = req.url.path;
    if (path == '/repos/yo/finanzas-datos' && req.method == 'GET') {
      return http.Response(
          jsonEncode({'private': private, 'default_branch': 'main', 'permissions': {'push': true}}), 200);
    }
    if (path == '/repos/yo/finanzas-datos/contents/datos.json') {
      if (req.method == 'GET') {
        if (sha == null) return http.Response('{"message":"Not Found"}', 404);
        return http.Response(jsonEncode({'sha': sha, 'size': 1, 'content': content}), 200);
      }
      if (req.method == 'PUT') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (body['sha'] != sha) return http.Response('{"message":"sha does not match"}', 409);
        content = body['content'] as String;
        sha = sha1.convert(base64Decode(content!)).toString();
        commits.add(body['message'] as String);
        dataCommits.add(DateTime.utc(2026, 12, 6, 20, dataCommits.length));
        return http.Response(jsonEncode({'content': {'sha': sha}}), 201);
      }
    }
    if (path == '/repos/yo/finanzas-datos/commits' && req.url.queryParameters['path'] == 'datos.json') {
      if (dataCommits.isEmpty) return http.Response('[]', 200);
      final n = dataCommits.length;
      return http.Response(
        jsonEncode([
          {
            'commit': {
              'committer': {'date': dataCommits.last.toIso8601String()},
            },
          },
        ]),
        200,
        headers: {
          if (n > 1)
            'link': '<https://api.github.com/x/commits?path=datos.json&per_page=1&page=2>; rel="next", '
                '<https://api.github.com/x/commits?path=datos.json&per_page=1&page=$n>; rel="last"',
        },
      );
    }
    // Otros archivos del repo (ej. suscripciones.json).
    final other = RegExp(r'^/repos/yo/finanzas-datos/contents/(.+)$').firstMatch(path)?.group(1);
    if (other != null) {
      final file = files[other];
      if (req.method == 'GET') {
        if (file == null) return http.Response('{"message":"Not Found"}', 404);
        return http.Response(jsonEncode({'sha': file.sha, 'size': 1, 'content': base64Encode(utf8.encode(file.text))}), 200);
      }
      if (req.method == 'PUT') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        if (body['sha'] != file?.sha) return http.Response('{"message":"sha does not match"}', 409);
        final text = utf8.decode(base64Decode(body['content'] as String));
        files[other] = (text: text, sha: sha1.convert(utf8.encode(text)).toString());
        commits.add(body['message'] as String);
        return http.Response(jsonEncode({'content': {'sha': files[other]!.sha}}), 201);
      }
    }
    return http.Response('{"message":"Not Found"}', 404);
  });

  final files = <String, ({String text, String sha})>{};
  final dataCommits = <DateTime>[];
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => initializeDateFormatting('es'));

  Future<(AppDatabase, GithubSyncService)> device(FakeGithub gh, {bool seeded = true}) async {
    final db = AppDatabase(NativeDatabase.memory());
    if (seeded) await SeedLoader(db).importJson(sampleSeed());
    return (db, GithubSyncService(db, BackupService(db), gh.client));
  }

  test('computador guarda → celular trae → celular guarda → computador ve que hay algo nuevo', () async {
    final gh = FakeGithub();
    final (pc, pcSync) = await device(gh);
    final budget = DriftBudgetRepository(pc);
    await PeriodService(budget, DriftPlanningRepository(pc))
        .startMonth(await PeriodService(budget, DriftPlanningRepository(pc)).draftFor(const YearMonth(2026, 12)));

    expect(await pcSync.connect(repo: 'https://github.com/yo/finanzas-datos', token: ' tok '), isNull);
    expect((await pcSync.localStatus()).hasLocalChanges, isTrue);
    expect(await pcSync.save(now: DateTime(2026, 12, 6, 15, 40)), SaveResult.saved);
    expect(gh.commits.single, 'Guardado 6 dic 2026 15:40 · Diciembre 2026');
    expect((await pcSync.localStatus()).hasLocalChanges, isFalse);
    expect(await pcSync.save(), SaveResult.unchanged);
    // El token nunca viaja dentro de los datos.
    expect(utf8.decode(base64Decode(gh.content!)), isNot(contains('tok')));

    // Celular vacío: conecta, ve la versión de GitHub y la trae.
    final (phone, phoneSync) = await device(gh, seeded: false);
    final remote = await phoneSync.connect(repo: 'yo/finanzas-datos', token: 'tok');
    expect(remote!.info.months, 4);
    await phoneSync.pull();
    expect(await BackupService(phone).exportJson(now: DateTime(2026)),
        await BackupService(pc).exportJson(now: DateTime(2026)));
    expect((await phoneSync.localStatus()).hasLocalChanges, isFalse);
    expect(await SeedLoader(phone).seedIfNeeded(), isFalse);

    // El celular registra un consumo y guarda.
    final phoneBudget = DriftBudgetRepository(phone);
    final dec = (await phoneBudget.findPeriod(const YearMonth(2026, 12)))!;
    final gas = (await phoneBudget.getPeriodDetail(dec.id))!.items.firstWhere((i) => i.kind == ItemKind.envelope);
    await phoneBudget.saveMovement(Movement(id: 0, itemId: gas.id, date: DateTime(2026, 12, 7), amount: 80000));
    expect((await phoneSync.localStatus()).hasLocalChanges, isTrue);
    await phoneSync.save();
    expect(gh.commits, hasLength(2));

    // El computador se entera, y no puede pisar la versión del celular sin querer.
    expect(await pcSync.remoteIsNewer(), isTrue);
    await budget.setItemPaid((await budget.getPeriodDetail(dec.id))!.items.first.id, true);
    await expectLater(pcSync.save(), throwsA(isA<GithubConflict>()));
    expect(gh.commits, hasLength(2));

    // Decide traer lo del celular.
    await pcSync.pull();
    expect((await budget.getPeriodDetail(dec.id))!.movements.single.amount, 80000);
    expect(await pcSync.remoteIsNewer(), isFalse);
    await pc.close();
    await phone.close();
  });

  test('conectar a un repositorio con datos y sin haber sincronizado: no se pisa sin preguntar', () async {
    final gh = FakeGithub();
    final (a, aSync) = await device(gh);
    await aSync.connect(repo: 'yo/finanzas-datos', token: 'tok');
    await aSync.save();

    final (b, bSync) = await device(gh);
    expect(await bSync.connect(repo: 'yo/finanzas-datos', token: 'tok'), isNotNull);
    await expectLater(bSync.save(), throwsA(isA<GithubConflict>()));
    expect(await bSync.save(overwrite: true), SaveResult.saved);
    expect(gh.commits, hasLength(2));
    await a.close();
    await b.close();
  });

  test('rechaza repositorios públicos y tokens inválidos, sin guardar la conexión', () async {
    final gh = FakeGithub(private: false);
    final (db, sync) = await device(gh);
    await expectLater(
      sync.connect(repo: 'yo/finanzas-datos', token: 'tok'),
      throwsA(isA<GithubException>().having((e) => e.message, 'message', contains('público'))),
    );
    gh.private = true;
    await expectLater(
      sync.connect(repo: 'yo/finanzas-datos', token: 'otro'),
      throwsA(isA<GithubException>().having((e) => e.message, 'message', contains('token'))),
    );
    expect(await sync.config(), isNull);
    expect(GithubSyncService.parseRepo('yo'), isNull);
    expect(GithubSyncService.parseRepo('github.com/yo/finanzas-datos.git'), 'yo/finanzas-datos');
    await db.close();
  });

  test('la copia de seguridad no incluye el token ni se lo lleva al restaurar', () async {
    final gh = FakeGithub();
    final (db, sync) = await device(gh);
    await sync.connect(repo: 'yo/finanzas-datos', token: 'tok');
    final backup = BackupService(db);
    final json = await backup.exportJson();
    expect(jsonEncode(json), isNot(contains('github.')));
    await backup.importJson(json);
    expect((await sync.config())?.token, 'tok');
    await db.close();
  });

  test('avisos con la app cerrada: cada dispositivo queda una vez en suscripciones.json', () async {
    final gh = FakeGithub();
    final (db, sync) = await device(gh);
    await sync.connect(repo: 'yo/finanzas-datos', token: 'tok');
    Map<String, dynamic> sub(String id) => {
          'endpoint': 'https://push.example/$id',
          'keys': {'p256dh': 'k$id', 'auth': 'a$id'},
        };
    List<dynamic> subs() => (jsonDecode(gh.files['suscripciones.json']!.text) as Map)['suscripciones'] as List;

    await sync.saveSubscription(sub('iphone'), device: 'iPhone · app', now: DateTime.utc(2026, 12, 6, 15));
    await sync.saveSubscription(sub('mac'), device: 'Mac · Chrome');
    await sync.saveSubscription(sub('iphone'), device: 'iPhone · app'); // volver a activar: no duplica
    expect(subs().map((s) => (s as Map)['dispositivo']), ['Mac · Chrome', 'iPhone · app']);
    expect((subs().last as Map)['keys'], {'p256dh': 'kiphone', 'auth': 'aiphone'});
    expect(gh.commits.first, 'Activar avisos · iPhone · app');

    await sync.removeSubscription('https://push.example/mac', device: 'Mac · Chrome');
    expect(subs().map((s) => (s as Map)['dispositivo']), ['iPhone · app']);
    // datos.json no se tocó.
    expect(gh.sha, isNull);
    await db.close();
  });

  test('versión 1.N = N guardados; cada dispositivo sabe cuál tiene y cuándo guardó', () async {
    final gh = FakeGithub();
    final (pc, pcSync) = await device(gh);
    final (cel, celSync) = await device(gh, seeded: false);
    await pcSync.connect(repo: 'yo/finanzas-datos', token: 'tok');
    expect(await pcSync.latestVersion(), isNull);

    await pcSync.save(now: DateTime(2026, 12, 6, 15, 0));
    var v = (await pcSync.latestVersion())!;
    expect(v.label, '1.1');
    expect((await pcSync.localStatus()).version, 1);
    expect((await pcSync.localStatus()).savedAt, DateTime(2026, 12, 6, 15, 0));

    await celSync.connect(repo: 'yo/finanzas-datos', token: 'tok');
    await celSync.pull();
    expect((await celSync.localStatus()).version, 1);
    expect((await celSync.localStatus()).savedAt, isNull); // trajo, pero no ha guardado

    await DriftBudgetRepository(cel).saveSplit(
        const FortnightSplit(id: 0, periodId: 1, fortnight: 1, amount: 1000));
    await celSync.save(now: DateTime(2026, 12, 6, 16, 0));
    v = (await celSync.latestVersion())!;
    expect(v.label, '1.2');
    expect((await celSync.localStatus()).version, 2);
    // El computador sigue en la 1.1 y puede ver que hay una más nueva.
    expect((await pcSync.localStatus()).version, 1);
    expect((await pcSync.latestVersion())!.number, 2);
    await pc.close();
    await cel.close();
  });

  test('guardar y traer informan su avance (siempre sube y termina en 100 %)', () async {
    final gh = FakeGithub();
    final (pc, pcSync) = await device(gh);
    await pcSync.connect(repo: 'yo/finanzas-datos', token: 'tok');
    final steps = <(double, String)>[];
    await pcSync.save(progress: (from, to, log) {
      expect(to, greaterThanOrEqualTo(from));
      steps.add((from, log));
    });
    expect(steps.map((s) => s.$1), orderedEquals([...steps.map((s) => s.$1)]..sort()));
    expect(steps.last.$1, 1);
    expect(steps.map((s) => s.$2), contains(startsWith('Datos leídos: ')));
    expect(steps.map((s) => s.$2), contains(startsWith('Subiendo ')));
    expect(steps.last.$2, 'Listo: versión 1.1 guardada');

    steps.clear();
    await pcSync.save(progress: (from, to, log) => steps.add((from, log)));
    expect(steps.last, (1.0, 'No hay cambios nuevos: GitHub ya está al día'));

    final (cel, celSync) = await device(gh, seeded: false);
    await celSync.connect(repo: 'yo/finanzas-datos', token: 'tok');
    steps.clear();
    await celSync.pull(progress: (from, to, log) => steps.add((from, log)));
    expect(steps.last, (1.0, 'Listo: tienes la versión 1.1'));
    await pc.close();
    await cel.close();
  });
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../backup/backup_service.dart';
import '../database/app_database.dart';
import '../notifications/push_config.dart';
import '../utils/year_month.dart';
import 'merge.dart';

/// Error de sincronización con un mensaje listo para mostrar.
class GithubException implements Exception {
  const GithubException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// GitHub tiene una versión que este dispositivo no conoce (guardada desde otro lado).
class GithubConflict extends GithubException {
  const GithubConflict(this.remote)
      : super('GitHub tiene cambios que no están en este dispositivo.');
  final RemoteFile? remote;
}

class GithubConfig {
  const GithubConfig({required this.repo, required this.branch, required this.path, required this.token});
  final String repo; // "usuario/repositorio"
  final String branch;
  final String path;
  final String token;
}

class RemoteFile {
  const RemoteFile({required this.sha, required this.bytes, required this.info});
  final String sha;
  final Uint8List bytes;
  final BackupInfo info;
}

/// Versión de los datos en GitHub: 1.N, donde N es el número de guardados (commits de
/// datos.json), con la fecha del último.
class DataVersion {
  const DataVersion(this.number, this.date);
  final int number;
  final DateTime date;
  String get label => versionLabel(number);
}

String versionLabel(int n) => '1.$n';

class LocalSyncStatus {
  const LocalSyncStatus({this.config, this.syncedAt, this.savedAt, this.version, this.hasLocalChanges = false});
  final GithubConfig? config;
  final DateTime? syncedAt;

  /// Último "Guardar en GitHub" hecho desde este dispositivo.
  final DateTime? savedAt;

  /// Versión de los datos que tiene este dispositivo (la que guardó o trajo).
  final int? version;
  final bool hasLocalChanges;
  bool get connected => config != null;
}

/// No hubo respuesta de GitHub. Los cambios siguen en el dispositivo y se suben después.
class GithubOffline extends GithubException {
  const GithubOffline() : super('Sin conexión. Se guardará cuando vuelva el internet.');
}

/// Qué hizo [GithubSyncService.sync]: nada, guardar, traer, o mezclar y guardar.
enum SyncOutcome { unchanged, saved, updated, merged }

/// Avance de guardar/traer: el porcentaje pasa a [from] y avanza solo hacia [to]
/// mientras dura el paso (subir o bajar el archivo no informa su propio avance).
typedef SyncProgress = void Function(double from, double to, String log);

void _noProgress(double from, double to, String log) {}

String _kb(int bytes) => bytes < 1024 ? '$bytes B' : '${(bytes / 1024).toStringAsFixed(0)} KB';

String _contents(Map<String, dynamic> exported) {
  final t = exported['tables'] as Map;
  int n(String k) => (t[k] as List?)?.length ?? 0;
  return '${n('periods')} meses, ${n('budget_items')} rubros, ${n('movements')} movimientos';
}

/// Guarda todos los datos como un archivo JSON en un repositorio **privado** de GitHub
/// (un commit por guardado) y los mantiene iguales entre dispositivos. Cuándo se
/// sincroniza lo decide `AutoSync`.
///
/// El token y la configuración viven solo en este dispositivo: son ajustes `github.*`,
/// que la copia de seguridad excluye.
class GithubSyncService {
  GithubSyncService(this._db, this._backup, this._client);

  final AppDatabase _db;
  final BackupService _backup;
  final http.Client _client;

  static const defaultPath = 'datos.json';
  static const _kRepo = 'github.repo';
  static const _kBranch = 'github.branch';
  static const _kPath = 'github.path';
  static const _kToken = 'github.token';
  static const _kSha = 'github.sha'; // sha del archivo en GitHub en el último guardado/traída
  static const _kHash = 'github.hash'; // huella de los datos locales en ese momento
  static const _kSyncedAt = 'github.syncedAt';
  static const _kSavedAt = 'github.savedAt';
  static const _kVersion = 'github.version';
  static const _kPrevious = 'github.previous'; // versiones que este dispositivo reemplazó
  static const _kPutAt = 'github.putAt'; // hora del último guardado, para [_isOwnEcho]

  static const _maxAttempts = 6;

  // ------------------------------------------------------------ configuración

  Future<GithubConfig?> config() async {
    final repo = await _db.getSetting(_kRepo);
    final token = await _db.getSetting(_kToken);
    if (repo == null || token == null) return null;
    return GithubConfig(
      repo: repo,
      token: token,
      branch: await _db.getSetting(_kBranch) ?? 'main',
      path: await _db.getSetting(_kPath) ?? defaultPath,
    );
  }

  /// Acepta "usuario/repo" o la URL completa del repositorio.
  static String? parseRepo(String input) {
    var s = input.trim().replaceAll(RegExp(r'\.git$'), '');
    s = s.replaceFirst(RegExp(r'^(https?://)?(www\.)?github\.com/'), '');
    final parts = s.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.length < 2) return null;
    final ok = RegExp(r'^[A-Za-z0-9_.-]+$');
    if (!ok.hasMatch(parts[0]) || !ok.hasMatch(parts[1])) return null;
    return '${parts[0]}/${parts[1]}';
  }

  /// Verifica el token y el repositorio (debe ser privado y con permiso de escritura) y
  /// guarda la conexión. Devuelve el archivo que ya haya en GitHub, si existe.
  Future<RemoteFile?> connect({required String repo, required String token}) async {
    final name = parseRepo(repo);
    if (name == null) throw const GithubException('Escribe el repositorio como usuario/repositorio.');
    final t = token.trim();
    if (t.isEmpty) throw const GithubException('Pega el token de acceso.');

    final res = await _send('GET', 'repos/$name', token: t);
    if (res.statusCode == 404) {
      throw const GithubException(
          'No encuentro el repositorio. Revisa el nombre y que el token tenga acceso a él.');
    }
    _check(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (body['private'] != true) {
      throw const GithubException(
          'Ese repositorio es público: cualquiera vería tus finanzas. Usa uno privado.');
    }
    final perms = (body['permissions'] as Map?) ?? const {};
    if (perms['push'] == false) {
      throw const GithubException('El token no tiene permiso para escribir (Contents: lectura y escritura).');
    }

    final previous = await config();
    final sameTarget = previous?.repo == name;
    await _db.setSetting(_kRepo, name);
    await _db.setSetting(_kToken, t);
    await _db.setSetting(_kBranch, body['default_branch'] as String? ?? 'main');
    await _db.setSetting(_kPath, defaultPath);
    if (!sameTarget) await _clearSyncState();
    return fetchRemote();
  }

  Future<void> disconnect() async {
    for (final k in [_kRepo, _kToken, _kBranch, _kPath]) {
      await _db.deleteSetting(k);
    }
    await _clearSyncState();
  }

  Future<void> _clearSyncState() async {
    for (final k in [_kSha, _kHash, _kSyncedAt, _kSavedAt, _kVersion, _kPrevious, _kPutAt]) {
      await _db.deleteSetting(k);
    }
  }

  // ------------------------------------------------------------ estado

  Future<LocalSyncStatus> localStatus() async {
    final cfg = await config();
    if (cfg == null) return const LocalSyncStatus();
    final syncedAt = DateTime.tryParse(await _db.getSetting(_kSyncedAt) ?? '');
    final hash = await _db.getSetting(_kHash);
    return LocalSyncStatus(
      config: cfg,
      syncedAt: syncedAt,
      savedAt: DateTime.tryParse(await _db.getSetting(_kSavedAt) ?? ''),
      version: int.tryParse(await _db.getSetting(_kVersion) ?? ''),
      hasLocalChanges: hash != await _localHash(),
    );
  }

  Future<String> _localHash([Map<String, dynamic>? exported]) async {
    return _hashOf((exported ?? await _backup.exportJson())['tables']);
  }

  static String _hashOf(Object? tables) => sha256.convert(utf8.encode(jsonEncode(tables))).toString();

  // ------------------------------------------------------------ sincronizar

  /// Deja iguales este dispositivo y GitHub, en ambos sentidos:
  ///
  /// * solo cambió este dispositivo → guarda (un commit);
  /// * solo cambió GitHub → trae los datos;
  /// * cambiaron los dos → mezcla y guarda el resultado (ver [mergeTables]). La versión en
  ///   común se pide a GitHub, que conserva todas las anteriores.
  ///
  /// Lanza [GithubConflict] solo si no hay versión en común: la primera vez que se conecta
  /// un dispositivo con datos propios a un repositorio que ya tiene otros.
  Future<SyncOutcome> sync({DateTime? now, SyncProgress progress = _noProgress}) async {
    final cfg = await _requireConfig();
    var outcome = SyncOutcome.unchanged;
    // Cada vuelta parte del estado actual: si algo cambia a mitad de camino (aquí o en
    // GitHub), no se fuerza nada y se vuelve a empezar.
    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      if (attempt > 1) await Future<void>.delayed(Duration(milliseconds: 300 * attempt));
      progress(0.05, 0.25, 'Comparando con GitHub (${cfg.repo})…');
      final exported = await _backup.exportJson(now: now);
      final hash = await _localHash(exported);
      final known = await _db.getSetting(_kSha);
      final changed = hash != await _db.getSetting(_kHash);
      var remoteSha = await _remoteSha(cfg);
      if (await _isOwnEcho(remoteSha, known)) remoteSha = known;

      if (known != null && remoteSha == known && !changed) {
        progress(1, 1, outcome == SyncOutcome.merged ? 'Listo: cambios mezclados' : 'GitHub ya está al día');
        return outcome;
      }

      if (remoteSha == null || remoteSha == known) {
        if (!await _push(cfg, exported, hash: hash, sha: remoteSha, now: now, progress: progress)) continue;
        return outcome == SyncOutcome.merged ? outcome : SyncOutcome.saved;
      }

      progress(0.3, 0.6, 'Descargando los cambios de otro dispositivo…');
      final remote = await fetchRemote();
      if (known == null) throw GithubConflict(remote);
      if (remote == null || await _isOwnEcho(remote.sha, known)) continue;
      final remoteJson = _backup.decode(remote.bytes);

      if (!changed) {
        final applied = await _backup.importJson(
          remoteJson,
          onlyIf: () async => await _localHash() == hash,
          after: () async => _markSynced(remote.sha, await _localHash(), now),
        );
        if (!applied) continue;
        final v = await _rememberVersion();
        progress(1, 1, v == null ? 'Listo: datos actualizados' : 'Listo: tienes la versión ${v.label}');
        return SyncOutcome.updated;
      }

      progress(0.62, 0.75, 'Mezclando los cambios de ambos dispositivos…');
      final baseBytes = await _blob(cfg, known);
      if (baseBytes == null) throw GithubConflict(remote);
      final remoteTables = _backup.normalizedTables(remoteJson);
      final merged = mergeTables(
        base: _backup.normalizedTables(_backup.decode(baseBytes)),
        local: _backup.normalizedTables(exported),
        remote: remoteTables,
      );
      // Queda como "basado en la versión de GitHub, con cambios por guardar": la siguiente
      // vuelta sube la mezcla, y si no hay internet se sube después.
      final applied = await _backup.importJson(
        {...exported, 'tables': merged},
        onlyIf: () async => await _localHash() == hash,
        after: () => _markSynced(remote.sha, _hashOf(remoteTables), now),
      );
      if (applied) outcome = SyncOutcome.merged;
    }
    throw const GithubException('Los datos cambiaron varias veces mientras se guardaban. Se intentará de nuevo.');
  }

  /// Guarda los datos de este dispositivo encima de los de GitHub, sin mezclar. La versión
  /// anterior queda en el historial del repositorio.
  Future<void> overwrite({DateTime? now, SyncProgress progress = _noProgress}) async {
    final cfg = await _requireConfig();
    progress(0.03, 0.2, 'Leyendo los datos de este dispositivo…');
    final exported = await _backup.exportJson(now: now);
    final hash = await _localHash(exported);
    progress(0.22, 0.5, 'Datos leídos: ${_contents(exported)}');
    final sha = await _remoteSha(cfg);
    if (!await _push(cfg, exported, hash: hash, sha: sha, now: now, progress: progress)) {
      throw GithubConflict(await fetchRemote());
    }
  }

  /// Sube [exported] con un commit que reemplaza la versión [sha] (`null` = crear el
  /// archivo). Devuelve `false` si GitHub ya no está en esa versión.
  Future<bool> _push(
    GithubConfig cfg,
    Map<String, dynamic> exported, {
    required String hash,
    required String? sha,
    required DateTime? now,
    required SyncProgress progress,
  }) async {
    // Sin sangría: el archivo pesa bastante menos y se sube en cada cambio.
    final content = utf8.encode(jsonEncode(exported));
    progress(0.76, 0.9, 'Subiendo ${_kb(content.length)} a GitHub…');
    final res = await _send('PUT', _contentsPath(cfg), token: cfg.token, body: {
      'message': await _commitMessage(now ?? DateTime.now()),
      'content': base64Encode(content),
      'branch': cfg.branch,
      'sha': ?sha,
    });
    if (res.statusCode == 409 || (res.statusCode == 422 && res.body.contains('sha'))) return false;
    _check(res);
    final newSha = ((jsonDecode(res.body) as Map)['content'] as Map)['sha'] as String;
    await _markSynced(newSha, hash, now);
    await _db.setSetting(_kSavedAt, (now ?? DateTime.now()).toIso8601String());
    await _rememberOwn(sha);
    progress(0.94, 0.99, 'Consultando el número de versión…');
    final v = await _rememberVersion();
    progress(1, 1, v == null ? 'Listo: guardado en GitHub' : 'Listo: versión ${v.label} guardada');
    return true;
  }

  /// Anota que [sha] fue reemplazada por este dispositivo (se guardan las últimas 15).
  Future<void> _rememberOwn(String? sha) async {
    if (sha != null) {
      final all = [...await _ownShas(), sha];
      await _db.setSetting(_kPrevious, jsonEncode(all.length > 15 ? all.sublist(all.length - 15) : all));
    }
    await _db.setSetting(_kPutAt, DateTime.now().toIso8601String());
  }

  Future<List<String>> _ownShas() async =>
      (jsonDecode(await _db.getSetting(_kPrevious) ?? '[]') as List).cast<String>();

  /// Justo después de guardar, GitHub puede responder unos segundos con la versión que
  /// este dispositivo acaba de reemplazar: no es un cambio de otro dispositivo.
  Future<bool> _isOwnEcho(String? remoteSha, String? known) async {
    if (remoteSha == null || remoteSha == known) return false;
    final putAt = DateTime.tryParse(await _db.getSetting(_kPutAt) ?? '');
    if (putAt == null || DateTime.now().difference(putAt) > const Duration(minutes: 1)) return false;
    return (await _ownShas()).contains(remoteSha);
  }

  /// Reemplaza los datos de este dispositivo por los que hay en GitHub.
  Future<BackupInfo> pull({DateTime? now, SyncProgress progress = _noProgress}) async {
    final cfg = await _requireConfig();
    progress(0.03, 0.45, 'Descargando datos de GitHub (${cfg.repo})…');
    final remote = await fetchRemote();
    if (remote == null) throw const GithubException('Aún no hay datos guardados en GitHub.');
    progress(0.5, 0.55, 'Descargado ${_kb(remote.bytes.length)}: ${remote.info.months} meses');
    final json = _backup.decode(remote.bytes);
    progress(0.56, 0.85, 'Reemplazando los datos de este dispositivo…');
    await _backup.importJson(json);
    progress(0.86, 0.9, 'Datos importados: ${_contents(json)}');
    await _markSynced(remote.sha, await _localHash(), now);
    progress(0.91, 0.99, 'Consultando el número de versión…');
    final v = await _rememberVersion();
    progress(1, 1, v == null ? 'Listo: datos traídos de GitHub' : 'Listo: tienes la versión ${v.label}');
    return remote.info;
  }

  /// Anota qué versión quedó en este dispositivo (la última de GitHub, recién guardada o
  /// traída). Si no hay conexión para consultarla, se deja como estaba.
  Future<DataVersion?> _rememberVersion() async {
    try {
      final v = await latestVersion();
      if (v != null) await _db.setSetting(_kVersion, '${v.number}');
      return v;
    } on GithubException {
      return null; // sin conexión: no es grave
    }
  }

  /// Última versión de los datos en GitHub, o `null` si aún no hay nada guardado.
  Future<DataVersion?> latestVersion() async {
    final cfg = await config();
    if (cfg == null) return null;
    final res = await _send(
        'GET',
        'repos/${cfg.repo}/commits?path=${Uri.encodeQueryComponent(cfg.path)}'
            '&sha=${Uri.encodeQueryComponent(cfg.branch)}&per_page=1',
        token: cfg.token);
    if (res.statusCode == 404 || res.statusCode == 409) return null; // repo vacío
    _check(res);
    final list = jsonDecode(res.body) as List;
    if (list.isEmpty) return null;
    // Con per_page=1, la página "last" del encabezado Link es el número de commits.
    final last = RegExp(r'[?&]page=(\d+)[^>]*>; rel="last"').firstMatch(res.headers['link'] ?? '');
    final count = last == null ? list.length : int.parse(last.group(1)!);
    final commit = (list.first as Map)['commit'] as Map;
    return DataVersion(count, DateTime.parse((commit['committer'] as Map)['date'] as String));
  }

  Future<void> _markSynced(String sha, String hash, DateTime? now) async {
    await _db.setSetting(_kSha, sha);
    await _db.setSetting(_kHash, hash);
    await _db.setSetting(_kSyncedAt, (now ?? DateTime.now()).toIso8601String());
  }

  Future<String> _commitMessage(DateTime now) async {
    final open = await (_db.select(_db.periods)
          ..where((p) => p.status.equals('open'))
          ..limit(1))
        .getSingleOrNull();
    final when = DateFormat('d MMM yyyy HH:mm', 'es').format(now);
    return 'Guardado $when${open == null ? '' : ' · ${YearMonth(open.year, open.month).label}'}';
  }

  // ------------------------------------------------- Suscripciones a avisos

  /// Agrega (o actualiza) este dispositivo en el archivo de suscripciones del repo de
  /// datos. El aviso diario lo envía GitHub Actions desde ese repo.
  Future<void> saveSubscription(Map<String, dynamic> subscription, {required String device, DateTime? now}) =>
      _updateJsonFile(subscriptionsPath, 'Activar avisos · $device', (doc) {
        final list = [
          for (final s in (doc['suscripciones'] as List? ?? const []))
            if ((s as Map)['endpoint'] != subscription['endpoint']) s,
        ];
        list.add({
          'endpoint': subscription['endpoint'],
          'keys': subscription['keys'],
          'dispositivo': device,
          'creada': (now ?? DateTime.now()).toUtc().toIso8601String(),
        });
        return {...doc, 'suscripciones': list};
      });

  Future<void> removeSubscription(String endpoint, {required String device}) =>
      _updateJsonFile(subscriptionsPath, 'Desactivar avisos · $device', (doc) => {
            ...doc,
            'suscripciones': [
              for (final s in (doc['suscripciones'] as List? ?? const []))
                if ((s as Map)['endpoint'] != endpoint) s,
            ],
          });

  /// Lee, modifica y guarda un JSON pequeño del repo; reintenta si alguien lo cambió
  /// entre tanto (otro dispositivo, o el robot que limpia suscripciones vencidas).
  Future<void> _updateJsonFile(
      String path, String message, Map<String, dynamic> Function(Map<String, dynamic>) change) async {
    final cfg = await _requireConfig();
    final url = 'repos/${cfg.repo}/contents/$path';
    for (var attempt = 0; attempt < 3; attempt++) {
      final get = await _send('GET', '$url?ref=${Uri.encodeQueryComponent(cfg.branch)}', token: cfg.token);
      String? sha;
      var doc = <String, dynamic>{};
      if (get.statusCode != 404) {
        _check(get);
        final body = jsonDecode(get.body) as Map<String, dynamic>;
        sha = body['sha'] as String;
        doc = jsonDecode(utf8.decode(base64Decode((body['content'] as String).replaceAll(RegExp(r'\s'), ''))))
            as Map<String, dynamic>;
      }
      final put = await _send('PUT', url, token: cfg.token, body: {
        'message': message,
        'content': base64Encode(utf8.encode(const JsonEncoder.withIndent(' ').convert(change(doc)))),
        'branch': cfg.branch,
        'sha': ?sha,
      });
      if (put.statusCode == 409 || (put.statusCode == 422 && put.body.contains('sha'))) continue;
      _check(put);
      return;
    }
    throw const GithubException('No se pudo actualizar GitHub: el archivo cambió varias veces. Intenta de nuevo.');
  }

  // ------------------------------------------------------------ API de GitHub

  Future<GithubConfig> _requireConfig() async {
    final cfg = await config();
    if (cfg == null) throw const GithubException('Primero conecta tu repositorio de GitHub.');
    return cfg;
  }

  String _contentsPath(GithubConfig cfg) => 'repos/${cfg.repo}/contents/${cfg.path}';

  /// Versión actual del archivo de datos, o `null` si no existe. Se lee de la lista de
  /// archivos del repositorio, que pesa muy poco, para no descargar los datos si no cambiaron.
  Future<String?> _remoteSha(GithubConfig cfg) async {
    final res = await _send('GET', 'repos/${cfg.repo}/contents?ref=${Uri.encodeQueryComponent(cfg.branch)}',
        token: cfg.token);
    if (res.statusCode == 404) return null; // repositorio vacío
    _check(res);
    for (final f in (jsonDecode(res.body) as List).cast<Map<String, dynamic>>()) {
      if (f['path'] == cfg.path) return f['sha'] as String;
    }
    return null;
  }

  /// Contenido de una versión cualquiera del archivo, o `null` si GitHub ya no la tiene.
  Future<Uint8List?> _blob(GithubConfig cfg, String sha) async {
    final res = await _send('GET', 'repos/${cfg.repo}/git/blobs/$sha', token: cfg.token);
    if (res.statusCode == 404) return null;
    _check(res);
    return base64Decode(((jsonDecode(res.body) as Map)['content'] as String).replaceAll(RegExp(r'\s'), ''));
  }

  /// Descarga el archivo de datos de GitHub, o `null` si aún no existe.
  Future<RemoteFile?> fetchRemote() async {
    final cfg = await _requireConfig();
    final res = await _send('GET', '${_contentsPath(cfg)}?ref=${Uri.encodeQueryComponent(cfg.branch)}',
        token: cfg.token);
    if (res.statusCode == 404) return null;
    _check(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final sha = body['sha'] as String;
    final content = (body['content'] as String? ?? '').replaceAll(RegExp(r'\s'), '');
    // Archivos de más de 1 MB: la API de contenidos no los incluye; se piden como blob.
    final bytes = content.isEmpty && (body['size'] as int? ?? 0) > 0 ? await _blob(cfg, sha) : base64Decode(content);
    if (bytes == null) return null;
    final BackupInfo info;
    try {
      info = _backup.inspect(_backup.decode(bytes));
    } on FormatException catch (e) {
      throw GithubException('El archivo en GitHub no es válido: ${e.message}');
    }
    return RemoteFile(sha: sha, bytes: bytes, info: info);
  }

  Future<http.Response> _send(String method, String path,
      {required String token, Map<String, dynamic>? body}) async {
    var uri = Uri.parse('https://api.github.com/$path');
    if (method == 'GET') {
      // GitHub deja que el navegador reutilice sus respuestas por un minuto; este parámetro,
      // que GitHub ignora, obliga a pedir siempre la versión actual.
      uri = uri.replace(queryParameters: {...uri.queryParameters, '_': '${DateTime.now().microsecondsSinceEpoch}'});
    }
    final req = http.Request(method, uri)
      ..headers.addAll({
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        if (body != null) 'Content-Type': 'application/json',
      });
    if (body != null) req.body = jsonEncode(body);
    try {
      return await http.Response.fromStream(await _client.send(req));
    } on Object {
      throw const GithubOffline();
    }
  }

  void _check(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    throw GithubException(switch (res.statusCode) {
      401 => 'El token no es válido o ya expiró. Crea uno nuevo y vuelve a conectar.',
      403 || 429 when res.headers['x-ratelimit-remaining'] == '0' =>
        'GitHub limitó las solicitudes por un rato. Intenta en unos minutos.',
      403 => 'El token no tiene permiso sobre ese repositorio (Contents: lectura y escritura).',
      404 => 'No se encontró el repositorio o el archivo en GitHub.',
      _ => 'GitHub respondió con un error (${res.statusCode}).',
    });
  }
}

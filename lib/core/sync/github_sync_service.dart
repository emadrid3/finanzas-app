import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../backup/backup_service.dart';
import '../database/app_database.dart';
import '../notifications/push_config.dart';
import '../utils/year_month.dart';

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

enum SaveResult { saved, unchanged }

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
/// (un commit por guardado) y los trae de vuelta, usando la API de contenidos de GitHub.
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
    for (final k in [_kSha, _kHash, _kSyncedAt, _kSavedAt, _kVersion]) {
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

  /// `true` si en GitHub hay una versión distinta a la última que este dispositivo
  /// guardó o trajo (por ejemplo, se guardó desde el celular).
  Future<bool> remoteIsNewer() async {
    final cfg = await config();
    if (cfg == null) return false;
    final sha = await _remoteSha(cfg);
    if (sha == null) return false;
    return sha != await _db.getSetting(_kSha);
  }

  Future<String> _localHash([Map<String, dynamic>? exported]) async {
    final tables = (exported ?? await _backup.exportJson())['tables'];
    return sha256.convert(utf8.encode(jsonEncode(tables))).toString();
  }

  // ------------------------------------------------------------ guardar / traer

  /// Hace un commit con los datos actuales. Si GitHub tiene una versión que este
  /// dispositivo no conoce lanza [GithubConflict], salvo que [overwrite] sea `true`.
  Future<SaveResult> save({bool overwrite = false, DateTime? now, SyncProgress progress = _noProgress}) async {
    final cfg = await _requireConfig();
    progress(0.03, 0.2, 'Leyendo los datos de este dispositivo…');
    final exported = await _backup.exportJson(now: now);
    progress(0.22, 0.28, 'Datos leídos: ${_contents(exported)}');
    final hash = await _localHash(exported);
    var sha = await _db.getSetting(_kSha);

    progress(0.3, 0.45, 'Consultando la versión en GitHub (${cfg.repo})…');
    if (overwrite) {
      sha = await _remoteSha(cfg);
      progress(0.46, 0.5, 'Se guardará encima de la versión de GitHub');
    } else if (sha == null) {
      final remote = await fetchRemote();
      if (remote != null) {
        progress(0.46, 0.46, 'GitHub ya tiene datos que no están en este dispositivo');
        throw GithubConflict(remote);
      }
      progress(0.46, 0.5, 'GitHub aún no tiene datos: se creará el archivo');
    } else if (await _remoteSha(cfg) != sha) {
      progress(0.46, 0.46, 'GitHub tiene una versión guardada desde otro dispositivo');
      throw GithubConflict(await fetchRemote());
    } else if (hash == await _db.getSetting(_kHash)) {
      progress(1, 1, 'No hay cambios nuevos: GitHub ya está al día');
      return SaveResult.unchanged;
    } else {
      progress(0.46, 0.5, 'GitHub no tiene cambios de otros dispositivos');
    }

    final content = utf8.encode(const JsonEncoder.withIndent(' ').convert(exported));
    progress(0.52, 0.88, 'Subiendo ${_kb(content.length)} a GitHub (commit)…');
    final res = await _send('PUT', _contentsPath(cfg), token: cfg.token, body: {
      'message': await _commitMessage(now ?? DateTime.now()),
      'content': base64Encode(content),
      'branch': cfg.branch,
      'sha': ?sha,
    });
    if (res.statusCode == 409 || (res.statusCode == 422 && res.body.contains('sha'))) {
      progress(0.88, 0.88, 'GitHub cambió mientras se subía (otro dispositivo guardó)');
      throw GithubConflict(await fetchRemote());
    }
    _check(res);
    final body = jsonDecode(res.body) as Map;
    final newSha = (body['content'] as Map)['sha'] as String;
    final commit = (body['commit'] as Map?)?['sha'] as String?;
    progress(0.9, 0.93, 'Commit creado${commit == null ? '' : ' (${commit.substring(0, 7)})'}');
    await _markSynced(newSha, hash, now);
    await _db.setSetting(_kSavedAt, (now ?? DateTime.now()).toIso8601String());
    progress(0.94, 0.99, 'Consultando el número de versión…');
    final v = await _rememberVersion();
    progress(1, 1, v == null ? 'Listo: guardado en GitHub' : 'Listo: versión ${v.label} guardada');
    return SaveResult.saved;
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
    final last = RegExp(r'[?&]page=(\d+)>; rel="last"').firstMatch(res.headers['link'] ?? '');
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
    final open = await (_db.select(_db.periods)..where((p) => p.status.equals('open'))).getSingleOrNull();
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

  Future<String?> _remoteSha(GithubConfig cfg) async {
    final res = await _send('GET', '${_contentsPath(cfg)}?ref=${Uri.encodeQueryComponent(cfg.branch)}',
        token: cfg.token, accept: 'application/vnd.github.object+json');
    if (res.statusCode == 404) return null;
    _check(res);
    return (jsonDecode(res.body) as Map)['sha'] as String?;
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
    var content = (body['content'] as String? ?? '').replaceAll(RegExp(r'\s'), '');
    if (content.isEmpty && (body['size'] as int? ?? 0) > 0) {
      // Archivos de más de 1 MB: la API de contenidos no los incluye; se piden como blob.
      final blob = await _send('GET', 'repos/${cfg.repo}/git/blobs/$sha', token: cfg.token);
      _check(blob);
      content = ((jsonDecode(blob.body) as Map)['content'] as String).replaceAll(RegExp(r'\s'), '');
    }
    final bytes = base64Decode(content);
    final BackupInfo info;
    try {
      info = _backup.inspect(_backup.decode(bytes));
    } on FormatException catch (e) {
      throw GithubException('El archivo en GitHub no es válido: ${e.message}');
    }
    return RemoteFile(sha: sha, bytes: bytes, info: info);
  }

  Future<http.Response> _send(String method, String path,
      {required String token, Map<String, dynamic>? body, String accept = 'application/vnd.github+json'}) async {
    final req = http.Request(method, Uri.parse('https://api.github.com/$path'))
      ..headers.addAll({
        'Authorization': 'Bearer $token',
        'Accept': accept,
        'X-GitHub-Api-Version': '2022-11-28',
        if (body != null) 'Content-Type': 'application/json',
      });
    if (body != null) req.body = jsonEncode(body);
    try {
      return await http.Response.fromStream(await _client.send(req));
    } on Object {
      throw const GithubException('No hay conexión con GitHub. Revisa tu internet.');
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

import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'parser.dart';

const yaClientIdBuild = String.fromEnvironment('YA_CLIENT_ID');
/// Адрес возврата, который по умолчанию разрешён у любого приложения на oauth.yandex.ru
const yaRedirect = 'https://oauth.yandex.ru/verification_code';

/// ID приложения: сначала введённый в самом приложении, иначе зашитый при сборке.
Future<String> getClientId() async {
  final p = await SharedPreferences.getInstance();
  final v = (p.getString('ya_client_id') ?? '').trim();
  return v.isNotEmpty ? v : yaClientIdBuild;
}

Future<void> setClientId(String id) async {
  final p = await SharedPreferences.getInstance();
  await p.setString('ya_client_id', id.trim());
}

/// Достаёт access_token из адреса вида https://...#access_token=...&token_type=bearer
String? tokenFromUrl(String url) {
  final i = url.indexOf('#');
  if (i < 0) return null;
  try {
    final t = Uri.splitQueryString(url.substring(i + 1))['access_token'];
    return (t == null || t.isEmpty) ? null : t;
  } catch (_) {
    return null;
  }
}
const rootFolderName = 'АлтГТУ';
const _api = 'https://cloud-api.yandex.net/v1/disk';

/// Убирает пометки вида "(лек)", "(пр)", "(лаб)", "(экз)" из названия предмета.
String cleanSubject(String s) => s
    .replaceAll(
        RegExp(r'\s*\((?:лек|пр|лаб|экз|д?зач|сем)[^)]*\)', caseSensitive: false), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String safeName(String s) {
  var r = s.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (r.length > 80) r = r.substring(0, 80).trim();
  return r.isEmpty ? 'Без названия' : r;
}

List<String> subjectsOf(List<Week> weeks) {
  final m = <String, String>{};
  for (final w in weeks) {
    for (final d in w.days) {
      for (final l in d.lessons) {
        final n = safeName(cleanSubject(l.subject));
        if (cleanSubject(l.subject).isEmpty) continue;
        m.putIfAbsent(n.toLowerCase(), () => n);
      }
    }
  }
  return m.values.toList()..sort();
}

class DiskItem {
  final String name, path, type;
  final int size;
  final DateTime? modified;
  DiskItem(this.name, this.path, this.type, this.size, this.modified);
  bool get isDir => type == 'dir';
}

class DiskException implements Exception {
  final int code;
  final String message;
  DiskException(this.code, this.message);
  @override
  String toString() => message;
}

class YaDisk {
  final String token;
  String root;
  YaDisk(this.token, this.root);

  Map<String, String> get _h => {'Authorization': 'OAuth $token', 'Accept': 'application/json'};
  Uri _u(String p, [Map<String, String>? q]) => Uri.parse('$_api$p').replace(queryParameters: q);
  String _base(String f) => f.endsWith('/') ? f : '$f/';
  String subjectPath(String subject) => '${_base(root)}${safeName(subject)}';

  DiskException _err(http.Response r) {
    String m = 'Ошибка Яндекс Диска (${r.statusCode})';
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      m = (j['description'] ?? j['message'] ?? m).toString();
    } catch (_) {}
    if (r.statusCode == 401) m = 'Токен недействителен или истёк. Войдите заново.';
    return DiskException(r.statusCode, m);
  }

  static Future<YaDisk?> load() async {
    final p = await SharedPreferences.getInstance();
    final t = p.getString('ya_token');
    if (t == null || t.isEmpty) return null;
    return YaDisk(t, p.getString('ya_root') ?? 'disk:/$rootFolderName');
  }

  static Future<void> logout() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('ya_token');
    await p.remove('ya_root');
    await p.remove('ya_subj_hash');
  }

  /// Проверяет токен, создаёт корневую папку (на всём Диске или в папке приложения).
  static Future<YaDisk> connect(String token) async {
    final d = YaDisk(token.trim(), 'disk:/$rootFolderName');
    try {
      await d.mkdir(d.root);
    } on DiskException catch (e) {
      if (e.code == 403) {
        d.root = 'app:/';
        await d.list(d.root);
      } else {
        rethrow;
      }
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('ya_token', d.token);
    await p.setString('ya_root', d.root);
    return d;
  }

  Future<void> mkdir(String path) async {
    if (path == 'app:/' || path == 'disk:/') return;
    final r = await http.put(_u('/resources', {'path': path}), headers: _h);
    if (r.statusCode == 201) return;
    if (r.statusCode == 409 && utf8.decode(r.bodyBytes).contains('PointsToExistent')) return;
    throw _err(r);
  }

  Future<void> ensureFolders(List<String> subjects) async {
    await mkdir(root);
    for (final s in subjects) {
      await mkdir(subjectPath(s));
    }
  }

  Future<List<DiskItem>> list(String path) async {
    final r = await http.get(
        _u('/resources', {'path': path, 'limit': '300', 'sort': 'name'}),
        headers: _h);
    if (r.statusCode == 404) return [];
    if (r.statusCode != 200) throw _err(r);
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final items = (j['_embedded']?['items'] as List?) ?? [];
    return items
        .map((e) => DiskItem(
              e['name'] ?? '',
              e['path'] ?? '',
              e['type'] ?? 'file',
              (e['size'] ?? 0) as int,
              DateTime.tryParse(e['modified'] ?? '')?.toLocal(),
            ))
        .toList();
  }

  Future<void> upload(String folder, File f, String name,
      {void Function(double)? onProgress}) async {
    final dest = '${_base(folder)}$name';
    final r = await http.get(_u('/resources/upload', {'path': dest, 'overwrite': 'true'}),
        headers: _h);
    if (r.statusCode != 200) throw _err(r);
    final href = jsonDecode(utf8.decode(r.bodyBytes))['href'] as String;
    final len = await f.length();
    final req = http.StreamedRequest('PUT', Uri.parse(href))..contentLength = len;
    var sent = 0;
    f.openRead().listen((c) {
      sent += c.length;
      req.sink.add(c);
      if (len > 0) onProgress?.call(sent / len);
    }, onDone: req.sink.close, onError: (e) => req.sink.addError(e));
    final resp = await req.send();
    if (resp.statusCode >= 300) {
      throw DiskException(resp.statusCode, 'Не удалось загрузить файл (${resp.statusCode})');
    }
  }

  Future<String> downloadLink(String path) async {
    final r = await http.get(_u('/resources/download', {'path': path}), headers: _h);
    if (r.statusCode != 200) throw _err(r);
    return jsonDecode(utf8.decode(r.bodyBytes))['href'] as String;
  }

  Future<void> delete(String path) async {
    final r = await http.delete(_u('/resources', {'path': path, 'permanently': 'false'}),
        headers: _h);
    if (r.statusCode >= 300) throw _err(r);
  }
}

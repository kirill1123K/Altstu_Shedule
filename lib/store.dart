import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';
import 'parser.dart';

const rootFolderName = 'АлтГТУ';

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
        final c = cleanSubject(l.subject);
        if (c.isEmpty) continue;
        final n = safeName(c);
        m.putIfAbsent(n.toLowerCase(), () => n);
      }
    }
  }
  return m.values.toList()..sort();
}

class StoreItem {
  final String name, path;
  final bool isDir;
  final int size;
  final DateTime? modified;
  StoreItem(this.name, this.path, this.isDir, this.size, this.modified);
}

class StoreException implements Exception {
  final int code;
  final String message;
  StoreException(this.code, this.message);
  @override
  String toString() => message;
}

/// Хранилище файлов: на телефоне или на Яндекс Диске (WebDAV).
abstract class FileStore {
  bool get isRemote;
  String get label;
  String subjectPath(String subject);
  Future<void> mkdir(String path);
  Future<void> ensureFolders(List<String> subjects);
  Future<List<StoreItem>> list(String path);
  Future<void> upload(String folder, File f, String name, {void Function(double)? onProgress});

  /// Возвращает локальный файл (для облака - скачивает во временную папку).
  Future<File> fetch(String path, String name);
  Future<void> delete(String path);
  Future<void> rename(String path, String newName);

  /// Публичная ссылка (только для облака), иначе null.
  Future<String?> publicLink(String path);
}

String _join(String a, String b) => a.endsWith('/') ? '$a$b' : '$a/$b';
String _parent(String p) {
  final i = p.lastIndexOf('/');
  return i <= 0 ? '/' : p.substring(0, i);
}

// ───────────────────────── Телефон ─────────────────────────

class LocalStore extends FileStore {
  final String root;
  LocalStore(this.root);

  static Future<LocalStore> open() async {
    final d = await getApplicationDocumentsDirectory();
    final r = Directory('${d.path}/$rootFolderName');
    await r.create(recursive: true);
    return LocalStore(r.path);
  }

  @override
  bool get isRemote => false;
  @override
  String get label => 'Память телефона';
  @override
  String subjectPath(String subject) => _join(root, safeName(subject));

  @override
  Future<void> mkdir(String path) => Directory(path).create(recursive: true);

  @override
  Future<void> ensureFolders(List<String> subjects) async {
    for (final s in subjects) {
      await mkdir(subjectPath(s));
    }
  }

  @override
  Future<List<StoreItem>> list(String path) async {
    final d = Directory(path);
    if (!await d.exists()) return [];
    final out = <StoreItem>[];
    await for (final e in d.list()) {
      final st = await e.stat();
      out.add(StoreItem(e.path.split('/').last, e.path, e is Directory,
          st.type == FileSystemEntityType.file ? st.size : 0, st.modified));
    }
    return out;
  }

  @override
  Future<void> upload(String folder, File f, String name,
      {void Function(double)? onProgress}) async {
    await Directory(folder).create(recursive: true);
    await f.copy(_join(folder, name));
    onProgress?.call(1);
  }

  @override
  Future<File> fetch(String path, String name) async => File(path);

  @override
  Future<void> delete(String path) async {
    final t = FileSystemEntity.typeSync(path);
    if (t == FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    } else {
      await File(path).delete();
    }
  }

  @override
  Future<void> rename(String path, String newName) async {
    await File(path).rename(_join(_parent(path), safeName(newName)));
  }

  @override
  Future<String?> publicLink(String path) async => null;
}

// ───────────────────────── Яндекс Диск (WebDAV, вход по логину и паролю) ─────────────────────────

class DavStore extends FileStore {
  static const _hosts = ['https://webdav.yandex.ru', 'https://webdav.yandex.com'];
  static int _hi = 0;
  static String get _host => _hosts[_hi];
  final String login, password;
  DavStore(this.login, this.password);

  @override
  bool get isRemote => true;
  @override
  String get label => 'Яндекс Диск · $login';
  String get root => '/$rootFolderName';
  @override
  String subjectPath(String subject) => '$root/${safeName(subject)}';

  Map<String, String> get _h => {
        'Authorization': 'Basic ${base64Encode(utf8.encode('$login:$password'))}',
        'User-Agent': 'AltstuSchedule/3',
      };

  Uri _uri(String path) {
    final segs = path.split('/').where((s) => s.isNotEmpty).toList();
    return Uri.parse('$_host/${segs.map(Uri.encodeComponent).join('/')}${segs.isEmpty ? '' : ''}');
  }

  StoreException _err(int code, [String? body]) {
    if (code == 401) {
      return StoreException(
          401,
          'Яндекс не принял логин или пароль. Если включена двухфакторная защита '
          'или обычный пароль не подходит - создайте «Пароль приложения» типа «Файлы» (WebDAV) и введите его.');
    }
    if (code == 403) return StoreException(403, 'Доступ запрещён (403)');
    if (code == 423) return StoreException(423, 'Ресурс заблокирован (423)');
    if (code == 507) return StoreException(507, 'На Яндекс Диске закончилось место');
    return StoreException(code, 'Ошибка Яндекс Диска ($code)');
  }

  Future<http.Response> _req(String method, String path,
      {Map<String, String>? headers, String? body}) async {
    // Если один адрес WebDAV не открывается (DNS, блокировка), пробуем второй.
    Object? last;
    for (var k = 0; k < _hosts.length; k++) {
      try {
        final r = http.Request(method, _uri(path));
        r.headers.addAll(_h);
        if (headers != null) r.headers.addAll(headers);
        if (body != null) {
          r.headers['Content-Type'] = 'application/xml; charset=utf-8';
          r.body = body;
        }
        final s = await http.Client().send(r).timeout(const Duration(seconds: 30));
        return await http.Response.fromStream(s);
      } on SocketException catch (e) {
        last = e;
      } on http.ClientException catch (e) {
        last = e;
      } on TimeoutException catch (e) {
        last = e;
      }
      _hi = (_hi + 1) % _hosts.length;
    }
    throw StoreException(0,
        'Нет доступа к Яндекс Диску: телефон не находит webdav.yandex.ru. Проверьте интернет, отключите VPN, частный DNS или блокировщик рекламы и повторите. ($last)');
  }

  /// Проверка логина/пароля.
  Future<void> check() async {
    final r = await _req('PROPFIND', '/', headers: {'Depth': '0'});
    if (r.statusCode != 207 && r.statusCode != 200) throw _err(r.statusCode);
  }

  static Future<DavStore?> load() async {
    final p = await SharedPreferences.getInstance();
    final l = p.getString('dav_login'), pw = p.getString('dav_pass');
    if (l == null || pw == null || l.isEmpty) return null;
    return DavStore(l, pw);
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('dav_login', login);
    await p.setString('dav_pass', password);
  }

  static Future<void> logout() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('dav_login');
    await p.remove('dav_pass');
    await p.remove('dav_subj_hash');
  }

  @override
  Future<void> mkdir(String path) async {
    final r = await _req('MKCOL', path);
    if (r.statusCode == 201 || r.statusCode == 405 || r.statusCode == 200) return;
    throw _err(r.statusCode);
  }

  @override
  Future<void> ensureFolders(List<String> subjects) async {
    await mkdir(root);
    for (final s in subjects) {
      await mkdir(subjectPath(s));
    }
  }

  /// Декодирует %XX, не падая на «битых» последовательностях (в отличие от Uri.decodeFull).
  static String _dec(String s) {
    final src = utf8.encode(s);
    final out = <int>[];
    int hex(int c) {
      if (c >= 48 && c <= 57) return c - 48;
      if (c >= 65 && c <= 70) return c - 55;
      if (c >= 97 && c <= 102) return c - 87;
      return -1;
    }

    for (var i = 0; i < src.length; i++) {
      if (src[i] == 0x25 && i + 2 < src.length + 0 && hex(src[i + 1]) >= 0 && hex(src[i + 2]) >= 0) {
        out.add(hex(src[i + 1]) * 16 + hex(src[i + 2]));
        i += 2;
      } else {
        out.add(src[i]);
      }
    }
    return utf8.decode(out, allowMalformed: true);
  }

  @override
  Future<List<StoreItem>> list(String path) async {
    final r = await _req('PROPFIND', path, headers: {'Depth': '1'});
    if (r.statusCode == 404) return [];
    if (r.statusCode != 207) throw _err(r.statusCode);
    final doc = XmlDocument.parse(utf8.decode(r.bodyBytes));
    final self = path.replaceAll(RegExp(r'/+$'), '');
    final out = <StoreItem>[];
    for (final resp in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'response')) {
      String? text(String n) {
        for (final e in resp.descendants.whereType<XmlElement>()) {
          if (e.name.local == n) return e.innerText.trim();
        }
        return null;
      }

      final href = text('href');
      if (href == null) continue;
      var hp = href;
      final sch = hp.indexOf('://');
      if (sch >= 0) {
        final sl = hp.indexOf('/', sch + 3);
        hp = sl < 0 ? '/' : hp.substring(sl);
      }
      final q = hp.indexOf('?');
      if (q >= 0) hp = hp.substring(0, q);
      var p = _dec(hp).replaceAll(RegExp(r'/+$'), '');
      if (p == self || p.isEmpty) continue;
      final isDir = resp.descendants
          .whereType<XmlElement>()
          .any((e) => e.name.local == 'collection');
      DateTime? m;
      try {
        final lm = text('getlastmodified');
        if (lm != null && lm.isNotEmpty) m = HttpDate.parse(lm).toLocal();
      } catch (_) {}
      out.add(StoreItem(p.split('/').last, p, isDir,
          int.tryParse(text('getcontentlength') ?? '') ?? 0, m));
    }
    return out;
  }

  @override
  Future<void> upload(String folder, File f, String name,
      {void Function(double)? onProgress}) async {
    final len = await f.length();
    final req = http.StreamedRequest('PUT', _uri(_join(folder, name)))
      ..headers.addAll(_h)
      ..contentLength = len;
    var sent = 0;
    f.openRead().listen((c) {
      sent += c.length;
      req.sink.add(c);
      if (len > 0) onProgress?.call(sent / len);
    }, onDone: req.sink.close, onError: (e) => req.sink.addError(e));
    final resp = await req.send();
    if (resp.statusCode >= 300) throw _err(resp.statusCode);
  }

  @override
  Future<File> fetch(String path, String name) async {
    final r = http.Request('GET', _uri(path))..headers.addAll(_h);
    final s = await http.Client().send(r);
    if (s.statusCode != 200) throw _err(s.statusCode);
    final dir = await getTemporaryDirectory();
    final d = Directory('${dir.path}/dl');
    await d.create(recursive: true);
    final f = File('${d.path}/$name');
    final sink = f.openWrite();
    await s.stream.pipe(sink);
    return f;
  }

  @override
  Future<void> delete(String path) async {
    final r = await _req('DELETE', path);
    if (r.statusCode >= 300) throw _err(r.statusCode);
  }

  @override
  Future<void> rename(String path, String newName) async {
    final dest = _uri(_join(_parent(path), safeName(newName))).toString();
    final r = await _req('MOVE', path, headers: {'Destination': dest, 'Overwrite': 'F'});
    if (r.statusCode >= 300) throw _err(r.statusCode);
  }

  @override
  Future<String?> publicLink(String path) async {
    final r = await _req('PROPPATCH', path,
        body: '<?xml version="1.0" encoding="utf-8"?>'
            '<propertyupdate xmlns="DAV:"><set><prop>'
            '<public_url xmlns="urn:yandex:disk:meta">true</public_url>'
            '</prop></set></propertyupdate>');
    if (r.statusCode >= 300) throw _err(r.statusCode);
    final g = await _req('PROPFIND', path,
        headers: {'Depth': '0'},
        body: '<?xml version="1.0" encoding="utf-8"?>'
            '<propfind xmlns="DAV:"><prop><public_url xmlns="urn:yandex:disk:meta"/></prop></propfind>');
    if (g.statusCode != 207) throw _err(g.statusCode);
    final doc = XmlDocument.parse(utf8.decode(g.bodyBytes));
    for (final e in doc.descendants.whereType<XmlElement>()) {
      if (e.name.local == 'public_url' && e.innerText.trim().startsWith('http')) {
        return e.innerText.trim();
      }
    }
    return null;
  }
}

// ───────────────────────── Выбор хранилища ─────────────────────────

Future<String> storeMode() async =>
    (await SharedPreferences.getInstance()).getString('store_mode') ?? 'local';

Future<void> setStoreMode(String m) async =>
    (await SharedPreferences.getInstance()).setString('store_mode', m);

/// Текущее хранилище: телефон либо Яндекс Диск (если выбран и выполнен вход).
Future<FileStore> currentStore() async {
  if (await storeMode() == 'yandex') {
    final d = await DavStore.load();
    if (d != null) return d;
  }
  return LocalStore.open();
}

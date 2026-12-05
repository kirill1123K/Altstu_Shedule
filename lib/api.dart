import 'dart:convert';
import 'package:html/parser.dart' as hp;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'parser.dart';
import 'widget_sync.dart';

const refreshEvery = Duration(minutes: 15);
const siteRoot = 'https://www.altstu.ru';
const scheduleIndexUrls = [
  'https://www.altstu.ru/main/schedule/',
  'https://www.altstu.ru/m/s/',
];
const _ua =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36';

class ParseFail implements Exception {
  final String html;
  final String groupName; // не пусто, если страница открылась, но пар в ней нет
  ParseFail(this.html, {this.groupName = ''});
}

class GroupsFail implements Exception {
  final String message;
  GroupsFail(this.message);
  @override
  String toString() => message;
}

class Cached {
  final DateTime ts;
  final String groupName;
  final List<Week> weeks;
  Cached(this.ts, this.groupName, this.weeks);
}

Future<String> fetchHtml(String url) async {
  final r = await http.get(Uri.parse(url), headers: {
    'User-Agent': _ua,
    'Accept': 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8',
    'Accept-Language': 'ru-RU,ru;q=0.9',
    'X-Requested-With': 'XMLHttpRequest',
  }).timeout(const Duration(seconds: 20));
  if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
  return utf8.decode(r.bodyBytes, allowMalformed: true);
}

String _nm(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

void _scanText(String text, Map<String, Group> out) {
  for (final m in RegExp('(\\d{6,})["\']?\\s*[:,]\\s*["\']([^"\'<>]{2,20})["\']').allMatches(text)) {
    final n = _nm(m[2]!);
    if (looksLikeGroup(n)) out.putIfAbsent(m[1]!, () => Group(m[1]!, n));
  }
  for (final m in RegExp('["\']([^"\'<>]{2,20})["\']\\s*[:,]\\s*["\']?(\\d{6,})["\']?').allMatches(text)) {
    final n = _nm(m[1]!);
    if (looksLikeGroup(n)) out.putIfAbsent(m[2]!, () => Group(m[2]!, n));
  }
}

void _walkJson(dynamic j, Map<String, Group> out) {
  if (j is List) {
    for (final e in j) {
      _walkJson(e, out);
    }
  } else if (j is Map) {
    String? id, name;
    j.forEach((k, v) {
      final s = v?.toString() ?? '';
      final m = RegExp(r'(?:^|/)(\d{6,})/?$').firstMatch(s);
      if (id == null && m != null) {
        id = m[1];
      } else if (v is String && looksLikeGroup(_nm(v))) {
        name ??= _nm(v);
      }
    });
    if (id != null && name != null) {
      out.putIfAbsent(id!, () => Group(id!, name!));
    } else {
      for (final v in j.values) {
        if (v is Map || v is List) _walkJson(v, out);
      }
    }
  }
}

void _ingest(String body, Uri from, Map<String, Group> out) {
  try {
    _walkJson(jsonDecode(body), out);
  } catch (_) {
    for (final g in parseGroupLinks(body, from).groups) {
      out.putIfAbsent(g.id, () => g);
    }
    _scanText(body, out);
  }
}

/// Автодополнение отдаёт ограниченное число результатов на запрос, поэтому перебираем
/// приставки вглубь: если ответ упёрся в предел, уточняем его ещё одним символом.
Future<void> _expandByPrefix(Uri e, String key, Map<String, Group> out) async {
  final alphabet = 'абвгдежзийклмнопрстуфхцчшщэюя0123456789-'.split('');
  var level = alphabet.toList();
  var cap = 0;
  var requests = 0;
  final sw = Stopwatch()..start();
  for (var depth = 0; depth < 4 && level.isNotEmpty; depth++) {
    final counts = <String, int>{};
    for (var i = 0; i < level.length; i += 8) {
      if (requests > 450 || sw.elapsed.inSeconds > 50) break;
      final batch = level.skip(i).take(8).toList();
      requests += batch.length;
      await Future.wait(batch.map((pfx) async {
        try {
          final u = e.replace(queryParameters: {...e.queryParameters, key: pfx});
          final tmp = <String, Group>{};
          _ingest(await fetchHtml(u.toString()), u, tmp);
          counts[pfx] = tmp.length;
          for (final g in tmp.values) {
            out.putIfAbsent(g.id, () => g);
          }
        } catch (_) {}
      }));
    }
    if (depth == 0) cap = counts.values.fold(0, (a, b) => a > b ? a : b);
    if (cap < 5) break;
    level = [
      for (final en in counts.entries)
        if (en.value >= cap) for (final c in alphabet) '${en.key}$c'
    ];
  }
}

Set<Uri> _endpoints(String text, Uri base) {
  final res = <Uri>{};
  final re = RegExp('["\'](/[A-Za-z0-9_\\-./]*(?:schedule|group|autocomplete|search|suggest|ajax|find|list)[A-Za-z0-9_\\-./?=&%]*)["\']');
  for (final m in re.allMatches(text)) {
    final p = m[1]!;
    if (RegExp(r'\.(js|css|png|jpe?g|gif|svg|ico|pdf)(\?|$)').hasMatch(p)) continue;
    res.add(base.resolve(p));
  }
  return res;
}

class Repo {
  static Future<Cached?> cached(Group g) => _cached('sch_${g.id}');

  static Future<Cached?> _cached(String key) async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final s = p.getString(key);
    if (s == null) return null;
    try {
      final j = jsonDecode(s);
      return Cached(DateTime.fromMillisecondsSinceEpoch(j['ts']), j['name'],
          (j['weeks'] as List).map((e) => Week.fromJson(e)).toList());
    } catch (_) {
      return null;
    }
  }

  static Future<void> _save(String key, ParsedPage page, DateTime now) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        key,
        jsonEncode({
          'ts': now.millisecondsSinceEpoch,
          'name': page.groupName,
          'weeks': page.weeks.map((e) => e.toJson()).toList()
        }));
  }

  /// Возможные адреса страницы группы (как у преподавателей: /main/schedule/teacher/<id>/).
  static List<String> groupUrls(String id) => [
        '$siteRoot/m/s/$id/',
        '$siteRoot/main/schedule/$id/',
        '$siteRoot/main/schedule/group/$id/',
      ];

  static Future<Cached> sync(Group g) async {
    final p0 = await SharedPreferences.getInstance();
    final urls = groupUrls(g.id);
    final first = p0.getInt('grp_url_j') ?? 0;
    final order = [first, ...List.generate(urls.length, (i) => i).where((i) => i != first)];
    ParsedPage? page;
    String lastHtml = '';
    String lastName = '';
    Object? netErr;
    for (final i in order) {
      try {
        final html = await fetchHtml(urls[i]);
        final pg = parseSchedulePage(html);
        if (pg.weeks.isNotEmpty) {
          page = pg;
          await p0.setInt('grp_url_j', i);
          break;
        }
        if (lastHtml.isEmpty || pg.groupName.isNotEmpty) {
          lastHtml = html;
          lastName = pg.groupName;
        }
      } catch (e) {
        netErr = e;
      }
    }
    if (page == null) {
      if (lastHtml.isEmpty && netErr != null) throw netErr;
      throw ParseFail(lastHtml, groupName: lastName);
    }
    final now = DateTime.now();
    await _save('sch_${g.id}', page, now);
    await pushWidget(page.groupName.isNotEmpty ? page.groupName : g.name, page.weeks);
    return Cached(now, page.groupName, page.weeks);
  }

  // ───── преподаватели ─────

  static Future<Cached?> cachedTeacher(String id) => _cached('tsch_$id');

  static Future<Cached> syncTeacher(String id, String name) async {
    final html = await fetchHtml('$siteRoot/main/schedule/teacher/$id/');
    final page = parseSchedulePage(html);
    final now = DateTime.now();
    final fixed = ParsedPage(name, page.weeks);
    await _save('tsch_$id', fixed, now);
    return Cached(now, name, page.weeks);
  }

  /// Список преподавателей на букву (страница сайта ?l=А): [(ФИО, id)].
  static Future<List<(String, String)>> teachersByLetter(String letter) async {
    final p = await SharedPreferences.getInstance();
    final key = 'tl_$letter';
    final ts = p.getInt('${key}_ts') ?? 0;
    final c = p.getString(key);
    if (c != null && DateTime.now().millisecondsSinceEpoch - ts < const Duration(days: 3).inMilliseconds) {
      return (jsonDecode(c) as List).map((e) => (e[0] as String, e[1] as String)).toList();
    }
    final html = await fetchHtml('$siteRoot/main/schedule/teacher/?l=${Uri.encodeQueryComponent(letter)}');
    final doc = hp.parse(html);
    final out = <(String, String)>[];
    for (final a in doc.querySelectorAll('a[href]')) {
      final m = RegExp(r'/main/schedule/teacher/(\d+)/?$').firstMatch(a.attributes['href'] ?? '');
      if (m != null) out.add((_nm(a.text), m[1]!));
    }
    if (out.isNotEmpty) {
      await p.setString(key, jsonEncode(out.map((e) => [e.$1, e.$2]).toList()));
      await p.setInt('${key}_ts', DateTime.now().millisecondsSinceEpoch);
    }
    return out;
  }

  // ───── группы (по буквам, как список преподавателей) ─────

  static final _grpLink = RegExp(r'/schedule/(?:group/|groups/)?(\d{5,})/?$|/m/s/(\d{5,})/?$');

  /// Группы на букву: страница сайта ?l=И (так же, как у преподавателей).
  static Future<List<Group>> groupsByLetter(String letter) async {
    final p = await SharedPreferences.getInstance();
    final key = 'gl_$letter';
    final ts = p.getInt('${key}_ts') ?? 0;
    final c = p.getString(key);
    if (c != null && DateTime.now().millisecondsSinceEpoch - ts < const Duration(days: 3).inMilliseconds) {
      return (jsonDecode(c) as List).map((e) => Group(e[1] as String, e[0] as String)).toList();
    }
    final l = Uri.encodeQueryComponent(letter);
    final urls = [
      '$siteRoot/main/schedule/group/?l=$l',
      '$siteRoot/main/schedule/groups/?l=$l',
      '$siteRoot/main/schedule/?l=$l',
      '$siteRoot/m/s/?l=$l',
    ];
    final out = <String, Group>{};
    for (final u in urls) {
      try {
        final base = Uri.parse(u);
        final doc = hp.parse(await fetchHtml(u));
        for (final a in doc.querySelectorAll('a[href]')) {
          final path = base.resolve(a.attributes['href'] ?? '').path;
          if (path.contains('/teacher')) continue;
          final m = _grpLink.firstMatch(path);
          final name = _nm(a.text);
          if (m != null && looksLikeGroup(name)) {
            final id = m[1] ?? m[2]!;
            out.putIfAbsent(id, () => Group(id, name));
          }
        }
        if (out.isNotEmpty) break;
      } catch (_) {}
    }
    final res = out.values.toList()..sort((a, b) => a.name.compareTo(b.name));
    if (res.isNotEmpty) {
      await p.setString(key, jsonEncode(res.map((e) => [e.name, e.id]).toList()));
      await p.setInt('${key}_ts', DateTime.now().millisecondsSinceEpoch);
    }
    return res;
  }

  // ───── группы ─────

  /// Живой поиск: тот же запрос автодополнения, что отправляет форма на сайте.
  static Future<List<Group>> searchGroups(String text) async {
    final p = await SharedPreferences.getInstance();
    var ep = p.getString('grp_ep');
    if (ep == null) {
      try {
        await groups(force: true);
      } catch (_) {}
      ep = p.getString('grp_ep');
    }
    if (ep == null) return [];
    final i = ep.lastIndexOf('|');
    final base = Uri.parse(ep.substring(0, i));
    final key = ep.substring(i + 1);
    final u = base.replace(queryParameters: {...base.queryParameters, key: text});
    final out = <String, Group>{};
    _ingest(await fetchHtml(u.toString()), u, out);
    return out.values.toList();
  }

  static Future<List<Group>> groups({bool force = false}) async {
    final p = await SharedPreferences.getInstance();
    List<Group> cachedList = [];
    final c = p.getString('groups');
    if (c != null) {
      try {
        cachedList = (jsonDecode(c) as List).map((e) => Group.fromJson(e)).toList();
      } catch (_) {}
    }
    final age = DateTime.now().millisecondsSinceEpoch - (p.getInt('groups_ts') ?? 0);
    if (!force && cachedList.isNotEmpty && age < const Duration(days: 7).inMilliseconds) {
      return cachedList;
    }
    final err = <String>[];
    var found = await _discover(err);
    if (found.isEmpty) found = await _crawl(err);
    if (found.isNotEmpty) {
      found.sort((a, b) => a.name.compareTo(b.name));
      await p.setString('groups', jsonEncode(found.map((e) => e.toJson()).toList()));
      await p.setInt('groups_ts', DateTime.now().millisecondsSinceEpoch);
      return found;
    }
    if (cachedList.isNotEmpty) return cachedList;
    throw GroupsFail(err.isEmpty
        ? 'Сайт отдаёт список групп только через скрипт автодополнения'
        : err.first);
  }

  /// Список групп на сайте подгружается JavaScript-автодополнением, поэтому ищем его
  /// в самой странице, в её скриптах и в найденных адресах (JSON / HTML).
  static Future<List<Group>> _discover(List<String> errors) async {
    final found = <String, Group>{};
    final prefixEndpoints = <(Uri, String)>[];
    final sw = Stopwatch()..start();
    for (final u in scheduleIndexUrls) {
      String html;
      try {
        html = await fetchHtml(u);
      } catch (e) {
        errors.add('${Uri.parse(u).path}: $e');
        continue;
      }
      final base = Uri.parse(u);
      for (final g in parseGroupLinks(html, base).groups) {
        found.putIfAbsent(g.id, () => g);
      }
      _scanText(html, found);
      final doc = hp.parse(html);
      final endpoints = <Uri>{};
      final texts = <String>[];
      for (final s in doc.querySelectorAll('script')) {
        final src = s.attributes['src'];
        if (src == null) {
          texts.add(s.text);
        } else {
          try {
            final su = base.resolve(src);
            if (su.host == base.host && texts.length < 12) texts.add(await fetchHtml(su.toString()));
          } catch (_) {}
        }
      }
      for (final t in texts) {
        _scanText(t, found);
        endpoints.addAll(_endpoints(t, base));
      }
      endpoints.removeWhere((e) => e.path == base.path || e.host != base.host);
      for (final e in endpoints.take(12)) {
        if (sw.elapsed.inSeconds > 25) break;
        final variants = e.query.isNotEmpty
            ? [e]
            : [e, ...['term', 'q', 'query', 'name'].map((k) => e.replace(queryParameters: {k: 'а'}))];
        for (final v in variants) {
          try {
            final body = await fetchHtml(v.toString());
            final before = found.length;
            _ingest(body, v, found);
            if (found.length > before) {
              final key = ['term', 'q', 'query', 'name']
                  .where((k) => v.queryParameters.containsKey(k) && e.query.isEmpty)
                  .firstOrNull;
              if (key != null) {
                prefixEndpoints.add((e, key));
                (await SharedPreferences.getInstance()).setString('grp_ep', '$e|$key');
              }
              break;
            }
          } catch (_) {}
        }
      }
      if (prefixEndpoints.isNotEmpty) break;
    }
    for (final pe in prefixEndpoints) {
      await _expandByPrefix(pe.$1, pe.$2, found);
    }
    return found.values.toList();
  }

  static Future<List<Group>> _crawl(List<String> errors) async {
    final found = <String, Group>{};
    final seen = <String>{};
    var queue = scheduleIndexUrls.map(Uri.parse).toList();
    var total = 0;
    for (var depth = 0; depth < 3 && queue.isNotEmpty && total < 60; depth++) {
      final next = <Uri>[];
      final todo = queue.where((u) => seen.add(u.toString())).toList();
      for (var i = 0; i < todo.length && total < 60; i += 6) {
        final batch = todo.skip(i).take(6).toList();
        total += batch.length;
        final res = await Future.wait(batch.map((u) async {
          try {
            return parseGroupLinks(await fetchHtml(u.toString()), u);
          } catch (e) {
            errors.add('${u.host}${u.path}: $e');
            return null;
          }
        }));
        for (final r in res) {
          if (r == null) continue;
          for (final g in r.groups) {
            found.putIfAbsent(g.id, () => g);
          }
          next.addAll(r.pages);
        }
      }
      queue = next;
      if (found.length >= 30 && depth >= 1) break;
    }
    return found.values.toList();
  }

  /// Поиск группы по точному названию: повторяем отправку формы с сайта.
  static Future<Group?> findByName(String name) async {
    final q = name.trim();
    if (q.isEmpty) return null;
    final pageUrl = Uri.parse(scheduleIndexUrls.first);
    final doc = hp.parse(await fetchHtml(pageUrl.toString()));
    final client = http.Client();
    for (final f in doc.querySelectorAll('form')) {
      final inputs = f.querySelectorAll('input');
      final text = inputs.where((i) {
        final t = (i.attributes['type'] ?? 'text').toLowerCase();
        return (t == 'text' || t == 'search') && (i.attributes['name'] ?? '').isNotEmpty;
      }).toList();
      if (text.isEmpty) continue;
      final data = <String, String>{};
      for (final i in inputs) {
        final n = i.attributes['name'];
        if (n == null || n.isEmpty) continue;
        final t = (i.attributes['type'] ?? 'text').toLowerCase();
        if (t == 'hidden') data[n] = i.attributes['value'] ?? '';
      }
      data[text.first.attributes['name']!] = q;
      final action = pageUrl.resolve(f.attributes['action'] ?? '');
      final post = (f.attributes['method'] ?? 'get').toLowerCase() == 'post';
      try {
        http.Response r;
        final hdr = {'User-Agent': _ua, 'Referer': pageUrl.toString()};
        if (post) {
          r = await client.post(action, headers: hdr, body: data).timeout(const Duration(seconds: 20));
        } else {
          r = await client
              .get(action.replace(queryParameters: data), headers: hdr)
              .timeout(const Duration(seconds: 20));
        }
        for (var i = 0; i < 4 && r.statusCode >= 300 && r.statusCode < 400; i++) {
          final loc = r.headers['location'];
          if (loc == null) break;
          final nu = action.resolve(loc);
          final m = RegExp(r'/schedule/(\d{5,})').firstMatch(nu.path);
          if (m != null) return Group(m[1]!, q);
          r = await client.get(nu, headers: hdr).timeout(const Duration(seconds: 20));
        }
        final body = utf8.decode(r.bodyBytes, allowMalformed: true);
        final m = RegExp(r'/main/schedule/(\d{5,})/').firstMatch(body) ??
            RegExp(r'/m/s/(\d{5,})/').firstMatch(body);
        if (m != null) return Group(m[1]!, q);
      } catch (_) {}
    }
    return null;
  }
}

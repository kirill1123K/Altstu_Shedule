import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'parser.dart';
import 'widget_sync.dart';

const refreshEvery = Duration(minutes: 15);
const scheduleIndexUrls = [
  'https://www.altstu.ru/main/schedule/',
  'https://www.altstu.ru/m/s/',
];

class ParseFail implements Exception {
  final String html;
  ParseFail(this.html);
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
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
    'Accept': 'text/html,application/xhtml+xml',
    'Accept-Language': 'ru-RU,ru;q=0.9',
  }).timeout(const Duration(seconds: 20));
  if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
  return utf8.decode(r.bodyBytes, allowMalformed: true);
}

class Repo {
  static Future<Cached?> cached(Group g) async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final s = p.getString('sch_${g.id}');
    if (s == null) return null;
    try {
      final j = jsonDecode(s);
      return Cached(DateTime.fromMillisecondsSinceEpoch(j['ts']), j['name'],
          (j['weeks'] as List).map((e) => Week.fromJson(e)).toList());
    } catch (_) {
      return null;
    }
  }

  static Future<Cached> sync(Group g) async {
    final html = await fetchHtml(g.url);
    final page = parseSchedulePage(html);
    if (page.weeks.isEmpty) throw ParseFail(html);
    final now = DateTime.now();
    final p = await SharedPreferences.getInstance();
    await p.setString(
        'sch_${g.id}',
        jsonEncode({
          'ts': now.millisecondsSinceEpoch,
          'name': page.groupName,
          'weeks': page.weeks.map((e) => e.toJson()).toList()
        }));
    // обновляем нативный виджет рабочего стола
    await pushWidget(page.groupName.isNotEmpty ? page.groupName : g.name, page.weeks);
    return Cached(now, page.groupName, page.weeks);
  }

  /// Список групп. Сначала кэш (7 дней), потом обход сайта на 2-3 уровня вглубь.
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
    final found = await _crawl(err);
    if (found.isNotEmpty) {
      found.sort((a, b) => a.name.compareTo(b.name));
      await p.setString('groups', jsonEncode(found.map((e) => e.toJson()).toList()));
      await p.setInt('groups_ts', DateTime.now().millisecondsSinceEpoch);
      return found;
    }
    if (cachedList.isNotEmpty) return cachedList;
    throw GroupsFail(err.isEmpty
        ? 'На страницах расписания не найдено ни одной группы'
        : err.first);
  }

  static Future<List<Group>> _crawl(List<String> errors) async {
    final found = <String, Group>{};
    final seen = <String>{};
    var queue = scheduleIndexUrls.map(Uri.parse).toList();
    var total = 0;
    for (var depth = 0; depth < 3 && queue.isNotEmpty && total < 80; depth++) {
      final next = <Uri>[];
      final todo = queue.where((u) => seen.add(u.toString())).toList();
      for (var i = 0; i < todo.length && total < 80; i += 6) {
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
}

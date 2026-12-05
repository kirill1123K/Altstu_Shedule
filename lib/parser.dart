import 'package:html/dom.dart';
import 'package:html/parser.dart' as hp;

final _dateRe = RegExp(r'\d{2}\.\d{2}\.\d{4}');
final _weekRe = RegExp(
    r'(\d{2}\.\d{2}\.\d{4})\s*[-–—]\s*(\d{2}\.\d{2}\.\d{4})\s*(?:\(([^)]*)\))?');
final _dayRe = RegExp(
    r'^(\d{2}\.\d{2}\.\d{4})\s+([Пп]онедельник|[Вв]торник|[Сс]реда|[Чч]етверг|[Пп]ятница|[Сс]уббота|[Вв]оскресенье)\s*$');
final _timeRe = RegExp(r'^(\d{1,2}:\d{2})\s*[-–—]\s*(\d{1,2}:\d{2})');
final _examRe = RegExp(r'\((экз|д?зач)', caseSensitive: false);
final _teacherRe = RegExp(r'^(.+?\s[А-ЯЁ]\.\s?[А-ЯЁ]\.?)\s*(.*)$');

String _norm(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

DateTime parseDate(String s) {
  final p = s.split('.');
  return DateTime(int.parse(p[2]), int.parse(p[1]), int.parse(p[0]));
}

String fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

class Group {
  final String id, name;
  const Group(this.id, this.name);
  String get url => 'https://www.altstu.ru/m/s/$id/';
  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  factory Group.fromJson(Map j) => Group(j['id'], j['name']);
}

class Lesson {
  final String start, end, subject, room, teacher, position;
  final bool exam, once;
  const Lesson(this.start, this.end, this.subject,
      {this.room = '', this.teacher = '', this.position = '', this.exam = false, this.once = false});
  Map<String, dynamic> toJson() => {
        's': start, 'e': end, 'subj': subject, 'r': room,
        't': teacher, 'p': position, 'x': exam, 'o': once
      };
  factory Lesson.fromJson(Map j) => Lesson(j['s'], j['e'], j['subj'],
      room: j['r'], teacher: j['t'], position: j['p'], exam: j['x'], once: j['o']);
}

class Day {
  final String date, title;
  final List<Lesson> lessons;
  Day(this.date, this.title, [List<Lesson>? l]) : lessons = l ?? [];
  Map<String, dynamic> toJson() =>
      {'d': date, 'n': title, 'l': lessons.map((e) => e.toJson()).toList()};
  factory Day.fromJson(Map j) => Day(j['d'], j['n'],
      (j['l'] as List).map((e) => Lesson.fromJson(e)).toList());
}

class Week {
  final String range, label;
  final List<Day> days;
  Week(this.range, this.label, [List<Day>? d]) : days = d ?? [];
  DateTime get from {
    final m = _dateRe.firstMatch(range);
    if (m != null) return parseDate(m[0]!);
    return days.isNotEmpty ? parseDate(days.first.date) : DateTime(2000);
  }

  DateTime get to {
    final ms = _dateRe.allMatches(range).toList();
    if (ms.length > 1) return parseDate(ms[1][0]!);
    return days.isNotEmpty ? parseDate(days.last.date) : DateTime(2100);
  }

  Map<String, dynamic> toJson() =>
      {'r': range, 'l': label, 'd': days.map((e) => e.toJson()).toList()};
  factory Week.fromJson(Map j) =>
      Week(j['r'], j['l'], (j['d'] as List).map((e) => Day.fromJson(e)).toList());
}

class ParsedPage {
  final String groupName;
  final List<Week> weeks;
  ParsedPage(this.groupName, this.weeks);
}

class _B {
  final weeks = <Week>[];
  Week? w;
  Day? d;
  void week(Match m) {
    w = Week('${m[1]} - ${m[2]}', m[3] ?? '');
    weeks.add(w!);
    d = null;
  }

  void day(Match m) {
    if (w == null) {
      w = Week('', '');
      weeks.add(w!);
    }
    d = Day(m[1]!, '${m[1]} ${m[2]}');
    w!.days.add(d!);
  }

  void lesson(Lesson l) => d?.lessons.add(l);
  int get count => weeks.fold(0, (a, w) => a + w.days.fold(0, (b, d) => b + d.lessons.length));
}

(String, String) _splitTeacher(List<String> lines) {
  lines = lines.map(_norm).where((e) => e.isNotEmpty).toList();
  if (lines.isEmpty) return ('', '');
  if (lines.length > 1) return (lines.first, lines.skip(1).join(' '));
  final m = _teacherRe.firstMatch(lines.first);
  return m == null ? (lines.first, '') : (m[1]!, m[2]!);
}

List<String> _lines(Node n) {
  final out = <String>[];
  void rec(Node x) {
    if (x is Text) {
      final t = _norm(x.text);
      if (t.isNotEmpty) out.add(t);
    } else {
      for (final c in x.nodes) {
        rec(c);
      }
    }
  }

  rec(n);
  return out;
}

void _row(Element tr, _B b) {
  final cells = tr.children.where((c) => c.localName == 'td' || c.localName == 'th').toList();
  if (cells.isEmpty) return;
  final texts = cells.map((c) => _norm(c.text)).toList();
  final joined = texts.join(' ').trim();
  if (joined.isEmpty) return;
  final tm = _timeRe.firstMatch(texts.first);
  if (tm == null) {
    final dm = _dayRe.firstMatch(joined);
    if (dm != null) return b.day(dm);
    final wm = _weekRe.firstMatch(joined);
    if (wm != null && joined.length < 80) return b.week(wm);
    return;
  }
  if (cells.length < 2) return;
  final attrs = '${tr.className} ${tr.attributes['style'] ?? ''}'.toLowerCase();
  final subject = texts[1];
  final room = cells.length > 2 ? texts[2] : '';
  final (teacher, pos) = cells.length > 3 ? _splitTeacher(_lines(cells[3])) : ('', '');
  b.lesson(Lesson(tm[1]!, tm[2]!, subject,
      room: room,
      teacher: teacher,
      position: pos,
      exam: _examRe.hasMatch(subject) || attrs.contains('pink'),
      once: attrs.contains('green') || attrs.contains('success')));
}

void _fromText(String text, _B b) {
  final lines = text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final tm = _timeRe.firstMatch(l);
    if (tm == null) {
      final wm = _weekRe.firstMatch(l);
      if (wm != null && l.length < 80) {
        b.week(wm);
        continue;
      }
      final dm = _dayRe.firstMatch(l);
      if (dm != null) b.day(dm);
      continue;
    }
    var parts = l.substring(tm.end).trim().split('\t').map((e) => e.trim()).toList();
    if (parts.length < 2) parts = l.substring(tm.end).trim().split(RegExp(r'\s{2,}'));
    final subject = parts.isNotEmpty ? parts[0] : '';
    final room = parts.length > 1 ? parts[1] : '';
    var teacher = parts.length > 2 ? parts[2] : '';
    var pos = '';
    if (teacher.isNotEmpty && i + 1 < lines.length) {
      final nx = lines[i + 1];
      if (nx.length < 40 && !_timeRe.hasMatch(nx) && !_dayRe.hasMatch(nx) &&
          !_weekRe.hasMatch(nx) && !nx.contains('цвет')) {
        pos = nx;
      }
    }
    b.lesson(Lesson(tm[1]!, tm[2]!, subject,
        room: room, teacher: teacher, position: pos, exam: _examRe.hasMatch(subject)));
  }
}

// ───── мобильная версия сайта (/m/s/<id>/): h4 «Неделя N», .block-index с h2 «30.11.26 Понедельник»,
// ───── .list-group-item: «11:35-13:05 <strong>Предмет</strong> (пр.) - ауд. - Преподаватель - должность»

String _clean(String s) => s
    .replaceAll('\u00a0', ' ')
    .replaceAll('\u2009', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

final _teacherNameRe = RegExp(r'^[А-ЯЁ][А-Яа-яЁё\-]+\s+[А-ЯЁ]\.');
final _listDayRe = RegExp(r'(\d{2})\.(\d{2})\.(\d{2,4})');

String _kindWord(String type) {
  final t = type.toLowerCase().trim();
  if (t.isEmpty) return '';
  if (t.startsWith('л.р') || t.startsWith('лаб')) return 'лаб';
  if (t.startsWith('лек') || t.startsWith('л.') || t == 'л') return 'лек';
  if (t.startsWith('пр')) return 'пр';
  if (t.startsWith('экз')) return 'экз';
  if (t.startsWith('зач') || t.startsWith('д.з') || t.startsWith('дз') || t.startsWith('д/з')) return 'зач';
  if (t.startsWith('сем')) return 'сем';
  return t.split(',').first.replaceAll('.', '').trim();
}

Lesson? _listLesson(Element it) {
  final txt = _clean(it.text);
  final tm = _timeRe.firstMatch(txt);
  if (tm == null) return null;
  final subject = _clean(it.querySelector('strong')?.text ?? '');
  var rest = txt.substring(tm.end);
  if (subject.isNotEmpty) rest = rest.replaceFirst(subject, '');
  rest = rest.trim();
  var type = '';
  final tmatch = RegExp(r'^\(([^)]*)\)').firstMatch(rest);
  if (tmatch != null) {
    type = tmatch[1]!;
    rest = rest.substring(tmatch.end).trim();
  }
  var subgroup = '';
  var room = '';
  var teacher = '';
  for (final e in it.querySelectorAll('nobr')) {
    final n = _clean(e.text);
    if (n.isEmpty) continue;
    if (n.toLowerCase().startsWith('подгруппа')) {
      subgroup = n;
    } else if (teacher.isEmpty && _teacherNameRe.hasMatch(n)) {
      teacher = n;
    } else {
      room = room.isEmpty ? n : '$room, $n';
    }
  }
  var position = '';
  if (teacher.isNotEmpty) {
    final i = rest.indexOf(teacher);
    if (i >= 0) {
      position = rest.substring(i + teacher.length).replaceFirst(RegExp(r'^\s*-\s*'), '').trim();
    }
  }
  final kw = _kindWord(type);
  final full = kw.isEmpty
      ? subject
      : '$subject ($kw${subgroup.isNotEmpty ? ', $subgroup' : ''})';
  final cls = it.classes;
  return Lesson(tm[1]!, tm[2]!, full,
      room: room,
      teacher: teacher,
      position: position,
      exam: _examRe.hasMatch(full) || cls.any((c) => c.contains('pink')),
      once: cls.contains('once') || cls.any((c) => c.contains('green')));
}

List<Week> _parseListFormat(Element body) {
  final weeks = <Week>[];
  var label = '';
  var days = <Day>[];

  void flush() {
    if (days.isNotEmpty) {
      final d0 = parseDate(days.first.date);
      final mon = DateTime(d0.year, d0.month, d0.day - (d0.weekday - 1));
      final sun = DateTime(mon.year, mon.month, mon.day + 6);
      weeks.add(Week('${fmtDate(mon)} - ${fmtDate(sun)}', label, days));
    }
    days = <Day>[];
  }

  for (final e in body.querySelectorAll('h4, .block-index')) {
    if (e.localName == 'h4') {
      flush();
      label = _clean(e.text);
      continue;
    }
    final h2 = e.querySelector('h2');
    final m = h2 == null ? null : _listDayRe.firstMatch(_clean(h2.text));
    if (m == null) continue;
    var y = int.parse(m[3]!);
    if (y < 100) y += 2000;
    final date = '${m[1]}.${m[2]}.$y';
    final wd = _clean(h2!.text).replaceFirst(m[0]!, '').trim();
    final day = Day(date, '$date $wd');
    for (final it in e.querySelectorAll('.list-group-item')) {
      final l = _listLesson(it);
      if (l != null) day.lessons.add(l);
    }
    if (day.lessons.isNotEmpty) days.add(day);
  }
  flush();
  return weeks;
}

ParsedPage parseSchedulePage(String html) {
  final doc = hp.parse(html);
  doc.querySelectorAll('script,style,noscript').forEach((e) => e.remove());
  final body = doc.body ?? doc.documentElement!;
  final gm = RegExp(r'Группа:?\s*([^\s]+)').firstMatch(body.text);
  final listWeeks = _parseListFormat(body);
  if (listWeeks.isNotEmpty) return ParsedPage(gm?[1] ?? '', listWeeks);
  final b = _B();

  void walk(Node n) {
    if (n is Element) {
      final hasRows = n.localName == 'tr' ? n.querySelector('tr') != null : n.querySelector('tr') != null;
      if (n.localName == 'tr' && !hasRows) return _row(n, b);
      if (n.localName != 'tr' && !hasRows) {
        final t = _norm(n.text);
        final wm = _weekRe.firstMatch(t);
        if (wm != null && t.length < 80 && !_timeRe.hasMatch(t)) return b.week(wm);
      }
    }
    for (final c in n.nodes.toList()) {
      walk(c);
    }
  }

  walk(body);
  if (b.count == 0) {
    final t = _B();
    _fromText(body.text, t);
    if (t.count > 0) return ParsedPage(gm?[1] ?? '', t.weeks);
  }
  for (final w in b.weeks) {
    w.days.removeWhere((d) => d.lessons.isEmpty);
  }
  b.weeks.removeWhere((w) => w.days.isEmpty);
  return ParsedPage(gm?[1] ?? '', b.weeks);
}

bool looksLikeGroup(String t) =>
    t.length <= 18 &&
    RegExp(r'\d').hasMatch(t) &&
    RegExp(r'[А-Яа-яЁёA-Za-z]').hasMatch(t) &&
    t.split(' ').length <= 2;

class GroupLinks {
  final List<Group> groups;
  final List<Uri> pages;
  GroupLinks(this.groups, this.pages);
}

/// Ищет группы (ссылки и <option>) и ссылки на вложенные страницы со списками.
GroupLinks parseGroupLinks(String html, Uri base) {
  final doc = hp.parse(html);
  final idRe = RegExp(r'/schedule/(\d{5,})|/m/s/(\d{5,})');
  final groups = <String, Group>{};
  final pages = <String, Uri>{};

  for (final a in doc.querySelectorAll('a[href]')) {
    final href = (a.attributes['href'] ?? '').trim();
    if (href.isEmpty || href.startsWith('#') || href.startsWith('mailto:') ||
        href.startsWith('javascript:')) {
      continue;
    }
    final t = _norm(a.text);
    Uri u;
    try {
      u = base.resolve(href).removeFragment();
    } catch (_) {
      continue;
    }
    if (u.host != base.host) continue;
    final m = idRe.firstMatch(u.path);
    if (m != null && looksLikeGroup(t)) {
      final id = m[1] ?? m[2]!;
      groups.putIfAbsent(id, () => Group(id, t));
      continue;
    }
    final low = u.path.toLowerCase();
    if (RegExp(r'\.(pdf|docx?|xlsx?|zip|rar|jpe?g|png)$').hasMatch(low)) continue;
    if (low.contains('/schedule') || low.contains('/m/s')) {
      pages[u.toString()] = u;
    }
  }

  for (final o in doc.querySelectorAll('option[value]')) {
    final v = (o.attributes['value'] ?? '').trim();
    final t = _norm(o.text);
    final m = RegExp(r'(\d{5,})').firstMatch(v);
    if (m != null && looksLikeGroup(t)) groups.putIfAbsent(m[1]!, () => Group(m[1]!, t));
  }

  return GroupLinks(groups.values.toList(), pages.values.toList());
}

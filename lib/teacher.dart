import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'parser.dart';
import 'schedule_page.dart';
import 'theme.dart';

/// Разбирает «Иванов И.И.» или «Иванов Иван Иванович» на (фамилия, инициалы).
(String, String) _split(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  final m = RegExp(r'^(\S+)\s*(.*)$').firstMatch(t);
  if (m == null) return (t.toLowerCase().replaceAll('ё', 'е'), '');
  final words = m[2]!
      .split(RegExp(r'[\s.]+'))
      .map((e) => e.replaceAll(RegExp(r'[^А-Яа-яЁёA-Za-z]'), ''))
      .where((e) => e.isNotEmpty)
      .toList();
  final ini = words.length == 1 && words[0].length <= 3
      ? words[0].toUpperCase()
      : words.map((e) => e[0]).join().toUpperCase();
  return (m[1]!.toLowerCase().replaceAll('ё', 'е'), ini);
}

/// Находит преподавателей на сайте по «Фамилия И.О.» или по полному ФИО.
Future<List<(String, String)>> findTeachers(String raw) async {
  final (sur, ini) = _split(raw);
  if (sur.isEmpty) return [];
  final all = await Repo.teachersByLetter(sur[0].toUpperCase());
  final bySur = all.where((e) => _split(e.$1).$1 == sur).toList();
  final src = bySur.isNotEmpty ? bySur : all.where((e) => _split(e.$1).$1.startsWith(sur)).toList();
  if (ini.isEmpty) return src;
  final exact = src.where((e) {
    final i = _split(e.$1).$2;
    return i.startsWith(ini) || ini.startsWith(i);
  }).toList();
  return exact.isNotEmpty ? exact : src;
}

/// Нажатие на преподавателя в карточке пары.
Future<void> openTeacher(BuildContext context, String raw) async {
  final names = raw.split(RegExp(r'[,;]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  if (names.isEmpty) return;
  String? n = names.first;
  if (names.length > 1) {
    n = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Преподаватели', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
          for (final x in names)
            ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(x),
                onTap: () => Navigator.pop(c, x)),
        ]),
      ),
    );
  }
  if (n == null || !context.mounted) return;
  Navigator.push(context, MaterialPageRoute(builder: (_) => TeacherSchedulePage(name: n!)));
}

/// Расписание преподавателя: ищем его на сайте, показываем и обновляем раз в 15 минут.
class TeacherSchedulePage extends StatefulWidget {
  final String name;
  final String? id;
  const TeacherSchedulePage({super.key, required this.name, this.id});
  @override
  State<TeacherSchedulePage> createState() => _TeacherSchedulePageState();
}

class _TeacherSchedulePageState extends State<TeacherSchedulePage> {
  String? id;
  String title = '';
  Cached? data;
  String? error;
  bool loading = true;
  List<(String, String)> variants = [];
  Timer? timer;

  @override
  void initState() {
    super.initState();
    title = widget.name;
    start();
    timer = Timer.periodic(refreshEvery, (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> start() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (widget.id != null) {
        id = widget.id;
      } else {
        final r = await findTeachers(widget.name);
        if (r.isEmpty) {
          setState(() {
            error = 'Преподаватель «${widget.name}» не найден на сайте';
            loading = false;
          });
          return;
        }
        if (r.length > 1) {
          setState(() {
            variants = r;
            loading = false;
          });
          return;
        }
        id = r.first.$2;
        title = r.first.$1;
      }
      final c = await Repo.cachedTeacher(id!);
      if (c != null && mounted) setState(() => data = c);
      await refresh();
    } catch (_) {
      if (mounted) {
        setState(() {
          error = 'Нет связи с сайтом';
          loading = false;
        });
      }
    }
  }

  Future<void> pickVariant((String, String) v) async {
    id = v.$2;
    title = v.$1;
    variants = [];
    await start2();
  }

  Future<void> start2() async {
    setState(() => loading = true);
    final c = await Repo.cachedTeacher(id!);
    if (c != null && mounted) setState(() => data = c);
    await refresh();
  }

  Future<void> refresh() async {
    if (id == null) return;
    try {
      final c = await Repo.syncTeacher(id!, title);
      if (mounted) {
        setState(() {
          data = c;
          error = null;
        });
      }
    } catch (_) {
      if (mounted && data == null) setState(() => error = 'Нет связи с сайтом');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget body;
    if (variants.isNotEmpty) {
      body = ListView(padding: const EdgeInsets.all(16), children: [
        const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text('Найдено несколько преподавателей, выберите:',
                style: TextStyle(fontWeight: FontWeight.w700))),
        for (final v in variants)
          Card(
              child: ListTile(
                  leading: const Icon(Icons.person_search_outlined),
                  title: Text(v.$1),
                  onTap: () => pickVariant(v))),
      ]);
    } else if (error != null && data == null) {
      body = Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(error!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(onPressed: start, child: const Text('Повторить')),
              ])));
    } else if (data == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (data!.weeks.isEmpty) {
      body = Center(
          child: Text('Занятий в расписании не найдено', style: TextStyle(color: cs.onSurfaceVariant)));
    } else {
      body = WeeksView(weeks: data!.weeks, teacherMode: true);
    }
    return Scaffold(
      body: Column(children: [
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? [const Color(0xFF7C2D12), const Color(0xFF9D174D)]
                    : [const Color(0xFFFF7A45), const Color(0xFFE63E8C)]),
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(30)),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 8, 16),
              child: Row(children: [
                IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Расписание преподавателя',
                        style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                    if (data != null)
                      Text(
                          'Обновлено в ${data!.ts.hour.toString().padLeft(2, '0')}:${data!.ts.minute.toString().padLeft(2, '0')} · авто раз в 15 мин',
                          style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ]),
                ),
                IconButton(
                    onPressed: refresh,
                    icon: loading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                        : const Icon(Icons.refresh_rounded, color: Colors.white)),
              ]),
            ),
          ),
        ),
        Expanded(child: body),
      ]),
    );
  }
}

/// Поиск преподавателя по фамилии (вкладка «Меню»).
class TeacherSearchPage extends StatefulWidget {
  const TeacherSearchPage({super.key});
  @override
  State<TeacherSearchPage> createState() => _TeacherSearchPageState();
}

class _TeacherSearchPageState extends State<TeacherSearchPage> {
  final ctl = TextEditingController();
  List<(String, String)> res = [];
  bool loading = false;
  String? msg;

  Future<void> search() async {
    final q = ctl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      loading = true;
      msg = null;
    });
    try {
      final r = await findTeachers(q);
      setState(() {
        res = r;
        if (r.isEmpty) msg = 'Никого не найдено';
      });
    } catch (_) {
      setState(() => msg = 'Нет связи с сайтом');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Преподаватели', style: TextStyle(fontWeight: FontWeight.w800))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Container(
            decoration: BoxDecoration(
                color: surface(context),
                borderRadius: BorderRadius.circular(18),
                boxShadow: softShadow(context)),
            child: TextField(
              controller: ctl,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => search(),
              decoration: InputDecoration(
                hintText: 'Фамилия преподавателя',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(onPressed: search, icon: const Icon(Icons.arrow_forward_rounded)),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
        ),
        if (loading) const LinearProgressIndicator(minHeight: 3),
        if (msg != null) Padding(padding: const EdgeInsets.all(16), child: Text(msg!)),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            for (final v in res)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: surface(context),
                  borderRadius: BorderRadius.circular(16),
                  child: ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    leading: const Icon(Icons.person_outline),
                    title: Text(v.$1, style: const TextStyle(fontWeight: FontWeight.w700)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => TeacherSchedulePage(name: v.$1, id: v.$2))),
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

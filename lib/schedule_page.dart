import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api.dart';
import 'files_page.dart';
import 'parser.dart';
import 'plan.dart';
import 'theme.dart';
import 'site_picker.dart';
import 'store.dart';
import 'teacher.dart';

// ───────────────────────── Выбор группы ─────────────────────────

String _nq(String s) {
  const map = {
    'a': 'а', 'b': 'в', 'c': 'с', 'e': 'е', 'h': 'н', 'k': 'к',
    'm': 'м', 'o': 'о', 'p': 'р', 't': 'т', 'x': 'х', 'y': 'у'
  };
  final r = s.toLowerCase().replaceAll('ё', 'е').split('').map((c) => map[c] ?? c).join();
  return r.replaceAll(RegExp(r'[^0-9а-я]'), '');
}

class GroupPicker extends StatefulWidget {
  const GroupPicker({super.key});
  @override
  State<GroupPicker> createState() => _GroupPickerState();
}

class _GroupPickerState extends State<GroupPicker> {
  List<Group> all = [];
  bool loading = true;
  String? error;
  String q = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool force = false}) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final g = await Repo.groups(force: force);
      if (mounted) setState(() => all = g);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  final _letters = <String>{};

  /// Как у преподавателей: по первой букве запроса подгружаем список групп с сайта.
  Timer? _deb;

  void _merge(List<Group> r) {
    final m = {for (final g in all) g.id: g};
    for (final g in r) {
      m[g.id] = g;
    }
    setState(() {
      error = null;
      all = m.values.toList()..sort((a, b) => a.name.compareTo(b.name));
    });
  }

  @override
  void dispose() {
    _deb?.cancel();
    super.dispose();
  }

  Future<void> onQuery(String v) async {
    setState(() => q = v);
    _deb?.cancel();
    if (v.trim().length >= 2) {
      _deb = Timer(const Duration(milliseconds: 450), () async {
        try {
          final r = await Repo.searchGroups(v.trim());
          if (mounted && r.isNotEmpty) _merge(r);
        } catch (_) {}
      });
    }
    final nq = _nq(v);
    if (nq.isEmpty || !RegExp(r'^[а-я]').hasMatch(nq)) return;
    final letter = nq[0].toUpperCase();
    if (!_letters.add(letter)) return;
    setState(() => loading = true);
    try {
      final r = await Repo.groupsByLetter(letter);
      if (mounted && r.isNotEmpty) {
        final m = {for (final g in all) g.id: g};
        for (final g in r) {
          m[g.id] = g;
        }
        setState(() {
          error = null;
          all = m.values.toList()..sort((a, b) => a.name.compareTo(b.name));
        });
      } else {
        _letters.remove(letter);
      }
    } catch (_) {
      _letters.remove(letter);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> pickOnSite() async {
    final g = await Navigator.push<Group>(
        context, MaterialPageRoute(builder: (_) => const SitePickerPage()));
    if (g != null && mounted) Navigator.pop(context, g);
  }

  bool finding = false;
  Future<void> findOnSite() async {
    setState(() => finding = true);
    Group? g;
    try {
      g = await Repo.findByName(q);
    } catch (_) {}
    if (!mounted) return;
    setState(() => finding = false);
    if (g != null) {
      Navigator.pop(context, g);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Группа не найдена. Нажмите «Выбрать на сайте altstu.ru»')));
    }
  }

  /// Если введена ссылка или номер (6+ цифр) - можно выбрать напрямую.
  Group? get direct {
    final m = RegExp(r'(\d{6,})').firstMatch(q);
    return m == null ? null : Group(m[1]!, 'Группа ${m[1]}');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final nq = _nq(q);
    final list = nq.isEmpty ? all : all.where((g) => _nq(g.name).contains(nq)).toList();
    final d = direct;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Выбор группы', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
              tooltip: 'Обновить список',
              onPressed: loading ? null : () => load(force: true),
              icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Container(
            decoration: BoxDecoration(
                color: surface(context),
                borderRadius: BorderRadius.circular(18),
                boxShadow: softShadow(context)),
            child: TextField(
              autofocus: true,
              onChanged: onQuery,
              decoration: InputDecoration(
                hintText: 'Название группы, например ИБ-61',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: q.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => q = '')),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
                onPressed: pickOnSite,
                icon: const Icon(Icons.travel_explore_rounded),
                label: const Text('Выбрать на сайте altstu.ru')),
          ),
        ),
        if (q.trim().length >= 3 && d == null && list.isEmpty && !loading)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                  onPressed: finding ? null : findOnSite,
                  icon: finding
                      ? const SizedBox(
                          width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.search_rounded),
                  label: Text('Найти «${q.trim()}» на сайте')),
            ),
          ),
        if (d != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: FilledButton.tonalIcon(
                onPressed: () => Navigator.pop(context, d),
                icon: const Icon(Icons.link),
                label: Text('Открыть по номеру ${d.id}')),
          ),
        if (loading) const LinearProgressIndicator(minHeight: 3),
        if (error != null)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: cs.errorContainer, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Icon(Icons.wifi_off, color: cs.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                  child: Text(
                      'Список групп не удалось получить автоматически.\nНажмите «Выбрать на сайте altstu.ru» — группа выберется на самом сайте.',
                      style: TextStyle(color: cs.onErrorContainer, fontSize: 13))),
            ]),
          ),
        Expanded(
          child: list.isEmpty && !loading
              ? Center(
                  child: Text(all.isEmpty ? '' : 'Ничего не найдено',
                      style: TextStyle(color: cs.onSurfaceVariant)))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: list.length,
                  itemBuilder: (c, i) {
                    final g = list[i];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: surface(context),
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => Navigator.pop(context, g),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(children: [
                              CircleAvatar(
                                  radius: 18,
                                  backgroundColor: cs.primary.withOpacity(0.14),
                                  child: Icon(Icons.groups_rounded, size: 20, color: cs.primary)),
                              const SizedBox(width: 14),
                              Expanded(
                                  child: Text(g.name,
                                      style: const TextStyle(
                                          fontSize: 16, fontWeight: FontWeight.w700))),
                              Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
                            ]),
                          ),
                        ),
                      ),
                    );
                  }),
        ),
      ]),
    );
  }
}

// ───────────────────────── Расписание ─────────────────────────

class SchedulePage extends StatefulWidget {
  final Group group;
  final VoidCallback onChange;
  final void Function(List<String>) onSubjects;
  final void Function(List<Week>)? onWeeks;
  const SchedulePage(
      {super.key,
      required this.group,
      required this.onChange,
      required this.onSubjects,
      this.onWeeks});
  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> with WidgetsBindingObserver {
  Cached? data;
  String? error;
  String? failedHtml;
  bool loading = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Repo.cached(widget.group).then((c) {
      if (mounted && c != null) {
        setState(() => data = c);
        widget.onSubjects(subjectsOf(c.weeks));
        widget.onWeeks?.call(c.weeks);
      }
    });
    refresh();
    timer = Timer.periodic(refreshEvery, (_) => refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed &&
        (data == null || DateTime.now().difference(data!.ts) >= refreshEvery)) {
      refresh();
    }
  }

  Future<void> refresh() async {
    if (loading) return;
    setState(() => loading = true);
    try {
      final c = await Repo.sync(widget.group);
      if (!mounted) return;
      setState(() {
        data = c;
        error = null;
        failedHtml = null;
      });
      widget.onSubjects(subjectsOf(c.weeks));
      widget.onWeeks?.call(c.weeks);
    } on ParseFail catch (e) {
      if (mounted) {
        setState(() {
          error = e.groupName.isNotEmpty
              ? 'Для группы ${e.groupName} на сайте сейчас нет пар (№ ${widget.group.id}). Выберите другую группу.'
              : 'Не удалось распознать страницу группы «${widget.group.name}» (№ ${widget.group.id}). Нажмите «Сменить группу» и выберите её кнопкой «Выбрать на сайте».';
          failedHtml = e.html;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Нет связи с сайтом');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final d = data;
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final title = (d != null && d.groupName.isNotEmpty) ? d.groupName : widget.group.name;
    return Column(children: [
      Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? [const Color(0xFF22346B), const Color(0xFF3B2A78)]
                : [const Color(0xFF3D6DF2), const Color(0xFF7A5AF8)],
          ),
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(30)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 18),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(todayLine(),
                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
                  if (planSummary(DateTime.now()).isNotEmpty)
                    Text(planSummary(DateTime.now()),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  const SizedBox(height: 2),
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 2),
                  Text(
                      d == null ? 'Загрузка…' : 'Обновлено в ${hm(d.ts)} · авто раз в 15 мин',
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ]),
              ),
              IconButton(
                  tooltip: 'Сменить группу',
                  onPressed: widget.onChange,
                  icon: const Icon(Icons.swap_horiz_rounded, color: Colors.white)),
              IconButton(
                  tooltip: 'Обновить',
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
      if (error != null)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
              color: cs.errorContainer, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Icon(Icons.error_outline, color: cs.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(child: Text(error!, style: TextStyle(color: cs.onErrorContainer))),
            if (failedHtml != null)
              TextButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: failedHtml!));
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('HTML скопирован')));
                  },
                  child: const Text('HTML')),
            TextButton(onPressed: refresh, child: const Text('Повторить')),
          ]),
        ),
      Expanded(
          child: d == null
              ? Center(child: loading ? const CircularProgressIndicator() : const Text('Нет данных'))
              : WeeksView(weeks: d.weeks)),
    ]);
  }
}

DateTime _dt(String date, String hm) {
  final d = parseDate(date);
  final p = hm.split(':');
  return DateTime(d.year, d.month, d.day, int.parse(p[0]), int.parse(p[1]));
}

class WeeksView extends StatefulWidget {
  final List<Week> weeks;
  final bool teacherMode;
  const WeeksView({super.key, required this.weeks, this.teacherMode = false});
  @override
  State<WeeksView> createState() => _WeeksViewState();
}

class _WeeksViewState extends State<WeeksView> {
  Timer? t;
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  List<Week> get weeks => widget.weeks;

  int initial() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    for (var i = 0; i < weeks.length; i++) {
      if (!today.isBefore(weeks[i].from) && !today.isAfter(weeks[i].to)) return i;
    }
    for (var i = 0; i < weeks.length; i++) {
      if (!weeks[i].to.isBefore(today)) return i;
    }
    return weeks.length - 1;
  }

  String tabTitle(Week w) {
    final dm = RegExp(r'(\d{2}\.\d{2})\.\d{4}').allMatches(w.range).map((m) => m[1]).toList();
    final r = dm.length > 1 ? '${dm[0]}–${dm[1]}' : w.range;
    return w.label.isEmpty ? r : '$r · ${w.label}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DefaultTabController(
      key: ValueKey(weeks.length),
      length: weeks.length,
      initialIndex: initial(),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerColor: Colors.transparent,
            indicatorSize: TabBarIndicatorSize.tab,
            indicator: BoxDecoration(
                color: cs.primary, borderRadius: BorderRadius.circular(22)),
            labelColor: cs.onPrimary,
            unselectedLabelColor: cs.onSurfaceVariant,
            labelStyle: const TextStyle(fontWeight: FontWeight.w800),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            tabs: [for (final w in weeks) Tab(height: 38, text: tabTitle(w))],
          ),
        ),
        Expanded(
          child: TabBarView(children: [for (final w in weeks) _WeekList(week: w, teacherMode: widget.teacherMode)]),
        ),
      ]),
    );
  }
}

class _WeekList extends StatelessWidget {
  final Week week;
  final bool teacherMode;
  const _WeekList({required this.week, this.teacherMode = false});

  @override
  Widget build(BuildContext context) {
    final today = fmtDate(DateTime.now());
    final cs = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      for (final d in week.days) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: d.date == today ? cs.primary : cs.primary.withOpacity(0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(d.date.substring(0, 2),
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: d.date == today ? cs.onPrimary : cs.primary)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(d.title.substring(d.title.indexOf(' ') + 1),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            ),
            if (d.date == today)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                    color: cs.primary.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(12)),
                child: Text('сегодня',
                    style: TextStyle(
                        color: cs.primary, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
          ]),
        ),
        for (final l in d.lessons) _LessonCard(day: d, lesson: l, teacherMode: teacherMode),
      ],
    ]);
  }
}

class _LessonCard extends StatelessWidget {
  final Day day;
  final Lesson lesson;
  final bool teacherMode;
  const _LessonCard({required this.day, required this.lesson, this.teacherMode = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = lesson;
    final kind = kindOf(l);
    final color = kindColor(kind);
    final now = DateTime.now();
    final start = _dt(day.date, l.start);
    final end = _dt(day.date, l.end);
    final active = !now.isBefore(start) && now.isBefore(end);
    final progress =
        active ? now.difference(start).inSeconds / end.difference(start).inSeconds : 0.0;
    final past = now.isAfter(end);

    Widget info(IconData i, String t, {VoidCallback? onTap}) => Padding(
          padding: const EdgeInsets.only(top: 5),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Icon(i, size: 15, color: onTap != null ? cs.primary : cs.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(t,
                        style: TextStyle(
                            fontSize: 13,
                            color: onTap != null ? cs.primary : cs.onSurfaceVariant,
                            fontWeight: onTap != null ? FontWeight.w600 : FontWeight.w400),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis)),
                if (onTap != null) Icon(Icons.chevron_right, size: 16, color: cs.primary),
              ]),
            ),
          ),
        );

    return Opacity(
      opacity: past ? 0.55 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: surface(context),
          borderRadius: BorderRadius.circular(20),
          border: active ? Border.all(color: color, width: 2) : null,
          boxShadow: softShadow(context),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(width: 6, color: color),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 4, 14),
                child: SizedBox(
                  width: 46,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(l.start,
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(l.end, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  ]),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 4, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                            color: color.withOpacity(0.16),
                            borderRadius: BorderRadius.circular(8)),
                        child: Text(kindLabel(kind),
                            style: TextStyle(
                                color: color, fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                      if (active) ...[
                        const SizedBox(width: 8),
                        Text('идёт сейчас',
                            style: TextStyle(
                                color: color, fontSize: 11, fontWeight: FontWeight.w800)),
                      ],
                      if (l.once) ...[
                        const SizedBox(width: 8),
                        Text('разово',
                            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11)),
                      ],
                    ]),
                    const SizedBox(height: 6),
                    Text(l.subject,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    if (l.room.isNotEmpty) info(Icons.meeting_room_outlined, l.room),
                    if (l.teacher.isNotEmpty)
                      teacherMode
                          ? info(Icons.groups_rounded, l.teacher)
                          : info(Icons.person_outline,
                              l.position.isEmpty ? l.teacher : '${l.teacher} · ${l.position}',
                              onTap: () => openTeacher(context, l.teacher)),
                    if (active) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                            value: progress.clamp(0.0, 1.0),
                            minHeight: 5,
                            color: color,
                            backgroundColor: color.withOpacity(0.18)),
                      ),
                    ],
                  ]),
                ),
              ),
              IconButton(
                tooltip: 'Заметки и файлы предмета',
                icon: Icon(Icons.sticky_note_2_outlined, color: cs.primary),
                onPressed: () {
                  final n = cleanSubject(l.subject);
                  if (n.isNotEmpty) openSubjectFolder(context, n);
                },
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

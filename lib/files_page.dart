import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'notes.dart';
import 'store.dart';
import 'theme.dart';

String fmtSize(int b) {
  if (b < 1024) return '$b Б';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} КБ';
  if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} МБ';
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} ГБ';
}

IconData fileIcon(String name) {
  final e = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  if (['pdf'].contains(e)) return Icons.picture_as_pdf_rounded;
  if (['doc', 'docx', 'odt', 'rtf', 'txt'].contains(e)) return Icons.description_rounded;
  if (['xls', 'xlsx', 'csv'].contains(e)) return Icons.table_chart_rounded;
  if (['ppt', 'pptx'].contains(e)) return Icons.slideshow_rounded;
  if (['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic'].contains(e)) return Icons.image_rounded;
  if (['zip', 'rar', '7z'].contains(e)) return Icons.folder_zip_rounded;
  if (['mp4', 'mov', 'mkv'].contains(e)) return Icons.movie_rounded;
  return Icons.insert_drive_file_rounded;
}

void _snack(BuildContext c, String t) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));

String _dm(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Открывает страницу предмета: заметки и файлы (вызывается и с карточки пары).
Future<void> openSubjectFolder(BuildContext context, String subject) async {
  Navigator.push(context, MaterialPageRoute(builder: (_) => SubjectPage(subject: subject)));
}

// ───────────────────────── Вкладка «Файлы» ─────────────────────────

class FilesPage extends StatefulWidget {
  final ValueNotifier<List<String>> subjects;
  const FilesPage({super.key, required this.subjects});
  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  String mode = 'local';
  FileStore? store;
  bool ready = false;
  bool busy = false;
  String? error;
  final loginCtl = TextEditingController();
  final passCtl = TextEditingController();
  bool showPass = false;

  @override
  void initState() {
    super.initState();
    _init();
    widget.subjects.addListener(_syncFolders);
  }

  @override
  void dispose() {
    widget.subjects.removeListener(_syncFolders);
    super.dispose();
  }

  Future<void> _init() async {
    mode = await storeMode();
    store = await currentStore();
    if (mode == 'yandex' && !(store?.isRemote ?? false)) store = null;
    if (!mounted) return;
    setState(() => ready = true);
    _syncFolders();
  }

  Future<void> _setMode(String m) async {
    await setStoreMode(m);
    mode = m;
    store = m == 'local' ? await LocalStore.open() : await DavStore.load();
    if (mounted) setState(() => error = null);
    _syncFolders(force: true);
  }

  /// Создаёт папку под каждый предмет (если набор предметов изменился).
  Future<void> _syncFolders({bool force = false}) async {
    final s = store;
    final subj = widget.subjects.value;
    if (s == null || subj.isEmpty || busy) return;
    final p = await SharedPreferences.getInstance();
    final key = s.isRemote ? 'dav_subj_hash' : 'loc_subj_hash';
    final hash = subj.join('|');
    if (!force && p.getString(key) == hash) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await s.ensureFolders(subj);
      await p.setString(key, hash);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _login() async {
    final l = loginCtl.text.trim(), pw = passCtl.text;
    if (l.isEmpty || pw.isEmpty) {
      setState(() => error = 'Введите логин и пароль');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final d = DavStore(l, pw);
      await d.check();
      await d.save();
      await setStoreMode('yandex');
      mode = 'yandex';
      store = d;
      passCtl.clear();
      setState(() => busy = false);
      await _syncFolders(force: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString().contains('SocketException') || e.toString().contains('Timeout')
              ? 'Нет связи с Яндекс Диском'
              : e.toString();
          busy = false;
        });
      }
    }
  }

  Future<void> _logout() async {
    await DavStore.logout();
    if (mounted) setState(() => store = null);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final s = store;
    return Column(children: [
      Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? [const Color(0xFF14532D), const Color(0xFF0F766E)]
                : [const Color(0xFF16A34A), const Color(0xFF0EA5A4)],
          ),
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(30)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Файлы',
                        style: TextStyle(
                            color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                    Text(s == null ? 'Хранилище не подключено' : s.label,
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ]),
                ),
                if (s != null)
                  IconButton(
                      tooltip: 'Создать недостающие папки',
                      onPressed: busy ? null : () => _syncFolders(force: true),
                      icon: busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                          : const Icon(Icons.create_new_folder_rounded, color: Colors.white)),
                if (s != null && s.isRemote)
                  IconButton(
                      tooltip: 'Выйти из Яндекса',
                      onPressed: _logout,
                      icon: const Icon(Icons.logout_rounded, color: Colors.white)),
              ]),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                      backgroundColor: Colors.white24,
                      foregroundColor: Colors.white,
                      selectedBackgroundColor: Colors.white,
                      selectedForegroundColor: const Color(0xFF0F766E)),
                  segments: const [
                    ButtonSegment(
                        value: 'local', icon: Icon(Icons.smartphone_rounded), label: Text('Телефон')),
                    ButtonSegment(
                        value: 'yandex', icon: Icon(Icons.cloud_rounded), label: Text('Яндекс Диск')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (v) => _setMode(v.first),
                ),
              ),
            ]),
          ),
        ),
      ),
      if (error != null)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          padding: const EdgeInsets.all(12),
          decoration:
              BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            Icon(Icons.error_outline, color: cs.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(child: Text(error!, style: TextStyle(color: cs.onErrorContainer))),
          ]),
        ),
      Expanded(
        child: !ready
            ? const Center(child: CircularProgressIndicator())
            : s == null
                ? _loginCard(context)
                : ValueListenableBuilder<List<String>>(
                    valueListenable: widget.subjects,
                    builder: (c, subj, _) => subj.isEmpty
                        ? Center(
                            child: Text('Предметы появятся после загрузки расписания',
                                style: TextStyle(color: cs.onSurfaceVariant)))
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                            itemCount: subj.length,
                            itemBuilder: (c, i) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Material(
                                color: surface(context),
                                borderRadius: BorderRadius.circular(18),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () => openSubjectFolder(context, subj[i]),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Row(children: [
                                      Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                            color: const Color(0xFFFFB020).withOpacity(0.16),
                                            borderRadius: BorderRadius.circular(14)),
                                        child: const Icon(Icons.folder_rounded,
                                            color: Color(0xFFFFB020)),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                          child: Text(subj[i],
                                              style: const TextStyle(
                                                  fontSize: 16, fontWeight: FontWeight.w700))),
                                      Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
                                    ]),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
      ),
    ]);
  }

  Widget _loginCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.all(20), children: [
      Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
            color: surface(context),
            borderRadius: BorderRadius.circular(26),
            boxShadow: softShadow(context)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.cloud_rounded, size: 44, color: cs.primary),
          const SizedBox(height: 12),
          const Text('Вход в Яндекс Диск',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(
              'Войдите в аккаунт — приложение создаст папку «$rootFolderName» и внутри неё папку под каждый предмет.',
              style: TextStyle(color: cs.onSurfaceVariant, height: 1.35)),
          const SizedBox(height: 16),
          TextField(
            controller: loginCtl,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(
                labelText: 'Логин или почта Яндекса',
                prefixIcon: Icon(Icons.person_outline),
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: passCtl,
            obscureText: !showPass,
            autocorrect: false,
            decoration: InputDecoration(
                labelText: 'Пароль',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                    onPressed: () => setState(() => showPass = !showPass),
                    icon: Icon(showPass ? Icons.visibility_off : Icons.visibility)),
                border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
                onPressed: busy ? null : _login,
                icon: const Icon(Icons.login_rounded),
                label: const Text('Войти')),
          ),
          const SizedBox(height: 10),
          Text(
              'Если Яндекс не принимает обычный пароль (включена 2FA) — создайте «Пароль приложения» '
              'для «Файлы (WebDAV)» и введите его вместо пароля.',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12, height: 1.35)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
                onPressed: () => launchUrl(Uri.parse('https://id.yandex.ru/security/app-passwords'),
                    mode: LaunchMode.externalApplication),
                child: const Text('Создать пароль приложения')),
          ),
          if (busy)
            const Padding(
                padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(minHeight: 3)),
        ]),
      ),
    ]);
  }
}

// ───────────────────────── Страница предмета ─────────────────────────

class SubjectPage extends StatefulWidget {
  final String subject;
  const SubjectPage({super.key, required this.subject});
  @override
  State<SubjectPage> createState() => _SubjectPageState();
}

class _SubjectPageState extends State<SubjectPage> with SingleTickerProviderStateMixin {
  late final TabController tc;
  final filesKey = GlobalKey<_SubjectFilesState>();
  final notesKey = GlobalKey<_SubjectNotesState>();

  @override
  void initState() {
    super.initState();
    tc = TabController(length: 2, vsync: this)..addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.subject,
            maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        bottom: TabBar(controller: tc, tabs: const [
          Tab(icon: Icon(Icons.sticky_note_2_outlined), text: 'Заметки'),
          Tab(icon: Icon(Icons.folder_open_rounded), text: 'Файлы'),
        ]),
      ),
      floatingActionButton: tc.index == 0
          ? FloatingActionButton.extended(
              onPressed: () => notesKey.currentState?.edit(null),
              icon: const Icon(Icons.add_task_rounded),
              label: const Text('Заметка'))
          : FloatingActionButton.extended(
              onPressed: () => filesKey.currentState?.addFiles(),
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('Добавить файлы')),
      body: TabBarView(controller: tc, children: [
        _SubjectNotes(key: notesKey, subject: widget.subject),
        _SubjectFiles(key: filesKey, subject: widget.subject),
      ]),
    );
  }
}

// ───── Заметки ─────

class _SubjectNotes extends StatefulWidget {
  final String subject;
  const _SubjectNotes({super.key, required this.subject});
  @override
  State<_SubjectNotes> createState() => _SubjectNotesState();
}

class _SubjectNotesState extends State<_SubjectNotes> {
  List<Note> notes = [];
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    NotesStore.load(widget.subject).then((l) {
      if (mounted) setState(() {
        notes = l;
        loaded = true;
      });
    });
  }

  void _save() => NotesStore.save(widget.subject, notes);

  Future<void> edit(Note? n) async {
    final ctl = TextEditingController(text: n?.text ?? '');
    DateTime? due = n?.due;
    final res = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: Text(n == null ? 'Новая заметка' : 'Заметка'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: ctl,
              autofocus: true,
              minLines: 2,
              maxLines: 6,
              decoration: const InputDecoration(
                  hintText: 'Что нужно сделать?', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.event_rounded),
                  label: Text(due == null ? 'Срок сдачи' : _dm(due!)),
                  onPressed: () async {
                    final now = DateTime.now();
                    final d = await showDatePicker(
                        context: c,
                        initialDate: due ?? now,
                        firstDate: DateTime(now.year - 1),
                        lastDate: DateTime(now.year + 3));
                    if (d != null) setD(() => due = d);
                  },
                ),
              ),
              if (due != null)
                IconButton(
                    onPressed: () => setD(() => due = null), icon: const Icon(Icons.close_rounded)),
            ]),
          ]),
          actions: [
            if (n != null)
              TextButton(
                  onPressed: () {
                    notes.remove(n);
                    Navigator.pop(c, true);
                  },
                  child: const Text('Удалить')),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Отмена')),
            FilledButton(
                onPressed: () {
                  final t = ctl.text.trim();
                  if (t.isEmpty) return;
                  if (n == null) {
                    notes.add(Note(DateTime.now().microsecondsSinceEpoch.toString(), t, due: due));
                  } else {
                    n.text = t;
                    n.due = due;
                  }
                  Navigator.pop(c, true);
                },
                child: const Text('Сохранить')),
          ],
        ),
      ),
    );
    if (res == true) {
      _save();
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (!loaded) return const Center(child: CircularProgressIndicator());
    if (notes.isEmpty) {
      return Center(
          child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.sticky_note_2_outlined, size: 64, color: cs.outline),
          const SizedBox(height: 12),
          Text('Заметок пока нет.\nДобавьте задание и срок сдачи.',
              textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
        ]),
      ));
    }
    final today = DateTime.now();
    final t0 = DateTime(today.year, today.month, today.day);
    final sorted = [...notes]..sort((a, b) {
        if (a.done != b.done) return a.done ? 1 : -1;
        if (a.due == null && b.due == null) return 0;
        if (a.due == null) return 1;
        if (b.due == null) return -1;
        return a.due!.compareTo(b.due!);
      });
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      itemCount: sorted.length,
      itemBuilder: (c, i) {
        final n = sorted[i];
        String? label;
        Color col = cs.primary;
        if (n.due != null) {
          final dd = DateTime(n.due!.year, n.due!.month, n.due!.day).difference(t0).inDays;
          if (n.done) {
            label = _dm(n.due!);
            col = cs.outline;
          } else if (dd < 0) {
            label = 'просрочено · ${_dm(n.due!)}';
            col = const Color(0xFFFF5C7A);
          } else if (dd == 0) {
            label = 'сегодня';
            col = const Color(0xFFFF9F43);
          } else if (dd == 1) {
            label = 'завтра';
            col = const Color(0xFFFF9F43);
          } else {
            label = 'через $dd дн. · ${_dm(n.due!)}';
          }
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: surface(context),
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => edit(n),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 8, 14, 8),
                child: Row(children: [
                  Checkbox(
                      value: n.done,
                      onChanged: (v) {
                        setState(() => n.done = v ?? false);
                        _save();
                      }),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(n.text,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              decoration: n.done ? TextDecoration.lineThrough : null,
                              color: n.done ? cs.outline : null)),
                      if (label != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                                color: col.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(8)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.event_rounded, size: 13, color: col),
                              const SizedBox(width: 4),
                              Text(label,
                                  style: TextStyle(
                                      color: col, fontSize: 12, fontWeight: FontWeight.w800)),
                            ]),
                          ),
                        ),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ───── Файлы предмета ─────

class _SubjectFiles extends StatefulWidget {
  final String subject;
  const _SubjectFiles({super.key, required this.subject});
  @override
  State<_SubjectFiles> createState() => _SubjectFilesState();
}

class _SubjectFilesState extends State<_SubjectFiles> {
  FileStore? store;
  List<StoreItem> items = [];
  bool loading = true;
  String? error;
  String? uploading;
  double progress = 0;
  int queue = 0;

  String get path => store!.subjectPath(widget.subject);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      store ??= await currentStore();
      if (store!.isRemote == false && await storeMode() == 'yandex') {
        error = 'Войдите в Яндекс Диск на вкладке «Файлы» или переключитесь на «Телефон»';
        return;
      }
      await store!.mkdir(path);
      final l = await store!.list(path);
      l.sort((a, b) => (b.modified ?? DateTime(2000)).compareTo(a.modified ?? DateTime(2000)));
      if (mounted) setState(() => items = l);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> addFiles() async {
    if (store == null) return;
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res == null) return;
    final files = res.files.where((f) => f.path != null).toList();
    setState(() => queue = files.length);
    for (final f in files) {
      setState(() {
        uploading = f.name;
        progress = 0;
      });
      try {
        await store!.upload(path, File(f.path!), f.name, onProgress: (p) {
          if (mounted) setState(() => progress = p);
        });
      } catch (e) {
        if (mounted) _snack(context, '${f.name}: $e');
      }
      if (mounted) setState(() => queue--);
    }
    if (mounted) setState(() => uploading = null);
    await load();
  }

  Future<File?> _fetch(StoreItem it) async {
    try {
      _snack(context, store!.isRemote ? 'Скачиваю…' : 'Открываю…');
      return await store!.fetch(it.path, it.name);
    } catch (e) {
      if (mounted) _snack(context, e.toString());
      return null;
    }
  }

  Future<void> open(StoreItem it, {bool edit = false}) async {
    final f = await _fetch(it);
    if (f == null) return;
    final res = await OpenFilex.open(f.path);
    if (res.type != ResultType.done && mounted) {
      _snack(context, 'Не найдено приложение для открытия файла');
      return;
    }
    if (edit && store!.isRemote && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(minutes: 5),
        content: Text('Закончили править «${it.name}»?'),
        action: SnackBarAction(
            label: 'Сохранить на Диск',
            onPressed: () async {
              try {
                await store!.upload(path, f, it.name);
                if (mounted) {
                  _snack(context, 'Изменения сохранены');
                  load();
                }
              } catch (e) {
                if (mounted) _snack(context, e.toString());
              }
            }),
      ));
    }
  }

  Future<void> saveCopy(StoreItem it) async {
    final f = await _fetch(it);
    if (f == null) return;
    final out = await FilePicker.platform
        .saveFile(dialogTitle: 'Сохранить файл', fileName: it.name, bytes: await f.readAsBytes());
    if (out != null && mounted) _snack(context, 'Файл сохранён');
  }

  Future<void> shareFile(StoreItem it) async {
    final f = await _fetch(it);
    if (f == null) return;
    await Share.shareXFiles([XFile(f.path)], text: it.name);
  }

  Future<void> shareLink(StoreItem it) async {
    try {
      final link = await store!.publicLink(it.path);
      if (link == null) {
        if (mounted) _snack(context, 'Не удалось получить ссылку');
        return;
      }
      await Clipboard.setData(ClipboardData(text: link));
      if (mounted) _snack(context, 'Ссылка скопирована');
      await Share.share(link);
    } catch (e) {
      if (mounted) _snack(context, e.toString());
    }
  }

  Future<void> rename(StoreItem it) async {
    final ctl = TextEditingController(text: it.name);
    final n = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Переименовать'),
        content: TextField(
            controller: ctl, autofocus: true, decoration: const InputDecoration(border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: const Text('Готово')),
        ],
      ),
    );
    if (n == null || n.isEmpty || n == it.name) return;
    try {
      await store!.rename(it.path, n);
      await load();
    } catch (e) {
      if (mounted) _snack(context, e.toString());
    }
  }

  Future<void> remove(StoreItem it) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Удалить файл?'),
        content: Text('«${it.name}» будет удалён.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await store!.delete(it.path);
      await load();
    } catch (e) {
      if (mounted) _snack(context, e.toString());
    }
  }

  void actions(StoreItem it) {
    Widget tile(IconData i, String t, VoidCallback f) => ListTile(
        leading: Icon(i),
        title: Text(t),
        onTap: () {
          Navigator.pop(context);
          f();
        });
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(it.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          tile(Icons.visibility_rounded, 'Открыть / посмотреть', () => open(it)),
          tile(Icons.edit_rounded, 'Редактировать', () => open(it, edit: true)),
          if (store!.isRemote) tile(Icons.link_rounded, 'Поделиться ссылкой', () => shareLink(it)),
          tile(Icons.share_rounded, 'Поделиться файлом', () => shareFile(it)),
          tile(Icons.download_rounded, 'Скачать на телефон', () => saveCopy(it)),
          tile(Icons.drive_file_rename_outline_rounded, 'Переименовать', () => rename(it)),
          tile(Icons.delete_outline_rounded, 'Удалить', () => remove(it)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      if (store != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(children: [
            Icon(store!.isRemote ? Icons.cloud_rounded : Icons.smartphone_rounded,
                size: 15, color: cs.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(
                child: Text(store!.label,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))),
          ]),
        ),
      if (uploading != null)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          padding: const EdgeInsets.all(14),
          decoration:
              BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Загрузка: $uploading${queue > 1 ? ' (ещё ${queue - 1})' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cs.onPrimaryContainer, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: progress == 0 ? null : progress, minHeight: 5),
          ]),
        ),
      if (error != null)
        Padding(padding: const EdgeInsets.all(16), child: Text(error!, style: TextStyle(color: cs.error))),
      Expanded(
        child: RefreshIndicator(
          onRefresh: load,
          child: loading && items.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
                  ? ListView(children: [
                      const SizedBox(height: 90),
                      Icon(Icons.folder_open_rounded, size: 64, color: cs.outline),
                      const SizedBox(height: 12),
                      Center(
                          child: Text('Папка пуста — добавьте первые файлы',
                              style: TextStyle(color: cs.onSurfaceVariant))),
                    ])
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: items.length,
                      itemBuilder: (c, i) {
                        final it = items[i];
                        final m = it.modified;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Material(
                            color: surface(context),
                            borderRadius: BorderRadius.circular(16),
                            child: ListTile(
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              leading: CircleAvatar(
                                  backgroundColor: cs.primary.withOpacity(0.12),
                                  child: Icon(it.isDir ? Icons.folder_rounded : fileIcon(it.name),
                                      color: cs.primary)),
                              title: Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                              subtitle: Text([
                                if (!it.isDir) fmtSize(it.size),
                                if (m != null) _dm(m),
                              ].join(' · ')),
                              onTap: it.isDir ? null : () => actions(it),
                              trailing: it.isDir
                                  ? null
                                  : IconButton(
                                      icon: const Icon(Icons.more_vert_rounded),
                                      onPressed: () => actions(it)),
                            ),
                          ),
                        );
                      }),
        ),
      ),
    ]);
  }
}

import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'theme.dart';
import 'ya_login.dart';
import 'yadisk.dart';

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

/// Открывает папку предмета (вызывается и с карточки пары).
Future<void> openSubjectFolder(BuildContext context, String subject) async {
  final disk = await YaDisk.load();
  if (!context.mounted) return;
  if (disk == null) {
    _snack(context, 'Сначала подключите Яндекс Диск на вкладке «Файлы»');
    return;
  }
  Navigator.push(context,
      MaterialPageRoute(builder: (_) => SubjectFolderPage(subject: subject, disk: disk)));
}

class FilesPage extends StatefulWidget {
  final ValueNotifier<List<String>> subjects;
  const FilesPage({super.key, required this.subjects});
  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  YaDisk? disk;
  bool ready = false;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    YaDisk.load().then((d) {
      if (!mounted) return;
      setState(() {
        disk = d;
        ready = true;
      });
      _syncFolders();
    });
    widget.subjects.addListener(_syncFolders);
  }

  @override
  void dispose() {
    widget.subjects.removeListener(_syncFolders);
    super.dispose();
  }

  /// Создаёт на Диске папку под каждый предмет (только если набор предметов изменился).
  Future<void> _syncFolders({bool force = false}) async {
    final d = disk;
    final subj = widget.subjects.value;
    if (d == null || subj.isEmpty || busy) return;
    final p = await SharedPreferences.getInstance();
    final hash = subj.join('|');
    if (!force && p.getString('ya_subj_hash') == hash) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await d.ensureFolders(subj);
      await p.setString('ya_subj_hash', hash);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _connectWith(String token) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final d = await YaDisk.connect(token);
      if (!mounted) return;
      setState(() => disk = d);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
    await _syncFolders(force: true);
  }

  Future<String?> _askClientId({String initial = ''}) async {
    final ctl = TextEditingController(text: initial);
    final r = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('ID приложения Яндекса'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
                '1. Откройте oauth.yandex.ru → «Создать приложение».\n'
                '2. Платформа: «Веб-сервисы», Callback URI: $yaRedirect\n'
                '3. Доступ: cloud_api:disk.read и cloud_api:disk.write (или disk.app_folder).\n'
                '4. Скопируйте ClientID и вставьте сюда. Вводится один раз.',
                style: TextStyle(fontSize: 13, height: 1.35)),
            const SizedBox(height: 12),
            TextField(
              controller: ctl,
              autofocus: true,
              decoration: const InputDecoration(
                  hintText: 'ClientID', border: OutlineInputBorder()),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Сохранить')),
        ],
      ),
    );
    final id = (r ?? '').trim();
    if (id.isEmpty) return null;
    await setClientId(id);
    return id;
  }

  Future<void> _changeClientId() async {
    final cur = await getClientId();
    await _askClientId(initial: cur);
    if (mounted) setState(() {});
  }

  Future<void> _oauth() async {
    try {
      var id = await getClientId();
      if (id.isEmpty) {
        id = await _askClientId() ?? '';
        if (id.isEmpty) return;
      }
      if (!mounted) return;
      final t = await Navigator.push<String>(
          context, MaterialPageRoute(builder: (_) => YandexLoginPage(clientId: id)));
      if (t == null || t.isEmpty) return; // пользователь закрыл окно входа
      await _connectWith(t);
    } catch (e) {
      if (mounted) setState(() => error = 'Вход не удался: $e');
    }
  }

  Future<void> _pasteToken() async {
    final ctl = TextEditingController();
    final t = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('OAuth-токен Яндекс Диска'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'y0_…', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Подключить')),
        ],
      ),
    );
    if (t != null && t.trim().isNotEmpty) await _connectWith(t.trim());
  }

  Future<void> _logout() async {
    await YaDisk.logout();
    if (mounted) setState(() => disk = null);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final d = disk;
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
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 20),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Файлы',
                      style: TextStyle(
                          color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 2),
                  Text(
                      d == null
                          ? 'Яндекс Диск не подключён'
                          : 'Яндекс Диск · ${d.root == 'app:/' ? 'папка приложения' : d.root}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ]),
              ),
              if (d != null) ...[
                IconButton(
                    tooltip: 'Создать недостающие папки',
                    onPressed: busy ? null : () => _syncFolders(force: true),
                    icon: busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                        : const Icon(Icons.create_new_folder_rounded, color: Colors.white)),
                IconButton(
                    tooltip: 'Выйти',
                    onPressed: _logout,
                    icon: const Icon(Icons.logout_rounded, color: Colors.white)),
              ],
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
            : d == null
                ? _connectCard(context)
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
                                  onTap: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                          builder: (_) =>
                                              SubjectFolderPage(subject: subj[i], disk: d))),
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

  Widget _connectCard(BuildContext context) {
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
          const Text('Подключите Яндекс Диск',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Text(
              'Приложение создаст на Диске папку «$rootFolderName» и внутри неё отдельную папку под каждый предмет из расписания. Туда можно загружать свои файлы.',
              style: TextStyle(color: cs.onSurfaceVariant, height: 1.35)),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
                onPressed: busy ? null : _oauth,
                icon: const Icon(Icons.login_rounded),
                label: const Text('Войти через Яндекс')),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
                onPressed: busy ? null : _pasteToken,
                icon: const Icon(Icons.key_rounded),
                label: const Text('Вставить токен вручную')),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
                onPressed: busy ? null : _changeClientId,
                child: const Text('Указать / изменить ID приложения')),
          ),
          if (busy)
            const Padding(
                padding: EdgeInsets.only(top: 14), child: LinearProgressIndicator(minHeight: 3)),
        ]),
      ),
    ]);
  }
}

// ───────────────────────── Папка предмета ─────────────────────────

class SubjectFolderPage extends StatefulWidget {
  final String subject;
  final YaDisk disk;
  const SubjectFolderPage({super.key, required this.subject, required this.disk});
  @override
  State<SubjectFolderPage> createState() => _SubjectFolderPageState();
}

class _SubjectFolderPageState extends State<SubjectFolderPage> {
  List<DiskItem> items = [];
  bool loading = true;
  String? error;
  String? uploading; // имя загружаемого файла
  double progress = 0;
  int queue = 0;

  String get path => widget.disk.subjectPath(widget.subject);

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
      await widget.disk.mkdir(path);
      final l = await widget.disk.list(path);
      l.sort((a, b) => (b.modified ?? DateTime(2000)).compareTo(a.modified ?? DateTime(2000)));
      if (mounted) setState(() => items = l);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> addFiles() async {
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
        await widget.disk.upload(path, File(f.path!), f.name,
            onProgress: (p) {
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

  Future<void> open(DiskItem it) async {
    try {
      final href = await widget.disk.downloadLink(it.path);
      await launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) _snack(context, e.toString());
    }
  }

  Future<void> remove(DiskItem it) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Удалить файл?'),
        content: Text('«${it.name}» переместится в корзину Яндекс Диска.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Удалить')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.disk.delete(it.path);
      await load();
    } catch (e) {
      if (mounted) _snack(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.subject,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: uploading == null ? addFiles : null,
        icon: const Icon(Icons.upload_file_rounded),
        label: const Text('Добавить файлы'),
      ),
      body: Column(children: [
        if (uploading != null)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: cs.primaryContainer, borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Загрузка: $uploading${queue > 1 ? ' (ещё ${queue - 1})' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: cs.onPrimaryContainer, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: progress == 0 ? null : progress, minHeight: 5),
            ]),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(error!, style: TextStyle(color: cs.error)),
          ),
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
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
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
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16)),
                                leading: CircleAvatar(
                                    backgroundColor: cs.primary.withOpacity(0.12),
                                    child: Icon(it.isDir ? Icons.folder_rounded : fileIcon(it.name),
                                        color: cs.primary)),
                                title: Text(it.name,
                                    maxLines: 2, overflow: TextOverflow.ellipsis),
                                subtitle: Text([
                                  if (!it.isDir) fmtSize(it.size),
                                  if (m != null)
                                    '${m.day.toString().padLeft(2, '0')}.${m.month.toString().padLeft(2, '0')}.${m.year}',
                                ].join(' · ')),
                                onTap: it.isDir ? null : () => open(it),
                                trailing: it.isDir
                                    ? null
                                    : IconButton(
                                        icon: const Icon(Icons.delete_outline_rounded),
                                        onPressed: () => remove(it)),
                              ),
                            ),
                          );
                        }),
          ),
        ),
      ]),
    );
  }
}

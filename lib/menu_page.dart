import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'teacher.dart';
import 'theme.dart';

class _Entry {
  final IconData icon;
  final String title, subtitle;
  final List<Color> colors;
  final VoidCallback Function(BuildContext) action;
  const _Entry(this.icon, this.title, this.subtitle, this.colors, this.action);
}

void _viewer(BuildContext c, String title, List<String> assets) => Navigator.push(
    c, MaterialPageRoute(builder: (_) => ImageViewerPage(title: title, assets: assets)));

class MenuPage extends StatelessWidget {
  const MenuPage({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final entries = <_Entry>[
      _Entry(Icons.map_rounded, 'Карта вуза', 'Корпуса АлтГТУ',
          const [Color(0xFFEF4444), Color(0xFFF97316)],
          (c) => () => _viewer(c, 'Карта вуза', ['assets/img/campus_map.jpg'])),
      _Entry(Icons.notifications_active_rounded, 'Расписание звонков', 'Время пар',
          const [Color(0xFF3D6DF2), Color(0xFF7A5AF8)],
          (c) => () => _viewer(c, 'Расписание звонков', ['assets/img/bells.jpg'])),
      _Entry(Icons.contact_phone_rounded, 'Полезные контакты', 'Бухгалтерия, деканаты, здравпункт',
          const [Color(0xFF16A34A), Color(0xFF0EA5A4)],
          (c) => () => _viewer(c, 'Полезные контакты',
              ['assets/img/contacts1.jpg', 'assets/img/contacts2.jpg'])),
      _Entry(Icons.person_search_rounded, 'Преподаватели', 'Поиск и расписание преподавателя',
          const [Color(0xFFFF7A45), Color(0xFFE63E8C)],
          (c) => () => Navigator.push(
              c, MaterialPageRoute(builder: (_) => const TeacherSearchPage()))),
      _Entry(Icons.public_rounded, 'Сайт АлтГТУ', 'altstu.ru',
          const [Color(0xFF0EA5E9), Color(0xFF6366F1)],
          (c) => () => launchUrl(Uri.parse('https://www.altstu.ru/'),
              mode: LaunchMode.externalApplication)),
      _Entry(Icons.phone_in_talk_rounded, 'Телефонный справочник', 'altstu.ru/main/phones',
          const [Color(0xFF8B5CF6), Color(0xFFEC4899)],
          (c) => () => launchUrl(Uri.parse('https://www.altstu.ru/main/phones/'),
              mode: LaunchMode.externalApplication)),
    ];
    return Column(children: [
      Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? [const Color(0xFF312E81), const Color(0xFF6D28D9)]
                  : [const Color(0xFF6366F1), const Color(0xFFA855F7)]),
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(30)),
        ),
        child: const SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Меню',
                  style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
              Text('Карта, звонки, контакты и поиск преподавателей',
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
        ),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Material(
                color: surface(context),
                borderRadius: BorderRadius.circular(22),
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: e.action(context),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22), boxShadow: softShadow(context)),
                    child: Row(children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                            gradient: LinearGradient(colors: e.colors),
                            borderRadius: BorderRadius.circular(16)),
                        child: Icon(e.icon, color: Colors.white, size: 28),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.title,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 2),
                          Text(e.subtitle,
                              style: TextStyle(
                                  fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                        ]),
                      ),
                      Icon(Icons.chevron_right, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }
}

/// Просмотр картинок с масштабированием (щипок) и листанием.
class ImageViewerPage extends StatefulWidget {
  final String title;
  final List<String> assets;
  const ImageViewerPage({super.key, required this.title, required this.assets});
  @override
  State<ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends State<ImageViewerPage> {
  int page = 0;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
            widget.assets.length > 1 ? '${widget.title} · ${page + 1}/${widget.assets.length}' : widget.title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
      ),
      body: PageView(
        onPageChanged: (i) => setState(() => page = i),
        children: [
          for (final a in widget.assets)
            InteractiveViewer(
              minScale: 1,
              maxScale: 6,
              child: Center(child: Image.asset(a, fit: BoxFit.contain)),
            ),
        ],
      ),
    );
  }
}

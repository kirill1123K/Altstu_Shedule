import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'bg.dart';
import 'calendar_page.dart';
import 'files_page.dart';
import 'menu_page.dart';
import 'parser.dart';
import 'schedule_page.dart';
import 'theme.dart';

const defaultGroup = Group('7000022511', 'ИБ-61');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  setupBackground();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Расписание АлтГТУ',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: ThemeMode.system,
        home: const Shell(),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  Group? group;
  int tab = 0;
  final subjects = ValueNotifier<List<String>>([]);
  final weeks = ValueNotifier<List<Week>>([]);

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final s = p.getString('group');
      final g = s != null ? Group.fromJson(jsonDecode(s)) : defaultGroup;
      p.setString('group', jsonEncode(g.toJson()));
      setState(() => group = g);
    });
  }

  Future<void> pick() async {
    final g = await Navigator.push<Group>(
        context, MaterialPageRoute(builder: (_) => const GroupPicker()));
    if (g == null) return;
    (await SharedPreferences.getInstance()).setString('group', jsonEncode(g.toJson()));
    subjects.value = [];
    weeks.value = [];
    setState(() => group = g);
  }

  @override
  Widget build(BuildContext context) {
    final g = group;
    if (g == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      body: IndexedStack(index: tab, children: [
        SchedulePage(
          key: ValueKey(g.id),
          group: g,
          onChange: pick,
          onSubjects: (l) => subjects.value = l,
          onWeeks: (w) => weeks.value = w,
        ),
        CalendarPage(weeks: weeks),
        FilesPage(subjects: subjects),
        const MenuPage(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.view_agenda_outlined),
              selectedIcon: Icon(Icons.view_agenda),
              label: 'Расписание'),
          NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month),
              label: 'Календарь'),
          NavigationDestination(
              icon: Icon(Icons.folder_open_outlined),
              selectedIcon: Icon(Icons.folder),
              label: 'Файлы'),
          NavigationDestination(
              icon: Icon(Icons.apps_outlined),
              selectedIcon: Icon(Icons.apps_rounded),
              label: 'Меню'),
        ],
      ),
    );
  }
}

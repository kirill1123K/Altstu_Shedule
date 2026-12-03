import 'package:flutter/material.dart';
import 'parser.dart';

const _seed = Color(0xFF3D6DF2);

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final cs = ColorScheme.fromSeed(seedColor: _seed, brightness: b);
  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    scaffoldBackgroundColor: dark ? const Color(0xFF0E1014) : const Color(0xFFF3F5FA),
    appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? const Color(0xFF161A21) : Colors.white,
      indicatorColor: cs.primary.withOpacity(0.18),
      labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ),
  );
}

Color surface(BuildContext c) => Theme.of(c).brightness == Brightness.dark
    ? const Color(0xFF181C24)
    : Colors.white;

List<BoxShadow> softShadow(BuildContext c) => Theme.of(c).brightness == Brightness.dark
    ? []
    : [BoxShadow(color: const Color(0xFF1B2B55).withOpacity(0.07), blurRadius: 18, offset: const Offset(0, 6))];

enum Kind { lecture, practice, lab, exam, other }

Kind kindOf(Lesson l) {
  final s = l.subject.toLowerCase();
  if (l.exam || s.contains('экз') || RegExp(r'д?зач').hasMatch(s)) return Kind.exam;
  if (s.contains('лаб')) return Kind.lab;
  if (s.contains('лек')) return Kind.lecture;
  if (s.contains('практ') || RegExp(r'\(\s*пр').hasMatch(s) || s.contains('семин')) {
    return Kind.practice;
  }
  return Kind.other;
}

Color kindColor(Kind k) => switch (k) {
      Kind.lecture => const Color(0xFF4C8DFF),
      Kind.practice => const Color(0xFF2FBF8F),
      Kind.lab => const Color(0xFFFF9F43),
      Kind.exam => const Color(0xFFFF5C7A),
      Kind.other => const Color(0xFF8E7CFF),
    };

String kindLabel(Kind k) => switch (k) {
      Kind.lecture => 'Лекция',
      Kind.practice => 'Практика',
      Kind.lab => 'Лабораторная',
      Kind.exam => 'Экзамен / зачёт',
      Kind.other => 'Занятие',
    };

const weekdaysFull = [
  'Понедельник', 'Вторник', 'Среда', 'Четверг', 'Пятница', 'Суббота', 'Воскресенье'
];
const monthsGen = [
  'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
  'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря'
];

String todayLine([DateTime? d]) {
  d ??= DateTime.now();
  return '${weekdaysFull[d.weekday - 1]}, ${d.day} ${monthsGen[d.month - 1]}';
}

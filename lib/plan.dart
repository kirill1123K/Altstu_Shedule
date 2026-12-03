import 'package:flutter/material.dart';

/// Календарный учебный график: 10.03.01, ИБ-6х, 2026/27 уч. год.
/// Перенесён из таблицы «График учебного процесса» личного кабинета АлтГТУ.
///
/// Каждая строка - одна неделя (с понедельника по воскресенье), символы:
///  T - теоретическое обучение, E - экзаменационная сессия, K - каникулы,
///  = - занятия отсутствуют, * - нерабочий праздничный день,
///  V - воскресенье в период обучения.
enum PlanKind { theory, exam, vacation, none, holiday, sunday }

final DateTime planStart = DateTime.utc(2026, 8, 31); // понедельник 1-й недели

const List<String> _weeks = [
  '=TTTTTV', // 1  (31.08) начало семестра 01.09
  'TTTTTTV', // 2
  'TTTTTTV', // 3
  'TTTTTTV', // 4
  'TTTTTTV', // 5
  'TTTTTTV', // 6
  'TTTTTTV', // 7  аттестация
  'TTTTTTV', // 8
  'TTTTTTV', // 9
  'TT*TTTV', // 10 (04.11)
  'TTTTTTV', // 11
  'TTTTTTV', // 12
  'TTTTTTV', // 13 аттестация
  'TTTTTTV', // 14
  'TTTTTTV', // 15
  'TTTTTTV', // 16
  'TTEEEEV', // 17 начало сессии 23.12
  'EEE***V', // 18 (31.12-02.01)
  '*****EV', // 19 (04.01-08.01)
  'EEEEEEV', // 20
  'EEEEEEV', // 21
  'EEKKKKK', // 22 каникулы с 27.01
  'TTTTTTV', // 23 начало 2-го семестра 01.02
  'TTTTTTV', // 24
  'TTTTTTV', // 25
  'T*TTTTV', // 26 (23.02)
  'TTTTTTV', // 27
  '*TTTTTV', // 28 (08.03)
  'TTTTTTV', // 29 аттестация
  'TTTTTTV', // 30
  'TTTTTTV', // 31
  'TTTTTTV', // 32
  'TTTTTTV', // 33
  'TTTTTTV', // 34
  'TTTTT*V', // 35 аттестация (01.05)
  'TTTTTTV', // 36
  '*TTTTTV', // 37 (10.05)
  'TTTTTTV', // 38
  'TTTTEEV', // 39 начало сессии 28.05
  'EEEEEEV', // 40
  'EEEEE*V', // 41 (12.06)
  'EEEEEEV', // 42
  'EEEEEEV', // 43
  'EEKKKKK', // 44 каникулы с 30.06
  'KKKKKKK', // 45
  'KKKKKKK', // 46
  'KKKKKKK', // 47
  'KKKKKKK', // 48
  'KKKKKKK', // 49
  'KKKKKKK', // 50
  'KKKKKKK', // 51
  'KKKKKKK', // 52
  'KK=====', // 53
];

/// Недели аттестации и недели начала семестра (подсвечиваются в таблице).
const Set<int> _attestationWeeks = {7, 13, 29, 35};
const Set<int> _semesterStartWeeks = {1, 23};

class PlanDay {
  final PlanKind kind;
  final int week; // номер недели учебного года (1..53)
  final int flow; // «Поток» 1 или 2
  final bool attestation;
  final bool semesterStart;
  const PlanDay(this.kind, this.week, this.flow, this.attestation, this.semesterStart);
}

/// Описание дня по графику; null - дата вне учебного года 2026/27.
PlanDay? planFor(DateTime d) {
  final days = DateTime.utc(d.year, d.month, d.day).difference(planStart).inDays;
  if (days < 0 || days >= _weeks.length * 7) return null;
  final w = days ~/ 7;
  final ch = _weeks[w][days % 7];
  final kind = switch (ch) {
    'T' => PlanKind.theory,
    'E' => PlanKind.exam,
    'K' => PlanKind.vacation,
    '*' => PlanKind.holiday,
    'V' => PlanKind.sunday,
    _ => PlanKind.none,
  };
  final no = w + 1;
  return PlanDay(
    kind,
    no,
    w.isEven ? 1 : 2,
    _attestationWeeks.contains(no),
    _semesterStartWeeks.contains(no) && kind != PlanKind.none,
  );
}

String planSymbol(PlanKind k) => switch (k) {
      PlanKind.theory => 'Т',
      PlanKind.exam => 'Э',
      PlanKind.vacation => 'К',
      PlanKind.none => '=',
      PlanKind.holiday => '*',
      PlanKind.sunday => 'В',
    };

String planLabel(PlanKind k) => switch (k) {
      PlanKind.theory => 'Теоретическое обучение',
      PlanKind.exam => 'Экзаменационная сессия',
      PlanKind.vacation => 'Каникулы',
      PlanKind.none => 'Занятия отсутствуют',
      PlanKind.holiday => 'Нерабочий праздничный день',
      PlanKind.sunday => 'Воскресенье в период обучения',
    };

Color planColor(PlanKind k) => switch (k) {
      PlanKind.theory => const Color(0xFF4C8DFF),
      PlanKind.exam => const Color(0xFFFF9F43),
      PlanKind.vacation => const Color(0xFF34C77B),
      PlanKind.none => const Color(0xFF8A93A6),
      PlanKind.holiday => const Color(0xFFFF5C7A),
      PlanKind.sunday => const Color(0xFFE5645F),
    };

const Color attestationColor = Color(0xFFA37CFF);
const Color semesterStartColor = Color(0xFF2E6BFF);

/// Короткая строка для шапки: «Неделя 14 · Теоретическое обучение».
String planSummary(DateTime d) {
  final p = planFor(d);
  if (p == null) return '';
  final extra = p.attestation ? ' · аттестация' : '';
  return 'Неделя ${p.week} · ${planLabel(p.kind)}$extra';
}

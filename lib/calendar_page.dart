import 'package:flutter/material.dart';
import 'parser.dart';
import 'plan.dart';
import 'theme.dart';

const _monthsNom = [
  'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь',
  'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь'
];
const _wd = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

/// Мини-календарь с календарным учебным графиком (теория / сессия / каникулы / праздники).
class CalendarPage extends StatefulWidget {
  final ValueNotifier<List<Week>> weeks;
  const CalendarPage({super.key, required this.weeks});
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime month;
  late DateTime selected;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    month = DateTime(n.year, n.month);
    selected = DateTime(n.year, n.month, n.day);
  }

  void shift(int d) => setState(() => month = DateTime(month.year, month.month + d));

  void goToday() {
    final n = DateTime.now();
    setState(() {
      month = DateTime(n.year, n.month);
      selected = DateTime(n.year, n.month, n.day);
    });
  }

  bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  Day? lessonsDay(DateTime d) {
    final key = fmtDate(d);
    for (final w in widget.weeks.value) {
      for (final x in w.days) {
        if (x.date == key) return x;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(children: [
      Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? [const Color(0xFF3B2A78), const Color(0xFF1E4F8F)]
                : [const Color(0xFF7A5AF8), const Color(0xFF3D9BF2)],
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
                  const Text('Учебный план',
                      style: TextStyle(
                          color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 2),
                  const Text('График учебного процесса 2026/27 · 10.03.01 ИБ-6х',
                      style: TextStyle(color: Colors.white70, fontSize: 12)),
                ]),
              ),
              IconButton(
                  tooltip: 'Сегодня',
                  onPressed: goToday,
                  icon: const Icon(Icons.today_rounded, color: Colors.white)),
            ]),
          ),
        ),
      ),
      Expanded(
        child: ValueListenableBuilder<List<Week>>(
          valueListenable: widget.weeks,
          builder: (context, _, __) => ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            children: [
              _calendarCard(context),
              const SizedBox(height: 12),
              _detailCard(context),
              const SizedBox(height: 12),
              _legend(context),
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _calendarCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final first = DateTime(month.year, month.month, 1);
    final gridStart = first.subtract(Duration(days: first.weekday - 1));
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final rows = ((first.weekday - 1 + daysInMonth) / 7).ceil();

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
      decoration: BoxDecoration(
          color: surface(context),
          borderRadius: BorderRadius.circular(24),
          boxShadow: softShadow(context)),
      child: Column(children: [
        Row(children: [
          IconButton(onPressed: () => shift(-1), icon: const Icon(Icons.chevron_left_rounded)),
          Expanded(
            child: Text('${_monthsNom[month.month - 1]} ${month.year}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          ),
          IconButton(onPressed: () => shift(1), icon: const Icon(Icons.chevron_right_rounded)),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          const SizedBox(width: 26),
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Center(
                child: Text(_wd[i],
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: i == 6 ? const Color(0xFFE5645F) : cs.onSurfaceVariant)),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        for (var r = 0; r < rows; r++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              SizedBox(
                width: 26,
                child: Center(
                  child: Text(
                      planFor(gridStart.add(Duration(days: r * 7)))?.week.toString() ?? '',
                      style: TextStyle(fontSize: 10, color: cs.outline)),
                ),
              ),
              for (var c = 0; c < 7; c++)
                Expanded(child: _cell(context, gridStart.add(Duration(days: r * 7 + c)))),
            ]),
          ),
      ]),
    );
  }

  Widget _cell(BuildContext context, DateTime d) {
    final cs = Theme.of(context).colorScheme;
    final inMonth = d.month == month.month;
    final p = planFor(d);
    final today = same(d, DateTime.now());
    final sel = same(d, selected);
    final color = p == null ? cs.outline : planColor(p.kind);
    return Padding(
      padding: const EdgeInsets.all(1.5),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() {
          selected = DateTime(d.year, d.month, d.day);
          if (!inMonth) month = DateTime(d.year, d.month);
        }),
        child: Opacity(
          opacity: inMonth ? 1 : 0.35,
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              color: p == null ? Colors.transparent : color.withOpacity(0.16),
              borderRadius: BorderRadius.circular(10),
              border: sel
                  ? Border.all(color: cs.primary, width: 2)
                  : p != null && (p.attestation || p.semesterStart)
                      ? Border.all(
                          color: p.semesterStart ? semesterStartColor : attestationColor,
                          width: 1.4)
                      : null,
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration:
                    today ? BoxDecoration(color: cs.primary, shape: BoxShape.circle) : null,
                child: Text('${d.day}',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: today ? cs.onPrimary : null)),
              ),
              if (p != null)
                Text(planSymbol(p.kind),
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _detailCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = planFor(selected);
    final day = lessonsDay(selected);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: surface(context),
          borderRadius: BorderRadius.circular(22),
          boxShadow: softShadow(context)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(todayLine(selected),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        if (p == null)
          Text('Дата вне учебного года 2026/27',
              style: TextStyle(color: cs.onSurfaceVariant))
        else ...[
          Row(children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: planColor(p.kind).withOpacity(0.18),
                  borderRadius: BorderRadius.circular(9)),
              child: Text(planSymbol(p.kind),
                  style: TextStyle(
                      fontWeight: FontWeight.w900, color: planColor(p.kind))),
            ),
            const SizedBox(width: 10),
            Expanded(
                child: Text(planLabel(p.kind),
                    style: const TextStyle(fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 6),
          Text('Неделя ${p.week} · поток ${p.flow}',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          if (p.attestation)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Аттестационная неделя',
                  style: TextStyle(
                      color: attestationColor, fontWeight: FontWeight.w700, fontSize: 13)),
            ),
          if (p.semesterStart)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Начало семестра',
                  style: TextStyle(
                      color: semesterStartColor, fontWeight: FontWeight.w700, fontSize: 13)),
            ),
        ],
        if (day != null && day.lessons.isNotEmpty) ...[
          const Divider(height: 22),
          for (final l in day.lessons)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 48,
                  child: Text(l.start,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.subject, style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (l.room.isNotEmpty)
                      Text(l.room,
                          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                  ]),
                ),
              ]),
            ),
        ],
      ]),
    );
  }

  Widget _legend(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget item(Color c, String sym, String t, {bool ring = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.withOpacity(0.16),
                borderRadius: BorderRadius.circular(8),
                border: ring ? Border.all(color: c, width: 1.4) : null,
              ),
              child: Text(sym, style: TextStyle(fontWeight: FontWeight.w900, color: c)),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(t, style: const TextStyle(fontSize: 14))),
          ]),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
          color: surface(context),
          borderRadius: BorderRadius.circular(22),
          boxShadow: softShadow(context)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Обозначения',
            style: TextStyle(fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
        const SizedBox(height: 6),
        for (final k in PlanKind.values) item(planColor(k), planSymbol(k), planLabel(k)),
        item(attestationColor, '', 'Аттестация (рамка)', ring: true),
        item(semesterStartColor, '', 'Начало семестра (рамка)', ring: true),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Число слева от строки - номер недели учебного года.',
              style: TextStyle(fontSize: 12, color: cs.outline)),
        ),
      ]),
    );
  }
}

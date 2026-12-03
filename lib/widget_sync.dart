import 'dart:convert';
import 'package:home_widget/home_widget.dart';
import 'parser.dart';

const widgetClass = 'ru.altstu.altstu_schedule.ScheduleWidgetProvider';

/// Передаёт данные нативному виджету 4x2 и просит его перерисоваться.
Future<void> pushWidget(String groupName, List<Week> weeks) async {
  try {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final from = today.subtract(const Duration(days: 1));
    final to = today.add(const Duration(days: 21));
    var weekLabel = '';
    final out = <Map<String, dynamic>>[];
    for (final w in weeks) {
      if (!today.isBefore(w.from) && !today.isAfter(w.to)) weekLabel = w.label;
      for (final d in w.days) {
        final dt = parseDate(d.date);
        if (dt.isBefore(from) || dt.isAfter(to)) continue;
        for (final l in d.lessons) {
          out.add({'d': d.date, 's': l.start, 'e': l.end, 'n': l.subject, 'r': l.room, 't': l.teacher});
        }
      }
    }
    await HomeWidget.saveWidgetData<String>('w_group', groupName);
    await HomeWidget.saveWidgetData<String>('w_week', weekLabel);
    await HomeWidget.saveWidgetData<String>('w_lessons', jsonEncode(out));
    await HomeWidget.updateWidget(qualifiedAndroidName: widgetClass);
  } catch (_) {}
}

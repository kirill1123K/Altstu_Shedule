package ru.altstu.altstu_schedule

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

class ScheduleWidgetProvider : HomeWidgetProvider() {

    private data class L(val start: Long, val end: Long, val subj: String, val room: String, val teacher: String)

    private fun load(json: String?): List<L> {
        if (json.isNullOrEmpty()) return emptyList()
        val fmt = SimpleDateFormat("dd.MM.yyyy H:mm", Locale.US)
        val out = ArrayList<L>()
        try {
            val a = JSONArray(json)
            for (i in 0 until a.length()) {
                val o = a.getJSONObject(i)
                val d = o.getString("d")
                val s = fmt.parse(d + " " + o.getString("s"))?.time ?: continue
                val e = fmt.parse(d + " " + o.getString("e"))?.time ?: continue
                out.add(L(s, e, o.optString("n"), o.optString("r"), o.optString("t")))
            }
        } catch (_: Exception) {
        }
        return out.sortedBy { it.start }
    }

    private fun hm(t: Long): String {
        val c = Calendar.getInstance()
        c.time = Date(t)
        return String.format(Locale.US, "%02d:%02d", c.get(Calendar.HOUR_OF_DAY), c.get(Calendar.MINUTE))
    }

    private fun dayDiff(t: Long, now: Long): Int {
        fun mid(x: Long): Long {
            val c = Calendar.getInstance()
            c.timeInMillis = x
            c.set(Calendar.HOUR_OF_DAY, 0); c.set(Calendar.MINUTE, 0)
            c.set(Calendar.SECOND, 0); c.set(Calendar.MILLISECOND, 0)
            return c.timeInMillis
        }
        return ((mid(t) - mid(now)) / 86_400_000L).toInt()
    }

    private fun when_(t: Long, now: Long): String {
        val dd = dayDiff(t, now)
        val time = hm(t)
        return when (dd) {
            0 -> time
            1 -> "завтра $time"
            else -> SimpleDateFormat("dd.MM", Locale.US).format(Date(t)) + " " + time
        }
    }

    private fun details(l: L): String {
        val parts = ArrayList<String>()
        if (l.room.isNotBlank()) {
            parts.add(if (l.room.startsWith("ауд", true)) l.room else "Ауд. " + l.room)
        }
        if (l.teacher.isNotBlank()) parts.add(l.teacher)
        return if (parts.isEmpty()) "—" else parts.joinToString(" • ")
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val group = widgetData.getString("w_group", null)
        val week = widgetData.getString("w_week", "") ?: ""
        val lessons = load(widgetData.getString("w_lessons", null))
        val now = System.currentTimeMillis()

        val cur = lessons.firstOrNull { it.start <= now && now < it.end }
        val upcoming = lessons.filter { it.start > now }
        val next = if (cur != null) upcoming.firstOrNull() else upcoming.drop(1).firstOrNull()
        val main = cur ?: upcoming.firstOrNull()

        val status: String
        val title: String
        val det: String
        if (group == null) {
            status = "Откройте приложение"
            title = "Группа не выбрана"
            det = "Выберите группу в приложении"
        } else if (cur != null) {
            status = "Идёт пара · до " + hm(cur.end)
            title = cur.subj
            det = details(cur)
        } else if (main != null) {
            val mins = ((main.start - now) / 60_000L).toInt()
            status = if (dayDiff(main.start, now) == 0 && mins < 600) {
                "Следующая пара · через " + (if (mins >= 60) "${mins / 60} ч ${mins % 60} мин" else "$mins мин")
            } else {
                "Следующая пара · " + when_(main.start, now)
            }
            title = main.subj
            det = details(main)
        } else {
            status = "Пар больше нет"
            title = "Можно отдыхать"
            det = "Расписание обновится автоматически"
        }

        val footer = if (group == null) "" else if (next != null) {
            "Далее: " + when_(next.start, now) + " · " + next.subj
        } else {
            "Далее: пар больше нет"
        }

        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val pi: PendingIntent? = if (launch != null) PendingIntent.getActivity(
            context, 0, launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        ) else null

        for (id in appWidgetIds) {
            val v = RemoteViews(context.packageName, R.layout.schedule_widget)
            v.setTextViewText(R.id.w_group, group ?: "Группа не выбрана")
            v.setTextViewText(R.id.w_week, week)
            v.setTextViewText(R.id.w_status, status)
            v.setTextViewText(R.id.w_title, title)
            v.setTextViewText(R.id.w_details, det)
            v.setTextViewText(R.id.w_footer, footer)
            if (pi != null) v.setOnClickPendingIntent(R.id.w_root, pi)
            appWidgetManager.updateAppWidget(id, v)
        }
    }
}

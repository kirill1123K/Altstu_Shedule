package ru.altstu.altstu_schedule

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.StyleSpan
import android.graphics.Typeface
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

class ScheduleWidgetProvider : HomeWidgetProvider() {

    private data class L(
        val date: String, val start: Long, val end: Long,
        val subj: String, val room: String, val teacher: String
    )

    private val rowIds = intArrayOf(R.id.w_r1, R.id.w_r2, R.id.w_r3, R.id.w_r4, R.id.w_r5, R.id.w_r6)
    private val days = arrayOf("Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб")
    private val months = arrayOf(
        "янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"
    )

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
                out.add(L(d, s, e, o.optString("n"), o.optString("r"), o.optString("t")))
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

    private fun mid(x: Long): Long {
        val c = Calendar.getInstance()
        c.timeInMillis = x
        c.set(Calendar.HOUR_OF_DAY, 0); c.set(Calendar.MINUTE, 0)
        c.set(Calendar.SECOND, 0); c.set(Calendar.MILLISECOND, 0)
        return c.timeInMillis
    }

    private fun dayDiff(t: Long, now: Long): Int = Math.round((mid(t) - mid(now)) / 86_400_000.0).toInt()

    private fun whenStr(t: Long, now: Long): String {
        return when (dayDiff(t, now)) {
            0 -> hm(t)
            1 -> "завтра " + hm(t)
            else -> SimpleDateFormat("dd.MM", Locale.US).format(Date(t)) + " " + hm(t)
        }
    }

    private fun kindColor(subj: String): Int {
        val s = subj.lowercase(Locale.getDefault())
        return when {
            s.contains("экз") || Regex("д?зач").containsMatchIn(s) -> Color.parseColor("#FF7A93")
            s.contains("лаб") -> Color.parseColor("#FFB46B")
            s.contains("лек") -> Color.parseColor("#7FB2FF")
            s.contains("практ") || Regex("\\(\\s*пр").containsMatchIn(s) || s.contains("семин") ->
                Color.parseColor("#5DE0B0")
            else -> Color.parseColor("#B7A6FF")
        }
    }

    private fun kindName(subj: String): String {
        val s = subj.lowercase(Locale.getDefault())
        return when {
            s.contains("экз") || Regex("д?зач").containsMatchIn(s) -> "Экзамен/зачёт"
            s.contains("лаб") -> "Лабораторная"
            s.contains("лек") -> "Лекция"
            s.contains("практ") || Regex("\\(\\s*пр").containsMatchIn(s) || s.contains("семин") -> "Практика"
            else -> "Занятие"
        }
    }

    private fun clean(subj: String): String =
        subj.replace(Regex("\\s*\\((?:лек|пр|лаб|экз|д?зач|сем)[^)]*\\)", RegexOption.IGNORE_CASE), "").trim()

    private fun details(l: L): String {
        val parts = ArrayList<String>()
        parts.add(hm(l.start) + "–" + hm(l.end))
        if (l.room.isNotBlank()) {
            parts.add(if (l.room.startsWith("ауд", true)) l.room else "Ауд. " + l.room)
        }
        var s = parts.joinToString(" • ")
        if (l.teacher.isNotBlank()) s += "\n" + l.teacher
        return s
    }

    private fun fillCard(
        v: RemoteViews, p: String, status: String, l: L?, statusColor: Int, accent: Int, emptyTitle: String
    ) {
        val ids = when (p) {
            "now" -> intArrayOf(R.id.w_now_status, R.id.w_now_title, R.id.w_now_details, R.id.w_now_accent)
            else -> intArrayOf(R.id.w_next_status, R.id.w_next_title, R.id.w_next_details, R.id.w_next_accent)
        }
        v.setTextViewText(ids[0], status)
        v.setTextColor(ids[0], statusColor)
        if (l == null) {
            v.setTextViewText(ids[1], emptyTitle)
            v.setTextViewText(ids[2], "")
            v.setInt(ids[3], "setBackgroundColor", Color.parseColor("#55FFFFFF"))
        } else {
            v.setTextViewText(ids[1], clean(l.subj))
            v.setTextViewText(ids[2], details(l))
            v.setInt(ids[3], "setBackgroundColor", accent)
        }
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
        val todayStr = SimpleDateFormat("dd.MM.yyyy", Locale.US).format(Date(now))
        val today = lessons.filter { it.date == todayStr }

        val cal = Calendar.getInstance()
        val dateLine = days[cal.get(Calendar.DAY_OF_WEEK) - 1] + ", " +
                cal.get(Calendar.DAY_OF_MONTH) + " " + months[cal.get(Calendar.MONTH)]

        // верхняя карточка: идёт сейчас или ближайшая
        var nowStatus: String
        var nowColor = Color.parseColor("#7CFFB2")
        var nowLesson: L? = main
        var progress = 0
        if (group == null) {
            nowStatus = "ОТКРОЙТЕ ПРИЛОЖЕНИЕ"
            nowLesson = null
        } else if (cur != null) {
            val left = ((cur.end - now) / 60_000L).toInt()
            nowStatus = "СЕЙЧАС · ${kindName(cur.subj)} · осталось $left мин"
            progress = (((now - cur.start) * 100) / (cur.end - cur.start)).toInt().coerceIn(0, 100)
        } else if (main != null) {
            val mins = ((main.start - now) / 60_000L).toInt()
            nowColor = Color.parseColor("#FFD479")
            nowStatus = if (dayDiff(main.start, now) == 0 && mins < 600) {
                "СКОРО · через " + (if (mins >= 60) "${mins / 60} ч ${mins % 60} мин" else "$mins мин")
            } else {
                "БЛИЖАЙШАЯ · " + whenStr(main.start, now)
            }
        } else {
            nowStatus = "ПАР БОЛЬШЕ НЕТ"
        }

        val nextStatus = if (next != null) "ДАЛЕЕ · " + whenStr(next.start, now) else "ДАЛЕЕ"

        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val pi: PendingIntent? = if (launch != null) PendingIntent.getActivity(
            context, 0, launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        ) else null

        for (id in appWidgetIds) {
            val v = RemoteViews(context.packageName, R.layout.schedule_widget)
            v.setTextViewText(R.id.w_group, group ?: "Группа не выбрана")
            v.setTextViewText(R.id.w_date, dateLine)
            v.setTextViewText(R.id.w_week, week)
            v.setViewVisibility(R.id.w_week, if (week.isBlank()) View.GONE else View.VISIBLE)

            fillCard(
                v, "now", nowStatus, nowLesson, nowColor,
                if (nowLesson != null) kindColor(nowLesson.subj) else Color.WHITE,
                if (group == null) "Группа не выбрана" else "Можно отдыхать"
            )
            if (cur != null) {
                v.setViewVisibility(R.id.w_now_progress, View.VISIBLE)
                v.setProgressBar(R.id.w_now_progress, 100, progress, false)
            } else {
                v.setViewVisibility(R.id.w_now_progress, View.GONE)
            }
            fillCard(
                v, "next", nextStatus, next, Color.parseColor("#FFD479"),
                if (next != null) kindColor(next.subj) else Color.WHITE,
                if (group == null) "" else "Больше пар нет"
            )
            v.setViewVisibility(R.id.w_next_card, if (group == null) View.GONE else View.VISIBLE)

            // расписание на весь сегодняшний день
            v.setTextViewText(
                R.id.w_list_title,
                if (today.isEmpty()) "СЕГОДНЯ ПАР НЕТ" else "РАСПИСАНИЕ НА СЕГОДНЯ · ${today.size}"
            )
            val maxRows = rowIds.size
            val shown = if (today.size > maxRows) maxRows - 1 else today.size
            for (i in rowIds.indices) {
                if (i < shown) {
                    val l = today[i]
                    val past = l.end <= now
                    val active = cur != null && l.start == cur.start
                    val sb = SpannableStringBuilder()
                    val col = if (past) Color.parseColor("#8A93C9") else kindColor(l.subj)
                    val t = (if (active) "▶ " else "") + hm(l.start) + "  "
                    sb.append(t)
                    sb.setSpan(ForegroundColorSpan(col), 0, t.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    sb.setSpan(StyleSpan(Typeface.BOLD), 0, t.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    val st = sb.length
                    sb.append(clean(l.subj))
                    sb.setSpan(
                        ForegroundColorSpan(if (past) Color.parseColor("#8A93C9") else Color.WHITE),
                        st, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                    )
                    if (active) sb.setSpan(StyleSpan(Typeface.BOLD), st, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    if (l.room.isNotBlank()) {
                        val s2 = sb.length
                        sb.append("  " + l.room)
                        sb.setSpan(
                            ForegroundColorSpan(Color.parseColor("#B9C2FF")),
                            s2, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                        )
                    }
                    v.setTextViewText(rowIds[i], sb)
                    v.setViewVisibility(rowIds[i], View.VISIBLE)
                } else if (i == shown && today.size > maxRows) {
                    v.setTextViewText(rowIds[i], "… и ещё ${today.size - shown}")
                    v.setTextColor(rowIds[i], Color.parseColor("#B9C2FF"))
                    v.setViewVisibility(rowIds[i], View.VISIBLE)
                } else {
                    v.setViewVisibility(rowIds[i], View.GONE)
                }
            }
            if (pi != null) v.setOnClickPendingIntent(R.id.w_root, pi)
            appWidgetManager.updateAppWidget(id, v)
        }

        // обновиться точно к началу/концу ближайшей пары
        try {
            val times = ArrayList<Long>()
            if (cur != null) times.add(cur.end)
            lessons.firstOrNull { it.start > now }?.let { times.add(it.start) }
            val at = maxOf((times.minOrNull() ?: (now + 15 * 60_000L)) + 1_000L, now + 60_000L)
            val i = Intent(context, ScheduleWidgetProvider::class.java).apply {
                action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                putExtra(
                    AppWidgetManager.EXTRA_APPWIDGET_IDS,
                    AppWidgetManager.getInstance(context)
                        .getAppWidgetIds(ComponentName(context, ScheduleWidgetProvider::class.java))
                )
            }
            val alarmPi = PendingIntent.getBroadcast(
                context, 7, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager)
                .set(AlarmManager.RTC, minOf(at, now + 15 * 60_000L), alarmPi)
        } catch (_: Exception) {
        }
    }
}

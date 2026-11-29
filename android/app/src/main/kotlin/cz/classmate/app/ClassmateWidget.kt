package cz.classmate.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Typeface
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StrikethroughSpan
import android.text.style.StyleSpan
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * Widget "Classmate - Dnes": rozvrh dneška (po vyučování zítřka) se zvýrazněnou příští hodinou, testy a úkoly.
 * Data připravuje aplikace (klíč widget_days ve FlutterSharedPreferences); den a příští hodinu vybírá widget sám podle času,
 * takže je správně, i když aplikace neběží.
 */
class ClassmateWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, build(context))
        scheduleNext(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_TICK) {
            updateAll(context)
            return
        }
        super.onReceive(context, intent)
    }

    override fun onDisabled(context: Context) {
        (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(tickIntent(context))
    }

    companion object {
        private const val ACCENT = 0xFF34D399.toInt()
        private const val TEXT = 0xFFF2F4F3.toInt()
        private const val MUTED = 0xFF8C9590.toInt()
        private const val DANGER = 0xFFF87171.toInt()

        private const val ACTION_TICK = "cz.classmate.app.WIDGET_TICK"

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, ClassmateWidget::class.java))
            if (ids.isEmpty()) return
            for (id in ids) manager.updateAppWidget(id, build(context))
            scheduleNext(context)
        }

        private fun tickIntent(context: Context): PendingIntent =
            PendingIntent.getBroadcast(context, 1, Intent(context, ClassmateWidget::class.java).setAction(ACTION_TICK), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

        /**
         * Další obnova přesně na začátku nebo konci nejbližší hodiny (posune se zvýraznění „příští hodiny“),
         * nejpozději za 15 minut a vždy o půlnoci. Nepřesný budík s oknem 1 minuty – nepotřebuje zvláštní oprávnění.
         */
        private fun scheduleNext(context: Context) {
            val now = Calendar.getInstance()
            val nowMin = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
            val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(now.time)
            var next = 24 * 60 // půlnoc
            val raw = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).getString("flutter.widget_days", null)
            if (raw != null) {
                try {
                    val days = JSONArray(raw)
                    for (i in 0 until days.length()) {
                        val d = days.getJSONObject(i)
                        if (d.optString("date") != today) continue
                        val ls = d.optJSONArray("lessons") ?: JSONArray()
                        for (j in 0 until ls.length()) {
                            for (k in listOf("b", "e")) {
                                val m = minutes(ls.getJSONObject(j).optString(k))
                                if (m > nowMin && m < next) next = m
                            }
                        }
                    }
                } catch (e: Exception) {
                }
            }
            // během dne aspoň každých 15 minut (nová data od aplikace, odpolední přepnutí na zítřek)
            next = minOf(next, nowMin + 15)
            val at = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 5)
                set(Calendar.MILLISECOND, 0)
                add(Calendar.MINUTE, next)
            }
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.setWindow(AlarmManager.RTC, at.timeInMillis, 60_000L, tickIntent(context))
        }

        private fun minutes(hhmm: String): Int {
            val p = hhmm.split(":")
            return if (p.size == 2) (p[0].toIntOrNull() ?: 0) * 60 + (p[1].toIntOrNull() ?: 0) else -1
        }

        private fun empty(views: RemoteViews): RemoteViews {
            views.setTextViewText(R.id.widget_title, "Classmate")
            views.setTextViewText(R.id.widget_body, "Otevři aplikaci, ať se načte rozvrh.")
            return views
        }

        private fun build(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.classmate_widget)
            val open = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            views.setOnClickPendingIntent(R.id.widget_root, PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))

            val raw = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).getString("flutter.widget_days", null) ?: return empty(views)
            val days = try { JSONArray(raw) } catch (e: Exception) { JSONArray() }
            val now = Calendar.getInstance()
            val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(now.time)
            val nowMin = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)

            // dnešek; po poslední hodině (bez vyučování po 15:00) už další den
            var pick: JSONObject? = null
            var isToday = false
            for (i in 0 until days.length()) {
                val d = days.getJSONObject(i)
                val date = d.optString("date")
                if (date < today) continue
                if (date == today) {
                    val ls = d.optJSONArray("lessons") ?: JSONArray()
                    var lastEnd = -1
                    for (j in 0 until ls.length()) lastEnd = maxOf(lastEnd, minutes(ls.getJSONObject(j).optString("e")))
                    val over = if (lastEnd >= 0) nowMin > lastEnd else nowMin > 15 * 60
                    if (!over) {
                        pick = d
                        isToday = true
                        break
                    }
                    continue
                }
                pick = d
                break
            }
            if (pick == null) return empty(views)

            views.setTextViewText(R.id.widget_title, (if (isToday) "Dnes · " else "") + pick.optString("title"))
            val sb = SpannableStringBuilder()
            fun line(text: String, color: Int, bold: Boolean = false, strike: Boolean = false, small: Boolean = false) {
                if (sb.isNotEmpty()) sb.append("\n")
                val start = sb.length
                sb.append(text)
                sb.setSpan(ForegroundColorSpan(color), start, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                if (bold) sb.setSpan(StyleSpan(Typeface.BOLD), start, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                if (strike) sb.setSpan(StrikethroughSpan(), start, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                if (small) sb.setSpan(RelativeSizeSpan(0.88f), start, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            val note = pick.optString("note")
            if (note.isNotEmpty()) line(note, ACCENT, small = true)
            val ls = pick.optJSONArray("lessons") ?: JSONArray()
            var nextMarked = false
            for (j in 0 until ls.length()) {
                val l = ls.getJSONObject(j)
                val end = minutes(l.optString("e"))
                val cancelled = l.optBoolean("x")
                val past = isToday && end >= 0 && end < nowMin
                val next = isToday && !past && !cancelled && !nextMarked
                if (next) nextMarked = true
                val time = l.optString("b")
                val change = l.optString("c")
                val text = (if (time.isNotEmpty()) "$time  " else "") + l.optString("t") +
                    (if (change.isNotEmpty()) " · $change" else "") + (if (cancelled) " · odpadá" else "")
                val color = when {
                    cancelled -> DANGER
                    next -> ACCENT
                    past -> MUTED
                    change.isNotEmpty() -> ACCENT
                    else -> TEXT
                }
                line(text, color, bold = next, strike = cancelled)
            }
            if (ls.length() == 0) line(pick.optString("hint").ifEmpty { "Žádné vyučování" }, MUTED)
            val items = pick.optJSONArray("items") ?: JSONArray()
            if (items.length() > 0) {
                line("", TEXT)
                for (j in 0 until items.length()) line("• " + items.getString(j), TEXT, small = true)
            }
            views.setTextViewText(R.id.widget_body, sb)
            return views
        }
    }
}

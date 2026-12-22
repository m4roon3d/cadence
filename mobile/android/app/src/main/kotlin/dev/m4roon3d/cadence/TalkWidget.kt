package dev.m4roon3d.cadence

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File

/** Home screen widget: one tap to talk, and words spoken this week. */
class TalkWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = draw(context, manager, ids)

    companion object {
        fun update(c: Context) {
            val m = AppWidgetManager.getInstance(c) ?: return
            val ids = m.getAppWidgetIds(ComponentName(c, TalkWidget::class.java))
            if (ids.isNotEmpty()) draw(c, m, ids)
        }

        private fun draw(c: Context, m: AppWidgetManager, ids: IntArray) {
            val n = week(c)
            val open = PendingIntent.getActivity(c, 1, Intent(c, MainActivity::class.java).setAction(MainActivity.TALK).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val v = RemoteViews(c.packageName, R.layout.widget).apply {
                setTextViewText(R.id.count, if (n == 0) "Tap to talk" else "$n words this week")
                setOnClickPendingIntent(R.id.root, open)
            }
            ids.forEach { m.updateAppWidget(it, v) }
        }

        fun week(c: Context): Int = try {
            val h = JSONObject(File(c.filesDir, "cadence.json").readText()).optJSONArray("history")
            val since = System.currentTimeMillis() - 7 * 86_400_000L
            var n = 0
            for (i in 0 until (h?.length() ?: 0)) {
                val e = h!!.optJSONObject(i) ?: continue
                if (e.optLong("at") < since || e.optString("failed").isNotEmpty()) continue
                n += e.optString("text").trim().split(Regex("\\s+")).count { it.isNotEmpty() }
            }
            n
        } catch (_: Exception) { 0 }
    }
}

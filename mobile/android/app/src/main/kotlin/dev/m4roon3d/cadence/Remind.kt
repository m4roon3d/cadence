package dev.m4roon3d.cadence

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log

/** Reminders that ring even when Cadence is closed. */
object Remind {
    private const val FIRE = "dev.m4roon3d.cadence.REMIND"
    private const val DONE = "dev.m4roon3d.cadence.REMIND_DONE"
    private const val LATER = "dev.m4roon3d.cadence.REMIND_LATER"
    private const val BRIEF = "dev.m4roon3d.cadence.BRIEF"

    /** The morning brief at the time saved as "brief" (like "8:30"), every day. Empty turns it off. */
    fun brief(c: Context) {
        val am = c.getSystemService(AlarmManager::class.java)
        val pi = PendingIntent.getBroadcast(c, 7, Intent(c, RemindReceiver::class.java).setAction(BRIEF), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        am.cancel(pi)
        val at = Data.read(c).optString("brief").split(":").mapNotNull { it.toIntOrNull() }
        if (at.size != 2) return
        val next = java.util.Calendar.getInstance().apply { set(java.util.Calendar.HOUR_OF_DAY, at[0]); set(java.util.Calendar.MINUTE, at[1]); set(java.util.Calendar.SECOND, 0); set(java.util.Calendar.MILLISECOND, 0); if (timeInMillis <= System.currentTimeMillis() + 1000) add(java.util.Calendar.DAY_OF_YEAR, 1) }.timeInMillis
        if (exact(c)) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, pi) else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, pi)
    }

    /** Today's to-dos, what is overdue, and open action items from the last week's meetings. */
    fun briefText(c: Context): Pair<String, List<String>> {
        val o = Data.read(c); val now = System.currentTimeMillis()
        val end = java.util.Calendar.getInstance().apply { set(java.util.Calendar.HOUR_OF_DAY, 23); set(java.util.Calendar.MINUTE, 59) }.timeInMillis
        val due = mutableListOf<String>(); val later = mutableListOf<String>()
        o.optJSONArray("todos")?.let { l ->
            for (i in 0 until l.length()) {
                val t = l.optJSONObject(i) ?: continue
                if (t.optBoolean("done")) continue
                val at = if (t.isNull("due")) 0L else t.optLong("due")
                when { at in 1..end -> due.add((if (at < now - 3_600_000L && at < end - 86_400_000L) "Overdue: " else "") + t.optString("title")); at == 0L -> later.add(t.optString("title")) }
            }
        }
        val actions = mutableListOf<String>()
        o.optJSONArray("meetings")?.let { l ->
            for (i in 0 until l.length()) {
                val m = l.optJSONObject(i) ?: continue
                if (m.optString("status") != "done" || m.optString("kind") == "voice" || m.optLong("at") < now - 7 * 86_400_000L) continue
                m.optJSONArray("actions")?.let { a -> for (k in 0 until a.length()) a.optJSONObject(k)?.optString("text")?.let { actions.add(it) } }
            }
        }
        val title = when {
            due.isEmpty() && actions.isEmpty() -> "Nothing due today"
            else -> listOfNotNull(if (due.isNotEmpty()) "${due.size} to-do${if (due.size > 1) "s" else ""} today" else null, if (actions.isNotEmpty()) "${actions.size} action item${if (actions.size > 1) "s" else ""} from meetings" else null).joinToString(", ")
        }
        return title to (due + actions.map { "From a meeting: $it" } + later.take(3).map { "Some time: $it" }).take(7)
    }

    fun exact(c: Context) = Build.VERSION.SDK_INT < 31 || c.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()

    fun set(c: Context, id: String, at: Long) {
        Log.d("CadenceRemind", "set $id in ${(at - System.currentTimeMillis()) / 1000}s exact=${exact(c)}")
        if (at <= System.currentTimeMillis()) return
        val am = c.getSystemService(AlarmManager::class.java)
        if (exact(c)) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, fire(c, id)) else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, fire(c, id))
    }

    fun cancel(c: Context, id: String) {
        c.getSystemService(AlarmManager::class.java).cancel(fire(c, id))
        c.getSystemService(NotificationManager::class.java).cancel(id.hashCode())
    }

    /** After a restart or an update, alarms are gone, so set them again. */
    fun restore(c: Context) {
        val l = Data.read(c).optJSONArray("todos") ?: return
        for (i in 0 until l.length()) l.optJSONObject(i)?.let { t -> if (!t.optBoolean("done") && t.has("due") && !t.isNull("due")) set(c, t.optString("id"), t.optLong("due")) }
    }

    private fun fire(c: Context, id: String) = PendingIntent.getBroadcast(c, id.hashCode(), Intent(c, RemindReceiver::class.java).setAction(FIRE).putExtra("id", id), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    private fun act(c: Context, action: String, id: String, code: Int) = PendingIntent.getBroadcast(c, id.hashCode() * 3 + code, Intent(c, RemindReceiver::class.java).setAction(action).putExtra("id", id), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    fun handle(c: Context, i: Intent) {
        val id = i.getStringExtra("id") ?: ""
        Log.d("CadenceRemind", "${i.action} $id")
        val n = c.getSystemService(NotificationManager::class.java)
        when (i.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> { restore(c); brief(c) }
            BRIEF -> {
                brief(c)
                if (Build.VERSION.SDK_INT >= 33 && c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
                val (title, lines) = briefText(c)
                n.createNotificationChannel(NotificationChannel("brief", "Morning brief", NotificationManager.IMPORTANCE_DEFAULT))
                val open = PendingIntent.getActivity(c, 8, Intent(c, MainActivity::class.java).setAction(MainActivity.TODOS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                val style = Notification.InboxStyle().also { st -> lines.forEach { st.addLine(it) } }
                n.notify(77, Notification.Builder(c, "brief").setSmallIcon(R.drawable.myna_mono).setColor(0xFFFFB31A.toInt())
                    .setContentTitle("Good morning. $title").setContentText(lines.firstOrNull() ?: "Have a good day.").setStyle(style)
                    .setContentIntent(open).setAutoCancel(true).build())
            }
            DONE -> { Data.change(c) { o -> Data.todo(o, id)?.put("done", true) }; n.cancel(id.hashCode()) }
            LATER -> {
                val at = System.currentTimeMillis() + 3_600_000L
                Data.change(c) { o -> Data.todo(o, id)?.apply { put("due", at); put("timed", true) } }
                set(c, id, at); n.cancel(id.hashCode())
            }
            FIRE -> {
                val t = Data.todo(Data.read(c), id) ?: run { Log.d("CadenceRemind", "no such to-do"); return }
                if (t.optBoolean("done")) return
                if (Build.VERSION.SDK_INT >= 33 && c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
                n.createNotificationChannel(NotificationChannel("reminders", "Reminders", NotificationManager.IMPORTANCE_HIGH))
                val open = PendingIntent.getActivity(c, id.hashCode(), Intent(c, MainActivity::class.java).setAction(MainActivity.TODOS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                val note = Notification.Builder(c, "reminders")
                    .setSmallIcon(R.drawable.myna_mono).setColor(0xFFFFB31A.toInt())
                    .setContentTitle(t.optString("title")).setContentText(t.optString("from").ifEmpty { "Reminder from Cadence" })
                    .setContentIntent(open).setAutoCancel(true).setCategory(Notification.CATEGORY_REMINDER)
                    .addAction(Notification.Action.Builder(null, "Done", act(c, DONE, id, 1)).build())
                    .addAction(Notification.Action.Builder(null, "In an hour", act(c, LATER, id, 2)).build())
                    .build()
                n.notify(id.hashCode(), note)
            }
        }
    }
}

class RemindReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) = Remind.handle(c, i)
}

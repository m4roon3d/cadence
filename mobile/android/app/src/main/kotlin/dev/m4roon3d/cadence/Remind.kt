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
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> restore(c)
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

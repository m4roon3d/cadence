package dev.m4roon3d.cadence

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.MediaRecorder
import android.os.Build
import android.os.IBinder
import java.io.File

/** Records a meeting, with the screen off too. A notification shows it the whole time and can stop it. */
class MeetingService : Service() {
    companion object {
        private const val STOP = "dev.m4roon3d.cadence.MEET_STOP"
        @Volatile var file: String? = null
        @Volatile var since = 0L
        var onStopped: ((String) -> Unit)? = null

        fun start(c: Context, path: String) = c.startForegroundService(Intent(c, MeetingService::class.java).putExtra("path", path))
        fun stop(c: Context) { if (file != null) c.startService(Intent(c, MeetingService::class.java).setAction(STOP)) }
    }

    private var rec: MediaRecorder? = null

    override fun onBind(i: Intent?): IBinder? = null

    override fun onStartCommand(i: Intent?, flags: Int, id: Int): Int {
        if (i?.action == STOP) { finish(); return START_NOT_STICKY }
        val path = i?.getStringExtra("path") ?: run { stopSelf(); return START_NOT_STICKY }
        if (rec != null) return START_NOT_STICKY
        val n = getSystemService(NotificationManager::class.java)
        n.createNotificationChannel(NotificationChannel("meeting", "Recording a meeting", NotificationManager.IMPORTANCE_LOW))
        since = System.currentTimeMillis()
        val open = PendingIntent.getActivity(this, 5, Intent(this, MainActivity::class.java).setAction(MainActivity.MEET).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val stop = PendingIntent.getService(this, 6, Intent(this, MeetingService::class.java).setAction(STOP), PendingIntent.FLAG_IMMUTABLE)
        val note = Notification.Builder(this, "meeting")
            .setSmallIcon(R.drawable.myna_mono).setColor(0xFFFFB31A.toInt()).setColorized(true)
            .setContentTitle("Recording a meeting").setContentText("Tap Stop when it ends. Cadence then writes it up.")
            .setUsesChronometer(true).setWhen(since).setOngoing(true).setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "Stop", stop).build())
            .build()
        if (Build.VERSION.SDK_INT >= 30) startForeground(3, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE) else startForeground(3, note)
        try {
            File(path).parentFile?.mkdirs()
            val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(this) else @Suppress("DEPRECATION") MediaRecorder()
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.AAC_ADTS)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            // 44.1 kHz is what every phone's AAC encoder handles well. About 29 MB an hour.
            r.setAudioChannels(1); r.setAudioSamplingRate(44100); r.setAudioEncodingBitRate(64000)
            r.setMaxDuration(3 * 3600 * 1000)
            r.setOnInfoListener { _, what, _ -> if (what == MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED) finish() }
            r.setOutputFile(path); r.prepare(); r.start()
            rec = r; file = path
        } catch (_: Exception) { rec?.release(); rec = null; file = null; File(path).delete(); stopForeground(STOP_FOREGROUND_REMOVE); stopSelf() }
        return START_NOT_STICKY
    }

    private fun finish() {
        val path = file
        try { rec?.stop() } catch (_: Exception) {}
        rec?.release(); rec = null; file = null
        if (path != null) {
            File("$path.done").writeText(((System.currentTimeMillis() - since) / 1000.0).toString())
            onStopped?.invoke(path)
        }
        stopForeground(STOP_FOREGROUND_REMOVE); stopSelf()
    }

    override fun onDestroy() { if (rec != null) finish(); super.onDestroy() }
}

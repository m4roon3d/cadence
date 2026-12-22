package dev.m4roon3d.cadence

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.CalendarContract
import android.provider.ContactsContract
import android.provider.Settings
import android.speech.SpeechRecognizer
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var hearing: Hearing? = null
    private var channel: MethodChannel? = null
    private var micAnswer: MethodChannel.Result? = null
    private var contactsAnswer: MethodChannel.Result? = null
    private var notifyAnswer: MethodChannel.Result? = null
    private var importAnswer: MethodChannel.Result? = null
    private var calendarAnswer: MethodChannel.Result? = null
    private var fileAnswer: MethodChannel.Result? = null
    private var saving = ""
    private var pending: Map<String, Any?>? = null
    private var player: MediaPlayer? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pending = arrived(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        arrived(intent)?.let { m -> channel?.invokeMethod("intent", m) ?: run { pending = m } }
    }

    /** Text shared from another app, or the tile, widget or shortcut asking to start talking. */
    private fun arrived(i: Intent?): Map<String, Any?>? {
        if (i == null) return null
        @Suppress("DEPRECATION") val stream = if (i.action == Intent.ACTION_SEND) i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) else null
        if (stream != null && (i.type ?: "").let { it.startsWith("audio/") || it == "application/ogg" || it == "*/*" }) {
            val type = i.type; i.action = Intent.ACTION_MAIN
            return mapOf("importing" to true).also { Thread { AudioImport.bring(this, stream, type).let { m -> runOnUiThread { channel?.invokeMethod("intent", mapOf("imported" to (m ?: mapOf("failed" to true)))) ?: run { pending = mapOf("imported" to (m ?: mapOf("failed" to true))) } } } }.start() }
        }
        val text = if (i.action == Intent.ACTION_SEND) i.getStringExtra(Intent.EXTRA_TEXT) else null
        val talk = i.action == TALK
        val tab = when (i.action) { MEET -> "meetings"; TODOS -> "todos"; else -> null }
        if (text == null && !talk && tab == null) return null
        val start = i.getBooleanExtra("start", false)
        i.action = Intent.ACTION_MAIN
        return mapOf("text" to text, "talk" to talk, "tab" to tab, "start" to start)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val c = MethodChannel(engine.dartExecutor.binaryMessenger, "cadence/native"); channel = c
        MeetingService.onStopped = { path -> runOnUiThread { c.invokeMethod("meetingStopped", path) } }
        c.setMethodCallHandler { call, result ->
            when (call.method) {
                "dir" -> result.success(filesDir.path)
                "launch" -> { result.success(pending); pending = null }
                "status" -> result.success(mapOf("offline" to LocalHearing.works(this), "calendar" to canCalendar(), "mic" to hasMic(), "bubble" to bubbleOn(), "device" to Hearing.canHearOnDevice(this), "keyboard" to keyboardOn(), "live" to SpeechRecognizer.isRecognitionAvailable(this), "exact" to Remind.exact(this), "notify" to canNotify()))
                "askMic" -> if (hasMic()) result.success(true) else { micAnswer?.success(false); micAnswer = result; requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 7) }
                "contacts" -> if (checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) result.success(names()) else { contactsAnswer?.success(null); contactsAnswer = result; requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), 8) }
                "saveFile" -> { fileAnswer?.success(false); fileAnswer = result; saving = call.argument<String>("text") ?: ""; pick(Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(call.argument<String>("mime") ?: "application/json").putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")), 21) }
                "openFile" -> { fileAnswer?.success(null); fileAnswer = result; pick(Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), 22) }
                "askNotify" -> if (canNotify()) result.success(true) else { notifyAnswer?.success(false); notifyAnswer = result; requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 9) }
                "meetStart" -> if (!hasMic()) result.success(false) else { MeetingService.start(this, call.argument<String>("path")!!); result.success(true) }
                "play" -> {
                    player?.release(); player = null
                    result.success(try {
                        MediaPlayer().apply { setDataSource(call.argument<String>("path")); prepare(); setOnCompletionListener { c.invokeMethod("played", null); it.release(); if (player === it) player = null }; start() }.also { player = it }.duration / 1000.0
                    } catch (_: Exception) { null })
                }
                "stopPlay" -> { player?.release(); player = null; result.success(null) }
                "meetStop" -> { MeetingService.stop(this); result.success(null) }
                "meetState" -> result.success(mapOf("path" to MeetingService.file, "since" to MeetingService.since))
                "offlineLanguage" -> LocalHearing.language(this, call.argument<String>("lang") ?: "en-IN") { result.success(it) }
                "offlineDownload" -> { LocalHearing.download(this, call.argument<String>("lang") ?: "en-IN"); result.success(null) }
                "hearFile" -> LocalHearing.transcribe(this, call.argument<String>("path")!!, call.argument<String>("lang") ?: "en-IN") { lines, err -> result.success(mapOf("lines" to lines, "note" to err)) }
                "brief" -> { Remind.brief(this); result.success(null) }
                "remind" -> { Remind.set(this, call.argument<String>("id")!!, call.argument<Number>("at")!!.toLong()); result.success(null) }
                "unremind" -> { Remind.cancel(this, call.argument<String>("id")!!); result.success(null) }
                "exactAlarms" -> { if (Build.VERSION.SDK_INT >= 31) open(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.fromParts("package", packageName, null))); result.success(null) }
                "calendar" -> {
                    val at = call.argument<Number>("at")?.toLong()
                    val i = Intent(Intent.ACTION_INSERT).setData(CalendarContract.Events.CONTENT_URI).putExtra(CalendarContract.Events.TITLE, call.argument<String>("title")).putExtra(CalendarContract.Events.DESCRIPTION, call.argument<String>("details"))
                    if (at != null) { i.putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, at); if (call.argument<Boolean>("timed") == true) i.putExtra(CalendarContract.EXTRA_EVENT_END_TIME, at + 30 * 60_000L) else i.putExtra(CalendarContract.EXTRA_EVENT_ALL_DAY, true) }
                    result.success(try { startActivity(i); true } catch (_: Exception) { false })
                }
                "importAudio" -> { importAnswer?.success(null); importAnswer = result; pick(Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("audio/*").putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "application/ogg", "video/mp4")), 23) }
                "askCalendar" -> if (canCalendar()) result.success(true) else { calendarAnswer?.success(false); calendarAnswer = result; requestPermissions(arrayOf(Manifest.permission.READ_CALENDAR), 10) }
                "eventAt" -> result.success(if (canCalendar()) Calendar.at(this, call.argument<Number>("at")!!.toLong()) else null)
                "email" -> {
                    val i = Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:")).putExtra(Intent.EXTRA_EMAIL, (call.argument<List<String>>("to") ?: emptyList()).toTypedArray()).putExtra(Intent.EXTRA_SUBJECT, call.argument<String>("subject")).putExtra(Intent.EXTRA_TEXT, call.argument<String>("body"))
                    result.success(try { startActivity(i); true } catch (_: Exception) { false })
                }
                "openKeyboards" -> { open(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)); result.success(null) }
                "openBubble" -> { open(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)); result.success(null) }
                "openApp" -> { open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))); result.success(null) }
                "openUrl" -> { open(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url")))); result.success(null) }
                "share" -> { open(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, call.argument<String>("text")), null)); result.success(null) }
                "start" -> { start(c, call.argument<String>("engine") ?: "live", call.argument<String>("lang") ?: "en-IN", call.argument<List<String>>("bias") ?: emptyList()); result.success(null) }
                "stop" -> { hearing?.stop(); result.success(null) }
                "cancel" -> { end(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun start(c: MethodChannel, engine: String, lang: String, bias: List<String>) {
        hearing?.cancel()
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        hearing = Hearing(this, object : Hearing.Events {
            override fun words(text: String, live: String) = c.invokeMethod("words", mapOf("text" to text, "live" to live))
            override fun level(value: Float) = c.invokeMethod("level", value.toDouble())
            override fun done(text: String?, wav: String?, seconds: Double) { hearing = null; awake(); c.invokeMethod("done", mapOf("text" to text, "wav" to wav, "secs" to seconds)) }
            override fun failed(message: String) { hearing = null; awake(); c.invokeMethod("failed", message) }
        }).also { it.start(engine, lang, bias) }
    }

    /** Only names: no numbers, emails or anything else. */
    private fun names(): List<String> {
        val out = linkedSetOf<String>()
        try {
            contentResolver.query(ContactsContract.Contacts.CONTENT_URI, arrayOf(ContactsContract.Contacts.DISPLAY_NAME_PRIMARY), null, null, null)?.use { c ->
                while (c.moveToNext() && out.size < 3000) {
                    val n = c.getString(0)?.trim() ?: continue
                    if (n.length in 2..40 && n.any { it.isLetter() } && n.none { it.isDigit() || it == '@' }) out.add(n)
                }
            }
        } catch (_: Exception) {}
        return out.toList()
    }

    @Suppress("DEPRECATION") // the activity result API needs AndroidX, which this app doesn't use
    private fun pick(i: Intent, code: Int) = try { startActivityForResult(i, code) } catch (_: Exception) { fileAnswer?.success(if (code == 21) false else null); fileAnswer = null }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(code: Int, res: Int, data: Intent?) {
        @Suppress("DEPRECATION") super.onActivityResult(code, res, data)
        if (code == 23) {
            val uri = if (res == RESULT_OK) data?.data else null
            val answer = importAnswer; importAnswer = null
            if (uri == null) { answer?.success(null); return }
            Thread { val m = AudioImport.bring(this, uri, null); runOnUiThread { answer?.success(m ?: mapOf("failed" to true)) } }.start()
            return
        }
        if (code != 21 && code != 22) return
        val uri = if (res == RESULT_OK) data?.data else null
        val answer = fileAnswer; fileAnswer = null
        if (code == 21) answer?.success(uri != null && try { contentResolver.openOutputStream(uri, "wt")?.use { it.write(saving.toByteArray()) } != null } catch (_: Exception) { false })
        else answer?.success(if (uri == null) null else try { contentResolver.openInputStream(uri)?.use { s -> s.readBytes().takeIf { it.size < 30_000_000 }?.toString(Charsets.UTF_8) } } catch (_: Exception) { null })
        saving = ""
    }

    private fun awake() = window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    private fun end() { hearing?.cancel(); hearing = null; awake() }
    private fun canCalendar() = checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED
    private fun canNotify() = Build.VERSION.SDK_INT < 33 || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
    private fun hasMic() = checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
    private fun open(i: Intent) { try { startActivity(i) } catch (_: Exception) {} }
    private fun keyboardOn() = getSystemService(InputMethodManager::class.java).enabledInputMethodList.any { it.packageName == packageName }

    private fun bubbleOn(): Boolean {
        val on = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
        val me = ComponentName(this, BubbleService::class.java)
        return on.split(':').any { ComponentName.unflattenFromString(it) == me }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 7) { micAnswer?.success(hasMic()); micAnswer = null }
        if (code == 10) { calendarAnswer?.success(canCalendar()); calendarAnswer = null }
        if (code == 9) { notifyAnswer?.success(canNotify()); notifyAnswer = null }
        if (code == 8) { contactsAnswer?.success(if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) names() else null); contactsAnswer = null }
    }

    override fun onPause() { TalkWidget.update(this); super.onPause() }
    override fun onDestroy() {
        player?.release(); player = null
        if (MeetingService.onStopped != null && isFinishing) MeetingService.onStopped = null; end(); super.onDestroy() }

    companion object { const val TALK = "dev.m4roon3d.cadence.TALK"; const val MEET = "dev.m4roon3d.cadence.MEET"; const val TODOS = "dev.m4roon3d.cadence.TODOS" }
}

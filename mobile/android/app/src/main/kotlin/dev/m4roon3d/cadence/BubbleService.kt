package dev.m4roon3d.cadence

import android.Manifest
import android.accessibilityservice.AccessibilityService
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.PixelFormat
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import android.widget.Toast
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File

/**
 * The bubble that appears beside the keyboard in any app. Accessibility is what lets it know that a
 * text box is open and write into it. It reads nothing else, and stays away from password boxes.
 */
class BubbleService : AccessibilityService() {
    private val main = Handler(Looper.getMainLooper())
    private val windowManager by lazy { getSystemService(WINDOW_SERVICE) as WindowManager }
    private var bubble: BubbleView? = null
    private lateinit var place: WindowManager.LayoutParams
    private var hearing: Hearing? = null
    private var brain: MethodChannel? = null
    private var engine: FlutterEngine? = null
    private var ready = false
    private val waiting = mutableListOf<() -> Unit>()
    private var app = ""
    private var turn = 0
    private val prefs by lazy { getSharedPreferences("bubble", MODE_PRIVATE) }
    private var trial: BroadcastReceiver? = null
    private val look = Runnable { look() }

    override fun onServiceConnected() {
        main.post(look)
        // Debug builds only: lets the emulator check hand over words without a voice.
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0 && Build.VERSION.SDK_INT >= 33) {
            val r = object : BroadcastReceiver() {
                override fun onReceive(c: Context, i: Intent) { val mine = ++turn; set(BubbleView.State.THINK); think(mine, i.getStringExtra("raw"), null, 3.0) }
            }
            registerReceiver(r, IntentFilter("dev.m4roon3d.cadence.TRY"), RECEIVER_EXPORTED); trial = r
        }
    }

    override fun onAccessibilityEvent(e: AccessibilityEvent?) { main.removeCallbacks(look); main.postDelayed(look, 120) }
    override fun onInterrupt() {}

    /** Shows the bubble only while a keyboard is up over an ordinary text box. */
    private fun look() {
        val b = bubble
        if (b != null && b.state == BubbleView.State.THINK) return
        if (b != null && b.state == BubbleView.State.LISTEN) { watch(); return }
        val keyboard = try { windows.firstOrNull { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD } } catch (_: Exception) { null }
        val field = if (keyboard == null) null else field()
        if (keyboard == null || field == null || !field.isEditable || field.isPassword) { hide(); return }
        app = field.packageName?.toString() ?: ""
        val top = Rect().also { keyboard.getBoundsInScreen(it) }.top
        show(top)
    }

    /** Never listens on after the person has moved to something else. */
    private fun watch() {
        main.removeCallbacks(leave)
        if (field()?.packageName?.toString() != app) main.postDelayed(leave, 1500)
    }
    private val leave = Runnable { if (bubble?.state == BubbleView.State.LISTEN && field()?.packageName?.toString() != app) hearing?.stop() }
    private val quiet = Runnable { hearing?.stop() }

    private fun field(): AccessibilityNodeInfo? = try { findFocus(AccessibilityNodeInfo.FOCUS_INPUT) } catch (_: Exception) { null }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun show(keyboardTop: Int) {
        val height = dp(56)
        val y = (keyboardTop - height - dp(10) - prefs.getInt("lift", 0)).coerceAtLeast(dp(40))
        bubble?.let { if (place.y != y) { place.y = y; windowManager.updateViewLayout(it, place) }; return }
        place = WindowManager.LayoutParams(
            dp(56), height, WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply { gravity = Gravity.TOP or (if (prefs.getBoolean("left", false)) Gravity.START else Gravity.END); x = dp(8); this.y = y }
        val v = BubbleView(this, object : BubbleView.Taps {
            override fun talk() = this@BubbleService.talk()
            override fun stop() { hearing?.stop() }
            override fun cancel() = this@BubbleService.cancel()
            override fun drag(dy: Int, left: Boolean) {
                place.y = (place.y + dy).coerceAtLeast(dp(40))
                place.gravity = Gravity.TOP or (if (left) Gravity.START else Gravity.END)
                bubble?.let { windowManager.updateViewLayout(it, place) }
                prefs.edit().putBoolean("left", left).putInt("lift", (keyboardTop - dp(66) - place.y).coerceAtLeast(0)).apply()
            }
        })
        try { windowManager.addView(v, place); bubble = v; wakeBrain() } catch (_: Exception) {}
    }

    private fun hide() { bubble?.let { try { windowManager.removeView(it) } catch (_: Exception) {} }; bubble = null }

    private fun set(state: BubbleView.State) {
        val b = bubble ?: return
        b.state = state
        place.width = dp(if (state == BubbleView.State.LISTEN) 168 else 56)
        windowManager.updateViewLayout(b, place)
    }

    private fun rest() { turn++; main.removeCallbacks(quiet); main.removeCallbacks(leave); hearing = null; set(BubbleView.State.REST); main.removeCallbacks(look); main.postDelayed(look, 200) }
    private fun say(text: String) = Toast.makeText(this, text, Toast.LENGTH_LONG).show()

    private fun settings(): JSONObject = try { JSONObject(File(filesDir, "cadence.json").readText()) } catch (_: Exception) { JSONObject() }

    private fun talk() {
        if (hearing != null) return
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            say("Cadence needs the microphone first."); startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); return
        }
        val s = settings()
        val how = s.optString("engine", "live")
        if (how == "gemini" && s.optString("key").isEmpty()) { say("Add your Gemini key in Cadence first."); return }
        val mine = ++turn
        set(BubbleView.State.LISTEN)
        main.removeCallbacks(quiet); if (how != "gemini") main.postDelayed(quiet, 45_000)
        hearing = Hearing(this, object : Hearing.Events {
            override fun words(text: String, live: String) { main.removeCallbacks(quiet); main.postDelayed(quiet, 45_000) }
            override fun level(value: Float) { bubble?.level(value) }
            override fun failed(message: String) { if (mine == turn) { say(message); rest() } }
            override fun done(text: String?, wav: String?, seconds: Double) {
                if (mine != turn) return
                if (wav == null && text.isNullOrBlank()) { say("Cadence didn't hear any words."); rest(); return }
                set(BubbleView.State.THINK); think(mine, text, wav, seconds)
            }
        }).also { it.start(how, s.optString("lang", "en-IN").ifEmpty { "en-IN" }) }
    }

    private fun cancel() { hearing?.cancel(); rest() }

    // ---- Tidying happens in Dart, the same code the app and a future iPhone version use ----
    private fun wakeBrain() {
        if (engine != null) return
        val e = FlutterEngine(this); engine = e
        brain = MethodChannel(e.dartExecutor.binaryMessenger, "cadence/brain").also {
            it.setMethodCallHandler { call, result -> if (call.method == "ready") { ready = true; result.success(null); waiting.forEach { w -> w() }; waiting.clear() } else result.notImplemented() }
        }
        e.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(FlutterInjector.instance().flutterLoader().findAppBundlePath(), "package:cadence/main.dart", "bubbleMain"))
    }

    private fun think(mine: Int, raw: String?, wav: String?, seconds: Double) {
        wakeBrain()
        val ask = {
            brain?.invokeMethod("finish", mapOf("dir" to filesDir.path, "raw" to raw, "wav" to wav, "secs" to seconds, "app" to app), object : MethodChannel.Result {
                override fun success(r: Any?) {
                    if (mine != turn) return
                    val m = r as? Map<*, *>; val text = m?.get("text") as? String ?: ""; val note = m?.get("note") as? String ?: ""
                    if (text.isNotEmpty()) write(text)
                    if (note.isNotEmpty()) say(note)
                    rest()
                }
                override fun error(code: String, message: String?, details: Any?) = lost()
                override fun notImplemented() = lost()
                private fun lost() { if (mine == turn) { if (!raw.isNullOrBlank()) write(raw) else say("Something went wrong. Try again."); rest() } }
            })
            Unit
        }
        if (ready) ask() else waiting.add(ask)
    }

    // ---- Writing into the text box ----
    private fun write(text: String) {
        val here = field()
        if (here == null || here.isPassword || here.packageName?.toString() != app) { keep(text); say("You moved on, so Cadence copied it. Paste it anywhere."); return }
        // Android 13 and later: type exactly as a keyboard would.
        if (Build.VERSION.SDK_INT >= 33) {
            val line = inputMethod?.currentInputConnection
            if (line != null && inputMethod?.currentInputStarted == true) {
                val before = try { line.getSurroundingText(1, 0, 0)?.let { s -> s.text.take(s.selectionStart).lastOrNull() } } catch (_: Exception) { null }
                line.commitText(join(before, text), 1, null); return
            }
        }
        val f = field()
        if (f != null && f.isEditable && !f.isPassword) {
            val now = if (f.isShowingHintText) "" else f.text?.toString() ?: ""
            val a = f.textSelectionStart.let { if (it < 0) now.length else it.coerceAtMost(now.length) }
            val z = f.textSelectionEnd.let { if (it < 0) now.length else it.coerceIn(a, now.length) }
            val piece = join(now.getOrNull(a - 1), text)
            val ok = f.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, now.substring(0, a) + piece + now.substring(z)) })
            if (ok) {
                f.performAction(AccessibilityNodeInfo.ACTION_SET_SELECTION, Bundle().apply { putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, a + piece.length); putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, a + piece.length) })
                return
            }
        }
        keep(text)
        if (f?.performAction(AccessibilityNodeInfo.ACTION_PASTE) != true) say("Copied. Long press in the text box to paste.")
    }

    private fun keep(text: String) = (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Cadence", text))

    private fun join(before: Char?, text: String) = if (before == null || before.isWhitespace() || before in "([{\"'“‘@#/") text else " $text"

    override fun onUnbind(intent: Intent?): Boolean { shut(); return super.onUnbind(intent) }
    override fun onDestroy() { shut(); super.onDestroy() }
    private fun shut() { trial?.let { unregisterReceiver(it) }; trial = null; main.removeCallbacksAndMessages(null); hearing?.cancel(); hearing = null; hide(); engine?.destroy(); engine = null; brain = null; ready = false }
}

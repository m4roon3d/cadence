package dev.m4roon3d.cadence

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import android.speech.SpeechRecognizer
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var hearing: Hearing? = null
    private var micAnswer: MethodChannel.Result? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "cadence/native")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "dir" -> result.success(filesDir.path)
                "status" -> result.success(mapOf("mic" to hasMic(), "bubble" to bubbleOn(), "device" to Hearing.canHearOnDevice(this), "keyboard" to keyboardOn(), "live" to SpeechRecognizer.isRecognitionAvailable(this)))
                "askMic" -> if (hasMic()) result.success(true) else { micAnswer?.success(false); micAnswer = result; requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 7) }
                "openKeyboards" -> { open(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)); result.success(null) }
                "openBubble" -> { open(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)); result.success(null) }
                "openApp" -> { open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))); result.success(null) }
                "openUrl" -> { open(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url")))); result.success(null) }
                "share" -> { open(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, call.argument<String>("text")), null)); result.success(null) }
                "start" -> { start(channel, call.argument<String>("engine") ?: "live", call.argument<String>("lang") ?: "en-IN"); result.success(null) }
                "stop" -> { hearing?.stop(); result.success(null) }
                "cancel" -> { end(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun start(channel: MethodChannel, engine: String, lang: String) {
        hearing?.cancel()
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        hearing = Hearing(this, object : Hearing.Events {
            override fun words(text: String, live: String) = channel.invokeMethod("words", mapOf("text" to text, "keyboard" to keyboardOn(), "live" to live))
            override fun level(value: Float) = channel.invokeMethod("level", value.toDouble())
            override fun done(text: String?, wav: String?, seconds: Double) { hearing = null; awake(); channel.invokeMethod("done", mapOf("text" to text, "wav" to wav, "secs" to seconds)) }
            override fun failed(message: String) { hearing = null; awake(); channel.invokeMethod("failed", message) }
        }).also { it.start(engine, lang) }
    }

    private fun awake() = window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    private fun end() { hearing?.cancel(); hearing = null; awake() }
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
    }

    override fun onDestroy() { end(); super.onDestroy() }
}

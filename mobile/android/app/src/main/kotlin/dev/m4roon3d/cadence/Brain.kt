package dev.m4roon3d.cadence

import android.annotation.SuppressLint
import android.content.Context
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/** The Dart code that turns speech into writing, shared by the bubble and the voice keyboard. */
@SuppressLint("StaticFieldLeak") // holds the application, never a screen
object Brain {
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var ready = false
    private val waiting = mutableListOf<() -> Unit>()

    fun wake(context: Context) {
        if (engine != null) return
        val app = context.applicationContext
        val e = FlutterEngine(app); engine = e
        channel = MethodChannel(e.dartExecutor.binaryMessenger, "cadence/brain").also {
            it.setMethodCallHandler { call, result ->
                if (call.method != "ready") { result.notImplemented(); return@setMethodCallHandler }
                ready = true; result.success(null)
                val now = waiting.toList(); waiting.clear(); now.forEach { w -> w() }
            }
        }
        e.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(FlutterInjector.instance().flutterLoader().findAppBundlePath(), "package:cadence/main.dart", "brainMain"))
    }

    /** [answer] always runs once, with null if something broke. */
    fun ask(context: Context, method: String, args: Map<String, Any?>, answer: (Map<*, *>?) -> Unit) {
        wake(context)
        val go = {
            channel!!.invokeMethod(method, args + ("dir" to context.filesDir.path), object : MethodChannel.Result {
                override fun success(r: Any?) = answer(r as? Map<*, *>)
                override fun error(code: String, message: String?, details: Any?) = answer(null)
                override fun notImplemented() = answer(null)
            })
        }
        if (ready) go() else waiting.add(go)
    }
}

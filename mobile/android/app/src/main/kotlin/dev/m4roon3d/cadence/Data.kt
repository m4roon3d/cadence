package dev.m4roon3d.cadence

import android.content.Context
import org.json.JSONObject
import java.io.File

/** The same cadence.json the Dart side keeps, for the few things that happen with the app closed. */
object Data {
    fun read(c: Context): JSONObject = try { JSONObject(File(c.filesDir, "cadence.json").readText()) } catch (_: Exception) { JSONObject() }

    @Synchronized fun change(c: Context, fn: (JSONObject) -> Unit) {
        val o = read(c); fn(o)
        val t = File(c.filesDir, "cadence.json.kt"); t.writeText(o.toString()); t.renameTo(File(c.filesDir, "cadence.json"))
    }

    fun todo(o: JSONObject, id: String): JSONObject? {
        val l = o.optJSONArray("todos") ?: return null
        for (i in 0 until l.length()) l.optJSONObject(i)?.let { if (it.optString("id") == id) return it }
        return null
    }
}

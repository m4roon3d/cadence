package dev.m4roon3d.cadence

import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.util.Locale

/**
 * Select text in any app, then "Read aloud" or "Summarise" from the menu.
 * Reading uses the phone's own voice. Summarising sends the text to Gemini.
 */
class ReadActivity : Activity() {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var speaking = false
    private var original = ""
    private var shown = ""
    private var summary = ""
    private var note = ""
    private var working = false
    private var body: LinearLayout? = null

    private val dark get() = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
    private val ground get() = Color.parseColor(if (dark) "#170C1F" else "#FBFAFC")
    private val raise get() = Color.parseColor(if (dark) "#2A1A36" else "#F1EDF5")
    private val ink get() = Color.parseColor(if (dark) "#F7F1FA" else "#24122F")
    private val dim get() = Color.parseColor(if (dark) "#B9A9C4" else "#5F4F6A")
    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun face(w: Int) = try { Typeface.Builder(assets, "flutter_assets/fonts/AnekLatin.ttf").setFontVariationSettings("'wght' $w").setFallback("sans-serif").build() } catch (_: Exception) { null } ?: Typeface.DEFAULT
    private fun shape(c: Int, r: Int) = GradientDrawable().apply { setColor(c); cornerRadius = dp(r).toFloat() }
    private fun label(t: String, size: Float, color: Int = ink, w: Int = 440) = TextView(this).apply { text = t; textSize = size; setTextColor(color); typeface = face(w); setLineSpacing(0f, 1.3f) }
    private fun pill(t: String, solid: Boolean, go: () -> Unit) = label(t, 16f, if (solid) ground else ink, 600).apply {
        gravity = Gravity.CENTER; setPadding(dp(18), 0, dp(18), 0); tag = t.substringBefore(' ')
        background = RippleDrawable(ColorStateList.valueOf(Color.argb(50, 128, 100, 140)), shape(if (solid) ink else raise, 24), shape(Color.WHITE, 24))
        isClickable = true; setOnClickListener { go() }
    }

    override fun onCreate(saved: Bundle?) {
        super.onCreate(saved)
        original = (intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT) ?: intent.getStringExtra(Intent.EXTRA_TEXT) ?: "").toString().trim().take(20000)
        if (original.isEmpty()) { finish(); return }
        shown = original
        val root = FrameLayout(this).apply { setOnClickListener { finish() } }
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setPadding(dp(20), dp(18), dp(20), dp(20)); isClickable = true
            background = GradientDrawable().apply { setColor(ground); cornerRadii = floatArrayOf(dp(28).toFloat(), dp(28).toFloat(), dp(28).toFloat(), dp(28).toFloat(), 0f, 0f, 0f, 0f) }
        }
        body = card
        root.addView(card, FrameLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT, Gravity.BOTTOM))
        setContentView(root)
        card.setOnApplyWindowInsetsListener { v, w -> v.setPadding(dp(20), dp(18), dp(20), dp(20) + w.systemWindowInsetBottom); w }
        tts = TextToSpeech(this) { status ->
            ready = status == TextToSpeech.SUCCESS
            if (!ready) { note = "This phone has no voice for reading aloud. Add one under Settings, Text-to-speech."; draw(); return@TextToSpeech }
            tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) {}
                override fun onDone(id: String?) { if (id == "last") runOnUiThread { speaking = false; draw() } }
                @Deprecated("Deprecated in Java") override fun onError(id: String?) { runOnUiThread { speaking = false; draw() } }
            })
            if (intent.getBooleanExtra("summarise", false) || componentName.className.endsWith("Summarise")) summarise() else speak(shown)
        }
        draw()
    }

    /** The phone's voice for the script the text is written in. */
    private fun voiceFor(t: String): Locale = when {
        t.any { it in '\u0C80'..'\u0CFF' } -> Locale("kn", "IN")
        t.any { it in '\u0900'..'\u097F' } -> Locale("hi", "IN")
        t.any { it in '\u0B80'..'\u0BFF' } -> Locale("ta", "IN")
        t.any { it in '\u0C00'..'\u0C7F' } -> Locale("te", "IN")
        t.any { it in '\u0D00'..'\u0D7F' } -> Locale("ml", "IN")
        else -> Locale("en", "IN")
    }

    private fun speak(t: String) {
        val s = tts ?: return
        if (!ready) return
        s.stop()
        val l = voiceFor(t)
        if (s.setLanguage(l) < TextToSpeech.LANG_AVAILABLE) { s.setLanguage(Locale.getDefault()); note = "There’s no ${l.displayLanguage} voice on this phone, so it’s read in ${Locale.getDefault().displayLanguage}." }
        val max = TextToSpeech.getMaxSpeechInputLength() - 100
        val parts = mutableListOf<String>(); var cur = StringBuilder()
        for (piece in t.split(Regex("(?<=[.!?।])\\s+|\\n+"))) {
            if (cur.length + piece.length > max && cur.isNotEmpty()) { parts.add(cur.toString()); cur = StringBuilder() }
            cur.append(piece.take(max)).append(' ')
        }
        if (cur.isNotBlank()) parts.add(cur.toString())
        parts.forEachIndexed { i, p -> s.speak(p, if (i == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, if (i == parts.size - 1) "last" else "p$i") }
        speaking = parts.isNotEmpty(); draw()
    }

    private fun summarise() {
        if (summary.isNotEmpty()) { shown = summary; speak(shown); return }
        tts?.stop(); speaking = false; working = true; note = ""; draw()
        Brain.ask(this, "summarise", mapOf("text" to original)) { m ->
            working = false
            val t = m?.get("text") as? String ?: ""
            if (t.isEmpty()) { note = m?.get("note") as? String ?: "Something went wrong. Try again."; draw() } else { summary = t.trim(); shown = summary; speak(shown) }
        }
    }

    private fun draw() {
        val card = body ?: return
        card.removeAllViews()
        val head = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        head.addView(label(when { working -> "Summarising"; shown == summary && summary.isNotEmpty() -> "Summary"; else -> "Read aloud" }, 20f, ink, 650), LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f))
        head.addView(label("Close", 16f, dim, 560).apply { setPadding(dp(12), dp(8), 0, dp(8)); isClickable = true; contentDescription = "Close"; setOnClickListener { finish() } })
        card.addView(head)
        if (note.isNotEmpty()) card.addView(label(note, 15f, dim).apply { setPadding(0, dp(6), 0, 0) })
        val text = label(if (working) original else shown, 18f).apply { setTextIsSelectable(true) }
        card.addView(ScrollView(this).apply { addView(text); isVerticalScrollBarEnabled = false }, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(10); height = if (shown.length > 500 || working) dp(260) else WRAP_CONTENT })
        val row = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        row.addView(pill(if (speaking) "Stop reading" else "Read it", true) { if (speaking) { tts?.stop(); speaking = false; draw() } else speak(shown) }, LinearLayout.LayoutParams(0, dp(48), 1f))
        val other = when { working -> null; shown == summary && summary.isNotEmpty() -> pill("Full text", false) { tts?.stop(); speaking = false; shown = original; draw() }; else -> pill("Summarise", false) { summarise() } }
        other?.let { row.addView(it, LinearLayout.LayoutParams(WRAP_CONTENT, dp(48)).apply { leftMargin = dp(8) }) }
        card.addView(row, LinearLayout.LayoutParams(MATCH_PARENT, dp(48)).apply { topMargin = dp(16) })
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) card.postDelayed({ place(card) }, 250)
    }

    /** Debug builds only: says where each button is, for the emulator walk. */
    private fun place(v: View) {
        (v.tag as? String)?.let { val at = IntArray(2); v.getLocationOnScreen(at); Log.d("CadenceTry", "AT $it ${at[0] + v.width / 2} ${at[1] + v.height / 2}") }
        if (v is android.view.ViewGroup) for (i in 0 until v.childCount) place(v.getChildAt(i))
    }

    override fun onDestroy() { tts?.stop(); tts?.shutdown(); super.onDestroy() }
}

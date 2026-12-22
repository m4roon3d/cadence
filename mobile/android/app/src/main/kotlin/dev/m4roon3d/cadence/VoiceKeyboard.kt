package dev.m4roon3d.cadence

import android.Manifest
import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.inputmethodservice.InputMethodService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.util.Log
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.WindowInsets
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import kotlin.math.max
import kotlin.math.min

/**
 * A keyboard with no letters: talk, choose how it should read, check it, put it in.
 * It needs no Accessibility, because Android gives a keyboard the text box it is typing into.
 * It reads that text box only when Rewrite is tapped.
 */
class VoiceKeyboard : InputMethodService() {
    private enum class Step { REST, LISTEN, THINK, PREVIEW, OFF }

    private val main = Handler(Looper.getMainLooper())
    private var step = Step.REST
    private var root: FrameLayout? = null
    private var hearing: Hearing? = null
    private var wave: Wave? = null
    private var words: TextView? = null
    private var turn = 0
    private var trial: BroadcastReceiver? = null

    // What Cadence knows about where it is.
    private var app = ""
    private var secret = false
    private var hasKey = false
    private var engine = "live"
    private var lang = "en-IN"
    private var goBack = true
    private var styles = listOf("fix", "friendly", "professional", "english", "said")
    private var names = listOf("Fix my English", "Friendly", "Professional", "In English", "As I said it")
    private var style = "fix"
    private var bias = listOf<String>()
    private var shared = "" // a message shared to Cadence to reply to
    private var copied = "" // a message on the clipboard
    private var replying = false
    private var editing = "" // selected text that what is said will change
    private var picked = false // whether text is selected right now
    private var held = false // talking while the microphone is held
    private val reply get() = if (replying) shared.ifEmpty { copied } else ""

    // What is being written.
    private var heard = ""
    private var text = ""
    private var note = ""
    private var seconds = 0.0
    private var before = -1 // when rewriting what was already there, how much to replace on each side
    private var after = 0
    private val tried = mutableMapOf<String, String>()

    // ---- Look ----
    private val dark get() = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
    private val marigold = Color.parseColor("#FFB31A")
    private val deep = Color.parseColor("#24122F")
    private val ground get() = Color.parseColor(if (dark) "#170C1F" else "#F1EDF5")
    private val raise get() = Color.parseColor(if (dark) "#2A1A36" else "#FFFFFF")
    private val ink get() = Color.parseColor(if (dark) "#F7F1FA" else "#24122F")
    private val dim get() = Color.parseColor(if (dark) "#B9A9C4" else "#5F4F6A")
    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    private val faces = mutableMapOf<Int, Typeface>()
    private fun face(w: Int) = faces.getOrPut(w) { try { Typeface.Builder(assets, "flutter_assets/fonts/AnekLatin.ttf").setFontVariationSettings("'wght' $w").setFallback("sans-serif").build() } catch (_: Exception) { null } ?: Typeface.DEFAULT }

    private fun label(t: CharSequence, size: Float, color: Int = ink, weight: Int = 440) = TextView(this).apply { text = t; textSize = size; setTextColor(color); typeface = face(weight); includeFontPadding = false; setLineSpacing(0f, 1.22f) }
    private fun shape(color: Int, radius: Int) = GradientDrawable().apply { setColor(color); cornerRadius = dp(radius).toFloat() }
    private fun touch(color: Int, radius: Int) = RippleDrawable(ColorStateList.valueOf(Color.argb(50, 128, 100, 140)), shape(color, radius), shape(Color.WHITE, radius))
    private fun pill(t: String, bg: Int, fg: Int, weight: Int = 560, go: () -> Unit) = label(t, 16f, fg, weight).apply {
        gravity = Gravity.CENTER; minHeight = dp(44); setPadding(dp(17), dp(2), dp(17), 0); background = touch(bg, 22); isClickable = true; isFocusable = true; maxLines = 1
        setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP); go() }; tag = t
    }
    private fun key(icon: Int, name: String, bg: Int = raise, fg: Int = ink, go: () -> Unit) = ImageButton(this).apply {
        setImageResource(icon); imageTintList = ColorStateList.valueOf(fg); contentDescription = name; background = touch(bg, 14); tag = name
        setOnClickListener { it.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP); go() }
    }
    private fun row(vararg v: Pair<View, LinearLayout.LayoutParams>) = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL; v.forEach { addView(it.first, it.second) } }
    private fun size(w: Int, h: Int, weight: Float = 0f, left: Int = 0) = LinearLayout.LayoutParams(if (w > 0) dp(w) else w, if (h > 0) dp(h) else h, weight).apply { leftMargin = dp(left) }

    // ---- Being a keyboard ----
    override fun onCreate() {
        super.onCreate(); Brain.wake(this)
        // Debug builds only: lets the emulator check hand over words without a voice.
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0 && Build.VERSION.SDK_INT >= 33) {
            trial = object : BroadcastReceiver() { override fun onReceive(c: Context, i: Intent) { write(i.getStringExtra("raw") ?: "", null, 3.0) } }
            registerReceiver(trial, IntentFilter("dev.m4roon3d.cadence.SAY"), RECEIVER_EXPORTED)
        }
    }

    override fun onCreateInputView(): View = object : FrameLayout(this) {
        // The microphone button is gone by the time the finger lifts, so the whole keyboard watches for it.
        override fun dispatchTouchEvent(e: MotionEvent): Boolean {
            if (held && (e.actionMasked == MotionEvent.ACTION_UP || e.actionMasked == MotionEvent.ACTION_CANCEL)) { held = false; hearing?.stop() }
            return super.dispatchTouchEvent(e)
        }
    }.also {
        root = it
        it.setOnApplyWindowInsetsListener { v, w ->
            val b = if (Build.VERSION.SDK_INT >= 30) w.getInsets(WindowInsets.Type.navigationBars()).bottom else @Suppress("DEPRECATION") w.systemWindowInsetBottom
            v.setPadding(0, 0, 0, b); w
        }
        it.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(v: View) = v.requestApplyInsets()
            override fun onViewDetachedFromWindow(v: View) {}
        })
        draw()
    }

    override fun onEvaluateFullscreenMode() = false

    override fun onStartInputView(info: EditorInfo, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        root?.requestApplyInsets()
        val from = info.packageName ?: ""
        if (from != app) { forget(); app = from }
        val kind = info.inputType and InputType.TYPE_MASK_CLASS; val sort = info.inputType and InputType.TYPE_MASK_VARIATION
        val password = (kind == InputType.TYPE_CLASS_TEXT && sort in listOf(InputType.TYPE_TEXT_VARIATION_PASSWORD, InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD, InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD)) || (kind == InputType.TYPE_CLASS_NUMBER && sort == InputType.TYPE_NUMBER_VARIATION_PASSWORD)
        secret = info.imeOptions and EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING != 0
        if (password) { stopHearing(); go(Step.OFF) } else if (step == Step.OFF || !restarting) { if (step != Step.PREVIEW && step != Step.THINK && step != Step.LISTEN) go(Step.REST) }
        copied = clip(); if (shared.isEmpty() && copied.isEmpty()) replying = false
        learn()
    }

    /** A message copied in the last ten minutes, to offer as something to reply to. The keyboard in use may read the clipboard. */
    private fun clip(): String = try {
        val c = getSystemService(ClipboardManager::class.java).primaryClip
        val fresh = c != null && System.currentTimeMillis() - c.description.timestamp < 10 * 60_000
        if (!fresh || c!!.description.extras?.getBoolean("android.content.extra.IS_SENSITIVE") == true) "" else c.getItemAt(0)?.coerceToText(this)?.toString()?.trim()?.take(4000) ?: ""
    } catch (_: Exception) { "" }

    override fun onFinishInputView(finishing: Boolean) {
        // Never listen when the keyboard is out of sight.
        if (step == Step.LISTEN) { stopHearing(); go(Step.REST) }
        super.onFinishInputView(finishing)
    }

    override fun onDestroy() { trial?.let { unregisterReceiver(it) }; stopHearing(); super.onDestroy() }

    private fun learn() = Brain.ask(this, "about", mapOf("app" to app)) { m ->
        if (m == null) return@ask
        hasKey = m["key"] == true; engine = m["engine"] as? String ?: "live"; lang = m["lang"] as? String ?: "en-IN"; goBack = m["back"] != false
        styles = (m["styles"] as? List<*>)?.map { "$it" } ?: styles; names = (m["names"] as? List<*>)?.map { "$it" } ?: names
        bias = (m["bias"] as? List<*>)?.map { "$it" } ?: bias
        val was = shared; shared = m["reply"] as? String ?: ""
        if (shared.isNotEmpty() && shared != was && step == Step.REST) replying = true
        if (shared.isEmpty() && was.isNotEmpty() && copied.isEmpty()) replying = false
        if (step == Step.REST || step == Step.OFF) { style = m["style"] as? String ?: style; draw() }
    }

    private fun forget() { turn++; stopHearing(); editing = ""; heard = ""; text = ""; note = ""; before = -1; after = 0; tried.clear(); if (step != Step.OFF) step = Step.REST }
    private fun stopHearing() { hearing?.cancel(); hearing = null }
    private fun go(s: Step) { step = s; draw() }
    private fun openApp() { startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }

    /** Back to the keyboard they came from, or failing that, the first ordinary one they use. */
    private fun leave() {
        if (Build.VERSION.SDK_INT >= 28 && switchToPreviousInputMethod()) return
        val m = getSystemService(InputMethodManager::class.java)
        val usual = m.enabledInputMethodList.firstOrNull { k -> k.packageName != packageName && (k.subtypeCount == 0 || (0 until k.subtypeCount).any { k.getSubtypeAt(it).mode == "keyboard" }) }
        if (usual == null) { m.showInputMethodPicker(); return }
        try { switchInputMethod(usual.id) } catch (_: Exception) { m.showInputMethodPicker() }
    }

    // ---- Talking ----
    private fun talk(hold: Boolean = false) {
        held = false
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) { note = "Allow the microphone in Cadence first."; draw(); openApp(); return }
        if (engine == "gemini" && !hasKey) { note = "Add your Gemini key in Cadence first."; draw(); return }
        val keepStyle = style; forget(); style = keepStyle
        // With text selected, what is said is an instruction for it: "make it shorter", "put it in Hindi".
        editing = if (hasKey) currentInputConnection?.getSelectedText(0)?.toString()?.takeIf { it.isNotBlank() } ?: "" else ""
        val mine = turn
        go(Step.LISTEN); held = hold
        hearing = Hearing(this, object : Hearing.Events {
            override fun words(text: String, live: String) { if (mine == turn) words?.let { it.text = "$text $live".trim().ifEmpty { "Listening" }; (it.parent as? ScrollView)?.post { (it.parent as? ScrollView)?.fullScroll(View.FOCUS_DOWN) } } }
            override fun level(value: Float) { wave?.add(value) }
            override fun failed(message: String) { if (mine == turn) { hearing = null; held = false; note = message; go(Step.REST) } }
            override fun done(text: String?, wav: String?, seconds: Double) {
                if (mine != turn) return
                hearing = null; held = false
                if (wav == null && text.isNullOrBlank()) { note = "Cadence didn't hear any words."; go(Step.REST) } else if (editing.isNotEmpty()) change(text, wav) else write(text, wav, seconds)
            }
        }).also { it.start(engine, lang, bias) }
    }

    private fun write(raw: String?, wav: String?, secs: Double) {
        val mine = ++turn; val how = style; seconds = secs; heard = raw ?: ""; note = ""; tried.clear(); go(Step.THINK)
        Brain.ask(this, "finish", mapOf("raw" to raw, "wav" to wav, "secs" to secs, "app" to app, "style" to how, "keep" to false, "private" to secret, "reply" to reply)) { m ->
            if (mine != turn) return@ask
            text = m?.get("text") as? String ?: raw ?: ""; note = m?.get("note") as? String ?: ""; (m?.get("heard") as? String)?.let { if (it.isNotEmpty()) heard = it }
            if (text.isEmpty()) go(Step.REST) else { if (note.isEmpty()) tried[how] = text; go(Step.PREVIEW) }
        }
    }

    /** Changes the selected text the way the person asked. */
    private fun change(raw: String?, wav: String?) {
        val mine = ++turn; val was = editing; go(Step.THINK)
        Brain.ask(this, "edit", mapOf("text" to was, "raw" to raw, "wav" to wav, "app" to app)) { m ->
            if (mine != turn) return@ask
            val t = m?.get("text") as? String ?: ""
            note = m?.get("note") as? String ?: ""; editing = was; heard = was
            if (t.isEmpty()) { if (note.isEmpty()) note = "Something went wrong. Try again."; editing = ""; go(Step.REST) } else { text = t; go(Step.PREVIEW) }
        }
    }

    override fun onUpdateSelection(oldStart: Int, oldEnd: Int, newStart: Int, newEnd: Int, candStart: Int, candEnd: Int) {
        super.onUpdateSelection(oldStart, oldEnd, newStart, newEnd, candStart, candEnd)
        val now = newStart != newEnd
        if (now != picked) { picked = now; if (step == Step.REST) draw() }
    }

    private fun choose(s: String) {
        if (s != "said" && !hasKey) { note = "Add your Gemini key in Cadence to fix grammar and tone."; draw(); return }
        style = s; Brain.ask(this, "choose", mapOf("app" to app, "style" to s)) {}
        if (step != Step.PREVIEW) { draw(); return }
        tried[s]?.let { text = it; note = ""; draw(); return }
        restyle()
    }

    private fun restyle() {
        val mine = ++turn; val how = style; val old = text; go(Step.THINK)
        Brain.ask(this, "restyle", mapOf("heard" to heard, "app" to app, "style" to how, "reply" to if (before >= 0) "" else reply)) { m ->
            if (mine != turn) return@ask
            val t = m?.get("text") as? String ?: ""
            if (t.isEmpty()) { text = old; note = m?.get("note") as? String ?: "Something went wrong. Try again." } else { text = t; note = ""; tried[how] = t }
            go(if (text.isEmpty()) Step.REST else Step.PREVIEW)
        }
    }

    /** Improves what is already in the text box, or only the part that is selected. */
    private fun rewrite() {
        if (!hasKey) { note = "Add your Gemini key in Cadence to fix grammar and tone."; draw(); return }
        val line = currentInputConnection ?: return
        val picked = line.getSelectedText(0)?.toString() ?: ""
        val a = line.getTextBeforeCursor(4000, 0)?.toString() ?: ""; val z = line.getTextAfterCursor(4000, 0)?.toString() ?: ""
        val all = picked.ifBlank { a + z }
        if (all.isBlank()) { note = "There's nothing written here yet."; draw(); return }
        val keepStyle = if (style == "said") "fix" else style; forget(); style = keepStyle
        heard = all; if (picked.isBlank()) { before = a.length; after = z.length }
        restyle()
    }

    /** With [send], presses the app's send action too, or Enter where there is none. */
    private fun insert(send: Boolean = false) {
        val line = currentInputConnection ?: return
        line.beginBatchEdit()
        if (before >= 0) line.deleteSurroundingText(before, after)
        val last = if (before >= 0) null else line.getTextBeforeCursor(1, 0)?.lastOrNull()
        val gap = if (editing.isNotEmpty() || last == null || last.isWhitespace() || last in "([{\"'“‘@#/") "" else " "
        line.commitText(gap + text, 1)
        line.endBatchEdit()
        if (send) { buzz(); enter(true) }
        val answered = reply.isNotEmpty()
        if (!secret && editing.isEmpty()) Brain.ask(this, "keep", mapOf("app" to app, "heard" to heard, "text" to text, "secs" to seconds, "replied" to answered)) { TalkWidget.update(this) }
        else if (answered) Brain.ask(this, "unreply", emptyMap()) {}
        if (answered) { replying = false; shared = "" }
        forget(); go(Step.REST)
        if (goBack) leave()
    }

    private fun erase() {
        val line = currentInputConnection ?: return
        if (!line.getSelectedText(0).isNullOrEmpty()) line.commitText("", 1) else line.deleteSurroundingTextInCodePoints(1, 0)
    }

    private fun buzz() { root?.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS) }

    private fun enter(send: Boolean = false) {
        val o = currentInputEditorInfo?.imeOptions ?: 0; val act = o and EditorInfo.IME_MASK_ACTION
        if (send && act in listOf(EditorInfo.IME_ACTION_SEND, EditorInfo.IME_ACTION_GO, EditorInfo.IME_ACTION_SEARCH, EditorInfo.IME_ACTION_DONE)) { currentInputConnection?.performEditorAction(act); return }
        if (o and EditorInfo.IME_FLAG_NO_ENTER_ACTION == 0 && act != EditorInfo.IME_ACTION_NONE && act != EditorInfo.IME_ACTION_UNSPECIFIED) currentInputConnection?.performEditorAction(act)
        else sendDownUpKeyEvents(KeyEvent.KEYCODE_ENTER)
    }

    // ---- Drawing ----
    private fun draw() {
        val r = root ?: return
        r.removeAllViews(); wave = null; words = null
        r.setBackgroundColor(if (step == Step.LISTEN) marigold else ground)
        val page = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(12), dp(10), dp(12), dp(10)) }
        r.addView(page, FrameLayout.LayoutParams(MATCH_PARENT, dp(300)))
        when (step) {
            Step.REST -> { page.addView(chips(), size(MATCH_PARENT, WRAP_CONTENT)); page.addView(rest(), size(MATCH_PARENT, 0, 1f)); page.addView(keys(), size(MATCH_PARENT, 50)) }
            Step.LISTEN -> listen(page)
            Step.THINK -> think(page)
            Step.PREVIEW -> preview(page)
            Step.OFF -> off(page)
        }
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) r.postDelayed({ place(r) }, 250)
    }

    /** Debug builds only: says where each button is, so the emulator check can press it. */
    private fun place(v: View) {
        (v.tag as? String)?.let { val at = IntArray(2); v.getLocationOnScreen(at); Log.d("CadenceTry", "AT ${it.replace(' ', '_')} ${at[0] + v.width / 2} ${at[1] + v.height / 2}") }
        if (v is android.view.ViewGroup) for (i in 0 until v.childCount) place(v.getChildAt(i))
    }

    private fun chips() = HorizontalScrollView(this).apply {
        isHorizontalScrollBarEnabled = false; clipToPadding = false
        val line = LinearLayout(context)
        styles.forEachIndexed { i, s ->
            val on = s == style && (hasKey || s == "said") || (!hasKey && s == "said")
            line.addView(pill(names.getOrElse(i) { s }, if (on) ink else raise, if (on) ground else if (!hasKey && s != "said") dim else ink) { choose(s) }.apply { isSelected = on }, size(WRAP_CONTENT, WRAP_CONTENT, 0f, if (i == 0) 0 else 7))
            if (on) post { scrollTo(max(0, (line.getChildAt(i)?.left ?: 0) - dp(40)), 0) }
        }
        addView(line)
    }

    private fun rest() = LinearLayout(this).apply {
        gravity = Gravity.CENTER; orientation = LinearLayout.VERTICAL
        addView(key(R.drawable.ic_mic, "Talk", marigold, deep) { talk() }.apply {
            background = touch(marigold, 41); scaleType = android.widget.ImageView.ScaleType.FIT_CENTER; setPadding(dp(23), dp(23), dp(23), dp(23))
            setOnLongClickListener { performHapticFeedback(HapticFeedbackConstants.LONG_PRESS); talk(true); true }
        }, LinearLayout.LayoutParams(dp(82), dp(82)))
        addView(label(note.ifEmpty { if (picked && hasKey) "Say how to change what's selected" else "Tap and talk, or hold" }, 16f, if (note.isEmpty()) dim else ink).apply { gravity = Gravity.CENTER; maxLines = 3 }, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply { topMargin = dp(11) })
        val them = shared.ifEmpty { copied }
        if (them.isNotEmpty() && hasKey) {
            val t = if (replying) "Replying to: ${them.replace('\n', ' ')}" else if (shared.isNotEmpty()) "Reply to the shared message" else "Reply to the copied message"
            addView(pill(t, if (replying) ink else raise, if (replying) ground else ink, 520) { replying = !replying; draw() }.apply {
                tag = "Reply"; maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END; textSize = 14f; isSelected = replying
                contentDescription = if (replying) "Replying to: $them. Tap to stop replying" else t
            }, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply { topMargin = dp(10) })
        }
    }

    private fun keys(): View {
        val back = key(R.drawable.ic_keyboard, "Back to my keyboard") { leave() }
        val redo = pill("Rewrite", raise, ink) { rewrite() }.apply { contentDescription = "Rewrite what's in the text box" }
        val space = pill("space", raise, dim, 440) { currentInputConnection?.commitText(" ", 1) }
        val del = key(R.drawable.ic_erase, "Delete") { erase() }.also { hold(it) }
        return row(back to size(54, 48), redo to size(WRAP_CONTENT, 48, 0f, 6), space to size(0, 48, 1f, 6), del to size(54, 48, 0f, 6), key(R.drawable.ic_enter, "Enter") { enter() } to size(54, 48, 0f, 6))
    }

    @SuppressLint("ClickableViewAccessibility") // the click still does one delete
    private fun hold(v: View) {
        val again = object : Runnable { override fun run() { erase(); main.postDelayed(this, 55) } }
        v.setOnTouchListener { _, e ->
            when (e.actionMasked) { MotionEvent.ACTION_DOWN -> main.postDelayed(again, 420); MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> main.removeCallbacks(again) }
            false
        }
    }

    private fun listen(page: LinearLayout) {
        words = label("Listening", 23f, deep, 560)
        page.addView(ScrollView(this).apply { addView(words); isVerticalScrollBarEnabled = false; setPadding(dp(8), dp(8), dp(8), 0) }, size(MATCH_PARENT, 0, 1f))
        wave = Wave(this, deep)
        val stop = View(this).apply { background = shape(marigold, 6) }
        val round = FrameLayout(this).apply { background = shape(deep, 36); addView(stop, FrameLayout.LayoutParams(dp(24), dp(24), Gravity.CENTER)); contentDescription = "Finish talking"; tag = "Finish"; isClickable = true; isFocusable = true; setOnClickListener { performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP); hearing?.stop() } }
        page.addView(row(key(R.drawable.ic_close, "Cancel", Color.TRANSPARENT, deep) { forget(); go(Step.REST) } to size(54, 54), wave!! to size(0, 54, 1f, 6), round to size(72, 72, 0f, 14)), size(MATCH_PARENT, 76))
    }

    private fun think(page: LinearLayout) {
        page.addView(chips(), size(MATCH_PARENT, WRAP_CONTENT))
        val what = if (style == "said" || !hasKey) "Tidying up" else when (style) { "fix" -> "Fixing your English"; "friendly" -> "Making it friendly"; "professional" -> "Making it professional"; "english" -> "Writing it in English"; "kannada" -> "Writing it in Kannada"; "hindi" -> "Writing it in Hindi"; else -> names.getOrNull(styles.indexOf(style))?.let { "Writing it: $it" } ?: "Writing it" }
        page.addView(LinearLayout(this).apply { gravity = Gravity.CENTER; orientation = LinearLayout.VERTICAL; addView(label(what, 20f, ink, 600)); if (heard.isNotEmpty()) addView(label(heard, 16f, dim).apply { maxLines = 3; gravity = Gravity.CENTER; ellipsize = android.text.TextUtils.TruncateAt.END; setPadding(dp(12), dp(10), dp(12), 0) }) }, size(MATCH_PARENT, 0, 1f))
        page.addView(row(pill("Cancel", raise, ink) { forget(); go(Step.REST) } to size(0, 48, 1f)), size(MATCH_PARENT, 50))
    }

    private fun preview(page: LinearLayout) {
        page.addView(chips(), size(MATCH_PARENT, WRAP_CONTENT))
        val card = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(16), dp(14), dp(16), dp(12)) }
        if (note.isNotEmpty()) card.addView(label(note, 14f, dim, 520).apply { setPadding(0, 0, 0, dp(8)) })
        card.addView(label(text, 19f, ink, 460).apply { contentDescription = "Preview: $text" })
        if (heard.isNotEmpty() && heard.trim() != text.trim()) card.addView(label((if (before >= 0) "Before: " else "You said: ") + heard, 14f, dim).apply { setPadding(0, dp(10), 0, 0) })
        page.addView(ScrollView(this).apply { background = shape(raise, 18); clipToOutline = true; addView(card) }, size(MATCH_PARENT, 0, 1f).apply { topMargin = dp(8); bottomMargin = dp(8) })
        page.addView(row(
            key(R.drawable.ic_close, "Discard") { forget(); go(Step.REST) } to size(54, 50),
            key(R.drawable.ic_mic, "Say it again") { talk() } to size(54, 50, 0f, 6),
            pill(if (before >= 0 || editing.isNotEmpty()) "Replace it" else "Put it in", ink, ground, 620) { insert() }.apply {
                tag = "Insert"; textSize = 17f
                if (before < 0) { setOnLongClickListener { insert(send = true); true }; contentDescription = "Put it in. Hold to send" }
            } to size(0, 50, 1f, 6)), size(MATCH_PARENT, 50))
    }

    private fun off(page: LinearLayout) {
        page.addView(LinearLayout(this).apply { gravity = Gravity.CENTER; addView(label("Cadence stays off in password boxes.", 18f, ink, 560).apply { gravity = Gravity.CENTER }) }, size(MATCH_PARENT, 0, 1f))
        page.addView(row(pill("Back to my keyboard", ink, ground, 620) { leave() } to size(0, 50, 1f)), size(MATCH_PARENT, 50))
    }

    private class Wave(c: Context, color: Int) : View(c) {
        private val v = FloatArray(60); private val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color; strokeCap = Paint.Cap.ROUND }
        private val d = resources.displayMetrics.density
        fun add(x: Float) { System.arraycopy(v, 1, v, 0, v.size - 1); v[v.size - 1] = x; invalidate() }
        override fun onDraw(c: Canvas) {
            p.strokeWidth = 3.4f * d; val n = min(v.size, (width / (7 * d)).toInt()); if (n < 2) return
            val s = (width - 4 * d) / (n - 1)
            for (i in 0 until n) { p.alpha = 70 + 185 * i / n; val h = 1 * d + v[v.size - n + i] * (height / 2f - 4 * d); c.drawLine(2 * d + i * s, height / 2f - h, 2 * d + i * s, height / 2f + h, p) }
        }
    }
}

package dev.m4roon3d.cadence

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import kotlin.math.abs
import kotlin.math.sin

/** Tap to talk, tap again to finish. Or hold while talking. Drag to move it. */
@SuppressLint("ViewConstructor")
class BubbleView(context: Context, private val taps: Taps) : View(context) {
    enum class State { REST, LISTEN, THINK }
    interface Taps { fun talk(); fun stop(); fun cancel(); fun drag(dy: Int, left: Boolean) }

    private val d = resources.displayMetrics.density
    private val marigold = context.getColor(R.color.marigold)
    private val ink = context.getColor(R.color.ink)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val box = RectF()
    private val myna = context.getDrawable(R.drawable.myna)!!
    private val levels = FloatArray(13)

    var state = State.REST
        set(v) {
            field = v; levels.fill(0f)
            contentDescription = when (v) { State.REST -> "Talk with Cadence"; State.LISTEN -> "Finish talking"; State.THINK -> "Cadence is writing" }
            invalidate()
        }

    init { contentDescription = "Talk with Cadence"; elevation = 6 * d }

    fun level(v: Float) { System.arraycopy(levels, 1, levels, 0, levels.size - 1); levels[levels.size - 1] = v; invalidate() }

    override fun onDraw(c: Canvas) {
        val p = 3 * d; box.set(p, p, width - p, height - p)
        paint.color = marigold; c.drawRoundRect(box, box.height() / 2, box.height() / 2, paint)
        paint.color = ink
        val mid = height / 2f
        when (state) {
            State.REST -> { // the artwork has the launcher's margins, so draw it larger than the circle
                val s = (height * 0.80f).toInt(); val o = (height - s * 1.5f) / 2
                myna.setBounds(o.toInt(), o.toInt(), (o + s * 1.5f).toInt(), (o + s * 1.5f).toInt()); myna.draw(c)
            }
            State.LISTEN -> {
                paint.strokeWidth = 2.4f * d; paint.strokeCap = Paint.Cap.ROUND
                val x = 27 * d; val r = 5.5f * d; c.drawLine(x - r, mid - r, x + r, mid + r, paint); c.drawLine(x - r, mid + r, x + r, mid - r, paint)
                paint.strokeWidth = 3.2f * d
                val from = 48 * d; val step = (width - 48 * d - 56 * d) / (levels.size - 1)
                for (i in levels.indices) { val h = 1 * d + levels[i] * 13 * d; c.drawLine(from + i * step, mid - h, from + i * step, mid + h, paint) }
                c.drawCircle(width - 28 * d, mid, 18 * d, paint)
                paint.color = marigold; box.set(width - 34 * d, mid - 6 * d, width - 22 * d, mid + 6 * d); c.drawRoundRect(box, 3 * d, 3 * d, paint)
            }
            State.THINK -> {
                val t = System.currentTimeMillis() / 160.0
                for (i in -1..1) c.drawCircle(width / 2f + i * 11 * d, mid + (sin(t + i) * 3 * d).toFloat(), 3.4f * d, paint)
                postInvalidateOnAnimation()
            }
        }
    }

    private var downX = 0f; private var downY = 0f; private var lastY = 0f
    private var dragging = false; private var held = false
    private val slop = ViewConfiguration.get(context).scaledTouchSlop * 1.5f
    private val hold = Runnable { held = true; performHapticFeedback(HapticFeedbackConstants.LONG_PRESS); taps.talk() }

    @SuppressLint("ClickableViewAccessibility") // performClick is called for taps below
    override fun onTouchEvent(e: MotionEvent): Boolean {
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> { downX = e.rawX; downY = e.rawY; lastY = e.rawY; dragging = false; held = false; if (state == State.REST) postDelayed(hold, 320) }
            MotionEvent.ACTION_MOVE -> if (!held && state == State.REST && (dragging || abs(e.rawY - downY) > slop || abs(e.rawX - downX) > slop)) {
                dragging = true; removeCallbacks(hold)
                taps.drag((e.rawY - lastY).toInt(), e.rawX < resources.displayMetrics.widthPixels / 2); lastY = e.rawY
            }
            MotionEvent.ACTION_UP -> {
                removeCallbacks(hold)
                if (held) { performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP); taps.stop() }
                else if (!dragging) { if (state == State.LISTEN && e.x < 46 * d) taps.cancel() else performClick() }
            }
            MotionEvent.ACTION_CANCEL -> { removeCallbacks(hold); if (held) taps.stop() }
        }
        return true
    }

    override fun performClick(): Boolean {
        super.performClick(); performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        when (state) { State.REST -> taps.talk(); State.LISTEN -> taps.stop(); State.THINK -> {} }
        return true
    }
}

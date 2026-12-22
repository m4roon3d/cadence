package dev.m4roon3d.cadence

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread
import kotlin.math.min
import kotlin.math.sqrt

/**
 * One recording. Three ways of hearing:
 *   live    the phone's speech service, usually Google's
 *   device  Android's on-device speech, which never sends audio anywhere
 *   gemini  records to a file that Dart sends to Gemini with the person's own key
 * All callbacks arrive on the main thread, and exactly one of done or failed ends a recording.
 */
class Hearing(private val context: Context, private val events: Events) {
    interface Events {
        fun words(text: String, live: String)
        fun level(value: Float)
        fun done(text: String?, wav: String?, seconds: Double)
        fun failed(message: String)
    }

    private val main = Handler(Looper.getMainLooper())
    private var recognizer: SpeechRecognizer? = null
    private var recorder: AudioRecord? = null
    private var intent: Intent? = null
    private var settled = ""
    private var partial = ""
    private var startedAt = 0L
    private var openedAt = 0L
    private var quickEnds = 0
    private var stopping = false
    private var over = false
    private var onDevice = false
    @Volatile private var recording = false
    @Volatile private var keep = true

    val seconds get() = (System.currentTimeMillis() - startedAt) / 1000.0

    private var bias: List<String> = emptyList()
    private var lang = "en-IN"

    /** [hints] are names and words the speech service should expect. */
    fun start(engine: String, language: String, hints: List<String> = emptyList()) {
        startedAt = System.currentTimeMillis(); bias = hints.take(100); lang = language
        if (engine == "gemini") record() else listen(engine == "device", language)
    }

    fun stop() {
        if (stopping || over) return
        stopping = true
        if (recorder != null) { recording = false; return }
        val r = recognizer
        if (r == null) { finish(); return }
        r.stopListening()
        main.postDelayed({ finish() }, 2500) // some services never answer a stop
    }

    fun cancel() {
        over = true; keep = false; recording = false; endSide()
        main.removeCallbacksAndMessages(null)
        recognizer?.destroy(); recognizer = null
    }

    // ---- Phone speech ----
    private fun listen(device: Boolean, language: String) {
        onDevice = device
        recognizer = when {
            device && canHearOnDevice(context) && Build.VERSION.SDK_INT >= 31 -> SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
            device -> { fail("This phone has no on-device speech. Choose another way to listen in Settings."); return }
            !SpeechRecognizer.isRecognitionAvailable(context) -> { fail("This phone has no speech service. Install Google's Speech Recognition, or use Gemini."); return }
            else -> SpeechRecognizer.createSpeechRecognizer(context)
        }
        intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, context.packageName)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 6000L)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 6000L)
            if (device) putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            if (Build.VERSION.SDK_INT >= 33) putExtra(RecognizerIntent.EXTRA_ENABLE_FORMATTING, RecognizerIntent.FORMATTING_OPTIMIZE_QUALITY)
            if (Build.VERSION.SDK_INT >= 33 && bias.isNotEmpty()) putExtra(RecognizerIntent.EXTRA_BIASING_STRINGS, ArrayList(bias))
        }
        recognizer?.setRecognitionListener(listener)
        open()
    }

    private fun open() {
        if (over || stopping) return
        openedAt = System.currentTimeMillis()
        recognizer?.startListening(intent)
    }

    private fun settle(text: String?) {
        val t = (if (text.isNullOrBlank()) partial else text).trim()
        if (t.isNotEmpty()) settled = if (settled.isEmpty()) t else "$settled $t"
        partial = ""
        events.words(settled, "")
    }

    private val listener = object : RecognitionListener {
        private fun best(b: Bundle?) = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()

        override fun onPartialResults(b: Bundle?) { if (over) return; best(b)?.let { if (it.isNotBlank()) { partial = it; events.words(settled, it) } } }
        override fun onResults(b: Bundle?) { if (over) return; settle(best(b)); again() }
        override fun onRmsChanged(rms: Float) { if (!over) events.level(((rms + 2f) / 12f).coerceIn(0f, 1f)) }

        override fun onError(error: Int) {
            if (over) return
            if (stopping) { settle(null); finish(); return }
            when (error) {
                // A pause, not a problem: keep listening.
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT, SpeechRecognizer.ERROR_CLIENT, SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> { settle(null); again() }
                else -> { settle(null); if (settled.isNotEmpty()) { stopping = true; finish() } else fail(explain(error)) }
            }
        }

        private fun again() {
            if (stopping) { finish(); return }
            quickEnds = if (System.currentTimeMillis() - openedAt < 700) quickEnds + 1 else 0
            if (quickEnds >= 6) { if (settled.isNotEmpty()) { stopping = true; finish() } else fail("Listening kept stopping. Check that no other app is using the microphone."); return }
            main.postDelayed({ open() }, min(1200L, 80L shl quickEnds))
        }

        override fun onReadyForSpeech(b: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onBufferReceived(b: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(type: Int, b: Bundle?) {}
    }

    private fun explain(error: Int): String = when (error) {
        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Cadence can't use the microphone. Allow it in the app's permissions."
        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT, SpeechRecognizer.ERROR_SERVER -> "Live words need a connection. Choose On this phone in Settings to dictate offline."
        SpeechRecognizer.ERROR_AUDIO -> "Another app is using the microphone. Close it and try again."
        12 -> "This phone can't listen in that language. Pick another in Settings."
        13 -> {
            if (onDevice && Build.VERSION.SDK_INT >= 33) intent?.let { recognizer?.triggerModelDownload(it) }
            "Android needs to download this language first. Try again in a few minutes."
        }
        else -> "Listening stopped unexpectedly. Try again."
    }

    private fun finish() {
        if (over) return
        if (partial.isNotEmpty()) settle(null)
        over = true
        main.removeCallbacksAndMessages(null)
        recognizer?.destroy(); recognizer = null
        events.done(settled, null, seconds)
    }

    private fun fail(message: String) {
        if (over) return
        over = true
        main.removeCallbacksAndMessages(null)
        val r = recognizer; recognizer = null
        main.postDelayed({ r?.destroy() }, 500) // leaves time for a language download request to go out
        events.failed(message)
    }

    // ---- Recording to a file, 16 kHz mono ----
    @SuppressLint("MissingPermission") // both callers check first
    private fun record() {
        val rate = 16000
        val size = maxOf(AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT), 6400)
        val r = try { AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, size) } catch (e: Exception) { null }
        if (r == null || r.state != AudioRecord.STATE_INITIALIZED) { r?.release(); fail("The microphone didn't start. Try again."); return }
        recorder = r; recording = true
        try { r.startRecording() } catch (e: IllegalStateException) { r.release(); recorder = null; fail("Another app is using the microphone. Close it and try again."); return }
        val side = Build.VERSION.SDK_INT >= 33 && SpeechRecognizer.isRecognitionAvailable(context)
        if (side) { feeder(); sideListen() }
        val out = File(File(context.filesDir, "clips").apply { mkdirs() }, "${System.currentTimeMillis()}.wav")
        thread(name = "cadence-mic") {
            val buf = ShortArray(800); var bytes = 0
            try {
                RandomAccessFile(out, "rw").use { f ->
                    f.write(ByteArray(44))
                    while (recording && bytes < rate * 2 * 300) { // five minutes at most
                        val n = r.read(buf, 0, buf.size); if (n <= 0) break
                        val b = ByteBuffer.allocate(n * 2).order(ByteOrder.LITTLE_ENDIAN); var sum = 0.0
                        for (i in 0 until n) { b.putShort(buf[i]); val s = buf[i] / 32768.0; sum += s * s }
                        f.write(b.array()); bytes += n * 2
                        if (side) feed.offer(b.array())
                        val level = (sqrt(sum / n) * 7).toFloat().coerceIn(0f, 1f)
                        main.post { if (!over) events.level(level) }
                    }
                    f.seek(0); f.write(header(bytes, rate))
                }
            } catch (_: Exception) { bytes = 0 }
            try { r.stop() } catch (_: IllegalStateException) {}
            r.release()
            feed.offer(ByteArray(0))
            val length = bytes / (rate * 2.0)
            main.post {
                recorder = null
                endSide()
                when {
                    !keep -> out.delete()
                    over -> {}
                    bytes < rate / 2 -> { out.delete(); fail("That was too short to hear. Hold on a little longer.") }
                    else -> { over = true; events.done(null, out.path, length) }
                }
            }
        }
    }

    // ---- Rough live words while recording for Gemini ----
    // The phone's speech service reads a copy of the audio, so the microphone is opened only once. Android 13 and later.
    private val feed = ArrayBlockingQueue<ByteArray>(64)
    @Volatile private var pipe: OutputStream? = null
    private var pipeRead: ParcelFileDescriptor? = null
    private var side: SpeechRecognizer? = null
    private var sideText = ""
    private var sideFails = 0

    private fun feeder() = thread(name = "cadence-feed") {
        while (true) {
            val b = feed.poll(500, TimeUnit.MILLISECONDS) ?: if (recording) continue else break
            if (b.isEmpty()) break
            try { pipe?.write(b) } catch (_: IOException) { pipe = null }
        }
    }

    private fun sideListen() {
        if (Build.VERSION.SDK_INT < 33 || over || stopping || !recording || sideFails >= 4) return
        val (read, write) = try { ParcelFileDescriptor.createPipe().let { it[0] to it[1] } } catch (_: IOException) { return }
        closeSide()
        pipeRead = read; pipe = ParcelFileDescriptor.AutoCloseOutputStream(write)
        val rec = SpeechRecognizer.createSpeechRecognizer(context); side = rec
        val opened = System.currentTimeMillis()
        fun again(fine: Boolean) {
            if (side !== rec) return
            if (!fine && System.currentTimeMillis() - opened < 2000) sideFails++
            main.postDelayed({ if (side === rec) sideListen() }, 120)
        }
        rec.setRecognitionListener(object : RecognitionListener {
            override fun onPartialResults(b: Bundle?) { if (side === rec && !over) best(b)?.let { events.words(sideText, it) } }
            override fun onResults(b: Bundle?) {
                if (side !== rec || over) return
                best(b)?.let { if (it.isNotBlank()) sideText = "$sideText $it".trim() }
                events.words(sideText, ""); again(true)
            }
            override fun onError(error: Int) { if (side === rec && !over) again(error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT) }
            override fun onRmsChanged(rms: Float) {}
            override fun onReadyForSpeech(b: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onBufferReceived(b: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onEvent(type: Int, b: Bundle?) {}
        })
        rec.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, read)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, 16000)
            putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 6000L)
            if (bias.isNotEmpty()) putExtra(RecognizerIntent.EXTRA_BIASING_STRINGS, ArrayList(bias))
        })
    }

    private fun closeSide() {
        side?.destroy(); side = null
        try { pipe?.close() } catch (_: IOException) {}
        pipe = null
        try { pipeRead?.close() } catch (_: IOException) {}
        pipeRead = null
    }

    private fun endSide() { sideFails = 99; closeSide() }

    private fun best(b: Bundle?) = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()

    private fun header(bytes: Int, rate: Int): ByteArray = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN).apply {
        put("RIFF".toByteArray()); putInt(36 + bytes); put("WAVEfmt ".toByteArray()); putInt(16); putShort(1); putShort(1)
        putInt(rate); putInt(rate * 2); putShort(2); putShort(16); put("data".toByteArray()); putInt(bytes)
    }.array()

    companion object {
        fun canHearOnDevice(c: Context) = Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(c)
    }
}

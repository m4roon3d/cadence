package dev.m4roon3d.cadence

import android.content.Context
import android.content.Intent
import android.media.AudioFormat
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.util.concurrent.Executors
import kotlin.concurrent.thread

/**
 * Offline mode: writes out a recording with Android's own on-device speech recognition.
 * The audio never leaves the phone. Needs Android 13, and the language downloaded on the phone.
 */
object LocalHearing {
    private val main = Handler(Looper.getMainLooper())

    fun works(c: Context) = Build.VERSION.SDK_INT >= 33 && SpeechRecognizer.isOnDeviceRecognitionAvailable(c)

    private fun ask(lang: String) = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang).putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)

    /** Whether the language is on the phone ("ready"), can be downloaded ("download"), is downloading ("pending"), or isn't offered ("none"). */
    fun language(c: Context, lang: String, done: (String) -> Unit) {
        if (!works(c)) { done("none"); return }
        val r = SpeechRecognizer.createOnDeviceSpeechRecognizer(c)
        val base = lang.substringBefore('-')
        fun has(l: List<String>) = l.any { it.equals(lang, true) || it.substringBefore('-').equals(base, true) }
        r.checkRecognitionSupport(ask(lang), Executors.newSingleThreadExecutor(), object : RecognitionSupportCallback {
            override fun onSupportResult(s: RecognitionSupport) { main.post { r.destroy(); done(when { has(s.installedOnDeviceLanguages) -> "ready"; has(s.pendingOnDeviceLanguages) -> "pending"; has(s.supportedOnDeviceLanguages) -> "download"; else -> "none" }) } }
            override fun onError(error: Int) { main.post { r.destroy(); done("none") } }
        })
    }

    fun download(c: Context, lang: String) {
        if (!works(c)) return
        val r = SpeechRecognizer.createOnDeviceSpeechRecognizer(c)
        try { r.triggerModelDownload(ask(lang)) } catch (_: Exception) {}
        main.postDelayed({ r.destroy() }, 3000)
    }

    /** Writes out [path]. Calls back with turns of {at, text}, or an error message. Call on the main thread. */
    fun transcribe(c: Context, path: String, lang: String, done: (List<Map<String, String>>?, String?) -> Unit) {
        if (!works(c)) { done(null, "Offline writing-out needs Android 13 and on-device speech."); return }
        thread(name = "cadence-offline") {
            val wav = File(c.cacheDir, "offline.wav")
            val rate = try { AudioImport.decode(File(path), wav) } catch (_: Exception) { 0 }
            main.post { if (rate <= 0) done(null, "This recording couldn't be read.") else hear(c, wav, rate, lang, done) }
        }
    }

    private fun hear(c: Context, wav: File, rate: Int, lang: String, done: (List<Map<String, String>>?, String?) -> Unit) {
        val (read, write) = ParcelFileDescriptor.createPipe().let { it[0] to it[1] }
        val out = mutableListOf<Map<String, String>>()
        val r = SpeechRecognizer.createOnDeviceSpeechRecognizer(c)
        var fed = 0L
        var finished = false
        fun finish(err: String?) {
            if (finished) return
            finished = true; main.removeCallbacksAndMessages(null)
            try { r.destroy() } catch (_: Exception) {}
            try { read.close() } catch (_: IOException) {}
            wav.delete()
            done(if (out.isEmpty() && err != null) null else out, if (out.isEmpty()) err ?: "No speech was found in this recording." else null)
        }
        fun clock(): String { val t = (fed / 2 / rate).toInt(); return if (t >= 3600) "%d:%02d:%02d".format(t / 3600, t % 3600 / 60, t % 60) else "%d:%02d".format(t / 60, t % 60) }
        r.setRecognitionListener(object : RecognitionListener {
            override fun onSegmentResults(b: Bundle) { b.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim()?.takeIf { it.isNotEmpty() }?.let { out.add(mapOf("at" to clock(), "text" to it)) } }
            override fun onEndOfSegmentedSession() = finish(null)
            override fun onResults(b: Bundle?) { b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim()?.takeIf { it.isNotEmpty() }?.let { out.add(mapOf("at" to clock(), "text" to it)) }; finish(null) }
            override fun onError(error: Int) = finish(when (error) {
                SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED, SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "This language isn't on the phone yet. Download it in Settings, under Offline mode."
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> null
                else -> "The phone's speech service stopped ($error). Try again."
            })
            override fun onReadyForSpeech(b: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(v: Float) {}
            override fun onBufferReceived(b: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onPartialResults(b: Bundle?) {}
            override fun onEvent(t: Int, b: Bundle?) {}
        })
        r.startListening(ask(lang).apply {
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, read)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, rate)
            putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
            putExtra(RecognizerIntent.EXTRA_ENABLE_FORMATTING, RecognizerIntent.FORMATTING_OPTIMIZE_QUALITY)
        })
        // Feed the audio a little faster than it was spoken; the pipe holds back when the recognizer is busy.
        thread(name = "cadence-offline-feed") {
            try {
                ParcelFileDescriptor.AutoCloseOutputStream(write).use { o ->
                    RandomAccessFile(wav, "r").use { f ->
                        f.seek(44)
                        val buf = ByteArray(rate / 5 * 2) // 200 ms
                        while (!finished) {
                            val n = f.read(buf); if (n <= 0) break
                            o.write(buf, 0, n); fed += n
                            Thread.sleep(50)
                        }
                    }
                }
            } catch (_: Exception) {}
        }
        // A long recording takes about a quarter of its length, plus a margin.
        main.postDelayed({ finish("Writing it out took too long.") }, wav.length() / 2 / rate * 1000 / 3 + 120_000)
    }
}

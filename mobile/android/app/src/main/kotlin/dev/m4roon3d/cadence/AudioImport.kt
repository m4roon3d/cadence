package dev.m4roon3d.cadence

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Brings in audio shared from WhatsApp or picked from files, in a form Gemini reads:
 * Ogg/Opus, MP3, WAV, FLAC and AAC as they are; AAC inside M4A or MP4 repacked without re-encoding; anything else decoded to WAV.
 */
object AudioImport {
    private val direct = mapOf("ogg" to "audio/ogg", "opus" to "audio/ogg", "oga" to "audio/ogg", "mp3" to "audio/mpeg", "wav" to "audio/wav", "flac" to "audio/flac", "aac" to "audio/aac")

    fun bring(c: Context, uri: Uri, given: String?): Map<String, Any?>? = try {
        val name = c.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null } ?: ""
        val type = (given ?: c.contentResolver.getType(uri) ?: "").lowercase()
        val ext = name.substringAfterLast('.', "").lowercase().ifEmpty {
            when { "ogg" in type || "opus" in type -> "ogg"; "mpeg" in type || "mp3" in type -> "mp3"; "wav" in type -> "wav"; "flac" in type -> "flac"; "aac" in type -> "aac"; else -> "m4a" }
        }
        val id = System.currentTimeMillis().toString(36)
        val dir = File(c.filesDir, "meetings").apply { mkdirs() }
        val raw = File(dir, "$id.$ext")
        c.contentResolver.openInputStream(uri)!!.use { i -> FileOutputStream(raw).use { i.copyTo(it) } }
        val secs = seconds(raw.path)
        val (file, mime) = when {
            direct.containsKey(ext) -> raw to direct[ext]!!
            else -> {
                val aac = File(dir, "$id.aac")
                if (toAdts(raw, aac)) { raw.delete(); aac to "audio/aac" }
                else { val wav = File(dir, "$id.wav"); toWav(raw, wav); raw.delete(); wav to "audio/wav" }
            }
        }
        mapOf("audio" to file.path, "mime" to mime, "secs" to secs, "name" to name.substringBeforeLast('.'))
    } catch (e: Exception) { Log.w("CadenceImport", "couldn't bring in $uri", e); null }

    private fun seconds(path: String): Double = try {
        MediaMetadataRetriever().run { setDataSource(path); val d = extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toDoubleOrNull() ?: 0.0; release(); d / 1000.0 }
    } catch (_: Exception) { 0.0 }

    private fun audioTrack(x: MediaExtractor): Int = (0 until x.trackCount).firstOrNull { x.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true } ?: -1

    /** AAC frames from an MP4 container, each given the 7-byte ADTS header that a raw .aac file needs. */
    private fun toAdts(src: File, dst: File): Boolean {
        val x = MediaExtractor()
        try {
            x.setDataSource(src.path)
            val t = audioTrack(x); if (t < 0) return false
            val f = x.getTrackFormat(t)
            if (f.getString(MediaFormat.KEY_MIME) != MediaFormat.MIMETYPE_AUDIO_AAC) return false
            val rates = intArrayOf(96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350)
            val rate = rates.indexOf(f.getInteger(MediaFormat.KEY_SAMPLE_RATE)); if (rate < 0) return false
            val ch = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            val profile = if (f.containsKey(MediaFormat.KEY_AAC_PROFILE)) f.getInteger(MediaFormat.KEY_AAC_PROFILE) else 2
            x.selectTrack(t)
            val buf = ByteBuffer.allocate(1 shl 16)
            FileOutputStream(dst).use { out ->
                while (true) {
                    val n = x.readSampleData(buf, 0); if (n < 0) break
                    val len = n + 7
                    out.write(byteArrayOf(0xFF.toByte(), 0xF1.toByte(), (((profile - 1) shl 6) + (rate shl 2) + (ch shr 2)).toByte(), (((ch and 3) shl 6) + (len shr 11)).toByte(), ((len and 0x7FF) shr 3).toByte(), (((len and 7) shl 5) + 0x1F).toByte(), 0xFC.toByte()))
                    val b = ByteArray(n); buf.position(0); buf.get(b, 0, n); out.write(b)
                    buf.clear(); x.advance()
                }
            }
            return dst.length() > 0
        } catch (_: Exception) { dst.delete(); return false } finally { x.release() }
    }

    /** Decodes [src] into 16-bit mono WAV for offline mode. Returns the sample rate. */
    fun decode(src: File, dst: File): Int = toWav(src, dst)

    /** Decodes anything Android can play into 16-bit mono WAV, at no more than 16 kHz. Returns the sample rate. */
    private fun toWav(src: File, dst: File): Int {
        val x = MediaExtractor(); x.setDataSource(src.path)
        val t = audioTrack(x); require(t >= 0)
        val f = x.getTrackFormat(t); x.selectTrack(t)
        val codec = MediaCodec.createDecoderByType(f.getString(MediaFormat.KEY_MIME)!!)
        codec.configure(f, null, null, 0); codec.start()
        var rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE); var ch = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        var step = 1; var out = 0L; var k = 0
        RandomAccessFile(dst, "rw").use { w ->
            w.setLength(0); w.write(ByteArray(44))
            val info = MediaCodec.BufferInfo(); var inDone = false
            while (true) {
                if (!inDone) {
                    val i = codec.dequeueInputBuffer(10_000)
                    if (i >= 0) {
                        val n = x.readSampleData(codec.getInputBuffer(i)!!, 0)
                        if (n < 0) { codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); inDone = true } else { codec.queueInputBuffer(i, 0, n, x.sampleTime, 0); x.advance() }
                    }
                }
                val o = codec.dequeueOutputBuffer(info, 10_000)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) { codec.outputFormat.let { rate = it.getInteger(MediaFormat.KEY_SAMPLE_RATE); ch = it.getInteger(MediaFormat.KEY_CHANNEL_COUNT) } }
                if (o >= 0) {
                    step = maxOf(1, rate / 16000)
                    val s = codec.getOutputBuffer(o)!!.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                    val frames = info.size / 2 / ch
                    val bytes = ByteBuffer.allocate(frames / step * 2 + 4).order(ByteOrder.LITTLE_ENDIAN)
                    for (fr in 0 until frames) {
                        if (k++ % step != 0) continue
                        var sum = 0; for (cc in 0 until ch) sum += s.get(fr * ch + cc)
                        bytes.putShort((sum / ch).toShort())
                    }
                    w.write(bytes.array(), 0, bytes.position()); out += bytes.position()
                    codec.releaseOutputBuffer(o, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
            val r = rate / step
            val h = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
            h.put("RIFF".toByteArray()).putInt((36 + out).toInt()).put("WAVE".toByteArray()).put("fmt ".toByteArray()).putInt(16).putShort(1).putShort(1).putInt(r).putInt(r * 2).putShort(2).putShort(16).put("data".toByteArray()).putInt(out.toInt())
            w.seek(0); w.write(h.array())
        }
        codec.stop(); codec.release(); x.release()
        return rate / step
    }
}

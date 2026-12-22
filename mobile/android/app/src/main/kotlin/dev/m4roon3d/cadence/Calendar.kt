package dev.m4roon3d.cadence

import android.content.ContentUris
import android.content.Context
import android.provider.CalendarContract

/** The calendar event happening at a moment, with who was invited. Read only, and only with permission. */
object Calendar {
    fun at(c: Context, at: Long): Map<String, Any?>? = try {
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also { ContentUris.appendId(it, at - 3_600_000L); ContentUris.appendId(it, at + 3_600_000L) }.build()
        var best: Triple<Long, String, Long>? = null
        c.contentResolver.query(uri, arrayOf(CalendarContract.Instances.EVENT_ID, CalendarContract.Instances.TITLE, CalendarContract.Instances.BEGIN, CalendarContract.Instances.END, CalendarContract.Instances.ALL_DAY), null, null, null)?.use { q ->
            while (q.moveToNext()) {
                if (q.getInt(4) == 1) continue
                val begin = q.getLong(2); val end = q.getLong(3)
                if (begin > at + 15 * 60_000L || end < at) continue
                val gap = kotlin.math.abs(begin - at)
                if (best == null || gap < best!!.third) best = Triple(q.getLong(0), q.getString(1) ?: "", gap)
            }
        }
        best?.let { (id, title, _) ->
            val people = mutableListOf<Map<String, String>>()
            c.contentResolver.query(CalendarContract.Attendees.CONTENT_URI, arrayOf(CalendarContract.Attendees.ATTENDEE_NAME, CalendarContract.Attendees.ATTENDEE_EMAIL), "${CalendarContract.Attendees.EVENT_ID}=?", arrayOf(id.toString()), null)?.use { q ->
                while (q.moveToNext()) {
                    val email = q.getString(1) ?: ""
                    val name = (q.getString(0) ?: "").ifBlank { email.substringBefore('@').replace('.', ' ').split(' ').joinToString(" ") { w -> w.replaceFirstChar { it.uppercase() } } }
                    if (email.isNotBlank() || name.isNotBlank()) people.add(mapOf("name" to name, "email" to email))
                }
            }
            mapOf("title" to title, "people" to people)
        }
    } catch (_: Exception) { null }
}

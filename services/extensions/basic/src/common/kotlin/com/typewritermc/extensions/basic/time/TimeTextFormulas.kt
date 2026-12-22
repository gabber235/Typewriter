package com.typewritermc.extensions.basic.time

import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.time.Date
import com.typewritermc.time.TimeZone
import com.typewritermc.time.java
import kotlin.math.abs
import kotlin.time.Duration
import kotlin.time.Instant
import kotlin.time.toJavaInstant

/** Times as players read them, in English wherever they are shown. A duration below zero starts with a minus. */
@TypewriterFormulaProvider
object TimeTextFormulas {
    /** `1d 2h 5m 3s`, without the parts that are zero. A part of a second is left out. */
    val Duration.compact: String
        get() = parts { count, unit -> "$count${unit.first()}" }

    /** `1 day 2 hours 5 minutes`, without the parts that are zero. A part of a second is left out. */
    val Duration.inWords: String
        get() = parts { count, unit -> if (count == 1L) "1 $unit" else "$count ${unit}s" }

    /**
     * `75:03`, all minutes and then the seconds. A second that has begun counts as whole, so a countdown shows `0:00`
     * only once it is over.
     */
    val Duration.countdown: String
        get() {
            val seconds = Math.ceilDiv(inWholeMilliseconds, 1_000L)
            return "${if (seconds < 0) "-" else ""}${abs(seconds) / 60}:${(abs(seconds) % 60).toString().padStart(2, '0')}"
        }

    /** This moment as [pattern] writes it, in local time of [zone]. */
    fun Instant.format(
        pattern: TimePattern,
        zone: TimeZone = TimeZone.UTC,
    ): String = pattern.write(toJavaInstant().atZone(zone.java))

    /** This day as [pattern] writes it. Hours in the pattern are those of its start. */
    fun Date.format(pattern: TimePattern): String = pattern.write(java.atStartOfDay(TimeZone.UTC.java))

    private fun Duration.parts(text: (count: Long, unit: String) -> String): String {
        val seconds = abs(inWholeSeconds)
        val written =
            listOf(seconds / 86_400 to "day", seconds / 3_600 % 24 to "hour", seconds / 60 % 60 to "minute", seconds % 60 to "second")
                .filter { (count, _) -> count > 0 }
                .joinToString(" ") { (count, unit) -> text(count, unit) }
        return if (written.isEmpty()) {
            text(0, "second")
        } else if (isNegative()) {
            "-$written"
        } else {
            written
        }
    }
}

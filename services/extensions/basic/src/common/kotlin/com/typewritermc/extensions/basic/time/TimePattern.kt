package com.typewritermc.extensions.basic.time

import com.typewritermc.types.TypewriterType
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * How a moment or a day is written, in the letters of Java's date patterns: `EEEE d MMMM HH:mm` gives `Thursday 24
 * December 18:00`. The text is English and weeks start on Monday, wherever it runs.
 */
@TypewriterType(id = "712d790f08f14fa0b8f5d41ab7a8c777")
data class TimePattern(
    val pattern: String,
) {
    init {
        val problem = runCatching { DateTimeFormatter.ofPattern(pattern) }.exceptionOrNull()
        require(problem == null) { "`$pattern` is not a time pattern: ${problem?.message}" }
    }

    internal fun write(at: ZonedDateTime): String = DateTimeFormatter.ofPattern(pattern, ENGLISH).format(at)

    private companion object {
        /** English text with the weeks of ISO 8601, which the region Great Britain gives. */
        val ENGLISH: Locale = Locale.forLanguageTag("en-u-rg-gbzzzz")
    }
}

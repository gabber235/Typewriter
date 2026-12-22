package com.typewritermc.time

import com.typewritermc.types.TypewriterType
import java.time.YearMonth
import java.time.ZoneId
import java.time.LocalDate as JavaDate

/** A day on the calendar, the same wherever it is read. Which moments belong to it depends on a [TimeZone]. */
@TypewriterType(id = "72043ebd164045f79b71132a65af2bb8")
data class Date(
    val year: Int,
    val month: Int,
    val day: Int,
) : Comparable<Date> {
    init {
        require(year in 1..9999 && month in 1..12 && day in 1..YearMonth.of(year, month).lengthOfMonth()) {
            "There is no day $day of month $month in the year $year."
        }
    }

    override fun compareTo(other: Date): Int = java.compareTo(other.java)
}

/** The days of a week, which starts on Monday. */
@TypewriterType(id = "5bca25108c444e38972744a804efdc0c")
enum class DayOfWeek { Monday, Tuesday, Wednesday, Thursday, Friday, Saturday, Sunday }

/**
 * A place's rules for local time, by its IANA name such as `Europe/Amsterdam`. Nothing reads the zone of the machine it
 * runs on: what names no zone uses [UTC].
 */
@TypewriterType(id = "2e9536c6d6614f98a2096c4e4d57a0a6")
data class TimeZone(
    val id: String,
) {
    init {
        require(id in KNOWN) { "There is no time zone $id." }
    }

    companion object {
        private val KNOWN: Set<String> = ZoneId.getAvailableZoneIds()

        val UTC: TimeZone = TimeZone("UTC")
    }
}

/** This day in Java's calendar. */
val Date.java: JavaDate get() = JavaDate.of(year, month, day)

/** This zone's rules in Java's calendar. */
val TimeZone.java: ZoneId get() = ZoneId.of(id)

/** This day of Java's calendar. Fails outside the years 1 through 9999. */
fun JavaDate.toDate(): Date = Date(year, monthValue, dayOfMonth)

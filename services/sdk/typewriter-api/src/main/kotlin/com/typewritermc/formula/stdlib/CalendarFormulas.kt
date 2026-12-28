package com.typewritermc.formula.stdlib

import com.typewritermc.expression.operations.portableInstant
import com.typewritermc.formula.EvaluationTime
import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.time.Date
import com.typewritermc.time.DayOfWeek
import com.typewritermc.time.TimeZone
import com.typewritermc.time.java
import com.typewritermc.time.toDate
import java.time.LocalDate
import java.time.ZonedDateTime
import java.time.temporal.TemporalAdjusters
import kotlin.time.Instant
import kotlin.time.toJavaInstant
import java.time.DayOfWeek as JavaDayOfWeek

/** Days and local time. Whatever asks for local time takes a zone, and uses UTC without one. */
@TypewriterFormulaProvider
object CalendarFormulas {
    /** The day it is now. */
    fun today(
        zone: TimeZone = TimeZone.UTC,
        @EvaluationTime now: Instant,
    ): Date = now.date(zone)

    /** The day after today. */
    fun tomorrow(
        zone: TimeZone = TimeZone.UTC,
        @EvaluationTime now: Instant,
    ): Date = now.date(zone).plusDays(1)

    /** The day it is at this moment. */
    fun Instant.date(zone: TimeZone = TimeZone.UTC): Date = local(zone).toLocalDate().toDate()

    /** The hour of the day, from 0 to 23. */
    fun Instant.hour(zone: TimeZone = TimeZone.UTC): Int = local(zone).hour

    /** The day of the week, such as `Monday`. */
    fun Instant.dayOfWeek(zone: TimeZone = TimeZone.UTC): DayOfWeek = local(zone).toLocalDate().weekday

    /** The month, from 1 to 12. */
    fun Instant.month(zone: TimeZone = TimeZone.UTC): Int = local(zone).monthValue

    /**
     * The moment the next day starts, always after this one. That is midnight, or the first moment after it where the
     * clocks skip midnight.
     */
    fun Instant.nextMidnight(zone: TimeZone = TimeZone.UTC): Instant {
        val here = local(zone)
        val start = here.toLocalDate().plusDays(1).atStartOfDay(zone.java)
        // Where the clocks go back over midnight it comes twice, and the first one can lie behind this moment.
        val next = if (start.isAfter(here)) start else start.withLaterOffsetAtOverlap()
        return portableInstant(next.toInstant().toEpochMilli().toBigInteger())
    }

    /** The day of the week, such as `Monday`. */
    @TypewriterFormulaName("dayOfWeek")
    val Date.weekday: DayOfWeek get() = java.weekday

    /** The Monday of its week. */
    val Date.startOfWeek: Date get() = java.with(TemporalAdjusters.previousOrSame(JavaDayOfWeek.MONDAY)).toDate()

    /** The first day of its month. */
    val Date.startOfMonth: Date get() = copy(day = 1)

    /** The day this many days later, or earlier when it is below zero. */
    fun Date.plusDays(days: Int): Date = java.plusDays(days.toLong()).toDate()

    /** Monday comes first and Sunday last, so a weekend is `dayOfWeek >= Saturday`. */
    @TypewriterFormulaName("compareTo")
    fun DayOfWeek.compare(other: DayOfWeek): Int = compareTo(other)

    @TypewriterFormulaName("compareTo")
    fun Date.compare(other: Date): Int = compareTo(other)

    private fun Instant.local(zone: TimeZone): ZonedDateTime = toJavaInstant().atZone(zone.java)

    private val LocalDate.weekday: DayOfWeek get() = DayOfWeek.entries[dayOfWeek.ordinal]
}

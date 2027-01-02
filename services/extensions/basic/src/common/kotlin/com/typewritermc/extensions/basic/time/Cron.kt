package com.typewritermc.extensions.basic.time

import com.typewritermc.time.Recurrence
import com.typewritermc.time.TimeZone
import com.typewritermc.time.java
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import java.time.LocalDate
import java.time.LocalTime
import java.time.Month
import java.time.ZoneId
import kotlin.time.Instant
import kotlin.time.toJavaInstant
import kotlin.time.toKotlinInstant
import java.time.DayOfWeek as JavaDayOfWeek

/**
 * Runs at the local times of [zone] that [expression] names in the five fields of cron: `0 9 * * MON` is each Monday at
 * nine. A local time that the clocks skip is skipped, and one that comes twice runs the first time.
 */
@TypewriterType(id = "21f0258588874776af89c500ec322017")
@TypewriterDisplay(name = "Cron", description = "Runs at set times, such as every Monday at 9 am.", icon = "mdi:calendar-clock")
data class Cron(
    val expression: String,
    val zone: TimeZone,
) : Recurrence {
    init {
        val fields = CronTimes.parse(expression)
        // Far ahead only the lasting rules of a zone are left, so what comes once there keeps coming.
        require(fields.moments(FAR_AHEAD, zone.java).any()) { "`$expression` never comes." }
    }

    override fun next(moment: Instant): Instant {
        val after = moment.toJavaInstant()
        val moments = CronTimes.parse(expression).moments(after.atZone(zone.java).toLocalDate(), zone.java)
        return checkNotNull(moments.firstOrNull { it > after }) { "`$expression` never comes after $moment." }.toKotlinInstant()
    }

    override fun latest(
        moment: Instant,
        now: Instant,
    ): Instant {
        val fields = CronTimes.parse(expression)
        val (from, until) = moment.toJavaInstant() to now.toJavaInstant()
        val first = from.atZone(zone.java).toLocalDate()
        // When the clocks go back over midnight, the first moments of the day after have already been.
        val last = until.atZone(zone.java).toLocalDate().plusDays(1)
        return generateSequence(last) { it.minusDays(1) }
            .takeWhile { it >= first }
            .firstNotNullOfOrNull { day -> fields.moments(day, zone.java, days = 1).lastOrNull { it > from && it <= until } }
            ?.toKotlinInstant() ?: moment
    }

    private companion object {
        val FAR_AHEAD: LocalDate = LocalDate.of(2100, 1, 1)
    }
}

/** The times a cron expression names. */
private class CronTimes(
    private val times: List<LocalTime>,
    private val days: Set<Int>,
    private val months: Set<Int>,
    private val weekdays: Set<JavaDayOfWeek>,
    /** Whether one of the two day fields is enough. When one starts from every day, it only narrows the other. */
    private val eitherDay: Boolean,
) {
    /** The moments on the [days] from [first], in order. */
    fun moments(
        first: LocalDate,
        zone: ZoneId,
        days: Long = LONGEST_WAIT,
    ): Sequence<java.time.Instant> =
        generateSequence(first) { it.plusDays(1) }
            .takeWhile { it < first.plusDays(days) }
            .filter { it in this }
            .flatMap { day -> times.asSequence().map(day::atTime) }
            .mapNotNull { local ->
                zone.rules
                    .getValidOffsets(local)
                    .firstOrNull()
                    ?.let(local::toInstant)
            }

    private operator fun contains(date: LocalDate): Boolean {
        if (date.monthValue !in months) return false
        val (day, weekday) = (date.dayOfMonth in days) to (date.dayOfWeek in weekdays)
        return if (eitherDay) day || weekday else day && weekday
    }

    companion object {
        /** The 29th of February on a given weekday can be forty years away. */
        private const val LONGEST_WAIT = 41L * 366

        private val MINUTE = CronField("minute", 0..59)
        private val HOUR = CronField("hour", 0..23)
        private val DAY = CronField("day of the month", 1..31)
        private val MONTH = CronField("month", 1..12, Month.entries.associate { it.name.take(3) to it.value })
        private val WEEKDAY =
            CronField("day of the week", 0..7, JavaDayOfWeek.entries.associate { it.name.take(3) to it.value % 7 }, closing = "SUN")

        fun parse(expression: String): CronTimes {
            val fields = expression.trim().split(Regex("\\s+"))
            require(fields.size == 5) { "A schedule has five fields: minute, hour, day of the month, month and day of the week." }
            val (minute, hour, day, month, weekday) = fields
            val minutes = MINUTE.parse(minute)
            return CronTimes(
                times = HOUR.parse(hour).flatMap { at -> minutes.map { LocalTime.of(at, it) } }.sorted(),
                days = DAY.parse(day),
                months = MONTH.parse(month),
                weekdays = WEEKDAY.parse(weekday).mapTo(mutableSetOf()) { JavaDayOfWeek.of(if (it == 0) 7 else it) },
                eitherDay = !day.startsWith("*") && !weekday.startsWith("*"),
            )
        }
    }
}

/**
 * One field of a cron expression, whose values can also be written as [names]. The one that is [closing] also names the end
 * of the [range], so `SAT-SUN` ends on the Sunday after that Saturday.
 */
private class CronField(
    private val name: String,
    private val range: IntRange,
    private val names: Map<String, Int> = emptyMap(),
    private val closing: String? = null,
) {
    fun parse(field: String): Set<Int> = field.split(",").flatMapTo(mutableSetOf(), ::part)

    /** One of `*`, `5`, `1-5`, each also with a step such as `/2`. A step after one value goes on to the end. */
    private fun part(part: String): Iterable<Int> {
        val chosen = part.substringBefore("/")
        val step = if ("/" in part) step(part) else 1
        val first = chosen.substringBefore("-")
        val values =
            when {
                chosen == "*" -> range
                "-" in chosen -> between(first, chosen.substringAfter("-"))
                "/" in part -> value(chosen)..range.last
                else -> value(chosen).let { it..it }
            }
        require(!values.isEmpty()) { "The $name `$chosen` ends before it starts." }
        return values step step
    }

    private fun between(
        first: String,
        last: String,
    ): IntRange {
        val start = value(first)
        val end = value(last)
        return start..if (end < start && last.uppercase() == closing) range.last else end
    }

    private fun step(part: String): Int {
        val longest = range.last
        return requireNotNull(part.substringAfter("/").toIntOrNull()?.takeIf { it in 1..longest }) {
            "The $name `$part` needs a step from 1 to $longest."
        }
    }

    private fun value(written: String): Int =
        requireNotNull((names[written.uppercase()] ?: written.toIntOrNull())?.takeIf { it in range }) {
            "The $name `$written` is not from ${range.first} to ${range.last}."
        }
}

package com.typewritermc.extensions.basic.time

import com.typewritermc.time.Recurrence
import com.typewritermc.time.TimeZone
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlin.random.Random
import kotlin.time.Duration
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.microseconds
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

private val AMSTERDAM = TimeZone("Europe/Amsterdam")

private fun Recurrence.after(
    moment: String,
    count: Int,
): List<String> = generateSequence(next(Instant.parse(moment)), ::next).take(count).map { it.toString() }.toList()

/** When a schedule runs, by its own arithmetic. */
val RecurrenceTest by testSuite {
    test("an interval keeps its phase over a jump of any length") {
        val every = FixedInterval(7.days)
        val published = Instant.parse("2026-12-24T18:00:00Z")
        every.next(published) shouldBe Instant.parse("2026-12-31T18:00:00Z")
        every.latest(published, published + 6.days) shouldBe published
        every.latest(published, published + 7.days) shouldBe published + 7.days
        every.latest(published, published + 7000.days + 3.hours) shouldBe published + 7000.days
        FixedInterval(1.seconds).latest(published, published + 36_500.days + 1.milliseconds) shouldBe published + 36_500.days
    }

    test("an interval is at least a second, whole and finite") {
        for (wrong in listOf(Duration.ZERO, (-1).minutes, 999.milliseconds, Duration.INFINITE)) {
            withClue(wrong) {
                shouldThrow<IllegalArgumentException> { FixedInterval(wrong) }.message shouldBe
                    "An interval lasts from 1 second up to 36500 days."
            }
        }
        shouldThrow<IllegalArgumentException> { FixedInterval(1.seconds + 1.microseconds) }.message shouldBe
            "An interval counts in whole milliseconds."
    }

    test("a weekly moment keeps its local time when the clocks change") {
        Cron("0 9 * * MON", AMSTERDAM).after("2026-10-12T07:00:00Z", 3) shouldBe
            listOf("2026-10-19T07:00:00Z", "2026-10-26T08:00:00Z", "2026-11-02T08:00:00Z")
        Cron("0 9 * * MON", TimeZone.UTC).after("2026-10-12T07:00:00Z", 1) shouldBe listOf("2026-10-12T09:00:00Z")
    }

    test("a local time that the clocks skip is skipped, and one that comes twice runs the first time only") {
        // 02:30 does not exist on 29 March 2026, and comes twice on 25 October.
        val night = Cron("30 2 * * *", AMSTERDAM)
        night.after("2026-03-28T00:00:00Z", 2) shouldBe listOf("2026-03-28T01:30:00Z", "2026-03-30T00:30:00Z")
        night.after("2026-10-24T12:00:00Z", 2) shouldBe listOf("2026-10-25T00:30:00Z", "2026-10-26T01:30:00Z")
        night.latest(Instant.parse("2026-10-25T00:30:00Z"), Instant.parse("2026-10-25T01:45:00Z")) shouldBe
            Instant.parse("2026-10-25T00:30:00Z")
        night.latest(Instant.parse("2026-03-28T01:30:00Z"), Instant.parse("2026-03-29T12:00:00Z")) shouldBe
            Instant.parse("2026-03-28T01:30:00Z")
        // Midnight itself came twice in Havana.
        val havana = Cron("0 0,23 * * *", TimeZone("America/Havana"))
        havana.after("2024-11-03T02:00:00Z", 4) shouldBe
            listOf("2024-11-03T03:00:00Z", "2024-11-03T04:00:00Z", "2024-11-04T04:00:00Z", "2024-11-04T05:00:00Z")
    }

    test("the fields read as they do in cron") {
        fun first(expression: String) = Cron(expression, TimeZone.UTC).after("2026-12-24T18:00:00Z", 3)
        first("*/20 * * * *") shouldBe listOf("2026-12-24T18:20:00Z", "2026-12-24T18:40:00Z", "2026-12-24T19:00:00Z")
        first("5,10-12/2 8 * * *") shouldBe listOf("2026-12-25T08:05:00Z", "2026-12-25T08:10:00Z", "2026-12-25T08:12:00Z")
        first("0 0 1 JAN,jul *") shouldBe listOf("2027-01-01T00:00:00Z", "2027-07-01T00:00:00Z", "2028-01-01T00:00:00Z")
        first("0 0 * * 7") shouldBe first("0 0 * * SUN")
        first("0 0 * * 0") shouldBe first("0 0 * * SUN")
        first("0 0 29 2 *") shouldBe listOf("2028-02-29T00:00:00Z", "2032-02-29T00:00:00Z", "2036-02-29T00:00:00Z")
        // Either day is enough when both are chosen, unless one of them starts from every day.
        first("0 0 1 * MON") shouldBe listOf("2026-12-28T00:00:00Z", "2027-01-01T00:00:00Z", "2027-01-04T00:00:00Z")
        first("0 0 */2 * MON") shouldBe listOf("2027-01-11T00:00:00Z", "2027-01-25T00:00:00Z", "2027-02-01T00:00:00Z")
    }

    test("a range of days can end on the Sunday after it, and Sunday still starts a week") {
        fun days(field: String) = Cron("0 0 * * $field", TimeZone.UTC).after("2026-12-24T18:00:00Z", 7)
        days("SAT-SUN") shouldBe days("6-7")
        days("sat-sun") shouldBe days("6,0")
        days("MON-SUN") shouldBe days("*")
        days("FRI-SUN/2") shouldBe days("5,7")
        days("SUN-TUE") shouldBe days("0-2")
        days("SUN-SUN") shouldBe days("SUN")
        days("7-SUN") shouldBe days("SUN")
        days("SAT-SAT") shouldBe days("6")
        days("SUN/3") shouldBe days("0,3,6")
    }

    test("an expression that cannot be read, or never comes, says why") {
        mapOf(
            "0 9 * *" to "A schedule has five fields: minute, hour, day of the month, month and day of the week.",
            "@weekly" to "A schedule has five fields: minute, hour, day of the month, month and day of the week.",
            "60 9 * * *" to "The minute `60` is not from 0 to 59.",
            "0 9-8 * * *" to "The hour `9-8` ends before it starts.",
            "0 9 * * SAT-MON" to "The day of the week `SAT-MON` ends before it starts.",
            "0 9 * * 6-0" to "The day of the week `6-0` ends before it starts.",
            "0 9 0 * *" to "The day of the month `0` is not from 1 to 31.",
            "0 9 * FOO *" to "The month `FOO` is not from 1 to 12.",
            "0 9 * * MON#1" to "The day of the week `MON#1` is not from 0 to 7.",
            "*/0 9 * * *" to "The minute `*/0` needs a step from 1 to 59.",
            "0 9 * * MON," to "The day of the week `` is not from 0 to 7.",
            "0 0 30 2 *" to "`0 0 30 2 *` never comes.",
        ).forEach { (expression, reason) ->
            withClue(expression) {
                shouldThrow<IllegalArgumentException> { Cron(expression, TimeZone.UTC) }.message shouldBe reason
            }
        }
    }

    test("a jump lands where walking there one moment at a time does") {
        val random = Random(7)
        val start = Instant.parse("2026-01-01T00:00:00Z")
        val schedules =
            listOf("America/Havana", "Australia/Lord_Howe", "Europe/Amsterdam", "Asia/Kathmandu", "America/St_Johns").flatMap { zone ->
                listOf("17,45 */3 * * *", "0 0 * * *", "*/30 0-3 * 3,4,10,11 *", "30 2 * * SUN").map { Cron(it, TimeZone(zone)) }
            } + FixedInterval(7.hours + 13.minutes)
        for (schedule in schedules) {
            val moments = generateSequence(schedule.next(start), schedule::next).takeWhile { it < start + 400.days }.toList()
            moments.zipWithNext().all { (one, next) -> one < next } shouldBe true
            repeat(50) {
                val now = start + random.nextLong(400.days.inWholeSeconds).seconds
                withClue("$schedule at $now") {
                    schedule.latest(start, now) shouldBe (moments.lastOrNull { it <= now } ?: start)
                }
            }
        }
    }
}

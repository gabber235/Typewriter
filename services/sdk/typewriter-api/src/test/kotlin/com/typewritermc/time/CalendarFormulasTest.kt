package com.typewritermc.time

import com.typewritermc.formula.stdlib.CalendarFormulas.date
import com.typewritermc.formula.stdlib.CalendarFormulas.dayOfWeek
import com.typewritermc.formula.stdlib.CalendarFormulas.hour
import com.typewritermc.formula.stdlib.CalendarFormulas.month
import com.typewritermc.formula.stdlib.CalendarFormulas.nextMidnight
import com.typewritermc.formula.stdlib.CalendarFormulas.plusDays
import com.typewritermc.formula.stdlib.CalendarFormulas.startOfMonth
import com.typewritermc.formula.stdlib.CalendarFormulas.startOfWeek
import com.typewritermc.formula.stdlib.CalendarFormulas.weekday
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Instant

val CalendarFormulasTest by testSuite {
    val amsterdam = TimeZone("Europe/Amsterdam")

    test("a moment has its own day, hour, weekday and month in each zone") {
        val newYear = Instant.parse("2026-12-31T23:30:00Z")
        newYear.date() shouldBe Date(2026, 12, 31)
        newYear.hour() shouldBe 23
        newYear.dayOfWeek() shouldBe DayOfWeek.Thursday
        newYear.month() shouldBe 12

        newYear.date(amsterdam) shouldBe Date(2027, 1, 1)
        newYear.hour(amsterdam) shouldBe 0
        newYear.dayOfWeek(amsterdam) shouldBe DayOfWeek.Friday
        newYear.month(amsterdam) shouldBe 1
    }

    // Each row: the zone, the first moment of a day, and how long that day lasts.
    listOf(
        Triple(TimeZone.UTC, "2026-03-29T00:00:00Z", 24.hours),
        Triple(amsterdam, "2026-03-28T23:00:00Z", 23.hours),
        Triple(amsterdam, "2026-10-24T22:00:00Z", 25.hours),
        // Clocks went from midnight to one o'clock, so the day before still lasts 24 hours and this one starts at one.
        Triple(TimeZone("America/Sao_Paulo"), "2018-11-03T03:00:00Z", 24.hours),
        Triple(TimeZone("America/Sao_Paulo"), "2018-11-04T03:00:00Z", 23.hours),
    ).forEach { (zone, first, length) ->
        test("the day in ${zone.id} from $first lasts $length") {
            val start = Instant.parse(first)
            (start - 1.milliseconds).nextMidnight(zone) shouldBe start
            start.nextMidnight(zone) shouldBe start + length
            (start + length - 1.milliseconds).date(zone) shouldBe start.date(zone)
            (start + length).date(zone) shouldBe start.date(zone).plusDays(1)
        }
    }

    test("where the clocks go back over midnight, the next one still lies ahead") {
        val zone = TimeZone("America/St_Johns")
        // At one minute past midnight it became 23:01 again, so this is the second time it is half past eleven.
        val again = Instant.parse("2010-11-07T03:00:00Z")
        again.date(zone) shouldBe Date(2010, 11, 6)
        again.nextMidnight(zone) shouldBe Instant.parse("2010-11-07T03:30:00Z")
    }

    test("weeks start on Monday and months on their first day, also across a year") {
        listOf(Date(2026, 12, 28), Date(2026, 12, 31), Date(2027, 1, 1), Date(2027, 1, 3)).forEach {
            withClue(it) { it.startOfWeek shouldBe Date(2026, 12, 28) }
        }
        Date(2027, 1, 4).startOfWeek shouldBe Date(2027, 1, 4)
        Date(2026, 12, 28).weekday shouldBe DayOfWeek.Monday
        Date(2028, 2, 29).startOfMonth shouldBe Date(2028, 2, 1)
    }

    test("days are counted over leap days and back, and order by the calendar") {
        Date(2028, 2, 28).plusDays(2) shouldBe Date(2028, 3, 1)
        Date(2027, 3, 1).plusDays(-1) shouldBe Date(2027, 2, 28)
        listOf(Date(2027, 1, 1), Date(2026, 12, 31), Date(2026, 2, 28)).sorted() shouldBe
            listOf(Date(2026, 2, 28), Date(2026, 12, 31), Date(2027, 1, 1))
    }

    test("a day that does not exist and a zone nobody knows are refused") {
        shouldThrow<IllegalArgumentException> { Date(2026, 2, 29) }.message shouldBe "There is no day 29 of month 2 in the year 2026."
        shouldThrow<IllegalArgumentException> { Date(2026, 13, 1) }.message shouldBe "There is no day 1 of month 13 in the year 2026."
        shouldThrow<IllegalArgumentException> { TimeZone("Europe/Atlantis") }.message shouldBe "There is no time zone Europe/Atlantis."
    }
}

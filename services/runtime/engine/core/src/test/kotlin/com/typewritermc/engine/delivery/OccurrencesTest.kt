package com.typewritermc.engine.delivery

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import java.time.Clock
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import kotlin.time.Duration.Companion.seconds

/** What one run of an engine remembers of the occurrences it took. */
val OccurrencesTest by testSuite {
    val limits = OccurrenceLimits(margin = 5.seconds, horizon = 60.seconds, capacity = 2)

    fun deadline(seconds: Long): Instant = Instant.EPOCH.plusSeconds(seconds)

    test("OCCURRENCE-1 the same occurrence again joins the first, also after it finished, and other content under its id is refused") {
        val taken = Occurrences<String, String, String>(limits, SetClock())

        val first = taken.join("a", "input", deadline(10)).shouldBeInstanceOf<Joined.First<String>>()
        first.result.complete("done")

        taken.join("a", "input", deadline(10)) shouldBe Joined.Again(first.result)
        taken.join("a", "other", deadline(10)) shouldBe Joined.Reused
    }

    test("OCCURRENCE-2 a full table refuses a new occurrence and still knows every one whose retry is valid") {
        val clock = SetClock()
        val taken = Occurrences<String, String, String>(limits, clock)
        taken.join("a", "input", deadline(10))
        taken.join("b", "input", deadline(30))
        clock.now = deadline(15)

        taken.join("c", "input", deadline(40)) shouldBe Joined.Saturated
        taken.join("a", "input", deadline(10)).shouldBeInstanceOf<Joined.Again<String>>()

        clock.now = deadline(16)
        taken.join("c", "input", deadline(40)).shouldBeInstanceOf<Joined.First<String>>()
        taken.join("b", "input", deadline(30)).shouldBeInstanceOf<Joined.Again<String>>()
    }

    test("OCCURRENCE-3 an occurrence past its deadline is refused, also once the clock is set back after its record went") {
        val clock = SetClock()
        val taken = Occurrences<String, String, String>(limits, clock)
        taken.join("a", "input", deadline(10))
        taken.join("b", "input", deadline(10))
        clock.now = deadline(20)
        taken.join("c", "input", deadline(30))

        clock.now = deadline(5)

        taken.join("a", "input", deadline(10)) shouldBe Joined.Expired
    }

    test("OCCURRENCE-4 an occurrence that asks to be remembered beyond the horizon is refused") {
        val taken = Occurrences<String, String, String>(limits, SetClock())

        taken.join("a", "input", deadline(66)) shouldBe Joined.Expired
        taken.join("a", "input", deadline(65)).shouldBeInstanceOf<Joined.First<String>>()
    }
}

private class SetClock(
    var now: Instant = Instant.EPOCH,
) : Clock() {
    override fun getZone(): ZoneId = ZoneOffset.UTC

    override fun withZone(zone: ZoneId?): Clock = this

    override fun instant(): Instant = now
}

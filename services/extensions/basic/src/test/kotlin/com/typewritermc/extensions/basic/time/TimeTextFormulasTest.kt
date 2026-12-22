package com.typewritermc.extensions.basic.time

import com.typewritermc.extensions.basic.time.TimeTextFormulas.compact
import com.typewritermc.extensions.basic.time.TimeTextFormulas.countdown
import com.typewritermc.extensions.basic.time.TimeTextFormulas.format
import com.typewritermc.extensions.basic.time.TimeTextFormulas.inWords
import com.typewritermc.time.Date
import com.typewritermc.time.TimeZone
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldStartWith
import java.util.Locale
import kotlin.time.Duration
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

val TimeTextFormulasTest by testSuite {
    test("a duration is written compact, in words and as a countdown") {
        listOf(
            Duration.ZERO to Triple("0s", "0 seconds", "0:00"),
            1.milliseconds to Triple("0s", "0 seconds", "0:01"),
            59_001.milliseconds to Triple("59s", "59 seconds", "1:00"),
            61.seconds to Triple("1m 1s", "1 minute 1 second", "1:01"),
            75.minutes + 3.seconds to Triple("1h 15m 3s", "1 hour 15 minutes 3 seconds", "75:03"),
            2.days + 5.seconds to Triple("2d 5s", "2 days 5 seconds", "2880:05"),
            (-90).seconds to Triple("-1m 30s", "-1 minute 30 seconds", "-1:30"),
            (-1).milliseconds to Triple("0s", "0 seconds", "0:00"),
        ).forEach { (duration, texts) ->
            withClue(duration) { Triple(duration.compact, duration.inWords, duration.countdown) shouldBe texts }
        }
    }

    test("a moment is written in the local time of its zone, in English whatever the machine speaks") {
        val moment = Instant.parse("2026-12-31T23:30:00Z")
        val machine = Locale.getDefault()
        try {
            Locale.setDefault(Locale.GERMANY)
            moment.format(TimePattern("EEEE d MMMM HH:mm")) shouldBe "Thursday 31 December 23:30"
            moment.format(TimePattern("EEEE d MMMM yyyy HH:mm"), TimeZone("Europe/Amsterdam")) shouldBe "Friday 1 January 2027 00:30"
            Date(2026, 12, 24).format(TimePattern("d MMM")) shouldBe "24 Dec"
        } finally {
            Locale.setDefault(machine)
        }
    }

    test("written weeks start on Monday") {
        listOf(Date(2026, 12, 28), Date(2027, 1, 3)).map { it.format(TimePattern("w")) } shouldBe listOf("53", "53")
    }

    test("a pattern that is wrong is refused, and a day is written with the hours of its start") {
        shouldThrow<IllegalArgumentException> { TimePattern("HH:mm {") }.message shouldStartWith "`HH:mm {` is not a time pattern"
        Date(2026, 12, 24).format(TimePattern("HH:mm")) shouldBe "00:00"
    }
}

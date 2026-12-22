package com.typewritermc.formula.eval

import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.testing.EvaluationWorld
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.failure
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.run
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlin.time.Instant

/** Formulas as a creator writes them, on the Friday evening of 2027-01-01 in UTC, which is Saturday in Tokyo. */
val CalendarFormulaTest by testSuite {
    val world = EvaluationWorld(now = Instant.parse("2027-01-01T20:00:00Z"))

    for ((source, expected, value) in listOf(
        Triple("today == Date(2027, 1, 1)", boolean, true),
        Triple("today(TimeZone(\"Asia/Tokyo\")) == Date(2027, 1, 2)", boolean, true),
        Triple("tomorrow == today.plusDays(1)", boolean, true),
        Triple("Date(2026, 12, 31) < today", boolean, true),
        Triple("max(Date(2026, 12, 31), today).year", int, 2027),
        Triple("[today, Date(2026, 5, 4)].sorted().take(1).sumOf { it.month }", int, 5),
        Triple("[Date(2026, 5, 4), today].maxByOrNull { it }?.day ?: 0", int, 1),
        Triple("now.hour", int, 20),
        Triple("now.hour(TimeZone(\"Asia/Tokyo\"))", int, 5),
        Triple("now.dayOfWeek == Friday", boolean, true),
        Triple("now.dayOfWeek(TimeZone(\"Asia/Tokyo\")) == Saturday", boolean, true),
        Triple("now.dayOfWeek >= Saturday", boolean, false),
        Triple("now.dayOfWeek(TimeZone(\"Asia/Tokyo\")) >= Saturday", boolean, true),
        Triple("today.startOfWeek == Date(2026, 12, 28)", boolean, true),
        Triple("today.dayOfWeek == Friday", boolean, true),
        Triple("now.nextMidnight - now == 4.hours", boolean, true),
    )) {
        test("$source is $value") { run(source, expected, world) shouldBe Evaluation.Value(value) }
    }

    test("a zone nobody knows fails") {
        run("now.hour(TimeZone(\"Europe/Atlantis\"))", int, world).failure shouldBe
            FormulaFailure.ProviderThrew("There is no time zone Europe/Atlantis.")
    }
}

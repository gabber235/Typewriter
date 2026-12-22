package com.typewritermc.formula.eval

import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.double
import com.typewritermc.formula.testing.duration
import com.typewritermc.formula.testing.evaluationTime
import com.typewritermc.formula.testing.failure
import com.typewritermc.formula.testing.instant
import com.typewritermc.formula.testing.listType
import com.typewritermc.formula.testing.run
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds

val TimeFormulaTest by testSuite {
    for ((source, expected, value) in listOf(
        Triple("now", instant, evaluationTime),
        Triple("now + 10.minutes", instant, evaluationTime + 10.minutes),
        Triple("now - 1.days", instant, evaluationTime - 24.hours),
        Triple("let start = now - 90.seconds\nnow - start", duration, 90.seconds),
        Triple("now - (now + 5.seconds)", duration, (-5).seconds),
        Triple("now >= now + 1.seconds", boolean, false),
        Triple("[now + 1.hours, now].sorted()", listType(instant), listOf(evaluationTime, evaluationTime + 1.hours)),
        Triple("max(5.seconds, 1.minutes)", duration, 1.minutes),
        Triple("1.5.hours", duration, 90.minutes),
        Triple("2.hours + 30.minutes - 1.minutes", duration, 149.minutes),
        Triple("20.seconds * 3", duration, 1.minutes),
        Triple("20.seconds * 0.5", duration, 10.seconds),
        Triple("10.seconds / 3", duration, 3_333.milliseconds),
        Triple("1.minutes / 0.5", duration, 2.minutes),
        Triple("-(5.seconds)", duration, (-5).seconds),
        Triple("1.minutes / 40.seconds", double, 1.5),
        Triple("90.seconds.totalSeconds", double, 90.0),
        Triple("0.0005.seconds", duration, 1.milliseconds),
        // Regenerating stamina: one point each 6 seconds since it was last spent, at most 20.
        Triple("let since = now - 45.seconds\nmin(20.0, 3.0 + (now - since) / 6.seconds)", double, 10.5),
    )) {
        test("$source evaluates to $value") { run(source, expected) shouldBe Evaluation.Value(value) }
    }

    for ((source, expected, failure) in listOf(
        Triple("1.seconds / 0", duration, FormulaFailure.DivisionByZero),
        Triple("1.seconds / 0.0", duration, FormulaFailure.DivisionByZero),
        Triple("1.seconds / 0.seconds", double, FormulaFailure.DivisionByZero),
        Triple("200_000_000.days", duration, FormulaFailure.Overflow),
        Triple("100_000_000.days + 100_000_000.days", duration, FormulaFailure.Overflow),
        Triple("now + 9_000_000.days", instant, FormulaFailure.ProviderThrew("The timestamp is outside 0001-01-01 through 9999-12-31.")),
    )) {
        test("$source fails with $failure") { run(source, expected).failure shouldBe failure }
    }
}

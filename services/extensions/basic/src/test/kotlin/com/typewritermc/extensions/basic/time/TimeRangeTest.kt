package com.typewritermc.extensions.basic.time

import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.EngineValues
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.TestClock
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.Context
import com.typewritermc.events.EventContext
import com.typewritermc.extensions.basic.time.TimeRangeFormulas.active
import com.typewritermc.extensions.basic.time.TimeRangeFormulas.duration
import com.typewritermc.extensions.basic.time.TimeRangeFormulas.elapsed
import com.typewritermc.extensions.basic.time.TimeRangeFormulas.ended
import com.typewritermc.extensions.basic.time.TimeRangeFormulas.progress
import com.typewritermc.extensions.basic.time.TimeRangeFormulas.remaining
import com.typewritermc.extensions.basic.time.TimeRangeFormulas.started
import com.typewritermc.formula.Var
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

val TimeRangeTest by testSuite {
    val start = Instant.parse("2026-12-24T18:00:00Z")

    /** What a range answers at one moment. */
    data class Answers(
        val started: Boolean,
        val active: Boolean,
        val ended: Boolean,
        val elapsed: Duration,
        val progress: Double,
    )

    fun TimeRange.at(now: Instant) = Answers(started(now), active(now), ended(now), elapsed(now), progress(now))

    test("a range includes its start, excludes its end, and stays within itself before and after") {
        val range = TimeRange(start, start + 10.seconds)
        range.duration shouldBe 10.seconds
        listOf(
            (-1).milliseconds to Answers(started = false, active = false, ended = false, elapsed = Duration.ZERO, progress = 0.0),
            0.seconds to Answers(started = true, active = true, ended = false, elapsed = Duration.ZERO, progress = 0.0),
            4.seconds to Answers(started = true, active = true, ended = false, elapsed = 4.seconds, progress = 0.4),
            9_999.milliseconds to Answers(started = true, active = true, ended = false, elapsed = 9_999.milliseconds, progress = 0.9999),
            10.seconds to Answers(started = true, active = false, ended = true, elapsed = 10.seconds, progress = 1.0),
            1.minutes to Answers(started = true, active = false, ended = true, elapsed = 10.seconds, progress = 1.0),
        ).forEach { (after, answers) ->
            withClue(after) {
                range.at(start + after) shouldBe answers
                range.remaining(start + after) shouldBe 10.seconds - answers.elapsed
            }
        }
    }

    test("an empty range is over the moment it starts and is never active") {
        val range = TimeRange(start, start)
        range.at(start - 1.milliseconds) shouldBe
            Answers(started = false, active = false, ended = false, elapsed = Duration.ZERO, progress = 0.0)
        range.at(start) shouldBe Answers(started = true, active = false, ended = true, elapsed = Duration.ZERO, progress = 1.0)
    }

    test("a range cannot end before it starts") {
        shouldThrow<IllegalArgumentException> { TimeRange(start, start - 1.milliseconds) }.message shouldBe
            "A time range cannot end before it starts."
    }

    test("a formula builds a range, and asks a stored one about this moment") {
        val catalog =
            FixtureCatalog(
                listOf(TimeRangeDefinition),
                listOf(TimeRangeNativeBindingFactory),
                functions = TimeRangeFormulasGeneratedFormulaProvider().functions,
            )
        val clock = TestClock()
        val now = clock.evaluationTime()
        val context = Context.EMPTY.with(Said(protagonist("alex"), "hello"))
        val values =
            EngineValues(clock).publish(
                FormulaPublication(
                    definition("boost", TimeRangeDefinition.id.use(), Var.Value(TimeRange(now, now + 5.seconds))),
                    saidEntry("boosted", Var.Computed<Boolean, EventContext<Said>>(formula("boost.active", "boost"))),
                    saidEntry(
                        "built",
                        Var.Computed<Boolean, EventContext<Said>>(formula("TimeRange(now, now + 10.minutes).remaining == 10.minutes")),
                    ),
                    catalog = catalog,
                ),
            )
        val boosted = values.candidate<EventEntry<Said>>("boosted", context)

        boosted.condition() shouldBe true
        clock += 5.seconds
        boosted.condition() shouldBe false
        values.candidate<EventEntry<Said>>("built", context).condition() shouldBe true
    }
}

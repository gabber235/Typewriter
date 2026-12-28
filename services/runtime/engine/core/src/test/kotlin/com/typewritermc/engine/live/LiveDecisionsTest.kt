package com.typewritermc.engine.live

import com.typewritermc.engine.events.CancelableEvent_ruleHandler
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.cancelableSaidEntry
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.events.Outcome
import com.typewritermc.formula.Var
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

private class FirstDecision(
    val name: String,
    val condition: String,
    val vigor: Double,
    val observed: Boolean,
    val denied: Boolean,
)

/** The vigor of whoever the event is about. */
private const val MINE = "vigor(protagonist = event.protagonist)"

/** A decision the platform waits for reads live values, also ones nothing read before. */
val LiveDecisionsTest by testSuite {
    val alex = protagonist("alex")

    listOf(
        FirstDecision("a first decision knows a value nothing read before", "$MINE < 15", 9.0, observed = false, denied = true),
        FirstDecision("a first decision knows a value that waits for its first tick", "$MINE < 15", 9.0, observed = true, denied = true),
        FirstDecision("a first decision knows a value inside a predicate", "[1].any { $MINE < 15 }", 9.0, observed = false, denied = true),
        FirstDecision("a first decision passes when the value says so", "$MINE < 15", 20.0, observed = false, denied = false),
    ).forEach { case ->
        test(case.name) {
            val said = plainSource(Said::class)
            val writer = VigorWriter(alex to case.vigor)
            EventHarness(said, Beats(), writer, VigorShape(), CancelableEvent_ruleHandler()).use { events ->
                val guard = cancelableSaidEntry("guard", Var.Computed(formula(case.condition)), cancel = Var.Value(true))
                events.publish(FormulaPublication(guard).content(vigorFormulas))
                if (case.observed) events.observe(LiveValue(vigorKey(alex)))

                val outcome = events.owning { said.fire(Said(alex, "hello")) }

                (outcome is Outcome.Denied<*>) shouldBe case.denied
                writer.asked shouldBe listOf(alex)
            }
        }
    }
}

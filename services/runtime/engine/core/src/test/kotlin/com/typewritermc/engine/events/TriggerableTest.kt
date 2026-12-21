package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.Context
import com.typewritermc.events.EventContext
import com.typewritermc.formula.Var
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Local
import com.typewritermc.stored.Refused
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import kotlinx.coroutines.CompletableDeferred

/** How an entry's links lead a chain on to the entries they point at. */
val TriggerableTest by testSuite {
    val alex = protagonist("alex")
    // A step is an event entry that never starts on the event itself, so only links reach it.
    val never = Var.Value<Boolean, EventContext<Said>>(false)

    test("an advanced local chain never reopens and only a synchronous refusal selects the alternative") {
        val history = mutableListOf<String>()
        val pending = CompletableDeferred<Decision>()

        suspend fun route(
            attempt: com.typewritermc.stored.Attempt,
            alternative: Boolean,
        ) {
            attempt.advance(
                Context.EMPTY,
                alternative,
                next = { history += "continue" },
                refused = { history += it.get(RefusedWrite::class)!!.message },
                chat = { history += "chat $it" },
            )
        }
        route(Local(pending), true)
        pending.complete(Refused("late"))
        route(Refused("guard"), true)
        route(Refused("balance"), false)
        history shouldContainExactly listOf("continue", "guard", "chat balance")
    }

    test("firing a chosen set of links starts only those entries") {
        val said = plainSource(Said::class)
        val reached = StepsReached { step -> step.triggers().filter { it.target.value != "passed over" }.fire(step.context, step.subject) }
        EventHarness(
            said,
            Event_startHandler(),
            reached.handler,
        ).use { events ->
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("gate")),
                    saidEntry("gate", never, next = listOf("chosen", "passed over")),
                    saidEntry("chosen", never),
                    saidEntry("passed over", never),
                ).content(),
            )

            said.fire(Said(alex, "hello"))
            // One tick per link level: each start a link fires runs at the next tick end.
            events.tick()
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("gate", "chosen")
        }
    }

    test("firing one link three times in one call starts its entry three times") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(
            said,
            after(Said::class) { event, _ ->
                val reward = links(listOf("reward")).single()
                listOf(reward, reward, reward).fire(Context.EMPTY, event.protagonist)
            },
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(saidEntry("reward", never)).content())

            said.fire(Said(alex, "hello"))
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("reward", "reward", "reward")
        }
    }

    test("three equal fires in one tick still start the entry once") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(
            said,
            after(Said::class) { event, _ -> links(listOf("reward")).fire(Context.EMPTY, event.protagonist) },
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(saidEntry("reward", never)).content())

            repeat(3) { said.fire(Said(alex, "hello")) }
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("reward")
        }
    }

    test("a step fires the links stored in the publication applied now") {
        val said = plainSource(Said::class)
        val reached = StepsReached { step -> step.complete() }
        EventHarness(
            said,
            Event_startHandler(),
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(saidEntry("start", next = listOf("old step")), saidEntry("old step", never)).content())
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("new step")),
                    saidEntry("new step", never, next = listOf("end")),
                    saidEntry("end", never),
                ).content(),
            )

            said.fire(Said(alex, "hello"))
            events.tick()
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("new step", "end")
        }
    }

    test("a start whose entry the publication applied when it runs no longer holds is dropped, never run against the old one") {
        val said = plainSource(Said::class)
        val reached = StepsReached { step -> step.complete() }
        EventHarness(
            said,
            Event_startHandler(),
            reached.handler,
        ).use { events ->
            events.publish(
                FormulaPublication(saidEntry("start", next = listOf("removed step")), saidEntry("removed step", never)).content(),
            )

            said.fire(Said(alex, "hello"))
            // The start runs and fires its link; the linked start waits for the next tick end.
            events.tick()
            events.publish(FormulaPublication(saidEntry("start")).content())
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf()
        }
    }
}

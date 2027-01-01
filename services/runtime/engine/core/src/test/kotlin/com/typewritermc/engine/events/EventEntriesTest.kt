package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.RuleCase
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.sessionOf
import com.typewritermc.engine.session.PresenceChange
import com.typewritermc.engine.session.SessionEntry
import com.typewritermc.engine.session.SessionValue
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.cancelableSaidEntry
import com.typewritermc.engine.values.testing.eventEntry
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.EventContext
import com.typewritermc.events.Outcome
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.ProtagonistLeftDefinition
import com.typewritermc.formula.Var
import com.typewritermc.identity.EngineId
import com.typewritermc.services.libs.communicator.kv.LeaseState
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import java.time.Instant

/** The core event entries: one starts its chain on its event, the other may also cancel it. */
val EventEntriesTest by testSuite {
    val alex = protagonist("alex")
    val never = Var.Value<Boolean, EventContext<Said>>(false)

    test("an event entry starts its chain only while its condition, a formula over the event, holds") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(
            said,
            Event_startHandler(),
            reached.handler,
        ).use { events ->
            val greeting = Var.Computed<Boolean, EventContext<Said>>(formula("event.message == \"hello\""))
            events.publish(
                FormulaPublication(saidEntry("on hello", greeting, next = listOf("reward")), stepEntry("reward")).content(),
            )

            said.fire(Said(alex, "bye"))
            events.tick()
            events.tick()
            reached.names shouldBe emptyList()

            said.fire(Said(alex, "hello"))
            events.tick()
            events.tick()
            reached.names shouldContainExactly listOf("reward")
        }
    }

    test("a publication that changes a cancelable entry to no longer cancel allows the next occurrence, and its chain still starts") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(said, CancelableEvent_ruleHandler(), reached.handler).use { events ->
            val guard = { cancel: Boolean -> cancelableSaidEntry("guard", cancel = Var.Value(cancel), next = listOf("warning")) }
            events.publish(FormulaPublication(guard(true), stepEntry("warning")).content())
            val before = said.fire(Said(alex, "hello"))
            events.tick()
            events.tick()

            events.publish(FormulaPublication(guard(false), stepEntry("warning")).content())
            val after = said.fire(Said(alex, "hello"))
            events.tick()
            events.tick()

            before.shouldBeInstanceOf<Outcome.Denied<*>>()
            after.shouldBeInstanceOf<Outcome.Allowed<*>>()
            reached.names shouldContainExactly listOf("warning", "warning")
        }
    }

    test("who cancels an event is told by name, and as an entry without a name when it has none") {
        val said = plainSource(Said::class)
        EventHarness(said, CancelableEvent_ruleHandler()).use { events ->
            suspend fun reasonFrom(name: String): String {
                events.publish(FormulaPublication(cancelableSaidEntry("guard", cancel = Var.Value(true), name = name)).content())
                return said
                    .fire(Said(alex, "hello"))
                    .shouldBeInstanceOf<Outcome.Denied<*>>()
                    .reason.message
            }

            reasonFrom("night watch") shouldBe "night watch cancels this."
            reasonFrom("") shouldBe "An entry without a name cancels this."
        }
    }

    test("a publication that removes an event entry starts no more of its chains") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            events.publish(FormulaPublication(saidEntry("on said", next = listOf("reward")), stepEntry("reward")).content())
            said.fire(Said(alex, "hello"))
            events.tick()
            events.tick()

            events.publish(FormulaPublication(stepEntry("reward")).content())
            said.fire(Said(alex, "hello"))
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("reward")
        }
    }

    test("a leave entry's chain runs on the engine the protagonist left, though it no longer holds them") {
        val reached = StepsReached()
        EventHarness(Event_startHandler(), reached.handler).use { events ->
            events.publish(
                FormulaPublication(
                    eventEntry<ProtagonistLeft>("on leave", ProtagonistLeftDefinition.id, next = listOf("farewell")),
                    stepEntry("farewell"),
                ).content(),
            )
            val session = sessionOf(alex)
            val row = SessionEntry(LeaseState.Held(EngineId("harness"), Instant.EPOCH, "run", "claim"), SessionValue(alex, Instant.EPOCH))
            events.report(PresenceChange.Opened(alex), PresenceChange.Caught(alex), PresenceChange.Put(session, row))

            events.leave(alex)
            events.report(PresenceChange.Ended(session, row.copy(state = LeaseState.Vacant(EngineId("harness")))))
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("farewell")
        }
    }

    listOf(
        RuleCase(
            "a cancelable event entry denies its event while cancel holds, and starts its chain",
            Var.Value(true),
            true,
            true,
            listOf("warning"),
        ),
        RuleCase(
            "a cancelable event entry allows its event while cancel does not hold, and starts its chain",
            Var.Value(true),
            false,
            false,
            listOf("warning"),
        ),
        RuleCase("a cancelable event entry whose condition fails neither decides nor starts its chain", never, true, false, emptyList()),
    ).forEach { case ->
        test(case.name) {
            val said = plainSource(Said::class)
            val reached = StepsReached()
            EventHarness(said, CancelableEvent_ruleHandler(), reached.handler).use { events ->
                val guard =
                    cancelableSaidEntry("guard", condition = case.condition, cancel = Var.Value(case.cancel), next = listOf("warning"))
                events.publish(FormulaPublication(guard, stepEntry("warning")).content())

                val outcome = said.fire(Said(alex, "hello"))
                events.tick()
                events.tick()

                (outcome is Outcome.Denied<*>) shouldBe case.denied
                reached.names shouldContainExactly case.steps
            }
        }
    }
}

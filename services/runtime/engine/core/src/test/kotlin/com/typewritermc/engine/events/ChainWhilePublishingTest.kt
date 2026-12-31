package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.originOf
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.StepEntry
import com.typewritermc.engine.values.testing.fillingIn
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Param
import com.typewritermc.events.Triggered
import com.typewritermc.events.ruleType
import com.typewritermc.formula.Var
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.Write
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe

/** Where a chain goes on to when a creator publishes while it is under way: one version of the links, and all of it. */
val ChainWhilePublishingTest by testSuite {
    val alex = protagonist("alex")
    val asking = stepEntry("asking", inputs = mapOf("amount" to int))

    /** What steps are reached when [later] replaces [first] at the moment [event], [step] or the [realm] calls the given publication. */
    suspend fun reached(
        first: List<PublishedResource>,
        later: List<PublishedResource>,
        event: (publish: () -> Unit) -> Unit = {},
        step: suspend (Triggered<StepEntry>, publish: () -> Unit) -> Unit = { reached, _ -> reached.complete() },
        realm: (publish: () -> Unit) -> Attempt = { Committed },
    ): List<String> {
        val said = plainSource(Said::class)
        lateinit var publish: () -> Unit
        val steps = StepsReached { if (it.event.entry.name == "first") step(it, publish) else it.complete() }
        val start =
            after(Said::class, Param.Candidate(EventEntry::class.ruleType(), ofEvent = true, name = "entry")) { happened, values ->
                event(publish)
                @Suppress("UNCHECKED_CAST")
                happened.start(values.single() as Candidate<EventEntry<Said>>)
            }
        val writes =
            object : Submissions {
                override suspend fun submit(write: Write): Attempt = realm(publish)

                override suspend fun submit(write: GuardedWrite): Decision = error("Nothing here is guarded.")
            }
        EventHarness(said, start, steps.handler, writes = writes).use { events ->
            publish = { events.publish(FormulaPublication(*later.toTypedArray()).content()) }
            events.publish(FormulaPublication(*first.toTypedArray()).content())
            said.fire(Said(alex, "go"), originOf(alex))
            repeat(5) { events.tick() }
        }
        return steps.names
    }

    val known = listOf(stepEntry("praise"), stepEntry("full"))
    val withNew = known + stepEntry("new")
    val paying = Changes("paying", "changes", emptyMap())

    for ((what, before, now, others) in listOf(
        Later("are the same", listOf("praise"), listOf("praise")),
        Later("lead to another entry", listOf("praise"), listOf("full")),
        Later("lead to an entry that is new too", listOf("praise"), listOf("new"), withNew),
        Later("have one more", listOf("praise"), listOf("praise", "full")),
        Later("have one less", listOf("praise", "full"), listOf("praise")),
    )) {
        test("an event whose links $what since its chain started goes on to $now") {
            reached(
                listOf(saidEntry("start", next = before)) + known,
                listOf(saidEntry("start", next = now)) + others,
                event = { publish -> publish() },
            ) shouldContainExactlyInAnyOrder now
        }

        val start = saidEntry("start", next = listOf("first"))

        test("a step whose links $what while its action runs goes on to $now") {
            reached(
                listOf(start, stepEntry("first", next = before)) + known,
                listOf(start, stepEntry("first", next = now)) + others,
                step = { step, publish ->
                    publish()
                    step.complete()
                },
            ) shouldContainExactlyInAnyOrder listOf("first") + now
        }

        test("a step whose links $what while the realm makes its changes goes on to $now") {
            reached(
                listOf(start, stepEntry("first", next = before, changes = Var.Value(paying))) + known,
                listOf(start, stepEntry("first", next = now, changes = Var.Value(paying))) + others,
                realm = { publish ->
                    publish()
                    Committed
                },
            ) shouldContainExactlyInAnyOrder listOf("first") + now
        }

        test("a step whose refused links $what while the realm refuses its changes goes on to $now") {
            reached(
                listOf(start, stepEntry("first", refused = before, changes = Var.Value(paying))) + known,
                listOf(start, stepEntry("first", refused = now, changes = Var.Value(paying))) + others,
                realm = { publish ->
                    publish()
                    Refused("The purse is empty")
                },
            ) shouldContainExactlyInAnyOrder listOf("first") + now
        }
    }

    test("a step whose link is changed while it chooses among them goes on by one version of that link") {
        val start = saidEntry("start", next = listOf("first"))
        val steps = listOf(stepEntry("praise"), asking)
        reached(
            listOf(start, stepEntry("first", next = listOf("asking")).fillingIn(0, int, "5")) + steps,
            listOf(start, stepEntry("first", next = listOf("praise"))) + steps,
            step = { step, publish -> step.complete(step.triggers()) { possible -> possible.also { publish() } } },
        ).size shouldBe 2
    }
}

/** Links that led to [before] and lead to [now] once the publication with [others] is applied. */
private data class Later(
    val what: String,
    val before: List<String>,
    val now: List<String>,
    val others: List<PublishedResource> = listOf(stepEntry("praise"), stepEntry("full")),
)

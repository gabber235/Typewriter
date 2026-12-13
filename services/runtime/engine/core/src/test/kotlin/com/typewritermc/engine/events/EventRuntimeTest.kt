package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.BrokenLive
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.GuardEntry
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.Shove
import com.typewritermc.engine.events.testing.TestChat
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.published
import com.typewritermc.engine.events.testing.reason
import com.typewritermc.engine.events.testing.subjectOf
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.Candidate
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.allow
import com.typewritermc.events.deny
import com.typewritermc.events.emit
import com.typewritermc.events.pass
import com.typewritermc.identity.Protagonist
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import java.util.concurrent.CopyOnWriteArrayList

/** Verdicts decide an occurrence inline; what follows runs as chains of its subject once the engine kind's tick ends. */
val EventRuntimeTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")

    test("a verdict handler that throws counts as a pass") {
        val pokes = plainSource(Poke::class)
        EventHarness(
            pokes,
            verdict(Poke::class) { _, _ -> error("broken rule") },
            verdict(Poke::class) { _, _ -> deny(reason("guarded")) },
        ).use { events ->
            events.publish()
            pokes.fire(Poke()) shouldBe Outcome.Denied(Poke(), reason("guarded"))
        }
    }

    test("after handlers see only allowed occurrences, unless they ask for the outcome, and run once the tick ends") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            pokes,
            verdict(Poke::class) { poke, _ -> if (poke.strength > 1) deny(reason("too hard")) else allow() },
            after(Poke::class) { poke, _ -> seen += "allowed ${poke.strength}" },
            after(Poke::class, Param.Outcome) { _, values -> seen += "outcome ${(values.single() as Outcome<*>)::class.simpleName}" },
        ).use { events ->
            events.publish()
            pokes.fire(Poke(strength = 1))
            seen.shouldBeEmpty()
            events.tick()
            pokes.fire(Poke(strength = 2))
            events.tick()

            seen shouldContainExactly listOf("allowed 1", "outcome Allowed", "outcome Denied")
        }
    }

    test("a follow up runs in the occurrence's chain only when the outcome matches its verdict") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            pokes,
            verdict(Poke::class) { poke, _ ->
                if (poke.strength > 1) {
                    deny(reason("too hard")) { seen += "denied" }
                } else {
                    pass { seen += "passed" }
                }
            },
        ).use { events ->
            events.publish()
            pokes.fire(Poke(strength = 1))
            pokes.fire(Poke(strength = 2))
            events.tick()

            seen.sorted() shouldContainExactly listOf("denied", "passed")
        }
    }

    test("a follow up that throws leaves the other follow ups and the after handlers of its occurrence running") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            pokes,
            verdict(Poke::class) { _, _ -> pass { error("broken follow up") } },
            verdict(Poke::class) { _, _ -> pass { seen += "other follow up" } },
            after(Poke::class) { _, _ -> seen += "after" },
        ).use { events ->
            events.publish()
            pokes.fire(Poke())
            events.tick()

            seen.sorted() shouldContainExactly listOf("after", "other follow up")
        }
    }

    test("a live resolver that throws leaves its handler without the trait, and the occurrence still decided") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            pokes,
            BrokenLive(),
            verdict(Poke::class, Param.Trait(TestChat::class)) { _, _ -> allow { seen += "trait verdict" } },
            verdict(Poke::class) { _, _ -> deny(reason("guarded")) },
            after(Poke::class, Param.Trait(TestChat::class, optional = true), Param.Outcome) { _, _ -> seen += "after" },
        ).use { events ->
            events.publish()
            pokes.fire(Poke(alex)) shouldBe Outcome.Denied(Poke(alex), reason("guarded"))
            events.tick()

            seen shouldContainExactly listOf("after")
        }
    }

    test("a handler whose required parameter cannot be resolved does not run, an optional one runs with null") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<Any?>()
        EventHarness(
            pokes,
            after(Poke::class, Param.Origin()) { _, values -> seen += values.single() },
            after(Poke::class, Param.Origin(optional = true)) { _, values -> seen += values.single() },
            after(Poke::class, Param.Identity(Protagonist::class)) { _, values -> seen += values.single() },
            held = setOf(alex, sam),
        ).use { events ->
            events.publish()
            pokes.fire(Poke(sam))
            events.tick()

            seen.toSet() shouldBe setOf(null, sam)
            seen.size shouldBe 2
        }
    }

    test("a rule entry decides only on the event it is about, with its page priority") {
        val pokes = plainSource(Poke::class)
        EventHarness(
            pokes,
            verdict(CancelableEvent::class, Param.Candidate(GuardEntry::class, ofEvent = true)) { _, values ->
                deny(reason((values.single() as Candidate<*>).entry.name))
            },
            verdict(Poke::class) { _, _ -> allow() },
        ).use { events ->
            events.publish(published(GuardEntry<Shove>("about shoves"), about = Shove::class, priority = 5))
            pokes.fire(Poke()) shouldBe Outcome.Allowed(Poke())
            events.publish(published(GuardEntry<Poke>("about pokes"), about = Poke::class, priority = 5))
            pokes.fire(Poke()) shouldBe Outcome.Denied(Poke(), reason("about pokes"))
        }
    }

    test("an event an after handler emits is handled in a chain of its own, after the chain that emitted it") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            pokes,
            after(Poke::class) { poke, _ -> if (poke.strength == 1) emit(Poke(poke.protagonist, strength = 2)) },
            after(Poke::class) { poke, _ -> seen += "poke ${poke.strength}" },
        ).use { events ->
            events.publish()
            pokes.fire(Poke())
            events.tick()
            seen shouldContainExactly listOf("poke 1")
            events.chains.parked(subjectOf(alex)) shouldContainExactly listOf("Poke")
            events.tick()

            seen shouldContainExactly listOf("poke 1", "poke 2")
            events.chains.parked(subjectOf(alex)).shouldBeEmpty()
        }
    }

    test("an event emitted about a protagonist this engine does not hold runs no handler and is dropped") {
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(after(Poke::class) { poke, _ -> seen += poke.protagonist.principal.id }).use { events ->
            events.publish()
            events.emit(Poke(sam))
            events.emit(Poke(alex))
            events.chains.parked(subjectOf(sam)).shouldBeEmpty()
            events.tick()

            seen shouldContainExactly listOf("alex")
            events.telemetry
                .metrics()
                .single { it.name == DroppedEvents.DROPPED }
                .longSumData.points
                .sumOf { it.value } shouldBe 1
        }
    }

    test("what follows an occurrence never runs inside the platform event that raised it, only once its tick ends") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            pokes,
            verdict(Poke::class) { _, _ -> pass { seen += "follow up" } },
            after(Poke::class) { _, _ -> seen += "after" },
        ).use { events ->
            events.publish()
            pokes.fire(Poke())
            events.chains.settled()
            seen.shouldBeEmpty()

            events.tick()

            seen shouldContainExactly listOf("follow up", "after")
        }
    }
}

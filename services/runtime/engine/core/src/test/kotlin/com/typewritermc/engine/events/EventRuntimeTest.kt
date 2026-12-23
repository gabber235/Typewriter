package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.BrokenProvider
import com.typewritermc.engine.events.testing.Duel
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
import com.typewritermc.events.ComputedResultPolicy
import com.typewritermc.events.HasChat
import com.typewritermc.events.MaintainedRule
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.Timeout
import com.typewritermc.events.Values
import com.typewritermc.events.allow
import com.typewritermc.events.deny
import com.typewritermc.events.emit
import com.typewritermc.events.pass
import com.typewritermc.events.ruleType
import com.typewritermc.identity.Protagonist
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.typeOf

/** Verdicts decide an occurrence inline; what follows runs as chains of its subject once the engine kind's tick ends. */
val EventRuntimeTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")

    test("a handler requiring an unavailable host capability neither demands its source nor prevents other handlers") {
        val pokes = plainSource(Poke::class)
        val shoves = plainSource(Shove::class)
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            pokes,
            shoves,
            after(Poke::class, Param.Value("chat", typeOf<HasChat>())) { _, _ -> error("No chat capability exists on this host") },
            after(Shove::class) { _, _ -> seen += "available" },
        ).use { events ->
            events.publish()
            pokes.keys.shouldBeEmpty()
            events.emit(Poke(alex))
            shoves.fire(Shove(alex))
            events.tick()
            seen shouldContainExactly listOf("available")
        }
    }

    test("an occurrence consumes a discovered pure rule through its candidate receiver") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<Int>()
        val derived =
            object : MaintainedRule<Values<GuardEntry<Poke>>, Int> {
                override val id = "guard-value"
                override val receiver = typeOf<Values<GuardEntry<Poke>>>()
                override val inputs = emptyList<RuleInput>()
                override val result = typeOf<Int>()

                override suspend fun run(
                    receiver: Values<GuardEntry<Poke>>,
                    values: List<Any?>,
                ): Int = receiver.resource.resource.value.length
            }
        EventHarness(
            pokes,
            derived,
            ComputedResultPolicy,
            after(
                Poke::class,
                Param.Candidate(typeOf<GuardEntry<Poke>>(), name = "guard"),
                Param.Value("derived", typeOf<Int>()),
            ) { _, values -> seen += values[1] as Int },
        ).use { events ->
            events.publish(published(GuardEntry<Poke>(name = "guard")))
            pokes.fire(Poke(alex))
            events.tick()
            seen shouldContainExactly listOf(5)
        }
    }

    test("an event resolves declared value providers after a cold input becomes ready") {
        val pokes = plainSource(Poke::class)
        val answer = kotlinx.coroutines.CompletableDeferred<String>()
        val seen = CopyOnWriteArrayList<String>()
        val provider =
            object : RuleProvider {
                override val id = "greeting"
                override val inputs = listOf(RuleInput("player", typeOf<Protagonist>()))
                override val result = typeOf<String>()

                override suspend fun resolve(values: List<Any?>): Any = answer.await()
            }
        EventHarness(
            pokes,
            provider,
            after(Poke::class, Param.Value("greeting", typeOf<String>())) { _, values -> seen += values.single() as String },
        ).use { events ->
            events.publish()
            pokes.fire(Poke(alex))
            answer.complete("ready")
            events.tick()
            seen shouldContainExactly listOf("ready")
        }
    }

    test("a rule can ask for two different roles of the same identity kind") {
        val duels = plainSource(Duel::class)
        val seen = CopyOnWriteArrayList<Pair<Any?, Any?>>()
        EventHarness(
            duels,
            after(
                Duel::class,
                Param.Identity(Protagonist::class.ruleType(), role = "defender"),
                Param.Identity(Protagonist::class.ruleType(), role = "attacker"),
            ) { _, values ->
                seen += values[0] to values[1]
            },
        ).use { events ->
            events.publish()
            duels.fire(Duel(alex, sam))
            events.tick()
            seen shouldContainExactly listOf(sam to alex)
        }
    }

    test("a timed out verdict passes by default and a late answer only affects the next event") {
        val pokes = plainSource(Poke::class)
        val protected = CompletableDeferred<Boolean>()
        val seen = CopyOnWriteArrayList<Int>()
        EventHarness(
            pokes,
            verdict(Poke::class) { poke, _ ->
                if (protected.await()) deny(reason("guarded")) { seen += poke.strength } else pass()
            },
        ).use { events ->
            events.publish()
            pokes.fire(Poke(strength = 1)) shouldBe Outcome.Allowed(Poke(strength = 1))
            protected.complete(true)
            pokes.fire(Poke(strength = 2)) shouldBe Outcome.Denied(Poke(strength = 2), reason("guarded"))
            events.tick()
            seen shouldContainExactly listOf(2)
        }
    }

    test("a protective rule can deny on timeout without overriding its next ready answer") {
        val pokes = plainSource(Poke::class)
        val ready = CompletableDeferred<Unit>()
        EventHarness(
            pokes,
            verdict(Poke::class, onTimeout = Timeout.Deny) { _, _ ->
                ready.await()
                pass()
            },
        ).use { events ->
            events.publish()
            (pokes.fire(Poke()) is Outcome.Denied) shouldBe true
            ready.complete(Unit)
            pokes.fire(Poke()) shouldBe Outcome.Allowed(Poke())
        }
    }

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

    test("a failed provider skips its invocation while another verdict still decides the occurrence") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            pokes,
            BrokenProvider(),
            verdict(Poke::class, Param.Value("chat", typeOf<TestChat>())) { _, _ -> allow { seen += "trait verdict" } },
            verdict(Poke::class) { _, _ -> deny(reason("guarded")) },
            after(Poke::class, Param.Value("chat", typeOf<TestChat?>()), Param.Outcome) { _, _ -> seen += "after" },
        ).use { events ->
            events.publish()
            pokes.fire(Poke(alex)) shouldBe Outcome.Denied(Poke(alex), reason("guarded"))
            events.tick()

            seen shouldContainExactly emptyList()
        }
    }

    test("a handler whose required parameter cannot be resolved does not run, an optional one runs with null") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<Any?>()
        EventHarness(
            pokes,
            after(Poke::class, Param.Origin()) { _, values -> seen += values.single() },
            after(Poke::class, Param.Origin(optional = true)) { _, values -> seen += values.single() },
            after(Poke::class, Param.Identity(Protagonist::class.ruleType())) { _, values -> seen += values.single() },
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
            verdict(CancelableEvent::class, Param.Candidate(GuardEntry::class.ruleType(), ofEvent = true)) { _, values ->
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

    test("what a source event's rules emit about its player does not reach the connection that replaced theirs") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            pokes,
            verdict(Poke::class) { _, _ -> pass { emit(Shove(alex)) } },
            after(Poke::class) { _, _ -> emit(Shove(sam)) },
            after(Shove::class) { shove, _ -> seen += shove.protagonist.principal.id },
            held = setOf(alex, sam),
        ).use { events ->
            events.publish()
            pokes.fire(Poke(alex))
            events.leave(alex)
            events.join(alex)
            events.tick()
            events.tick()
            seen shouldContainExactly listOf("sam")

            pokes.fire(Poke(alex))
            events.tick()
            events.tick()
            seen shouldContainExactlyInAnyOrder listOf("sam", "sam", "alex")
        }
    }

    test("a source event whose player reconnects while it is taken belongs to the connection it was taken for") {
        val pokes = plainSource(Poke::class)
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            pokes,
            after(Poke::class) { _, _ -> emit(Shove(alex)) },
            after(Shove::class) { shove, _ -> seen += shove.protagonist.principal.id },
        ).use { events ->
            events.publish()
            events.afterNextClaimsRead {
                events.leave(alex)
                events.join(alex)
            }
            pokes.fire(Poke(alex))
            events.tick()
            events.tick()

            seen.shouldBeEmpty()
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

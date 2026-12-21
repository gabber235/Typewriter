package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.GuardEntry
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.Shove
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.published
import com.typewritermc.engine.events.testing.reason
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.EventKey
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.events.deny
import com.typewritermc.events.ruleType
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.nondeterministic.eventually
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.reflect.typeOf
import kotlin.time.Duration.Companion.seconds

/** A source produces only for the keys some handler could run for, and hears each change of them. */
val SourceKeysTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")
    val kai = protagonist("kai")

    test("subscription subject policy can keep one global observation with zero or many held players") {
        val delegate = plainSource(Poke::class)
        var candidates = emptySet<com.typewritermc.identity.Identity>()
        val source =
            object : Source<Poke, Unit> by delegate {
                override fun subjects(
                    subscription: Unit,
                    held: Set<com.typewritermc.identity.Identity>,
                    shape: com.typewritermc.events.EventShape<Poke>?,
                ): Set<com.typewritermc.identity.Identity?> {
                    candidates = held
                    return setOf(null)
                }
            }
        EventHarness(source, after(Poke::class) { _, _ -> }, held = emptySet()).use { events ->
            events.publish()
            delegate.keys shouldBe setOf(EventKey(null, Unit))
            candidates.any { it is com.typewritermc.identity.Engine } shouldBe true
            events.join(alex)
            events.join(sam)
            delegate.keys shouldBe setOf(EventKey(null, Unit))
            events.leave(alex)
            events.leave(sam)
            events.afterGrace()
            delegate.keys shouldBe setOf(EventKey(null, Unit))
        }
    }

    test("initial provider version replay closes the demand gap before its observer starts") {
        val version = MutableStateFlow<RuleAnswer<String>>(RuleAnswer.Ready("allowed-0"))
        val delegate = plainSource(Poke::class)
        val source =
            object : Source<Poke, Unit> by delegate {
                override fun open(sink: Sink<Poke>): Serving<Unit> {
                    val serving = delegate.open(sink)
                    version.value = RuleAnswer.Ready("denied-1")
                    return serving
                }
            }
        val provider =
            object : RuleProvider {
                override val id = "gate"
                override val inputs = emptyList<RuleInput>()
                override val result = typeOf<String>()
                override val state = version

                override fun peek(values: List<Any?>) = RuleAnswer.Ready(answer())

                override suspend fun resolve(values: List<Any?>): Any? = answer()

                private fun answer(): String? = (version.value as? RuleAnswer.Ready<String>)?.value?.takeIf { it.startsWith("allowed") }
            }
        EventHarness(
            source,
            provider,
            after(Poke::class, Param.Value("gate", typeOf<String>())) { _, _ -> },
        ).use { events ->
            version.value shouldBe RuleAnswer.Ready("denied-1")
            eventually(5.seconds) {
                events.afterGrace()
                delegate.open shouldBe false
            }
        }
    }

    test("a source sees only the subjects this engine holds, and is told those that left once their grace passed") {
        val pokes = plainSource(Poke::class)
        EventHarness(
            pokes,
            verdict(
                CancelableEvent::class,
                Param.Candidate(GuardEntry::class.ruleType(), ofEvent = true),
            ) { _, _ -> deny(reason("guarded")) },
        ).use { events ->
            pokes.open shouldBe false
            events.publish(published(GuardEntry<Poke>(), about = Poke::class))
            pokes.keys shouldBe setOf(EventKey(alex, Unit))

            events.join(sam)
            events.join(kai)
            pokes.keys shouldBe setOf(EventKey(alex, Unit), EventKey(sam, Unit), EventKey(kai, Unit))
            events.leave(alex)
            events.leave(kai)
            events.afterGrace()

            pokes.keys shouldBe setOf(EventKey(sam, Unit))
            pokes.changes.last() shouldBe (emptySet<EventKey<Unit>>() to setOf(EventKey(alex, Unit), EventKey(kai, Unit)))
        }
    }

    test("a player the engine starts holding is served before the event of that same join decides") {
        val pokes = plainSource(Poke::class)
        EventHarness(pokes, verdict(Poke::class) { _, _ -> deny(reason("guarded")) }).use { events ->
            events.publish()

            events.join(sam)

            pokes.fire(Poke(sam)) shouldBe Outcome.Denied(Poke(sam), reason("guarded"))
        }
    }

    test("a source is told a key it no longer serves only once the demand grace passed") {
        val pokes = plainSource(Poke::class)
        EventHarness(pokes, verdict(Poke::class) { _, _ -> deny(reason("guarded")) }).use { events ->
            events.publish()
            events.join(sam)
            events.leave(sam)

            pokes.keys shouldBe setOf(EventKey(alex, Unit), EventKey(sam, Unit))
            events.afterGrace()
            pokes.keys shouldBe setOf(EventKey(alex, Unit))
        }
    }

    test("a subject that leaves and returns within the grace keeps its key, and the source hears nothing of it") {
        val pokes = plainSource(Poke::class)
        EventHarness(pokes, verdict(Poke::class) { _, _ -> deny(reason("guarded")) }).use { events ->
            events.publish()
            val heard = pokes.changes.size
            events.leave(alex)
            events.join(alex)
            events.afterGrace()

            pokes.keys shouldBe setOf(EventKey(alex, Unit))
            pokes.changes.size shouldBe heard
        }
    }

    test("a publish that leaves no runnable handler closes the source, and one that brings one back opens it again") {
        val pokes = plainSource(Poke::class)
        EventHarness(
            pokes,
            verdict(
                CancelableEvent::class,
                Param.Candidate(GuardEntry::class.ruleType(), ofEvent = true),
            ) { _, _ -> deny(reason("guarded")) },
        ).use { events ->
            events.publish(published(GuardEntry<Poke>(), about = Poke::class))
            events.publish(published(GuardEntry<Shove>(), about = Shove::class))
            events.afterGrace()
            pokes.open shouldBe false
            events.publish(published(GuardEntry<Poke>("renamed"), about = Poke::class))

            pokes.open shouldBe true
            pokes.opens shouldBe 2
        }
    }

    test("a source with no handler for its events is never opened") {
        val pokes = plainSource(Poke::class)
        EventHarness(pokes, verdict(Shove::class) { _, _ -> deny(reason("guarded")) }).use { events ->
            events.publish()

            pokes.open shouldBe false
        }
    }
}

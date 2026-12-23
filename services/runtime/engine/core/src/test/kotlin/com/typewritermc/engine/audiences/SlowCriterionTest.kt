package com.typewritermc.engine.audiences

import com.typewritermc.engine.events.testing.CandidatesRan
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.reason
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.engine.live.Beats
import com.typewritermc.engine.live.Vigor
import com.typewritermc.engine.live.VigorWriter
import com.typewritermc.engine.live.vigorFormulas
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.pagedBook
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.EnginePart
import com.typewritermc.events.EventShape
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.Timeout
import com.typewritermc.events.deny
import com.typewritermc.events.pass
import com.typewritermc.events.ruleType
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.nondeterministic.eventually
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.ints.shouldBeLessThanOrEqual
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KClass
import kotlin.reflect.typeOf
import kotlin.time.Duration.Companion.seconds

/** Something about [protagonist] and the audience [node], so a handler can ask whether they are in it. */
private interface AboutAudience : CancelableEvent {
    val protagonist: Protagonist
    val node: ResourceIdentity<AudienceEntry>
}

private data class Asked(
    override val protagonist: Protagonist,
    override val node: ResourceIdentity<AudienceEntry>,
) : AboutAudience

/** As [Asked], for a handler no decision stands before. */
private data class Wondered(
    override val protagonist: Protagonist,
    override val node: ResourceIdentity<AudienceEntry>,
) : AboutAudience

private class AboutAudienceShape<E : AboutAudience>(
    override val event: KClass<E>,
) : EventShape<E> {
    override val subjectType = Protagonist::class
    override val identityTypes =
        mapOf("protagonist" to Protagonist::class.ruleType(), "node" to typeOf<ResourceIdentity<AudienceEntry>>())

    override fun subject(event: E) = event.protagonist

    override fun identities(event: E) = mapOf("protagonist" to event.protagonist, "node" to event.node)
}

private val alex = protagonist("alex")
private val wounded = ResourceIdentity<AudienceEntry>(ResourceId("wounded"))
private val vigorOf = Param.Value("vigor", typeOf<Vigor?>())
private val inside = Param.Value("inside", typeOf<InAudience?>())

/** An engine with one audience whose criterion the test can hold, so everything that reads it meanwhile can be seen. */
private class SlowAudience(
    vararg parts: EnginePart,
    private val watched: Boolean = true,
) : AutoCloseable {
    private val beats = Beats()
    private val writer = VigorWriter(alex to 20.0)
    val gate = Gate()
    val asks = plainSource(Asked::class)
    val events =
        EventHarness(
            *audienceParts(beats, writer, StepsReached()),
            AboutAudienceShape(Asked::class),
            AboutAudienceShape(Wondered::class),
            asks,
            *parts,
        )

    fun publish(criterion: String = "vigor < 15") {
        val reaction = if (watched) arrayOf(reaction(fireOnJoin = false)) else emptyArray()
        val audience = if (watched) audience("wounded", criterion, "reaction") else audience("wounded", criterion)
        events.publish(FormulaPublication(audience, *reaction).content(vigorFormulas(gate::pass)))
    }

    /** Ends a tick in which alex has [vigor]. */
    suspend fun tickAt(vigor: Double) {
        writer.levels[alex] = vigor
        beats.beat()
        events.tickEndsSoon()
    }

    /** Alex got to 9 and the worker is held working out who is in the audience for it. */
    suspend fun holdAtNine() {
        publish()
        repeat(2) { tickAt(20.0) }
        events.settled()
        gate.hold()
        tickAt(9.0)
        gate.reached()
    }

    suspend fun release() {
        gate.release()
        events.settled()
    }

    override fun close() {
        gate.release()
        events.close()
    }
}

/**
 * What reads a criterion slower than a tick sees while it is worked out. Nobody decides on an answer an ended tick
 * already replaced, the thread that owns the players never waits for the worker, and who does not need it goes on.
 */
val SlowCriterionTest by testSuite {
    test("a handler gets the values its own tick left, and one that needs the audience waits for the answer they give") {
        val said = plainSource(Said::class)
        val pokes = plainSource(Poke::class)
        val vigors = CopyOnWriteArrayList<Double?>()
        val answers = CopyOnWriteArrayList<Pair<Double?, Boolean>>()
        val unrelated = CopyOnWriteArrayList<Int>()
        SlowAudience(
            said,
            pokes,
            after(Said::class, vigorOf) { _, values -> vigors += (values.single() as Vigor?)?.value },
            after(Asked::class, vigorOf, inside) { _, values -> answers += (values[0] as Vigor?)?.value to (values[1] != null) },
            after(Poke::class) { poke, _ -> unrelated += poke.strength },
        ).use { slow ->
            slow.holdAtNine()

            // More than there are chain workers, so one that blocked its worker would hold up the unrelated one.
            repeat(8) { slow.asks.fire(Asked(alex, wounded)) }
            said.fire(Said(alex, "hello"))
            pokes.fire(Poke(alex, strength = 7))
            slow.tickAt(30.0)

            eventually(2.seconds) {
                unrelated shouldContainExactly listOf(7)
                vigors shouldContainExactly listOf(30.0)
            }
            answers shouldBe emptyList()
            val whileHeld = slow.gate.passes

            slow.release()
            answers shouldContainExactly List(8) { 30.0 to false }
            // Once for whoever asked and once for who watches, however many asked.
            (slow.gate.passes - whileHeld) shouldBeLessThanOrEqual 2
        }
    }

    test("a handler that waited finishes although every later tick changes the value again") {
        val answers = CopyOnWriteArrayList<Pair<Double?, Boolean>>()
        SlowAudience(
            after(Asked::class, vigorOf, inside) { _, values -> answers += (values[0] as Vigor?)?.value to (values[1] != null) },
        ).use { slow ->
            slow.holdAtNine()
            slow.asks.fire(Asked(alex, wounded))
            slow.tickAt(8.0)
            slow.gate.release()

            // Each criterion now takes longer than a tick.
            slow.gate.everyPassTakes(20)
            var vigor = 100.0
            eventually(3.seconds) {
                slow.tickAt(vigor++)
                answers.size shouldBe 1
            }
            slow.gate.everyPassTakes(0)
            val (seen, member) = answers.single()
            member shouldBe (checkNotNull(seen) < 15)
        }
    }

    test("a handler that waited follows a publication and a quit that came meanwhile") {
        val answers = CopyOnWriteArrayList<Pair<Double?, Boolean>>()
        val record = after(Asked::class, vigorOf, inside) { _, values -> answers += (values[0] as Vigor?)?.value to (values[1] != null) }
        SlowAudience(record).use { slow ->
            slow.holdAtNine()
            slow.asks.fire(Asked(alex, wounded))
            slow.tickAt(30.0)
            soon { slow.publish("vigor < 50") }
            slow.release()

            answers shouldContainExactly listOf(30.0 to true)
        }

        answers.clear()
        SlowAudience(record).use { slow ->
            slow.holdAtNine()
            slow.asks.fire(Asked(alex, wounded))
            slow.tickAt(8.0)
            soon { slow.events.owning { slow.events.leave(alex) } }
            slow.release()

            answers shouldContainExactly listOf(null to false)
        }
    }

    listOf(true, false).forEach { watched ->
        val described = if (watched) "while the worker works it out" else "that nothing read before"
        test("a decision about a slow audience $described never holds up the tick") {
            val said = plainSource(Said::class)
            val vigors = CopyOnWriteArrayList<Double?>()
            SlowAudience(
                said,
                verdict(Asked::class, inside, onTimeout = Timeout.Deny) { _, values ->
                    if (values.single() == null) pass() else deny(reason("wounded"))
                },
                verdict(Said::class, vigorOf) { _, values ->
                    vigors += (values.single() as Vigor?)?.value
                    pass()
                },
                watched = watched,
            ).use { slow ->
                if (watched) {
                    slow.holdAtNine()
                    slow.tickAt(30.0)
                } else {
                    slow.publish()
                    slow.gate.hold()
                }

                soon { slow.events.owning { slow.asks.fire(Asked(alex, wounded)) } }.shouldBeInstanceOf<Outcome.Denied<*>>()
                soon { slow.events.owning { said.fire(Said(alex, "hello")) } }.shouldBeInstanceOf<Outcome.Allowed<*>>()
                vigors shouldContainExactly listOf(if (watched) 30.0 else 20.0)

                slow.release()
                if (watched) {
                    slow.tickAt(30.0)
                    slow.events.settled()
                }
                // Kept current for who watches. Without one, what the decision that gave up asked for is there for the next,
                // which has nothing left to wait with in this tick.
                soon { slow.events.owning { slow.asks.fire(Asked(alex, wounded)) } }.shouldBeInstanceOf<Outcome.Allowed<*>>()
            }
        }
    }

    test("decisions that keep timing out cost each tick no more than one, and hold up no handler that still waits") {
        val answers = CopyOnWriteArrayList<Double?>()
        SlowAudience(
            verdict(Asked::class, inside, onTimeout = Timeout.Deny) { _, _ -> pass() },
            after(Wondered::class, vigorOf, inside) { _, values -> answers += (values[0] as Vigor?)?.value },
        ).use { slow ->
            slow.holdAtNine()
            slow.events.emit(Wondered(alex, wounded))
            slow.tickAt(30.0)

            repeat(5) {
                soon {
                    slow.events.owning {
                        repeat(100) { slow.asks.fire(Asked(alex, wounded)).shouldBeInstanceOf<Outcome.Denied<*>>() }
                    }
                }
                slow.tickAt(30.0)
            }
            answers shouldBe emptyList()

            slow.release()
            answers shouldContainExactly listOf(30.0)
            soon { slow.events.owning { slow.asks.fire(Asked(alex, wounded)) } }.shouldBeInstanceOf<Outcome.Allowed<*>>()
        }
    }

    test("a book with a slow condition holds up neither a tick nor a join, and applies once it is known") {
        val sam = protagonist("sam")
        val beats = Beats()
        val writer = VigorWriter(alex to 9.0, sam to 9.0)
        val said = plainSource(Said::class)
        val ran = CandidatesRan(Said::class)
        val gate = Gate()
        EventHarness(*audienceParts(beats, writer, StepsReached()), said, ran.handler).use { events ->
            events.publish(
                FormulaPublication(*pagedBook("quests", Var.Computed(formula("vigor < 15"))), saidEntry("greeting", page = "quests page"))
                    .content(vigorFormulas(gate::pass)),
            )
            events.tick()

            gate.hold()
            writer.levels[alex] = 8.0
            beats.beat()
            events.tickEndsSoon()
            gate.reached()
            soon { events.owning { said.fire(Said(alex, "hello")) } }
            soon { events.owning { events.join(sam) } }
            soon { events.owning { said.fire(Said(sam, "hello")) } }
            ran.subjects shouldBe emptyList()

            gate.release()
            events.settled()
            repeat(2) { events.tick() }
            said.fire(Said(alex, "hello"))
            said.fire(Said(sam, "hello"))
            ran.subjects shouldContainExactly listOf(alex, sam)
        }
    }
}

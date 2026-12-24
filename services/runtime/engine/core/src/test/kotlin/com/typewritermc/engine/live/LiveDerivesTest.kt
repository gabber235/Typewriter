package com.typewritermc.engine.live

import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.events.LiveResultPolicy
import com.typewritermc.events.MaintainedRule
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleLinkException
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.stored.Because
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KType
import kotlin.reflect.typeOf

/** That [protagonist] is about to fall over: a live value worked out from their vigor. */
private data class Faint(
    val protagonist: Protagonist,
    val vigor: Double,
) : Live

private class FaintShape : LiveShape<Faint> {
    override val type = typeOf<Faint>()
    override val declaration = "e1f0000000000000000000000000b003"
    override val inputs = listOf(RuleInput("protagonist", typeOf<Protagonist>()))

    override fun key(value: Faint) = faintKey(value.protagonist)
}

private fun faintKey(protagonist: Protagonist): LiveKey<Faint> = LiveKey(FaintShape().declaration, mapOf("protagonist" to protagonist))

/** A hand written rule on a vigor, as KSP generates one, that keeps every vigor it ran for in [ran]. */
private class OnVigor<O : Live>(
    override val result: KType,
    vararg inputs: RuleInput,
    private val derive: (Vigor, List<Any?>) -> O?,
) : MaintainedRule<Vigor, O> {
    override val id = "test.on_vigor.$result"
    override val receiver = typeOf<Vigor>()
    override val inputs = inputs.toList()
    val ran: MutableList<Double> = CopyOnWriteArrayList()

    override suspend fun run(
        receiver: Vigor,
        values: List<Any?>,
    ): O? {
        ran += receiver.value
        return derive(receiver, values)
    }
}

/** A live value a rule derives from others: when it runs, for whom, and what its absence means. */
val LiveDerivesTest by testSuite {
    val alex = protagonist("alex")
    val faint = LiveValue(faintKey(alex))

    fun faints() = OnVigor<Faint>(typeOf<Faint>()) { vigor, _ -> Faint(vigor.protagonist, vigor.value).takeIf { vigor.value < 10 } }

    test("a derived value follows what it is derived from, and runs only when that changes") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val rule = faints()
        EventHarness(beats, writer, rule, LiveResultPolicy, VigorShape(), FaintShape()).use { events ->
            events.observe(faint)
            events.tick()
            events.read(faint) shouldBe LiveAnswer.Absent(Because.Value)

            for (vigor in listOf(4.0, 4.0, 20.0)) {
                writer.levels[alex] = vigor
                beats.beat()
                events.tick()
                events.read(faint) shouldBe
                    if (vigor < 10) LiveAnswer.Present(Faint(alex, vigor)) else LiveAnswer.Absent(Because.Value)
            }

            rule.ran shouldContainExactly listOf(20.0, 4.0, 20.0)
        }
    }

    test("a derived value demands what it reads only while something reads it") {
        val beats = Beats()
        EventHarness(beats, VigorWriter(alex to 20.0), faints(), LiveResultPolicy, VigorShape(), FaintShape()).use { events ->
            events.tick()
            beats.open shouldBe false

            val reading = events.observe(faint)
            beats.open shouldBe true

            reading.close()
            events.afterGrace()
            beats.open shouldBe false
        }
    }

    test("a derived value of someone who quits is no longer tracked") {
        EventHarness(Beats(), VigorWriter(alex to 4.0), faints(), LiveResultPolicy, VigorShape(), FaintShape()).use { events ->
            events.observe(faint)
            events.tick()
            events.read(faint) shouldBe LiveAnswer.Present(Faint(alex, 4.0))

            events.leave(alex)

            events.read(faint) shouldBe LiveAnswer.Absent(Because.Tracking)
        }
    }

    test("a key of the result that no input holds is handed to the rule by its name") {
        val spawn = ResourceIdentity<Entry>(ResourceId("spawn"))
        val rule =
            OnVigor<Standing>(typeOf<Standing>(), RuleInput("place", typeOf<ResourceIdentity<Entry>>())) { vigor, values ->
                @Suppress("UNCHECKED_CAST")
                Standing(vigor.protagonist, values.single() as ResourceIdentity<Entry>)
            }
        EventHarness(Beats(), VigorWriter(alex to 20.0), rule, LiveResultPolicy, VigorShape(), StandingShape()).use { events ->
            events.observe(LiveValue(standingKey(alex, spawn)))
            events.tick()

            events.read(LiveValue(standingKey(alex, spawn))) shouldBe LiveAnswer.Present(Standing(alex, spawn))
        }
    }

    test("a rule that fails has no value that counts, and works again once its input changes") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val rule = OnVigor<Faint>(typeOf<Faint>()) { vigor, _ -> Faint(vigor.protagonist, vigor.value).also { check(vigor.value < 10) } }
        EventHarness(beats, writer, rule, LiveResultPolicy, VigorShape(), FaintShape()).use { events ->
            events.observe(faint)
            events.tick()
            events.read(faint) shouldBe LiveAnswer.Absent(Because.Tracking)

            writer.levels[alex] = 4.0
            beats.beat()
            events.tick()
            events.read(faint) shouldBe LiveAnswer.Present(Faint(alex, 4.0))
        }
    }

    test("a live type with a writer cannot be derived too") {
        val rule = OnVigor<Vigor>(typeOf<Vigor>()) { vigor, _ -> vigor }

        shouldThrow<RuleLinkException> { EventHarness(Beats(), VigorWriter(), rule, LiveResultPolicy, VigorShape()) }
            .message
            .orEmpty() shouldContain "more than one"
    }
}

package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.Beat
import com.typewritermc.engine.events.testing.BeatEntry
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.EveryBeat
import com.typewritermc.engine.events.testing.GuardEntry
import com.typewritermc.engine.events.testing.LivePlayers
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.beats
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.published
import com.typewritermc.engine.events.testing.reason
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.Candidate
import com.typewritermc.events.EventKey
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.HasChat
import com.typewritermc.events.Param
import com.typewritermc.events.deny
import com.typewritermc.identity.Protagonist
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import java.util.concurrent.CopyOnWriteArrayList

/** A source produces only for the keys some handler could run for, and hears each change of them. */
val SourceKeysTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")

    test("a source sees only the subjects a handler could run for, and is told those that left once their grace passed") {
        val pokes = plainSource(Poke::class)
        EventHarness(
            pokes,
            verdict(CancelableEvent::class, Param.Candidate(GuardEntry::class, ofEvent = true)) { _, _ -> deny(reason("guarded")) },
        ).use { events ->
            pokes.open shouldBe false
            events.publish(published(GuardEntry<Poke>(), about = Poke::class, appliesTo = { it != sam }))
            pokes.keys shouldBe setOf(EventKey(alex, Unit))

            events.join(sam)
            events.join(protagonist("kai"))
            pokes.keys shouldBe setOf(EventKey(alex, Unit), EventKey(protagonist("kai"), Unit))
            events.leave(alex)
            events.leave(protagonist("kai"))
            events.afterGrace()

            pokes.open shouldBe false
            pokes.changes.last() shouldBe (emptySet<EventKey<Unit>>() to setOf(EventKey(alex, Unit), EventKey(protagonist("kai"), Unit)))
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
            verdict(CancelableEvent::class, Param.Candidate(GuardEntry::class, ofEvent = true)) { _, _ -> deny(reason("guarded")) },
        ).use { events ->
            events.publish(published(GuardEntry<Poke>(), about = Poke::class))
            events.publish()
            events.afterGrace()
            pokes.open shouldBe false
            events.publish(published(GuardEntry<Poke>("renamed"), about = Poke::class))

            pokes.open shouldBe true
            pokes.opens shouldBe 2
        }
    }

    test("a subscribed source is served each subscription a handler uses: an object, and every published entry of a type") {
        val source = beats()
        EventHarness(
            source,
            after(Beat::class, subscription = HandlerSubscription.Object(EveryBeat)) { _, _ -> },
            after(
                Beat::class,
                Param.Candidate(BeatEntry::class, ofSubscription = true),
                subscription = HandlerSubscription.Entries(BeatEntry::class),
            ) { _, _ -> },
        ).use { events ->
            events.publish(published(BeatEntry("slow")), published(BeatEntry("fast")))
            source.keys shouldBe setOf(EventKey(null, EveryBeat), EventKey(null, BeatEntry("slow")), EventKey(null, BeatEntry("fast")))

            events.publish(published(BeatEntry("fast")))
            events.afterGrace()
            source.changes.last() shouldBe (emptySet<EventKey<Any>>() to setOf(EventKey(null, BeatEntry("slow"))))
        }
    }

    test("an occurrence runs only the handlers of its subscription, which receive it and its own entry") {
        val source = beats()
        val seen = CopyOnWriteArrayList<String>()
        EventHarness(
            source,
            after(Beat::class, subscription = HandlerSubscription.Object(EveryBeat)) { _, _ -> seen += "every" },
            after(
                Beat::class,
                Param.Candidate(BeatEntry::class, ofSubscription = true),
                subscription = HandlerSubscription.Entries(BeatEntry::class),
            ) { _, values ->
                seen += "entry ${(values.single() as Candidate<*>).entry.name}"
            },
        ).use { events ->
            events.publish(published(BeatEntry("slow")), published(BeatEntry("fast")))
            source.fire(Beat(BeatEntry("fast")))
            events.tick()

            seen shouldContainExactly listOf("entry fast")
        }
    }

    test("an event without a subject runs a handler that asks for a protagonist once per held protagonist") {
        val source = beats()
        val seen = CopyOnWriteArrayList<Protagonist>()
        EventHarness(
            source,
            after(Beat::class, Param.Identity(Protagonist::class), subscription = HandlerSubscription.Object(EveryBeat)) { _, values ->
                seen += values.single() as Protagonist
            },
            held = setOf(alex, sam),
        ).use { events ->
            events.publish()
            source.fire(Beat(EveryBeat))
            events.tick()

            seen.toSet() shouldBe setOf(alex, sam)
        }
    }

    test("an event without a subject runs no handler for a protagonist live on this host whose session another engine holds") {
        val source = beats()
        val seen = CopyOnWriteArrayList<Protagonist>()
        EventHarness(
            source,
            LivePlayers(alex, sam),
            after(Beat::class, Param.Identity(Protagonist::class), subscription = HandlerSubscription.Object(EveryBeat)) { _, values ->
                seen += values.single() as Protagonist
            },
            held = setOf(alex),
        ).use { events ->
            events.publish()
            source.fire(Beat(EveryBeat))
            events.tick()

            seen shouldContainExactly listOf(alex)
        }
    }

    test("an event without a subject runs a handler that asks for a live trait only for held protagonists live on this host") {
        val source = beats()
        val seen = CopyOnWriteArrayList<Protagonist>()
        EventHarness(
            source,
            LivePlayers(alex),
            after(
                Beat::class,
                Param.Identity(Protagonist::class),
                Param.Trait(HasChat::class),
                subscription = HandlerSubscription.Object(EveryBeat),
            ) { _, values ->
                seen += values.first() as Protagonist
            },
            held = setOf(alex, sam),
        ).use { events ->
            events.publish()
            source.fire(Beat(EveryBeat))
            events.tick()

            seen shouldContainExactly listOf(alex)
        }
    }

    test("an event without a subject runs a handler that asks for no player exactly once, however many players are held") {
        val source = beats()
        var runs = 0
        EventHarness(
            source,
            LivePlayers(alex, sam),
            after(Beat::class, subscription = HandlerSubscription.Object(EveryBeat)) { _, _ -> runs++ },
            held = setOf(alex, sam),
        ).use { events ->
            events.publish()
            source.fire(Beat(EveryBeat))
            events.tick()

            runs shouldBe 1
        }
    }

    test("a source with no handler for its events is never opened") {
        val pokes = plainSource(Poke::class)
        EventHarness(pokes).use { events ->
            events.publish()
            events.join(sam)

            pokes.opens shouldBe 0
            pokes.changes.shouldBeEmpty()
        }
    }
}

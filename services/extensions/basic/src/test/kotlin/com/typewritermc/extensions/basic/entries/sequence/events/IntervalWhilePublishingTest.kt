package com.typewritermc.extensions.basic.entries.sequence.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.PublishedEntry
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Candidate
import com.typewritermc.events.EventKey
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.events.ruleType
import com.typewritermc.extensions.basic.events.Tick
import com.typewritermc.extensions.basic.events.TickSchedule
import com.typewritermc.extensions.basic.events.TickSubscription
import com.typewritermc.extensions.basic.events.TickSubscriptionDefinition
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import kotlin.reflect.KClass

/** The ticks a [TickSchedule] finds due, for a server whose ticks the test starts. */
private class ServerTicks : Source<Tick<*>, TickSubscription> {
    @Suppress("UNCHECKED_CAST")
    override val event = Tick::class as KClass<Tick<*>>
    override val subscription = TickSubscription::class
    private val schedule = TickSchedule()
    private lateinit var sink: Sink<Tick<*>>

    fun started(tick: Long) = schedule.started(tick).forEach { sink.decide(it, null) }

    override fun open(sink: Sink<Tick<*>>): Serving<TickSubscription> {
        this.sink = sink
        return object : Serving<TickSubscription> {
            override fun changed(
                toServe: Map<EventKey, TickSubscription>,
                closed: Set<EventKey>,
            ) = schedule.changed(toServe, closed)

            override fun close() = Unit
        }
    }
}

/** An Interval Event that is published again keeps counting, unless its interval is another one. */
val IntervalWhilePublishingTest by testSuite {
    val basic =
        FixtureCatalog(
            listOf(TickSubscriptionDefinition, IntervalEventEntryDefinition),
            listOf(IntervalEventEntryNativeBindingFactory),
            dynamics = listOf(IntervalChains),
        )
    val every = IntervalEventEntry(Ref(ResourceId("sequence")), "every", GraphPlacement(), links(listOf("beat")), interval = 20)
    val moved = every.copy(placement = GraphPlacement(x = 3))

    fun content(entry: IntervalEventEntry?): EngineContent =
        FormulaPublication(
            *listOfNotNull(
                entry?.let { PublishedResource("every", IntervalEventEntryDefinition.id.use(), it) },
                stepEntry("beat"),
                stepEntry("other"),
            ).toTypedArray(),
            catalog = basic,
        ).content()

    for ((what, published, starts) in listOf(
        Case("published as it was at tick 10", mapOf(10L to every), listOf(20L, 40L, 60L)),
        Case("moved at tick 10", mapOf(10L to moved), listOf(20L, 40L, 60L)),
        Case("given another link at tick 10", mapOf(10L to every.copy(triggers = links(listOf("other")))), listOf(20L, 40L, 60L)),
        Case("moved in the tick it is due", mapOf(20L to moved), listOf(20L, 40L, 60L)),
        Case("given an interval of 15 at tick 10", mapOf(10L to every.copy(interval = 15)), listOf(25L, 40L, 55L)),
        Case("deleted at tick 15 and back at tick 25", mapOf(15L to null, 25L to moved), listOf(40L, 60L)),
    )) {
        test("an interval of 20 that is $what starts at $starts") {
            val ticks = ServerTicks()
            val reached = StepsReached()
            EventHarness(ticks, TickIntervalEventEntry_startHandler(), reached.handler).use { events ->
                events.publish(content(every))
                (1L..60L).filter { tick ->
                    val before = reached.names.size
                    ticks.started(tick)
                    if (tick in published) events.publish(content(published[tick]))
                    repeat(2) { events.tick() }
                    reached.names.size > before
                } shouldContainExactly starts
            }
        }
    }

    test("two equal uses of one book each count from their own opening, and a tick is for its own use only") {
        val ticks = ServerTicks()
        val (first, second) = listOf("first", "second").map { ResourceIdentity<Entry>(ResourceId("every"), InstancePath(listOf(it))) }
        val started = mutableListOf<Pair<Long, ResourceIdentity<*>>>()
        var now = 0L
        val entry = Param.Candidate(IntervalEventEntry::class.ruleType(), ofSubscription = true, name = "entry")
        val handler =
            object : AfterHandler<Tick<*>> by after(
                ticks.event,
                entry,
                run = { _, values -> started += now to (values.single() as Candidate<*>).resource },
            ) {
                override val subscription = HandlerSubscription.Entries(IntervalEventEntry::class)
            }
        EventHarness(ticks, handler).use { events ->
            events.publish(PublishedEntry(first, every, 0))
            for (tick in 1L..45L) {
                now = tick
                ticks.started(tick)
                if (tick == 5L) events.publish(PublishedEntry(first, every, 0), PublishedEntry(second, every, 0))
                events.tick()
            }
        }
        started shouldContainExactly listOf(20L to first, 25L to second, 40L to first, 45L to second)
    }
}

/** What is [published] after each of these ticks started and before it ended, null for a publication without the event. */
private data class Case(
    val what: String,
    val published: Map<Long, IntervalEventEntry?>,
    val starts: List<Long>,
)

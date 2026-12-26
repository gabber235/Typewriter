package com.typewritermc.extensions.basic.entries.sequence.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.pagedBook
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.EventContext
import com.typewritermc.extensions.basic.events.Tick
import com.typewritermc.extensions.basic.events.TickSubscriptionDefinition
import com.typewritermc.formula.Var
import com.typewritermc.identity.Identity
import com.typewritermc.library.BookContext
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe

/** An interval entry starts its links for every player this engine holds whom its book applies to, at each of its ticks. */
val IntervalEventEntryTest by testSuite {
    val basic =
        FixtureCatalog(
            listOf(TickSubscriptionDefinition, IntervalEventEntryDefinition),
            listOf(IntervalEventEntryNativeBindingFactory),
            dynamics = listOf(IntervalChains),
        )
    val alex = protagonist("alex")
    val sam = protagonist("sam")
    val never = Var.Value<Boolean, EventContext<Said>>(false)
    val every = IntervalEventEntry(Ref(ResourceId("ticks page")), "every", GraphPlacement(), links(listOf("beat")), interval = 20)
    val interval = PublishedResource("every", IntervalEventEntryDefinition.id.use(), every)

    test("the interval opens only while a held player qualifies for its book") {
        val ticks = TestSource(Tick::class, IntervalEventEntry::class)
        EventHarness(ticks, TickIntervalEventEntry_startHandler(), held = setOf(alex)).use { events ->
            val condition = Var.Computed<Boolean, BookContext>(formula("protagonist.principal.id == \"sam\""))
            events.publish(FormulaPublication(*pagedBook("ticks", condition), interval, catalog = basic).content())
            ticks.open shouldBe false

            events.join(sam)
            ticks.keys.map { it.subscription } shouldContainExactly listOf(every)
            events.leave(sam)
            events.afterGrace()
            ticks.open shouldBe false
        }
    }

    listOf(
        Triple(
            "a tick of an interval entry starts its links for every player this engine holds",
            Var.Value<Boolean, BookContext>(true),
            listOf<Identity>(alex, sam),
        ),
        Triple(
            "a tick of an interval entry starts its links only for the players its book applies to",
            Var.Computed<Boolean, BookContext>(formula("protagonist.principal.id == \"sam\"")),
            listOf<Identity>(sam),
        ),
    ).forEach { (name, condition, expected) ->
        test(name) {
            val reached = StepsReached()
            EventHarness(TickIntervalEventEntry_startHandler(), reached.handler, held = setOf(alex, sam)).use { events ->
                events.publish(
                    FormulaPublication(
                        *pagedBook("ticks", condition),
                        interval,
                        saidEntry("beat", never, page = "ticks page"),
                        catalog = basic,
                    ).content(),
                )

                events.emit(Tick(every))
                // The tick's chain runs at the first tick end; the step its links start, at the next.
                events.tick()
                events.tick()

                reached.runs.map { it.second } shouldContainExactlyInAnyOrder expected
            }
        }
    }

    test("a tick of an interval entry the publication no longer holds starts nothing") {
        val reached = StepsReached()
        EventHarness(TickIntervalEventEntry_startHandler(), reached.handler).use { events ->
            events.publish(FormulaPublication(interval, saidEntry("beat", never), catalog = basic).content())
            events.publish(FormulaPublication(saidEntry("beat", never), catalog = basic).content())

            events.emit(Tick(every))
            events.tick()
            events.tick()

            reached.names shouldContainExactly emptyList()
        }
    }
}

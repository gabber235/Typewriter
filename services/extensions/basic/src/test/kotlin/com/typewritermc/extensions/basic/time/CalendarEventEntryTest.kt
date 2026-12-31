package com.typewritermc.extensions.basic.time

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.CalendarEventEntry
import com.typewritermc.engine.events.CalendarEventEntryDefinition
import com.typewritermc.engine.events.CalendarMoment
import com.typewritermc.engine.events.CalendarMomentCalendarEventEntry_startHandler
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.link
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.formula.Var
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.time.TimeZone
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe

/** What a player sees of a Calendar Event, whose changes the realm already decided. */
val CalendarEventEntryTest by testSuite {
    test("the links of a calendar event start by what the realm made of its changes") {
        val event = rotate(triggers = links(listOf("rotated")), refused = links(listOf("stuck")))
        val came = TestSource(CalendarMoment::class, CalendarEventEntry::class)
        val reached = StepsReached()
        EventHarness(came, CalendarMomentCalendarEventEntry_startHandler(), reached.handler).use { events ->
            events.publish(published(event, stepEntry("rotated"), stepEntry("stuck")))

            for (refused in listOf(null, "The shelf is full")) {
                came.fire(CalendarMoment(event, ResourceIdentity<Entry>(ResourceId("rotate")), refused))
                events.tick()
                events.tick()
            }

            reached.names shouldContainExactly listOf("rotated", "stuck")
        }
    }

    test("a chance on a link of a calendar event is rolled again at each moment") {
        val event = rotate(triggers = listOf(link("rotated", Var.Computed(formula("chance(0.5)")))))
        val came = TestSource(CalendarMoment::class, CalendarEventEntry::class)
        val reached = StepsReached()
        EventHarness(came, CalendarMomentCalendarEventEntry_startHandler(), reached.handler).use { events ->
            events.publish(published(event, stepEntry("rotated")))

            val wentOn =
                List(32) {
                    val before = reached.names.size
                    came.fire(CalendarMoment(event, ResourceIdentity<Entry>(ResourceId("rotate"))))
                    repeat(2) { events.tick() }
                    reached.names.size > before
                }

            wentOn.toSet() shouldBe setOf(true, false)
        }
    }
}

private fun rotate(
    triggers: List<Link>,
    refused: List<Link> = emptyList(),
) = CalendarEventEntry(
    page = Ref(ResourceId("sequence")),
    name = "rotate",
    placement = GraphPlacement(),
    schedule = Cron("0 9 * * SUN", TimeZone("Europe/Amsterdam")),
    triggers = triggers,
    refused = refused,
)

private fun published(
    event: CalendarEventEntry,
    vararg steps: PublishedResource,
) = FormulaPublication(
    PublishedResource("rotate", CalendarEventEntryDefinition.id.use(), event),
    *steps,
    catalog = FixtureCatalog(listOf(CronDefinition), listOf(CronNativeBindingFactory)),
).content()

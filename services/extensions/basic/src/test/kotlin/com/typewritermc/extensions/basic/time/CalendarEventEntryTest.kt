package com.typewritermc.extensions.basic.time

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.CalendarEventEntry
import com.typewritermc.engine.events.CalendarEventEntryDefinition
import com.typewritermc.engine.events.CalendarMoment
import com.typewritermc.engine.events.CalendarMomentCalendarEventEntry_startHandler
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.EventContext
import com.typewritermc.formula.Var
import com.typewritermc.time.TimeZone
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly

/** What a player sees of a Calendar Event, whose changes the realm already decided. */
val CalendarEventEntryTest by testSuite {
    test("the links of a calendar event start by what the realm made of its changes") {
        val event =
            CalendarEventEntry(
                page = Ref(ResourceId("sequence")),
                name = "rotate",
                placement = GraphPlacement(),
                schedule = Cron("0 9 * * SUN", TimeZone("Europe/Amsterdam")),
                triggers = links(listOf("rotated")),
                refused = links(listOf("stuck")),
            )
        val came = TestSource(CalendarMoment::class, CalendarEventEntry::class)
        val reached = StepsReached()
        val never = Var.Value<Boolean, EventContext<Said>>(false)
        EventHarness(came, CalendarMomentCalendarEventEntry_startHandler(), reached.handler).use { events ->
            events.publish(
                FormulaPublication(
                    PublishedResource("rotate", CalendarEventEntryDefinition.id.use(), event),
                    saidEntry("rotated", never),
                    saidEntry("stuck", never),
                    catalog = FixtureCatalog(listOf(CronDefinition), listOf(CronNativeBindingFactory)),
                ).content(),
            )

            for (refused in listOf(null, "The shelf is full")) {
                came.fire(CalendarMoment(event, protagonist("alex"), refused))
                events.tick()
                events.tick()
            }

            reached.names shouldContainExactly listOf("rotated", "stuck")
        }
    }
}

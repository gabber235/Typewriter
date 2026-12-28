package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly

/** What a player sees of a Variable Event, whose changes the realm already decided. */
val VariableEventEntryTest by testSuite {
    test("the links of a variable event start by what the realm made of its changes") {
        val event =
            VariableEventEntry<Protagonist, Int>(
                page = Ref(ResourceId("sequence")),
                name = "hundred",
                placement = GraphPlacement(),
                variable = Ref(ResourceId("kills")),
                triggers = links(listOf("praise")),
                refused = links(listOf("full")),
            )
        val changed = TestSource(VariableChanged::class, VariableEventEntry::class)
        val reached = StepsReached()
        EventHarness(changed, VariableChangedVariableEventEntry_startHandler(), reached.handler).use { events ->
            events.publish(
                FormulaPublication(
                    // The type argument is the one the realm worked out from the variable.
                    PublishedResource("hundred", VariableEventEntryDefinition.id.use(listOf(ProtagonistDefinition.id.use(), int)), event),
                    stepEntry("praise"),
                    stepEntry("full"),
                ).content(),
            )

            for (refused in listOf(null, "The wall is full")) {
                changed.fire(VariableChanged(event, protagonist("alex"), refused))
                events.tick()
                events.tick()
            }

            reached.names shouldContainExactly listOf("praise", "full")
        }
    }
}

package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.EventContext
import com.typewritermc.formula.Var
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly

/** What a player sees of a Variable Event, whose changes the realm already decided. */
val VariableEventEntryTest by testSuite {
    test("the links of a variable event start by what the realm made of its changes") {
        val event =
            VariableEventEntry<Int>(
                page = Ref(ResourceId("sequence")),
                name = "hundred",
                placement = GraphPlacement(),
                variable = Ref(ResourceId("kills")),
                triggers = links(listOf("praise")),
                refused = links(listOf("full")),
            )
        val changed = TestSource(VariableChanged::class, VariableEventEntry::class)
        val reached = StepsReached()
        val never = Var.Value<Boolean, EventContext<Said>>(false)
        EventHarness(changed, VariableChangedVariableEventEntry_startHandler(), reached.handler).use { events ->
            events.publish(
                FormulaPublication(
                    // The type argument is the one the realm worked out from the variable.
                    PublishedResource("hundred", VariableEventEntryDefinition.id.use(listOf(int)), event),
                    saidEntry("praise", never),
                    saidEntry("full", never),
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

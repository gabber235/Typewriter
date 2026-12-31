package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.SaidDefinition
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import skirout.editor.v1.typed_value.PortableValue

/** What a player sees of a Deadline Event, whose changes the realm already decided. */
val DeadlineEventEntryTest by testSuite {
    test("the links of a deadline event start by what the realm made of its changes") {
        val event =
            DeadlineEventEntry<Said, Int>(
                page = Ref(ResourceId("sequence")),
                name = "finished",
                placement = GraphPlacement(),
                variable = Ref(ResourceId("order")),
                triggers = links(listOf("ready")),
                refused = links(listOf("stuck")),
            )
        val passed = TestSource(DeadlinePassed::class, DeadlineEventEntry::class)
        val given = mutableListOf<Map<String, Any>>()
        val reached = StepsReached { step -> given += step.context.outputs.getValue(ResourceIdentity<Entry>(ResourceId("finished"))) }
        EventHarness(passed, DeadlinePassedDeadlineEventEntry_startHandler(), reached.handler).use { events ->
            val content =
                FormulaPublication(
                    // The type arguments are those the realm worked out from the variable, and the first says what its links are given.
                    PublishedResource("finished", DeadlineEventEntryDefinition.id.use(listOf(SaidDefinition.id.use(), int)), event),
                    stepEntry("ready"),
                    stepEntry("stuck"),
                ).content()
            events.publish(content)
            val alex = protagonist("alex")
            val values = mapOf("protagonist" to alex, "message" to "hello")
            val portable =
                values.mapValues { (name, value) ->
                    val chains = checkNotNull(content.chains)
                    PortableValue.serializer.toJsonCode(
                        checkNotNull(chains.portable(ResourceIdentity<Entry>(ResourceId("finished")), name, value)),
                    )
                }

            for (refused in listOf(null, "The racks are full")) {
                passed.fire(DeadlinePassed(event, ResourceIdentity<Entry>(ResourceId("finished")), alex, refused, portable))
                events.tick()
                events.tick()
            }

            reached.names shouldContainExactly listOf("ready", "stuck")
            given shouldBe listOf(values, values + ("refusal" to Refusal("The racks are full", RefusalStage.Changes)))
        }
    }
}

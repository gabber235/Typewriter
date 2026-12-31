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
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.emit
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.typed_value.PortableValue

/** What a player sees of a Variable Event, whose changes the realm already decided. */
val VariableEventEntryTest by testSuite {
    test("the links of a variable event start by what the realm made of its changes") {
        val event =
            VariableEventEntry<Said, Int>(
                page = Ref(ResourceId("sequence")),
                name = "hundred",
                placement = GraphPlacement(),
                variable = Ref(ResourceId("kills")),
                triggers = links(listOf("praise")),
                refused = links(listOf("full")),
            )
        val changed = TestSource(VariableChanged::class, VariableEventEntry::class)
        val given = mutableListOf<Map<String, Any>>()
        val reached = StepsReached { step -> given += step.context.outputs.getValue(ResourceIdentity<Entry>(ResourceId("hundred"))) }
        EventHarness(changed, VariableChangedVariableEventEntry_startHandler(), reached.handler).use { events ->
            val content =
                FormulaPublication(
                    // The type arguments are those the realm worked out from the variable, and the first says what its links are given.
                    PublishedResource("hundred", VariableEventEntryDefinition.id.use(listOf(SaidDefinition.id.use(), int)), event),
                    stepEntry("praise"),
                    stepEntry("full"),
                ).content()
            events.publish(content)
            val alex = protagonist("alex")
            val values = mapOf("protagonist" to alex, "message" to "hello")
            val portable =
                values.mapValues { (name, value) ->
                    val chains = checkNotNull(content.chains)
                    PortableValue.serializer.toJsonCode(
                        checkNotNull(chains.portable(ResourceIdentity<Entry>(ResourceId("hundred")), name, value)),
                    )
                }

            for (refused in listOf(null, "The wall is full")) {
                changed.fire(VariableChanged(event, ResourceIdentity<Entry>(ResourceId("hundred")), alex, refused, portable))
                events.tick()
                events.tick()
            }

            reached.names shouldContainExactly listOf("praise", "full")
            given shouldBe listOf(values, values + ("refusal" to Refusal("The wall is full", RefusalStage.Changes)))
        }
    }
    test("every change of a variable starts its links, also several in one tick, and so does all that follows from them") {
        for (player in listOf(null, protagonist("alex"))) {
            val event =
                VariableEventEntry<Any, Int>(
                    page = Ref(ResourceId("sequence")),
                    name = "sold",
                    placement = GraphPlacement(),
                    variable = Ref(ResourceId("sales")),
                    triggers = links(listOf("count")),
                )
            val changed = TestSource(VariableChanged::class, VariableEventEntry::class)
            val reached =
                StepsReached { step ->
                    if (step.event.entry.name == "announce") emit(Said(protagonist("alex"), "sold"))
                    step.complete()
                }
            val starts = arrayOf(VariableChangedVariableEventEntry_startHandler(), Event_startHandler())
            EventHarness(changed, *starts, reached.handler).use { events ->
                events.publish(
                    FormulaPublication(
                        PublishedResource("sold", VariableEventEntryDefinition.id.use(listOf(ScalarKind.UNIT.use, int)), event),
                        stepEntry("count", next = listOf("announce")),
                        stepEntry("announce"),
                        saidEntry("heard", next = listOf("cheer")),
                        stepEntry("cheer"),
                    ).content(),
                )

                repeat(3) { changed.fire(VariableChanged(event, ResourceIdentity<Entry>(ResourceId("sold")), player)) }
                repeat(5) { events.tick() }

                reached.names shouldContainExactlyInAnyOrder listOf("count", "announce", "cheer").flatMap { name -> List(3) { name } }
            }
        }
    }
}

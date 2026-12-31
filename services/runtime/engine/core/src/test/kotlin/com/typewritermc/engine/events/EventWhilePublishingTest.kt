package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Param
import com.typewritermc.events.ruleType
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import skirout.editor.v1.type_catalog.ScalarKind

private val SOLD = ResourceId("sold")

private fun sold(
    x: Int = 0,
    next: String = "praise",
) = VariableEventEntry<Any, Int>(
    page = Ref(ResourceId("sequence")),
    name = "sold",
    placement = GraphPlacement(x = x),
    variable = Ref(ResourceId("sales")),
    triggers = links(listOf(next)),
)

private fun content(event: VariableEventEntry<Any, Int>?) =
    FormulaPublication(
        *listOfNotNull(
            event?.let { PublishedResource(SOLD.value, VariableEventEntryDefinition.id.use(listOf(ScalarKind.UNIT.use, int)), it) },
            stepEntry("praise"),
            stepEntry("full"),
        ).toTypedArray(),
    ).content()

/** An event that happens just as a creator publishes runs as it is after that, also when the publication changes it. */
val EventWhilePublishingTest by testSuite {
    for (player in listOf(null, protagonist("alex"))) {
        val whom = if (player == null) "for nobody" else "for a player"
        for ((what, later, starts) in listOf(
            Triple("leaves it as it was", sold(), listOf("praise")),
            Triple("moves it on the canvas", sold(x = 3), listOf("praise")),
            Triple("gives it another link", sold(next = "full"), listOf("full")),
            Triple("deletes it", null, emptyList()),
        )) {
            for (isDecided in listOf(false, true)) {
                val whenIt = if (isDecided) "just before" else "just after"
                test("an event $whom that is told $whenIt a publication that $what starts ${starts.ifEmpty { "nothing" }}") {
                    val changed = TestSource(VariableChanged::class, VariableEventEntry::class)
                    val reached = StepsReached()
                    EventHarness(changed, VariableChangedVariableEventEntry_startHandler(), reached.handler).use { events ->
                        events.publish(content(sold()))
                        val happened = { changed.fire(VariableChanged(sold(), SOLD, player)) }
                        if (isDecided) happened()
                        events.publish(content(later))
                        if (!isDecided) happened()
                        repeat(3) { events.tick() }
                        reached.names shouldContainExactly starts
                    }
                }
            }
        }
    }

    test("an event in one use of a book starts only that use, also when both uses are the same") {
        val (first, second) =
            listOf("first", "second").map {
                ResourceIdentity<VariableEventEntry<Any, Int>>(SOLD, InstancePath(listOf(it)))
            }
        val ran = mutableListOf<ResourceIdentity<*>>()
        val entry = Param.Candidate(VariableEventEntry::class.ruleType(), ofSubscription = true, name = "entry")
        val start = after(VariableChanged::class, entry) { _, values -> ran += (values.single() as Candidate<*>).resource }
        EventHarness(start).use { events ->
            events.publish(PublishedEntry(first, sold(x = 3), 0), PublishedEntry(second, sold(x = 3), 0))
            events.emit(VariableChanged(sold(), SOLD, null, path = second.path))
            events.tick()
            ran shouldContainExactly listOf(second)
        }
    }
}

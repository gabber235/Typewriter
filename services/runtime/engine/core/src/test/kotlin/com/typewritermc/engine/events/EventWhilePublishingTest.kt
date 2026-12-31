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
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Candidate
import com.typewritermc.events.EventKey
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.ruleType
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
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
                        val happened = { changed.fire(VariableChanged(sold(), ResourceIdentity(SOLD), player)) }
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
            events.emit(VariableChanged(sold(), second, null))
            events.tick()
            ran shouldContainExactly listOf(second)
        }
    }

    test("a source is told of an entry again only when it changed, and of each of two equal uses by itself") {
        val changed = TestSource(VariableChanged::class, VariableEventEntry::class)
        val first = ResourceIdentity<VariableEventEntry<Any, Int>>(SOLD, InstancePath(listOf("first")))
        val second = first.copy(path = InstancePath(listOf("second")))

        fun EventHarness.publish(vararg moved: Pair<ResourceIdentity<VariableEventEntry<Any, Int>>, Int>) =
            publish(*moved.map { (use, x) -> PublishedEntry(use, sold(x = x), 0) }.toTypedArray())

        val alex = protagonist("alex")

        EventHarness(changed, VariableChangedVariableEventEntry_startHandler(), held = setOf(alex)).use { events ->
            events.publish(first to 0, second to 0)
            events.publish(first to 0, second to 0)
            events.publish(first to 0, second to 3)

            changed.changes shouldContainExactly
                listOf(
                    mapOf(EventKey(alex, first) to sold(), EventKey(alex, second) to sold()) to emptySet(),
                    mapOf(EventKey(alex, second) to sold(x = 3)) to emptySet(),
                )
        }
    }

    test("an event for an entry that does not name it fails where it is raised, and says how to name it") {
        val changed = TestSource(Unnamed::class, VariableEventEntry::class)
        val listening =
            object : AfterHandler<Unnamed> by after(Unnamed::class, run = { _, _ -> }) {
                override val subscription = HandlerSubscription.Entries(VariableEventEntry::class)
            }
        EventHarness(changed, listening).use { events ->
            events.publish(content(sold()))

            for (raise in listOf<() -> Unit>({ changed.fire(Unnamed(sold())) }, { events.emit(Unnamed(sold())) })) {
                shouldThrow<IllegalArgumentException> { raise() }.message shouldBe
                    "Unnamed is raised for a published entry without naming it. Override `resource` in the event, and " +
                    "pass the `resource` of the key it is raised for."
            }
        }
    }
}

/** An event of a source whose author did not think of [SubscribedEvent.resource]. */
private data class Unnamed(
    override val subscription: VariableEventEntry<*, *>,
) : SubscribedEvent<VariableEventEntry<*, *>>

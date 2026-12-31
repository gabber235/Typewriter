package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.awaitBlockedOrEnded
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.link
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.reading
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Candidate
import com.typewritermc.events.EventKey
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Param
import com.typewritermc.events.Source
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.ruleType
import com.typewritermc.formula.Var
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Changes
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.integer
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.typed_value.PortableValue
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

private val SOLD = ResourceId("sold")

private fun sold(
    x: Int = 0,
    next: String = "praise",
    changes: String? = null,
) = VariableEventEntry<Any, Int>(
    page = Ref(ResourceId("sequence")),
    name = "sold",
    placement = GraphPlacement(x = x),
    variable = Ref(ResourceId("sales")),
    triggers = links(listOf(next)),
    changes = changes?.let { Var.Computed(formula(it)) } ?: Var.Value(Changes.NONE),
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

    test("a source hears of a publication and of who it serves one after the other, whichever comes first") {
        val (alex, steve) = protagonist("alex") to protagonist("steve")
        val id = ResourceIdentity<Entry>(SOLD)
        val (before, after) = sold() to sold(x = 3)

        /** What a source with alex was told, and what it serves, when [second] comes while it is told of [first]. */
        suspend fun told(
            first: EventHarness.(Source<*, *>) -> Unit,
            second: EventHarness.(Source<*, *>) -> Unit,
        ): Pair<List<Pair<Map<EventKey, Any>, Set<EventKey>>>, Map<EventKey, Any>> {
            val (telling, goesOn) = CountDownLatch(1) to CountDownLatch(1)
            val isHeld = AtomicBoolean()
            val changed =
                TestSource(VariableChanged::class, VariableEventEntry::class) {
                    if (isHeld.compareAndSet(true, false)) {
                        telling.countDown()
                        goesOn.await()
                    }
                }
            EventHarness(changed, VariableChangedVariableEventEntry_startHandler(), held = setOf(alex)).use { events ->
                events.publish(content(before))
                changed.changes.clear()
                isHeld.set(true)
                val failures = CopyOnWriteArrayList<Throwable>()

                fun beside(change: EventHarness.(Source<*, *>) -> Unit) =
                    thread { runCatching { events.change(changed) }.onFailure(failures::add) }
                val one = beside(first)
                telling.await()
                val other = beside(second)
                other.awaitBlockedOrEnded()
                goesOn.countDown()
                listOf(one, other).forEach(Thread::join)
                failures.forEach { throw it }
                return changed.changes.toList() to changed.served.toMap()
            }
        }

        val edit: EventHarness.(Source<*, *>) -> Unit = { publish(content(after)) }
        // Whoever reads the graph can demand a key, on any thread, such as for a live value.
        val demand: EventHarness.(Source<*, *>) -> Unit = { observe(Serves(it, EventKey(steve, id))) }
        val both = mapOf(EventKey(alex, id) to after, EventKey(steve, id) to after)

        told(first = edit, second = demand) shouldBe
            Pair(listOf(mapOf(EventKey(alex, id) to after) to emptySet(), mapOf(EventKey(steve, id) to after) to emptySet()), both)
        for (comes in listOf(demand, { join(steve) })) {
            told(first = comes, second = edit) shouldBe
                Pair(listOf(mapOf(EventKey(steve, id) to before) to emptySet(), both to emptySet()), both)
        }
    }

    for (player in listOf(null, protagonist("alex"))) {
        val whom = if (player == null) "for nobody" else "for a player"
        val five = PortableValue.serializer.toJsonCode(PortableValue(actualType = int, payload = DataValue.integer(5L)))

        /** The steps behind an event that kept [given], once its creator published [event], and what that event gave them. */
        suspend fun reached(
            event: VariableEventEntry<Any, Int>,
            given: Map<String, String>,
        ): Pair<List<String>, List<Any?>> {
            val changed = TestSource(VariableChanged::class, VariableEventEntry::class)
            val bonuses = CopyOnWriteArrayList<Any?>()
            val reached = StepsReached { step -> bonuses += step.context.outputs[ResourceIdentity<Entry>(SOLD)]?.get("bonus") }
            EventHarness(changed, VariableChangedVariableEventEntry_startHandler(), reached.handler).use { events ->
                events.publish(content(event))
                changed.fire(VariableChanged(event, ResourceIdentity(SOLD), player, given = given))
                repeat(3) { events.tick() }
            }
            return reached.names to bonuses
        }

        test("an event $whom whose let is gone or gives something else by the time it runs starts its links without that value") {
            reached(sold(), given = mapOf("bonus" to five)) shouldBe Pair(listOf("praise"), listOf(null))
            reached(sold(changes = "let bonus = \"five\""), given = mapOf("bonus" to five)) shouldBe Pair(listOf("praise"), listOf(null))
            reached(sold(changes = "let bonus = 5"), given = mapOf("bonus" to five)) shouldBe Pair(listOf("praise"), listOf(5))
        }

        test("an event $whom that gets a let as it runs has no value for it, which ends only the links that read it") {
            val reads = Var.Computed<Boolean, InteractionContext>(formula("bonus == 5").reading("bonus", SOLD.value, "bonus"))
            val event = sold(changes = "let bonus = 5").copy(triggers = listOf(link("praise", reads), link("full")))

            reached(event, given = emptyMap()).first shouldBe listOf("full")
            reached(event, given = mapOf("bonus" to five)).first shouldContainExactlyInAnyOrder listOf("praise", "full")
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

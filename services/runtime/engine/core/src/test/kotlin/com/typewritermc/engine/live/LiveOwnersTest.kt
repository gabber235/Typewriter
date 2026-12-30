package com.typewritermc.engine.live

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.WatchedBooleanLiveShape
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.LivePlayers
import com.typewritermc.engine.events.testing.TestChat
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.published
import com.typewritermc.engine.overrides.OverrideEntry
import com.typewritermc.engine.overrides.OverrideEntryFields
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.override
import com.typewritermc.engine.values.testing.text
import com.typewritermc.engine.values.testing.variable
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Event
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.RuleInput
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.live.Watched
import com.typewritermc.stored.Added
import com.typewritermc.stored.AddedEventShape
import com.typewritermc.stored.Changed
import com.typewritermc.stored.ChangedEventShape
import com.typewritermc.stored.Removed
import com.typewritermc.stored.RemovedEventShape
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KClass
import kotlin.reflect.typeOf

private val testPage = Ref<PageElements.Element, Page>(ResourceId("page"))

/** A gate, which nobody owns. */
private open class GateEntry(
    override val name: String,
    override val page: Ref<PageElements.Element, Page> = testPage,
    override val placement: GraphPlacement = GraphPlacement(),
) : Entry

/** A gate that a handler can ask for by its type. */
private class HeavyGateEntry(
    name: String,
) : GateEntry(name)

/** Another entry, which has no [Opening]. */
private class PlateEntry(
    override val name: String,
    override val page: Ref<PageElements.Element, Page> = testPage,
    override val placement: GraphPlacement = GraphPlacement(),
) : Entry

private fun id(name: String): ResourceIdentity<GateEntry> = ResourceIdentity(ResourceId(name))

/** How far [gate] is open. */
private data class Opening(
    val gate: ResourceIdentity<GateEntry>,
    val width: Int,
) : Live

private class OpeningShape : LiveShape<Opening> {
    override val type = typeOf<Opening>()
    override val declaration = "e1f0000000000000000000000000b004"
    override val inputs = listOf(RuleInput("gate", typeOf<ResourceIdentity<GateEntry>>()))

    override fun key(value: Opening) = LiveKey<Opening>(declaration, mapOf("gate" to value.gate))
}

/** Somebody or something moved [gate]. */
private data class Moved(
    val gate: ResourceIdentity<GateEntry>,
    val width: Int?,
) : Event

private class MovedShape : EventShape<Moved> {
    override val event = Moved::class
    override val identityTypes = mapOf("gate" to typeOf<ResourceIdentity<GateEntry>>())

    override fun subject(event: Moved): Identity? = null

    override fun identities(event: Moved) = mapOf("gate" to event.gate)
}

/** Every change of an [Opening] that a handler was told, as one short line. */
private class OpeningsTold(
    vararg params: Param,
) {
    val lines: MutableList<String> = CopyOnWriteArrayList()

    @Suppress("UNCHECKED_CAST")
    val handlers: List<AfterHandler<*>> =
        listOf(
            on(Added::class as KClass<Added<Opening>>, params) { "${it.value.gate.resource.value} added ${it.value.width}" },
            on(Changed::class as KClass<Changed<Opening>>, params) {
                "${it.new.gate.resource.value} changed ${it.old.width} to ${it.new.width}"
            },
            on(Removed::class as KClass<Removed<Opening>>, params) { "${it.value.gate.resource.value} removed by ${it.because}" },
        )

    private fun <E : Event> on(
        event: KClass<E>,
        params: Array<out Param>,
        line: (E) -> String,
    ): AfterHandler<E> =
        object : AfterHandler<E> {
            override val event = event
            override val params = params.toList()
            override val subscription = HandlerSubscription.Object(StoredSubscription(OpeningShape().declaration))

            override suspend fun run(
                event: E,
                values: List<Any?>,
            ) {
                lines += line(event)
            }
        }
}

/** Handlers hear a value change whoever or whatever it belongs to, also while no player is here. */
val LiveOwnersTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")

    class Gates(
        val told: OpeningsTold,
        held: Set<Protagonist> = emptySet(),
    ) : AutoCloseable {
        private val moved = plainSource(Moved::class)
        val events =
            EventHarness(
                moved,
                WriterOf(OpeningShape(), Moved::class) { event, _ -> event.width?.let { Opening(event.gate, it) } },
                OpeningShape(),
                MovedShape(),
                LivePlayers(alex, sam),
                AddedEventShape(),
                ChangedEventShape(),
                RemovedEventShape(),
                *told.handlers.toTypedArray(),
                held = held,
            )

        suspend fun publish(vararg entries: Entry) {
            events.publish(*entries.map { published(it) }.toTypedArray())
            events.tick()
        }

        suspend fun move(
            gate: String,
            width: Int?,
        ) {
            moved.fire(Moved(id(gate), width))
            repeat(2) { events.tick() }
        }

        override fun close() = events.close()
    }

    test("a value of an entry is told while nobody is here, each for its own entry") {
        Gates(OpeningsTold()).use { gates ->
            gates.publish(GateEntry("north"), GateEntry("south"), PlateEntry("plate"))
            gates.move("north", 1)
            gates.move("south", 5)
            gates.move("north", 3)
            gates.move("north", 3)
            gates.move("north", null)

            gates.told.lines shouldContainExactly
                listOf("north added 1", "south added 5", "north changed 1 to 3", "north removed by Value")
        }
    }

    test("a value of an entry stops being followed with its entry, and players who come and go change nothing") {
        Gates(OpeningsTold()).use { gates ->
            gates.publish(GateEntry("north"))
            gates.move("north", 1)
            gates.events.join(alex)
            gates.events.tick()
            gates.events.leave(alex)
            gates.events.tick()
            gates.told.lines shouldContainExactly listOf("north added 1")

            gates.publish()
            gates.told.lines shouldContainExactly listOf("north added 1", "north removed by Tracking")
        }
    }

    test("a handler that takes a kind of entry hears of those only") {
        val heavy = Param.Candidate(typeOf<HeavyGateEntry>())
        Gates(OpeningsTold(heavy)).use { gates ->
            gates.publish(GateEntry("north"), HeavyGateEntry("south"))
            gates.move("north", 1)
            gates.move("south", 5)

            gates.told.lines shouldContainExactly listOf("south added 5")
        }
    }

    test("a handler that also needs a player runs for each one here") {
        Gates(OpeningsTold(Param.Value("chat", typeOf<TestChat>())), held = setOf(alex, sam)).use { gates ->
            gates.publish(GateEntry("north"))
            gates.move("north", 1)

            gates.told.lines shouldContainExactly listOf("north added 1", "north added 1")
        }
    }

    test("a formula about no player is told once when an override changes what it reads, also while nobody is here") {
        val told = CopyOnWriteArrayList<Any?>()
        val handler =
            object : AfterHandler<Changed<Watched<Boolean>>> {
                @Suppress("UNCHECKED_CAST")
                override val event = Changed::class as KClass<Changed<Watched<Boolean>>>
                override val params = listOf(Param.Candidate(typeOf<OverrideEntry<*>>(), watches = OverrideEntryFields.during))
                override val subscription = HandlerSubscription.Object(StoredSubscription(WatchedBooleanLiveShape().declaration))

                override suspend fun run(
                    event: Changed<Watched<Boolean>>,
                    values: List<Any?>,
                ) {
                    told += event.new.value
                }
            }
        val content =
            arrayOf(
                variable("gate", text, "closed"),
                variable("lamp", text, "off"),
                override("lit", "lamp", text, formula("\"on\""), during = formula("gate == \"open\"", "gate")),
            )
        val opened = override("opened", "gate", text, formula("\"open\""), during = formula("true"))
        for (held in listOf(emptySet(), setOf(alex, sam))) {
            told.clear()
            EventHarness(
                WatchedBooleanLiveShape(),
                handler,
                AddedEventShape(),
                ChangedEventShape(),
                RemovedEventShape(),
                held = held,
            ).use { events ->
                suspend fun publish(vararg resources: PublishedResource) {
                    val published = FormulaPublication(*resources).content()
                    val codec = StoredCodec(published.values.catalog, published.values.bindings)
                    events.publish(published)
                    val gate = codec.wire(variableValue(ResourceIdentity<Variable<Unit, Any>>(ResourceId("gate")), Unit).place)
                    events.stored(setOf(gate, gate.copy(keys = emptyList())), emptyMap())
                    repeat(3) { events.tick() }
                }
                publish(*content)
                publish(*content, opened)
                publish(*content)
            }

            told shouldContainExactly listOf(true, false)
        }
    }
}

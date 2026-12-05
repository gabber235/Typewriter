package com.typewritermc.engine.events.testing

import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.DroppedEvents
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.EventParts
import com.typewritermc.engine.events.EventRuntime
import com.typewritermc.engine.events.HandlerCosts
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.PublishedEntry
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.EnginePart
import com.typewritermc.events.EntryReader
import com.typewritermc.events.EntryScope
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.HasChat
import com.typewritermc.events.LiveResolver
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.events.Verdict
import com.typewritermc.events.VerdictHandler
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.types.ResourceId
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ValuePath
import java.util.Collections
import kotlin.reflect.KClass
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TestTimeSource

/**
 * An event runtime over hand written [parts] and the test event shapes, on [chains]' work. The engine holds one
 * session of each protagonist in [held] (alex by default); [join] and [leave] change it, as claims and releases would.
 * Content is published with [publish]; [tick] ends a tick and waits until every chain it started ran; demand that
 * ended closes only once the test lets its grace pass with [afterGrace].
 */
class EventHarness(
    vararg parts: EnginePart,
    held: Set<Protagonist> = setOf(protagonist("alex")),
) : AutoCloseable {
    val chains = ChainKit()
    private val holding = TestHolding(held.mapTo(linkedSetOf(), ::sessionOf))

    /** The telemetry the runtime records handler times and dropped occurrences into. */
    val telemetry = TelemetryTestHarness.create()

    /** The clock demand grace is measured on, which moves only when the test says so. */
    private val time = TestTimeSource()
    private val runtime =
        EventRuntime(
            EventParts(
                handlers = parts.filterIsInstance<HandlerPlan<*>>(),
                shapes = testShapes,
                sources = parts.filterIsInstance<Source<*, *>>(),
                live = parts.filterIsInstance<LiveResolver<*>>(),
            ),
            chains.chains,
            holding,
            HandlerCosts(telemetry.openTelemetry),
            DroppedEvents(telemetry.openTelemetry),
            chains.scope,
            DemandGrace(GRACE, time),
        )

    fun publish(vararg entries: PublishedEntry<*>) = runtime.publish(TestContent(entries.toList()))

    /** Emits [event] as an after handler would. */
    fun emit(event: Event) = runtime.emit(event)

    /** The engine claims a session of [protagonist], and the runtime has heard it. */
    suspend fun join(protagonist: Protagonist) {
        holding.change { it + sessionOf(protagonist) }
        chains.settled()
    }

    /** The engine lets [protagonist]'s session go, and the runtime has heard it. */
    suspend fun leave(protagonist: Protagonist) {
        holding.change { it - sessionOf(protagonist) }
        chains.settled()
    }

    /** Ends a tick and waits until every chain it started, and the chains those started, ran or parked again. */
    suspend fun tick() {
        chains.tickEnds()
        chains.settled()
    }

    /** Lets the demand grace pass: every key no longer demanded since before now is closed. */
    fun afterGrace() {
        time += GRACE
        runtime.expire()
    }

    /** Wipes [protagonist] as the test host does between requirements. */
    fun wipe(protagonist: Protagonist) = chains.chains.wipe(WorkSubject(protagonist.principal.kind, protagonist.principal.id))

    override fun close() {
        runtime.close()
        chains.close()
        telemetry.close()
    }
}

/** The demand grace of a harness engine. */
private val GRACE = 10.seconds

/** The one session the harness gives [protagonist]. */
fun sessionOf(protagonist: Protagonist): Session = Session(protagonist, SessionId("game"))

private class TestHolding(
    initial: Set<Session>,
) : Holding {
    private val state = MutableStateFlow(initial)
    override val held: Set<Session> get() = state.value
    override val heldChanges: StateFlow<Set<Session>> = state

    fun change(by: (Set<Session>) -> Set<Session>) {
        state.value = by(state.value)
    }
}

/** Published entries in memory, each applying where its predicate in [appliesTo] holds, read as written. */
private class TestContent(
    private val published: List<PublishedEntry<*>>,
) : EngineContent {
    override val reader: EntryReader = WrittenOnly

    @Suppress("UNCHECKED_CAST")
    override fun <E : Entry> entries(
        type: KClass<E>,
        about: KClass<out Event>?,
    ): List<PublishedEntry<E>> =
        published.filter {
            type.isInstance(it.entry) && (about == null || it.about == about)
        } as List<PublishedEntry<E>>

    override fun entry(id: ResourceId): PublishedEntry<*>? = published.firstOrNull { it.id == id }

    override fun applies(
        entry: PublishedEntry<*>,
        subject: Identity?,
    ): Boolean {
        val protagonist = (subject as? Protagonist) ?: (subject as? Session)?.protagonist ?: return true
        return appliesTo[entry]?.invoke(protagonist) ?: true
    }
}

/** Who each test entry applies to, by entry, set through [published]. */
private val appliesTo = Collections.synchronizedMap(java.util.WeakHashMap<PublishedEntry<*>, (Protagonist) -> Boolean>())

/** Reads nothing: the runtime tests read no entry values. */
private object WrittenOnly : EntryReader {
    override fun read(
        scope: EntryScope<*>,
        path: ValuePath,
    ): Any? = error("The event runtime tests read no entry values.")

    override fun has(
        scope: EntryScope<*>,
        path: ValuePath,
    ): Boolean = error("The event runtime tests read no entry values.")

    override fun items(
        scope: EntryScope<*>,
        path: ValuePath,
    ): List<ItemId> = error("The event runtime tests read no entry values.")
}

/** [entry] as published on a page of [priority], about [about], in a book that applies where [appliesTo] holds. */
fun <E : Entry> published(
    entry: E,
    about: KClass<out Event>? = null,
    priority: Int = 0,
    appliesTo: (Protagonist) -> Boolean = { true },
): PublishedEntry<E> =
    PublishedEntry(ResourceId(entry.name), entry, priority, about).also {
        com.typewritermc.engine.events.testing.appliesTo[it] =
            appliesTo
    }

/** A verdict handler on [event] with [params]; for a subscribed event, [subscription] is the subscription type of its receiver. */
fun <E : Event> verdict(
    event: KClass<E>,
    vararg params: Param,
    subscription: HandlerSubscription? = null,
    run: (E, List<Any?>) -> Verdict,
): VerdictHandler<E> =
    object : VerdictHandler<E> {
        override val event = event
        override val params = params.toList()
        override val subscription = subscription

        override fun run(
            event: E,
            values: List<Any?>,
        ): Verdict = run(event, values)
    }

/** An after handler on [event] with [params]; for a subscribed event, [subscription] is the subscription type of its receiver. */
fun <E : Event> after(
    event: KClass<E>,
    vararg params: Param,
    subscription: HandlerSubscription? = null,
    run: suspend (E, List<Any?>) -> Unit,
): AfterHandler<E> =
    object : AfterHandler<E> {
        override val event = event
        override val params = params.toList()
        override val subscription = subscription

        override suspend fun run(
            event: E,
            values: List<Any?>,
        ) = run(event, values)
    }

/**
 * A source the test fires by hand, carrying subscriptions of [subscription]: [keys] are the keys it serves now, [opens]
 * how often it was opened and [changes] each change it was told; [fire] returns the applied outcome, or null while closed.
 */
class TestSource<E : Event, S : Any>(
    override val event: KClass<E>,
    override val subscription: KClass<S>,
) : Source<E, S> {
    private var sink: Sink<E>? = null
    var opens: Int = 0
        private set
    val open: Boolean get() = sink != null
    val keys: MutableSet<EventKey<S>> = linkedSetOf()
    val changes: MutableList<Pair<Set<EventKey<S>>, Set<EventKey<S>>>> = mutableListOf()

    override fun open(sink: Sink<E>): Serving<S> {
        opens++
        this.sink = sink
        return object : Serving<S> {
            override fun changed(
                opened: Set<EventKey<S>>,
                closed: Set<EventKey<S>>,
            ) {
                changes += opened to closed
                keys += opened
                keys -= closed
            }

            override fun close() {
                this@TestSource.sink = null
                keys.clear()
            }
        }
    }

    fun fire(
        event: E,
        origin: Origin? = null,
    ): Outcome<E>? {
        var applied: Outcome<E>? = null
        sink?.decide(event, origin) { applied = it }
        return applied
    }
}

/** A plain source of [event]: its keys are the subjects a handler could run for. */
fun <E : Event> plainSource(event: KClass<E>): TestSource<E, Unit> = TestSource(event, Unit::class)

/** The beat source: it emits a [Beat] for any subscription. */
fun beats(): TestSource<Beat<*>, Any> = TestSource(Beat::class, Any::class)

/** The protagonists live on this test engine, each with a chat that keeps what it was sent. */
class LivePlayers(
    vararg protagonists: Protagonist,
) : LiveResolver<Protagonist> {
    override val identity = Protagonist::class
    private val chats = protagonists.associateWith { TestChat() }

    override fun live(identity: Protagonist): TestChat? = chats[identity]

    override fun present(): Collection<Protagonist> = chats.keys
}

/** A chat that keeps every line it was sent. */
class TestChat : HasChat {
    val lines: MutableList<String> = Collections.synchronizedList(mutableListOf())

    override fun send(message: String) {
        lines += message
    }
}

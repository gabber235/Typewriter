package com.typewritermc.engine.events.testing

import com.typewritermc.elements.Entry
import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.EventParts
import com.typewritermc.engine.events.EventRuntime
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.PublishedEntry
import com.typewritermc.engine.events.ValueParts
import com.typewritermc.engine.evidence.EngineEvidence
import com.typewritermc.engine.evidence.EvidenceLimits
import com.typewritermc.engine.live.ComputedLive
import com.typewritermc.engine.runtime.testing.wiredDeploymentContext
import com.typewritermc.engine.session.PresenceChange
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.engine.session.SessionValue
import com.typewritermc.engine.stored.EngineStoredData
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.testing.TestClock
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.ComputedRules
import com.typewritermc.events.EnginePart
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.HasChat
import com.typewritermc.events.LiveRuleHost
import com.typewritermc.events.MaintainedRule
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleResultHost
import com.typewritermc.events.RuleResultPolicy
import com.typewritermc.events.RuleResults
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.events.Timeout
import com.typewritermc.events.Verdict
import com.typewritermc.events.VerdictHandler
import com.typewritermc.evidence.InspectionAccess
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.live.LiveShape
import com.typewritermc.services.libs.communicator.kv.LeaseClaim
import com.typewritermc.services.libs.communicator.kv.LeasePrevious
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredShape
import com.typewritermc.stored.Submissions
import com.typewritermc.types.ResourceId
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.flow
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import java.time.Instant
import java.util.Collections
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.reflect.KClass
import kotlin.reflect.typeOf
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TestTimeSource

/**
 * An event runtime over hand written [parts] and the test event shapes, on [chains]' work. The engine holds one
 * session of each protagonist in [held] (alex by default); [join] and [leave] change it, as an engine kind's sessions
 * would. Content is published with [publish]; [tick] ends a tick and waits until every chain it started ran; demand
 * that ended closes only once the test lets its grace pass with [afterGrace]. Without [ticked] the engine kind has no
 * ticks. With [stored] it has stored data that never connects. A decision inside a tick waits at most [answerWithin].
 * Its [evidence] stays within [limits], for whoever the parts permit. That and formulas read [clock], which moves only when
 * the test says so.
 * Its evidence names events in the order they happen, so a test rolls the same on every run. A record made while another
 * chain makes one is dropped, as on a real engine, so a test that needs every record gives one of [workers].
 */
class EventHarness(
    vararg parts: EnginePart,
    held: Set<Protagonist> = setOf(protagonist("alex")),
    ticked: Boolean = true,
    stored: StoredCodec? = null,
    answerWithin: Duration = 5.milliseconds,
    limits: EvidenceLimits = EvidenceLimits(),
    writes: Submissions? = null,
    val clock: TestClock = TestClock(),
    workers: Int = 4,
) : AutoCloseable {
    val chains = ChainKit(ticked, writes ?: EmptyCoroutineContext, workers)
    private val holding = TestHolding(held.mapTo(linkedSetOf(), ::sessionOf))
    private val interleaved = InterleavedHolding(holding)

    /** The telemetry the runtime records dropped occurrences into. */
    val telemetry = TelemetryTestHarness.create()

    /** The clock demand grace is measured on, which moves only when the test says so. */
    private val time = TestTimeSource()
    private val rules = RuleResults(parts.filterIsInstance<MaintainedRule<*, *>>(), parts.filterIsInstance<RuleResultPolicy>())
    private val results = rules.install(listOf(ComputedRules()) + parts.filterIsInstance<RuleResultHost>())

    /** What the runtime did, for whoever its parts let read it. */
    val evidence =
        EngineEvidence(
            OccurrenceSource.Service("harness"),
            EngineActivation("harness run"),
            parts.filterIsInstance<InspectionAccess>(),
            limits,
            clock,
        )
    private val runtime =
        EventRuntime(
            EventParts(
                handlers = parts.filterIsInstance<HandlerPlan<*>>(),
                shapes = testShapes + parts.filterIsInstance<EventShape<*>>(),
                sources = parts.filterIsInstance<Source<*, *>>(),
                providers = parts.filterIsInstance<RuleProvider>() + results.providers,
                values =
                    ValueParts(
                        stored = parts.filterIsInstance<StoredShape<*>>(),
                        live = parts.filterIsInstance<LiveShape<*>>(),
                        computed = parts.filterIsInstance<ComputedLive<*>>(),
                        derived = rules.forHost(LiveRuleHost::class),
                    ),
            ),
            chains.chains,
            interleaved,
            telemetry.openTelemetry,
            chains.scope,
            DemandGrace(GRACE, time),
            chains.ticks,
            stored?.let { EngineStoredData(wiredDeploymentContext(), chains.scope, holding, it) },
            answerWithin,
            evidence = evidence,
            clock = clock,
        )

    fun publish(vararg entries: PublishedEntry<*>) = runtime.publish(TestContent(entries.toList()))

    /** Makes [content] the applied publication, such as a compiled one with stored values. */
    fun publish(content: EngineContent) = runtime.publish(content)

    /** The realm answers that what is stored at [asked] is [rows], and nothing beside them. */
    fun stored(
        asked: Set<StoredPlace>,
        rows: Map<StoredPlace, DataValue>,
    ) {
        runtime.graph.followStored(StoredView(rows, emptyMap(), 0, ready = true), asked)
        // Everything the runtime worked out is looked at again after a change, which following the graph itself does not ask.
        runtime.tick()
    }

    /** Emits [event] as an after handler would. */
    fun emit(event: Event) = runtime.emit(event)

    /**
     * The engine claims a session of [protagonist] from now on, as a join adds it: [connected] then, and its first write
     * found none, or one that [began] on another engine.
     */
    fun join(
        protagonist: Protagonist,
        connected: Instant = Instant.EPOCH,
        began: Instant? = null,
    ) = holding.change(connected, began?.let { LeasePrevious.Kept(SessionValue(protagonist, it)) } ?: LeasePrevious.None) {
        it + sessionOf(protagonist)
    }

    /** The engine lets [protagonist]'s session go, as a quit removes it. */
    fun leave(protagonist: Protagonist) = holding.change { it - sessionOf(protagonist) }

    /** Runs [change] once, right after the runtime's next read of the claims and before it goes on. */
    fun afterNextClaimsRead(change: () -> Unit) {
        interleaved.afterNextRead = change
    }

    /** The protagonists whose sessions the runtime follows now, as its graph demands them. */
    val followed: Set<Protagonist> get() = holding.following.value

    /** The follow reports [changes] about followed sessions, in order; returns once the runtime applied each. */
    suspend fun report(vararg changes: PresenceChange) = changes.forEach { holding.report(it) }

    /** What this engine is called, and the graph its runtime works everything out in. */
    val engine: Engine get() = holding.engine
    val graph: EngineGraph get() = runtime.graph

    /** Reads [key] in the runtime's engine graph, as the engine's own queries do. */
    fun <T> read(key: GraphKey<T>): T = runtime.graph.read(key)

    /**
     * Keeps [key] demanded in the runtime's engine graph until the handle closes, and reads it once, as a derive's reader
     * does, so what it reads is demanded with it; a read with no answer yet still demands what it reached.
     */
    fun observe(key: GraphKey<*>): AutoCloseable = runtime.graph.observe(key).also { runCatching { runtime.graph.read(key) } }

    /** Ends a tick and waits until every chain it started, and the chains those started, ran or parked again. */
    suspend fun tick() {
        // A real tick lasts far longer than the work queued during it.
        chains.settled()
        chains.tickEnds()
        chains.settled()
    }

    /** The revision of the runtime's engine graph, which moves with everything that is read or demanded anew. */
    val revision: Long get() = runtime.graph.revision

    /** Waits until every engine task ran, without ending a tick. */
    suspend fun settled() = chains.settled()

    /** Runs [block] inside a tick, on the thread that owns the players. */
    fun <T> owning(block: () -> T): T = checkNotNull(chains.ticks) { "This engine kind has no ticks." }.owning(block)

    /** Lets the demand grace pass: every key no longer demanded since before now is closed. */
    fun afterGrace() {
        time += GRACE
        runtime.expire()
    }

    /** The runtime looks at its clock, as it does each second. */
    fun second() = runtime.tick()

    override fun close() {
        telemetry.use { chains.use { results.use { runtime.close() } } }
    }
}

/** The demand grace of a harness engine. */
private val GRACE = 10.seconds

/** The one session the harness gives [protagonist]. */
fun sessionOf(protagonist: Protagonist): Session = Session(protagonist, SessionId("game"))

/** The origin of what [protagonist] does in the game. */
fun originOf(protagonist: Protagonist): Origin = Origin(sessionOf(protagonist), protagonist.principal)

/**
 * The sessions bucket of a harness engine without a broker. Each session it holds was claimed, under an id of its own each
 * time, and its first write found no entry; what the runtime follows is kept in [following], and the follow reports only what a test [report]s.
 */
private class TestHolding(
    initial: Set<Session>,
) : Holding {
    override val engine: Engine = Engine(EngineId("harness"))
    private val claimed = AtomicInteger()

    @Volatile
    override var claims: Map<Session, SessionClaim> = initial.associateWith { firstWrite() }
        private set
    private val observers = CopyOnWriteArrayList<() -> Unit>()
    private val reports = Channel<PresenceChange>(Channel.UNLIMITED)
    private val applied = Channel<Unit>(Channel.UNLIMITED)

    override fun observeClaims(changed: () -> Unit): AutoCloseable {
        observers += changed
        return AutoCloseable { observers -= changed }
    }

    /** The protagonists the runtime follows now. */
    var following: StateFlow<Set<Protagonist>> = MutableStateFlow(emptySet())
        private set

    override fun follow(protagonists: StateFlow<Set<Protagonist>>): Flow<PresenceChange> {
        following = protagonists
        return flow {
            for (change in reports) {
                emit(change)
                applied.send(Unit)
            }
        }
    }

    /** Reports [change] to the runtime's follow; returns once the runtime applied it. */
    suspend fun report(change: PresenceChange) {
        reports.send(change)
        applied.receive()
    }

    fun change(
        connected: Instant = Instant.EPOCH,
        found: LeasePrevious<SessionValue> = LeasePrevious.None,
        by: (Set<Session>) -> Set<Session>,
    ) {
        val before = claims
        claims = by(before.keys).associateWith { before[it] ?: firstWrite(connected, found) }
        observers.forEach { it() }
    }

    /** A new claim whose first write landed and [found] this under its key. */
    private fun firstWrite(
        connected: Instant = Instant.EPOCH,
        found: LeasePrevious<SessionValue> = LeasePrevious.None,
    ): SessionClaim = LeaseClaim("claim ${claimed.incrementAndGet()}", connected, found, lives = 1)
}

/** Published entries in memory. */
private class TestContent(
    private val published: List<PublishedEntry<*>>,
) : EngineContent {
    @Suppress("UNCHECKED_CAST")
    override fun <E : Entry> entries(
        type: KClass<E>,
        about: KClass<out Event>?,
    ): List<PublishedEntry<E>> =
        published.filter {
            type.isInstance(it.entry) && (about == null || it.about == about)
        } as List<PublishedEntry<E>>

    override fun entry(id: ResourceIdentity<*>): PublishedEntry<*>? = published.firstOrNull { it.id == id }
}

/** [entry] as published with [priority], about [about]. */
fun <E : Entry> published(
    entry: E,
    about: KClass<out Event>? = null,
    priority: Int = 0,
): PublishedEntry<E> = PublishedEntry(ResourceIdentity(ResourceId(entry.name)), entry, priority, about)

/** A verdict handler on [event] with [params]. */
fun <E : Event> verdict(
    event: KClass<E>,
    vararg params: Param,
    onTimeout: Timeout = Timeout.Pass,
    run: suspend (E, List<Any?>) -> Verdict,
): VerdictHandler<E> =
    object : VerdictHandler<E> {
        override val event = event
        override val params = params.toList()

        override val onTimeout = onTimeout

        override suspend fun run(
            event: E,
            values: List<Any?>,
        ): Verdict = run(event, values)
    }

/** An after handler on [event] with [params]. */
fun <E : Event> after(
    event: KClass<E>,
    vararg params: Param,
    run: suspend (E, List<Any?>) -> Unit,
): AfterHandler<E> =
    object : AfterHandler<E> {
        override val event = event
        override val params = params.toList()

        override suspend fun run(
            event: E,
            values: List<Any?>,
        ) = run(event, values)
    }

/**
 * A plain source the test fires by hand: [served] is what it serves now, [opens] how often it was opened and
 * [changes] each change it was told, which it takes in after [telling]; [fire] returns the applied outcome, or null while closed.
 */
class TestSource<E : Event, S : Any>(
    override val event: KClass<E>,
    override val subscription: KClass<S>,
    private val telling: () -> Unit = {},
) : Source<E, S> {
    private var sink: Sink<E>? = null
    var opens: Int = 0
        private set
    val open: Boolean get() = sink != null
    val served: MutableMap<EventKey, S> = linkedMapOf()
    val keys: Set<EventKey> get() = served.keys
    val changes: MutableList<Pair<Map<EventKey, S>, Set<EventKey>>> = mutableListOf()

    override fun open(sink: Sink<E>): Serving<S> {
        opens++
        this.sink = sink
        return object : Serving<S> {
            override fun changed(
                toServe: Map<EventKey, S>,
                closed: Set<EventKey>,
            ) {
                telling()
                changes += toServe to closed
                served += toServe
                served -= closed
            }

            override fun close() {
                this@TestSource.sink = null
                served.clear()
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

/** The protagonists live on this test engine, each with a chat that keeps what it was sent. */
class LivePlayers(
    vararg protagonists: Protagonist,
) : RuleProvider {
    override val id = "test.chat"
    override val inputs = listOf(RuleInput("protagonist", typeOf<Protagonist>()))
    override val result = typeOf<TestChat>()
    override val effectful = true
    private val chats = protagonists.associateWith { TestChat() }

    override fun peek(values: List<Any?>) = RuleAnswer.Ready(chats[values.single()])

    override suspend fun resolve(values: List<Any?>): TestChat? = chats[values.single()]

    /** The lines [protagonist] was sent, in order. */
    fun lines(protagonist: Protagonist): List<String> = chats.getValue(protagonist).lines.toList()
}

/** A protagonist capability provider that fails on every lookup, as an extension's broken bridge would. */
class BrokenProvider : RuleProvider {
    override val id = "test.broken"
    override val inputs = listOf(RuleInput("protagonist", typeOf<Protagonist>()))
    override val result = typeOf<TestChat>()
    override val effectful = true

    override suspend fun resolve(values: List<Any?>): Any = error("broken bridge")
}

/** A chat that keeps every line it was sent. */
class TestChat : HasChat {
    val lines: MutableList<String> = Collections.synchronizedList(mutableListOf())

    override fun send(message: String) {
        lines += message
    }
}

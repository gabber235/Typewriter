package com.typewritermc.engine.observation

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.ServedKeys
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.GraphReader
import com.typewritermc.engine.values.answerOf
import com.typewritermc.events.Event
import com.typewritermc.events.Origin
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.SharedEvent
import com.typewritermc.events.Source
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.services.libs.communicator.kv.LeaseChange
import com.typewritermc.services.libs.communicator.kv.LeaseTimings
import com.typewritermc.services.libs.communicator.kv.Leases
import com.typewritermc.stored.StoredCodec
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import skirout.editor.v1.watch.ContentReport
import skirout.editor.v1.watch.ObservationRow
import skirout.editor.v1.watch.Watched
import java.time.Clock
import java.time.Instant
import java.util.UUID
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KClass
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds

/**
 * How often an engine tells it is alive ([alive]), how its other rows live ([rows]), and the least time between two
 * writes of what changed. An engine is gone for the others once its alive row expired, and with it all its rows, so
 * those need few refreshes however many there are.
 */
data class ObservationTimings(
    val alive: LeaseTimings = LeaseTimings(refresh = 3.seconds, ttl = 10.seconds, vacancy = 1.seconds),
    val rows: LeaseTimings = LeaseTimings(refresh = 2.minutes, ttl = 5.minutes, vacancy = 1.seconds),
    val pace: Duration = 250.milliseconds,
)

/** The event runtime, as observation reaches it. */
internal interface ObservationTarget {
    /** Runs [advance], which changes the graph, and finds again what depends on it. */
    fun change(advance: () -> Unit)

    /** Asks for another pass over the graph. */
    fun request()

    fun subjectOf(event: Event): Identity?

    /** Runs this engine's after handlers on [event], which a source of the engine [source] raised and allowed. */
    fun observed(
        id: OccurrenceId,
        event: Event,
        origin: Origin?,
        source: EngineId,
    )
}

/**
 * What this engine and the others of its realm observe of each other, in the realm's observations bucket. The engine
 * graph's demand decides what it asks ([MirrorsOf]), and what others ask is demand on its own producers and sources.
 * Occurrences go engine to engine ([Occurrences]), as the bucket keeps only the newest of a row.
 *
 * It follows and answers only while the deployment is active ([register]).
 */
@Suppress("LongParameterList") // The composition root of observation: each parameter is one collaborator.
class EngineObservation(
    private val activation: EngineActivation,
    private val holding: Holding,
    codec: StoredCodec,
    private val messaging: StateFlow<HostedMessagingSession?>,
    realm: String,
    private val service: String,
    private val scope: CoroutineScope,
    shared: List<SharedEvent<*>>,
    sources: List<Source<*, *>>,
    private val content: StateFlow<ContentReport>,
    private val timings: ObservationTimings = ObservationTimings(),
    private val clock: Clock = Clock.systemUTC(),
    openTelemetry: OpenTelemetry = OpenTelemetry.noop(),
) : RuntimeRegistrar,
    Observations,
    AutoCloseable {
    private val codec = ObservationCodec(codec)
    private val run = tokenOf(activation.id)
    private val engine: EngineId get() = holding.engine.id
    private val wanting = shared.mapTo(linkedSetOf()) { it.event }
    private val sharing =
        sources.filter { it.event in wanting && it.subscription == Unit::class }.mapTo(linkedSetOf()) { it.event.wantedName }

    /** What the graph starts with. */
    internal fun initial(keys: List<ServedKeys>): RemoteState =
        RemoteState(
            started = clock.instant(),
            shared =
                keys
                    .filter { it.source.subscription == Unit::class && it.source.event.wantedName in sharing }
                    .groupBy { it.source.event.wantedName },
        )

    private val store =
        observationStore(
            messaging.map { it?.buckets }.stateIn(scope, SharingStarted.Eagerly, messaging.value?.buckets),
            realm,
        )
    private val alive = leases(timings.alive)
    private val rows = leases(timings.rows)

    /** What the graph asks other engines for, each with its form and topic, or without one when it has none. */
    private val asked = MutableStateFlow<Map<Wanted, Topic?>>(emptyMap())
    private val answers = MutableStateFlow<Map<Wanted, OwnAnswers.Answer>>(emptyMap())
    private val watches = CopyOnWriteArrayList<OpenWatch>()
    private val watchIds = MutableStateFlow<Map<Wanted, Set<String>>>(emptyMap())
    private val running = MutableStateFlow<Map<EngineId, ContentReport>>(emptyMap())
    private val occurrences = Occurrences(this.codec, messaging, realm, service, engine, activation.id, openTelemetry)
    private lateinit var graph: EngineGraph
    private lateinit var target: ObservationTarget
    private var produced = emptySet<String>()

    override val engines: StateFlow<Map<EngineId, ContentReport>> = running.asStateFlow()

    private class Topic(
        val watched: Watched,
        val token: String,
    )

    private fun leases(timings: LeaseTimings) = Leases(engine, store, timings, activation.id, scope, clock)

    internal fun attach(
        graph: EngineGraph,
        target: ObservationTarget,
        produced: Set<String>,
    ) {
        this.graph = graph
        this.target = target
        this.produced = produced
        occurrences.attach(graph, target, ::hear)
    }

    /** Asks the other engines for what the graph demands now, and no longer for what it let go. */
    internal fun demandChanged(
        opened: Set<InputKey<*, *>>,
        closed: Set<InputKey<*, *>>,
    ) {
        val gained = opened.filterIsInstance<MirrorsOf>().map { it.wanted }
        val lost = closed.filterIsInstance<MirrorsOf>().mapTo(linkedSetOf()) { it.wanted }
        if (gained.isEmpty() && lost.isEmpty()) return
        asked.update { before -> before - lost + gained.associateWith { wanted -> topicOf(wanted) } }
    }

    private fun topicOf(wanted: Wanted): Topic? {
        if (wanted is Wanted.Every && graph.state.producers
                .shape(wanted.query.declaration)
                ?.canList(wanted.query) != true
        ) {
            return null
        }
        return codec.watched(wanted)?.let { Topic(it, codec.topic(it)) }
    }

    /** The shared events a rule here may want of another engine. */
    internal fun wants(event: KClass<out Event>): Boolean = event in wanting && event.wantedName !in sharing

    /** Reads what the others ask for and what the open watches show, at the newest graph. The runtime's worker calls it. */
    internal fun settle() {
        answers.value = graph.read(OwnAnswers)
        running.value =
            (answerOf { graph.read(RemoteEngines) } as? RuleAnswer.Ready)
                ?.value
                .orEmpty()
                .values
                .associate { it.writer.engine to it.content } + (engine to content.value)
        watches.forEach { it.settle() }
        occurrences.forget((answerOf { graph.read(RemoteEngines) } as? RuleAnswer.Ready)?.value.orEmpty())
    }

    /**
     * Sends [event], which a source here raised about [subject] and which was allowed, to every engine that observes it.
     * It never waits, so the source may call it on its own thread.
     */
    internal fun raised(
        occurrence: String,
        event: Event,
        subject: Identity,
        claims: Map<Session, String>,
        origin: Origin?,
        reads: GraphReader,
    ) {
        if (event::class.wantedName !in sharing) return
        val wanted = Wanted.Events(event::class.wantedName, subject)
        val interests = (answerOf { reads.read(RemoteInterests) } as? RuleAnswer.Ready)?.value?.get(wanted).orEmpty()
        interests.forEach { occurrences.offer(it, Raised(occurrence, wanted, event, claims, origin)) }
    }

    /** Hands [heard] to the watches it was raised for, and to the rules when they were among them. */
    private fun hear(
        heard: Observed<Event>,
        ids: Set<String>,
        id: OccurrenceId,
    ) {
        if (RULES in ids) target.observed(id, heard.event, heard.origin, heard.source)
        watches.forEach { if (it is OpenEventWatch<*> && it.id in ids) it.offer(heard) }
    }

    /** Follows and answers until cancelled, which is when the deployment quiesces. */
    suspend fun serve(): Nothing =
        coroutineScope {
            launch { follow() }
            launch { answerUnportable() }
            launch { publish() }
            launch { content.collect { target.request() } }
            launch { occurrences.send() }
            launch { loseContact() }
            try {
                occurrences.serve()
            } finally {
                // The others stop believing this run at once instead of when its row expires.
                alive.claims.value.keys
                    .forEach { alive.release(it) }
            }
        }

    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.coroutineScope.launch { serve() }
    }

    private suspend fun follow() {
        val follow = RowFollow(codec, activation.id) { graph.state.producers.canAnswer(it) }
        val always = setOf(RowKey.every(RowKind.PRODUCER), RowKey.every(RowKind.INTEREST))
        rows
            .follow(
                asked.map { asked ->
                    val topics = asked.entries.mapNotNull { (wanted, topic) -> topic?.let { it.token to wanted } }.toMap()
                    follow.name(topics)
                    always + topics.keys.map(RowKey::mirrorsOf)
                },
            ).collect { change -> apply(follow, change) }
    }

    /** What has no form for others is answered without asking. */
    private suspend fun answerUnportable(): Nothing =
        asked.collect { asked ->
            val unportable = asked.filterValues { it == null }.keys.associateWith { Mirrors.Unportable }
            target.change {
                graph.observeOthers { state -> state.copy(mirrors = state.mirrors.filterValues { it is Mirrors.Rows } + unportable) }
            }
        }

    private fun apply(
        follow: RowFollow,
        change: LeaseChange<EngineId, RowBody>,
    ) {
        val next = follow.apply(change) ?: return
        target.change { graph.observeOthers(next) }
    }

    /**
     * Forgets the others once this engine did not reach the broker for as long as an engine may stay silent: rows it no
     * longer sees change are not known to hold.
     */
    private suspend fun loseContact() {
        messaging.collectLatest { session ->
            if (session == null) {
                target.request()
                // Losing contact is waited out, not worked on.
                @Suppress("ForbiddenMethodCall/engineWaits")
                delay(timings.alive.ttl)
            }
            target.change { graph.observeOthers { it.copy(reachable = session != null) } }
        }
    }

    /** Writes what this engine asks and answers, at once after a quiet time and then at most once per pace. */
    private suspend fun publish() {
        val written = HashMap<String, ObservationRow>()
        combine(asked, watchIds, answers, content, rows.claims) { asked, ids, answers, content, _ ->
            Wishes(asked, ids, answers, content)
        }.collectLatestPaced { wishes ->
            val producer = key(RowKind.PRODUCER)
            val alivePart = codec.producer(produced, sharing, wishes.content)
            if (written.put(producer, alivePart) != alivePart) alive.claim(producer, now()) { RowBody(alivePart) }
            val desired = interests(wishes) + mirrors(wishes)
            (written.keys - desired.keys - producer).toList().forEach { gone ->
                written -= gone
                rows.release(gone)
            }
            desired.forEach { (key, row) -> if (written.put(key, row) != row) rows.claim(key, now()) { RowBody(row) } }
        }
    }

    private fun now() = clock.instant()

    private class Wishes(
        val asked: Map<Wanted, Topic?>,
        val ids: Map<Wanted, Set<String>>,
        val answers: Map<Wanted, OwnAnswers.Answer>,
        val content: ContentReport,
    )

    private fun interests(wishes: Wishes): Map<String, ObservationRow> =
        wishes.asked.entries
            .mapNotNull { (wanted, topic) ->
                val ids = wishes.ids[wanted].orEmpty()
                // A source would open for a want without a watch, and what it raised then would reach nobody.
                if (topic == null || (wanted is Wanted.Events && ids.isEmpty())) return@mapNotNull null
                key(RowKind.INTEREST, topic.token) to codec.interest(topic.watched, ids)
            }.toMap()

    private fun mirrors(wishes: Wishes): Map<String, ObservationRow> {
        val desired = LinkedHashMap<String, ObservationRow>()
        wishes.answers.forEach { (wanted, answer) ->
            val topic = codec.watched(wanted)?.let(codec::topic) ?: return@forEach
            answer.whole?.let { desired[key(RowKind.MIRROR, topic)] = codec.mirror(it) }
            val values = answer.values.entries.map { (key, value) -> key(RowKind.MIRROR, topic, codec.item(key)) to codec.mirror(value) }
            desired += values
            if (wanted is Wanted.Every) {
                val complete = key(RowKind.MIRROR, topic, RowKey.COMPLETE)
                val landed = answer.complete && values.all { (key, _) -> rows.claims.value[key]?.landed != null }
                // Once everything was told, a value that comes later is one more change and starts nothing over.
                if (landed || complete in rows.claims.value) desired[complete] = codec.mirror(COMPLETE)
            }
        }
        return desired
    }

    private fun key(
        kind: RowKind,
        topic: String = RowKey.NONE,
        item: String = RowKey.NONE,
    ): String = RowKey(kind, topic, item, service, run).text

    private suspend fun <T> Flow<T>.collectLatestPaced(action: suspend (T) -> Unit) {
        val newest = stateIn(CoroutineScope(kotlinx.coroutines.currentCoroutineContext()))
        newest.collect {
            action(it)
            // The pace of writes. What changes meanwhile is written once, as it is by then.
            @Suppress("ForbiddenMethodCall/engineWaits")
            delay(timings.pace)
        }
    }

    /** Names the watches of [wanted] in what this engine asks, so an occurrence tells which of them it was raised for. */
    internal fun watching(
        wanted: Wanted,
        id: String,
        open: Boolean,
    ) = watchIds.update { ids ->
        val now = ids[wanted].orEmpty().let { if (open) it + id else it - id }
        if (now.isEmpty()) ids - wanted else ids + (wanted to now)
    }

    /** The events the rules here want of others now. */
    internal fun rulesWant(wanted: Set<Wanted.Events>) =
        watchIds.update { ids ->
            val others = ids.mapValues { it.value - RULES }.filterValues { it.isNotEmpty() }
            others + wanted.associateWith { others[it].orEmpty() + RULES }
        }

    override fun <T : Live> watch(key: LiveKey<T>): Watch<Observation<Mirrored<T>>> = open(ObservedValue(key))

    override fun <T : Live> watch(query: LiveQuery<T>): Watch<Observation<List<Mirrored<T>>>> = open(ObservedValues(query))

    override fun <E : Event> watchElsewhere(
        event: KClass<E>,
        subject: Identity,
    ): EventWatch<E> = OpenEventWatch(event, subject).also(::begin)

    private fun <V> open(query: Query<EngineState, Observation<V>>): Watch<Observation<V>> = OpenValueWatch(query).also(::begin)

    private fun begin(watch: OpenWatch) {
        watches += watch
        target.request()
    }

    private abstract inner class OpenWatch : AutoCloseable {
        abstract fun settle()

        protected fun <V> read(query: Query<EngineState, Observation<V>>): Observation<V> =
            when (val answer = answerOf { graph.read(query) }) {
                is RuleAnswer.Ready -> {
                    answer.value
                }

                RuleAnswer.Pending -> {
                    if (messaging.value == null) Observation.Unavailable(Observation.Reason.DISCONNECTED) else Observation.Loading
                }
            }
    }

    private inner class OpenValueWatch<V>(
        private val query: Query<EngineState, Observation<V>>,
    ) : OpenWatch(),
        Watch<Observation<V>> {
        private val current = MutableStateFlow<Observation<V>>(Observation.Loading)
        private val demand = graph.observe(query)
        override val state: StateFlow<Observation<V>> = current.asStateFlow()

        override fun settle() {
            current.value = read(query)
        }

        override fun close() {
            watches -= this
            demand.close()
        }
    }

    private inner class OpenEventWatch<E : Event>(
        event: KClass<E>,
        subject: Identity,
    ) : OpenWatch(),
        EventWatch<E> {
        override val id: String = UUID.randomUUID().toString()
        private val wanted = Wanted.Events(event.wantedName, subject)
        private val query = ObservedSource(wanted, id)
        private val current = MutableStateFlow<Observation<Unit>>(Observation.Loading)
        private val inbox = WatchInbox<E>(this@EngineObservation.occurrences::missed)
        private val demand: AutoCloseable

        init {
            watching(wanted, id, open = true)
            demand = graph.observe(query)
        }

        override val state: StateFlow<Observation<Unit>> = current.asStateFlow()
        override val occurrences: Flow<Observed<E>> = inbox.occurrences

        @Suppress("UNCHECKED_CAST")
        fun offer(heard: Observed<Event>) = inbox.offer(heard as Observed<E>)

        override fun settle() {
            current.value = read(query)
        }

        override fun close() {
            inbox.close()
            watches -= this
            watching(wanted, id, open = false)
            demand.close()
        }
    }

    override fun close() {
        watches.toList().forEach { it.close() }
        alive.close()
        rows.close()
    }

    internal companion object {
        /** The watch of this engine's own rules, next to those opened by [watch]. */
        const val RULES = "rules"

        private val COMPLETE = OwnAnswer(emptyMap(), Instant.EPOCH, Told.Complete)
    }
}

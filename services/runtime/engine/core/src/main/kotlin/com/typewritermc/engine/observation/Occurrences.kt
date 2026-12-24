package com.typewritermc.engine.observation

import com.typewritermc.engine.delivery.isDeliveryId
import com.typewritermc.engine.delivery.serveEach
import com.typewritermc.engine.delivery.toSession
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.session.HoldsOf
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.events.Event
import com.typewritermc.events.Origin
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.EngineObserveAddress
import com.typewritermc.protocol.transport.generated.engineObserve
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.watch.ObserveOccurrencesRequest
import skirout.editor.v1.watch.ObserveOccurrencesResponse
import skirout.editor.v1.watch.ObserveRefusal
import skirout.editor.v1.watch.ObservedOccurrence
import skirout.editor.v1.watch.Watched
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource
import skirout.kernel.v1.session_id.EngineId as WireEngineId

/** An allowed occurrence of a shared event here, before it has a form for others. */
internal class Raised(
    val occurrence: String,
    val wanted: Wanted.Events,
    val event: Event,
    val claims: Map<Session, String>,
    val origin: Origin?,
)

/**
 * Carries occurrences from the source that raised them to the engines that observe them, once each and in order per
 * observing run. The source's thread only queues. A batch whose answer is lost is sent again under the same numbers, and
 * one that never gets through is dropped and counted: an observation is about now and is not kept for later.
 */
@Suppress("LongParameterList") // Who this engine is on the wire, and what it speaks through.
internal class Occurrences(
    private val codec: ObservationCodec,
    private val messaging: StateFlow<HostedMessagingSession?>,
    private val realm: String,
    private val service: String,
    private val engine: EngineId,
    private val activation: String,
    openTelemetry: OpenTelemetry,
) {
    private val outboxes = ConcurrentHashMap<RowWriter, Outbox>()
    private val opened = Channel<Outbox>(Channel.UNLIMITED)
    private val sources = ConcurrentHashMap<String, SourceProgress>()

    /** Counts over all receivers, so numbers keep growing for a receiver this engine lost sight of for a while. */
    private val numbers = AtomicLong()
    private val dropped =
        openTelemetry
            .meterBuilder(Occurrences::class.java.name)
            .build()
            .counterBuilder("typewriter.observation.dropped")
            .setDescription("Occurrences another engine observes that did not reach it or its reader")
            .setUnit("{occurrence}")
            .build()
    private lateinit var graph: EngineGraph
    private lateinit var target: ObservationTarget
    private lateinit var hear: (Observed<Event>, Set<String>, OccurrenceId) -> Unit

    fun attach(
        graph: EngineGraph,
        target: ObservationTarget,
        hear: (Observed<Event>, Set<String>, OccurrenceId) -> Unit,
    ) {
        this.graph = graph
        this.target = target
        this.hear = hear
    }

    private class Outbox(
        val to: RowWriter,
    ) {
        val waiting = Channel<Pair<Raised, Set<String>>>(QUEUE)
    }

    /** What this engine took from one run of a source so far. */
    private class SourceProgress {
        val turn = Mutex()
        var next = 0L
    }

    fun missed() = dropped.add(1)

    /** Queues [raised] for [interest] and returns at once. */
    fun offer(
        interest: RemoteInterest,
        raised: Raised,
    ) {
        val outbox = outboxes.computeIfAbsent(interest.writer) { Outbox(it).also(opened::trySend) }
        if (outbox.waiting.trySend(raised to interest.watches).isFailure) missed()
    }

    /** Forgets the runs that are not among [engines] any more. */
    fun forget(engines: Map<String, RemoteEngine>) {
        outboxes.keys.filter { !it.isKnownIn(engines) }.forEach { outboxes.remove(it)?.waiting?.close() }
        sources.keys.filter { it !in engines }.forEach(sources::remove)
    }

    /** Sends what is queued until cancelled, each observing run on its own, so a slow one holds up no other. */
    suspend fun send(): Unit =
        coroutineScope {
            for (outbox in opened) launch { send(outbox) }
        }

    private suspend fun send(outbox: Outbox) {
        for (head in outbox.waiting) {
            val batch = mutableListOf(head)
            while (batch.size < BATCH) batch += outbox.waiting.tryReceive().getOrNull() ?: break
            val occurrences = batch.mapNotNull { (raised, watches) -> encoded(raised, watches) }
            if (occurrences.isEmpty()) continue
            val first = numbers.getAndAdd(occurrences.size.toLong())
            if (!exchange(outbox.to, first, occurrences)) dropped.add(occurrences.size.toLong())
        }
    }

    @Suppress("TooGenericExceptionCaught") // An extension's own binding encodes the event and may throw anything.
    private fun encoded(
        raised: Raised,
        watches: Set<String>,
    ): ObservedOccurrence? =
        try {
            ObservedOccurrence(
                occurrence = raised.occurrence,
                watched = (codec.watched(raised.wanted) as Watched.EventsWrapper).value,
                watches = watches.sorted(),
                claims = raised.claims.toWire(),
                origin = raised.origin?.session?.toWire(),
                event = codec.encode(raised.event),
            )
        } catch (failure: Exception) {
            missed()
            log.log(Level.WARNING, "${raised.wanted.event} is shared and has no form for other engines.", failure)
            null
        }

    /** Whether [to] took the batch that begins at [first]. */
    private suspend fun exchange(
        to: RowWriter,
        first: Long,
        occurrences: List<ObservedOccurrence>,
    ): Boolean {
        val request =
            ObserveOccurrencesRequest(
                source = WireEngineId(value = engine.value),
                sourceActivation = activation,
                activation = to.activation,
                first = first,
                occurrences = occurrences,
            )
        repeat(ATTEMPTS) {
            val session = messaging.value
            if (session != null) {
                val scope = RealmServiceRouteScope(session.organizationId, realm, service)
                val contract = scope.engineObserve(to.engine.value)
                val address = EngineObserveAddress(scope, to.engine.value)
                when (val result = session.communicator.request(contract, address, request, timeout = ANSWER_WITHIN)) {
                    is CommunicationResult.Success -> return result.value == ObserveOccurrencesResponse.TAKEN
                    is CommunicationResult.Failure -> Unit
                }
            }
            // A pause between two tries of a lost exchange.
            @Suppress("ForbiddenMethodCall/engineWaits")
            delay(RETRY)
        }
        return false
    }

    /** Takes what other engines send until cancelled. */
    suspend fun serve(): Nothing =
        messaging.serveEach(PARALLELISM) { session ->
            val scope = RealmRouteScope(session.organizationId, realm)
            communicatorRoutes {
                unary(scope.engineObserve(engine.value), PARALLELISM) { call ->
                    take(call.address.scope.serviceId, call.request)
                }
            }
        }

    /** Takes a batch the broker says [caller] sent. */
    internal suspend fun take(
        caller: String,
        batch: ObserveOccurrencesRequest,
    ): ObserveOccurrencesResponse {
        if (batch.activation != activation) return refused(ObserveRefusal.ACTIVATION_CHANGED)
        val source = RowWriter(EngineId(batch.source.value), batch.sourceActivation, caller)
        // The source heard of this engine before this engine may have heard of the source.
        val patience = Patience()
        patience.await(KnownRun(source)) ?: return refused(ObserveRefusal.UNKNOWN_SOURCE)
        val progress = sources.computeIfAbsent(source.activation) { SourceProgress() }
        progress.turn.withLock {
            batch.occurrences.forEachIndexed { index, occurrence ->
                if (batch.first + index < progress.next) return@forEachIndexed
                progress.next = batch.first + index + 1
                heard(source, occurrence, patience)
            }
        }
        return ObserveOccurrencesResponse.TAKEN
    }

    private fun refused(why: ObserveRefusal) = ObserveOccurrencesResponse.RefusedErrorWrapper(why)

    @Suppress("TooGenericExceptionCaught") // An extension's own binding decodes the event and may throw anything.
    private suspend fun heard(
        source: RowWriter,
        occurrence: ObservedOccurrence,
        patience: Patience,
    ) {
        try {
            val wanted = codec.events(occurrence.watched)
            val event = codec.event(occurrence.event)
            // The subject decides whose holds are checked, so it is the event's own and never only what the source wrote.
            require(event::class.wantedName == wanted.event && target.subjectOf(event) == wanted.subject) {
                "The event is not what it was sent as."
            }
            val claims = occurrence.claims.toSessions()
            patience.await(HeldBy(source, wanted.subject, claims)) ?: return missed()
            val origin =
                occurrence.origin?.toSession()?.takeIf {
                    it in claims ||
                        patience
                            .await(HoldsOf(it))
                            ?.elsewhere
                            ?.get(it)
                            ?.activation == source.activation
                }
            require(occurrence.occurrence.isDeliveryId() && source.activation.isDeliveryId())
            val id = OccurrenceId(OccurrenceSource.Service(source.service), source.activation, occurrence.occurrence)
            // The local counter starts over on a restart. A pane needs one opaque id across runs.
            val pick = tokenOf("${source.activation}/${id.id}")
            hear(
                Observed(pick, event, origin?.let { Origin(it, it.protagonist.principal) }, source.engine),
                occurrence.watches.toSet(),
                id,
            )
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            missed()
            log.log(Level.WARNING, "An occurrence of ${occurrence.watched.event} from ${source.engine} cannot be read.", failure)
        }
    }

    /** How long one batch may wait for this engine to learn what its source knew already, so a stale batch ends soon. */
    private inner class Patience {
        private val until = TimeSource.Monotonic.markNow() + KNOWN_WITHIN

        // This wait bounds a read of the graph, which counts no work.
        @Suppress("ForbiddenMethodCall/engineWaits")
        suspend fun <T : Any> await(key: GraphKey<T>): T? =
            withTimeoutOrNull((-until.elapsedNow()).coerceAtLeast(KNOWN_NOW)) { graph.await(key) }
    }

    private companion object {
        const val QUEUE = 256
        const val BATCH = 64
        const val ATTEMPTS = 3
        const val PARALLELISM = 32
        val ANSWER_WITHIN = 4.seconds
        val KNOWN_WITHIN = 1.seconds

        /** Enough to read what is known already. */
        val KNOWN_NOW = 20.milliseconds
        val RETRY = 200.milliseconds
        val log: Logger = Logger.getLogger(Occurrences::class.java.name)
    }
}

/** Has an answer once [writer] is a run this engine knows under that service. */
private data class KnownRun(
    val writer: RowWriter,
) : Query<EngineState, Unit> {
    context(reads: QueryReads<EngineState>)
    override fun compute() {
        if (!writer.isKnownIn(reads.read(RemoteEngines))) throw NotLoaded("The engine ${writer.engine}")
    }
}

/** Wait for the same ownership proof used for live answers. */
private data class HeldBy(
    val source: RowWriter,
    val subject: Identity,
    val claims: Map<Session, String>,
) : Query<EngineState, Unit> {
    context(reads: QueryReads<EngineState>)
    override fun compute() {
        val current = reads.read(RemoteHolds(setOf(subject)))[source]
        if (!claims.areCurrent(current)) throw NotLoaded("That the source holds $subject")
    }
}

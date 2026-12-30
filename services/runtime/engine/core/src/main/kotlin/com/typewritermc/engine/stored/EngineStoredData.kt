package com.typewritermc.engine.stored

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.workSubjects
import com.typewritermc.engine.overrides.OverrideTelling
import com.typewritermc.engine.runtime.storedIO
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.engine.values.StoredRows
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.loader.api.HostedDeploymentContext
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.work.WorkItem
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Place
import com.typewritermc.stored.Refused
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Settable
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.WaitingStarts
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteRun
import com.typewritermc.stored.owners
import com.typewritermc.stored.waitingStarts
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.isActive
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okio.ByteString.Companion.toByteString
import skirout.editor.v1.stored.PurgeKind
import skirout.editor.v1.stored.StoredKeyValue
import skirout.editor.v1.stored.StoredLifetime
import skirout.editor.v1.stored.StoredOutcome
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.stored.StoredSubmission
import skirout.editor.v1.stored.SubmittedCall
import skirout.editor.v1.type_catalog.DataValue
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.logging.Logger
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.time.Duration.Companion.seconds

/** Delivery enters the same serialized update as claims, publications and provider changes. */
private class StoredTarget(
    val graph: EngineGraph,
    val advance: (() -> Unit) -> Unit,
) {
    fun followStored(
        view: StoredView,
        queries: Set<StoredPlace>,
        install: () -> Boolean = { true },
    ) = advance { graph.followStored(view, queries, install) }
}

/**
 * Injectable stored access stays stable while each activation owns the durable file and its workers.
 *
 * The workers run in [scope], the deployment's, until the activation that owns them ended all its other work. So whoever
 * stores something in an activation is stopped before what it waits for, and never takes that stop for a failure.
 */
class EngineStoredData(
    private val context: HostedDeploymentContext,
    private val scope: CoroutineScope,
    private val holding: Holding,
    private val identities: StoredCodec,
) : Submissions,
    RuntimeRegistrar {
    /**
     * Held while a change of [graph], [published] or [queries] is told to [active], and while a new activation gets them.
     * So an activation hears each change in order, and never something older after it.
     */
    private val lock = Any()
    private val active = MutableStateFlow<StoredActivation?>(null)
    private val current = MutableStateFlow(StoredView(emptyMap(), emptyMap(), 0, false))
    val values: StateFlow<StoredView> get() = current
    private var graph: StoredTarget? = null
    private var published: PublishedValues? = null
    private val queries = linkedSetOf<StoredRows>()
    private val starts = MutableStateFlow<ServerStarts?>(null)
    private val telling = MutableStateFlow<OverrideTelling?>(null)

    internal fun ownerKey(owner: Identity) = identities.encode(owner)

    context(runtime: RuntimeScope)
    override suspend fun register() {
        check(active.value == null) { "Stored data is already active" }
        val next =
            withContext(context.host.work.storedIO()) {
                // The activation owns it before anything can cancel this, since its scope does not end the workers.
                StoredActivation(context, scope, holding, identities).also { started -> runtime.own { end(started) } }
            }
        synchronized(lock) {
            active.value = next
            graph?.let(next::attach)
            next.publish(published)
            next.demandChanged(queries.toSet(), emptySet())
        }
        runtime.coroutineScope.launch { next.values.collect { current.value = it } }
        // It ends with this activation and looks again at what waits with the next one.
        runtime.coroutineScope.launch { starts.collectLatest { it?.follow() } }
        // The next one tells everything again, as another run of this server.
        runtime.coroutineScope.launch { telling.collectLatest { it?.follow() } }
    }

    private suspend fun end(activation: StoredActivation) {
        active.compareAndSet(activation, null)
        try {
            activation.stop()
        } finally {
            pending()
        }
    }

    fun attach(
        graph: EngineGraph,
        advance: (() -> Unit) -> Unit = { it() },
    ) {
        val target = StoredTarget(graph, advance)
        synchronized(lock) {
            this.graph = target
            active.value?.attach(target)
        }
    }

    fun publish(published: PublishedValues?) {
        synchronized(lock) {
            this.published = published
            active.value?.publish(published)
        }
    }

    internal fun demandChanged(
        opened: Set<StoredRows>,
        closing: Set<StoredRows>,
    ) {
        synchronized(lock) {
            queries += opened
            queries -= closing
            active.value?.demandChanged(opened, closing)
        }
    }

    suspend fun rows(query: StoredPlace): Map<StoredPlace, DataValue> =
        (active.value ?: throw NotLoaded("The stored runtime activation")).rows(query)

    /** The row at [place] now. It waits until the realm answered for it. */
    @Suppress("UNCHECKED_CAST")
    internal suspend fun <T : Stored> read(place: Settable<T>): T? {
        val wire = identities.wire(place.place)
        return rows(wire)[wire]?.let { identities.record(it) as T }
    }

    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    internal fun confirmed(places: (PublishedValues) -> Set<Place>) = active.flatMapLatest { it?.confirmed(places) ?: emptyFlow() }

    /** The starts that belong to no server, as the realm confirmed them, once it did and after each change. */
    private val waiting: Flow<WaitingStarts> =
        confirmed { setOf(waitingStarts().place) }
            .mapNotNull { (codec, places, view) ->
                if (!view.canPredict(StoredDemand(places = places))) return@mapNotNull null
                view.values[places.single()]?.let { codec.record(it) as WaitingStarts } ?: WaitingStarts.NONE
            }.distinctUntilChanged()

    /** Takes the starts that belong to no server for this one, or null on an engine that is none, such as the panel's. */
    internal fun starts(published: (ResourceIdentity<Entry>) -> Entry?): ServerStarts? {
        if (context.identity.placement != RuntimePlacement.PRIMARY_ENGINE) return null
        return ServerStarts(holding.engine, waiting, this, context.host.work, published).also { starts.value = it }
    }

    /** Tells the realm what the overrides in [graph] do, or null on an engine that is no server, such as the panel's. */
    internal fun telling(graph: EngineGraph): OverrideTelling? {
        if (context.identity.placement != RuntimePlacement.PRIMARY_ENGINE) return null
        val lifetimes =
            values.map { it.lifetimes }.distinctUntilChanged().map { known -> { owner: Identity -> known[identities.encode(owner)] } }
        return OverrideTelling(holding.engine, graph, this, lifetimes).also { telling.value = it }
    }

    /** What the realm made of changes of variables. Reads already see what each of them wrote. */
    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    internal val outcomes: Flow<StoredOutcome> get() = active.flatMapLatest { it?.outcomes ?: emptyFlow() }

    /** A local session can be visible before the realm admits its owner. Only admission supplies a lifetime. */
    suspend fun awaitAdmission(owner: Identity) {
        values.awaitAdmission(identities.encode(owner))
    }

    /** The lifetime the realm gave [owner], and each later one. It is null until the realm admits it, and once it ended. */
    internal fun lifetimes(owner: Identity): Flow<String?> {
        val key = identities.encode(owner)
        return values.map { it.lifetimes[key] }.distinctUntilChanged()
    }

    /** Waits until the realm decided all that was stored here so far, and gives the last change this engine knows by then. */
    internal suspend fun settled(): Long = active.value?.settled() ?: values.value.seen

    /** Waits until reads see [change] of the realm. */
    internal suspend fun awaitSeen(change: Long) {
        values.first { it.seen >= change }
    }

    suspend fun purge(
        owner: Identity,
        kind: PurgeKind,
    ): Decision = active.value?.purge(owner, kind) ?: Refused("The engine is not active")

    override suspend fun submit(write: Write): Attempt = active.value?.submit(write) ?: Refused("The engine is not active")

    override suspend fun submit(write: GuardedWrite): Decision = active.value?.submit(write) ?: Refused("The engine is not active")

    private fun pending() {
        val view = current.value.copy(ready = false)
        current.value = view
        synchronized(lock) { graph }?.followStored(view, emptySet())
    }
}

/** How large this call is, and how it reaches the realm. */
private fun EncodedStoredCall.size(): String =
    kept?.let { "${it.size} bytes, which the realm keeps apart" } ?: "${payload.size} bytes in one message"

private val log: Logger = Logger.getLogger(EngineStoredData::class.java.name)

/** Owns one engine's durable submissions, committed follow and predicted view. */
private class StoredActivation(
    private val context: HostedDeploymentContext,
    parent: CoroutineScope,
    private val holding: Holding,
    private val identities: StoredCodec,
) : Submissions {
    private val job = Job(parent.coroutineContext.job)
    private val scope = CoroutineScope(parent.coroutineContext + job)
    private val io = context.host.work.storedIO()
    private val publications = MutableStateFlow<PublishedValues?>(null)
    private val submittedWork = ConcurrentHashMap<SubmissionId, WorkItem>()
    private val outbox =
        DurableOutbox(
            context.directories.state.resolve("stored-outbox"),
            capacity = 1024,
            admitted = ::admitted,
            decided = { submittedWork.remove(it)?.end() },
        )
    private val signal = Channel<Unit>(Channel.CONFLATED)
    private val lock = Any()
    private val demand = MutableStateFlow(StoredDemand())
    private val current = MutableStateFlow(StoredView(emptyMap(), emptyMap(), 0, false))
    val values: StateFlow<StoredView> get() = current
    private val lastReady = MutableStateFlow<StoredView?>(null)
    private val authoritative = MutableStateFlow(current.value)
    private var committed: StoredView
        get() = authoritative.value
        set(value) {
            authoritative.value = value
        }

    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    fun confirmed(places: (PublishedValues) -> Set<Place>): Flow<Triple<StoredCodec, Set<StoredPlace>, StoredView>> =
        publications.flatMapLatest { publication ->
            if (publication == null) return@flatMapLatest emptyFlow()
            val codec = StoredCodec(publication.catalog, publication.bindings)
            val queries = places(publication).mapTo(linkedSetOf(), codec::wire)
            if (queries.isEmpty()) return@flatMapLatest emptyFlow()
            flow {
                val hold = RetainedDemand(StoredDemand(places = queries))
                try {
                    authoritative.collect { emit(Triple(codec, queries, it)) }
                } finally {
                    hold.close()
                }
            }
        }

    /** Outcomes of [committed] that wait until reads see it. */
    private val told = mutableListOf<StoredOutcome>()
    private val mutableOutcomes =
        MutableSharedFlow<StoredOutcome>(extraBufferCapacity = 1_024, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    val outcomes: Flow<StoredOutcome> = mutableOutcomes

    private var graph: StoredTarget? = null
    private val graphQueries = linkedSetOf<StoredPlace>()
    private val retained = mutableMapOf<RetainedDemand, StoredDemand>()
    private val closed = AtomicBoolean()
    private val visible = MutableStateFlow(0L)
    private val sending =
        EngineSubmissions(
            scope,
            outbox,
            object : StoredCallCodec {
                override suspend fun encode(write: Write) = capture(false) { it.encode(write) }

                override suspend fun encode(write: GuardedWrite) = capture(true) { it.encode(write) }
            },
            StoredCommitTransport { id, payload ->
                val session =
                    context.host.messaging
                        .filterNotNull()
                        .first()
                val subjects = submittedWork[id]?.subjects?.let(::WorkSubjects) ?: EmptyCoroutineContext
                withContext(subjects) { transport(session).commit(id, payload) }
            },
            changed = ::changed,
            awaitVisible = { id -> visible.first { it >= id.sequence } },
            io = io,
        )
    private val claims = holding.observeClaims(::changed)
    private val following =
        scope.launch {
            context.host.messaging.collectLatest { session ->
                if (session == null) {
                    synchronized(lock) { committed = committed.copy(ready = false) }
                    changed()
                    return@collectLatest
                }
                while (currentCoroutineContext().isActive) {
                    try {
                        transport(session)
                            .follow(outbox.engineEpoch, demand)
                            .collect { update ->
                                withContext(io) {
                                    synchronized(lock) {
                                        outbox.cover(update.view.through)
                                        committed = update.view
                                        told += update.outcomes
                                    }
                                }
                                changed()
                            }
                        break
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (_: StoredUnavailable) {
                        synchronized(lock) { committed = committed.copy(ready = false) }
                        changed()
                        @Suppress("ForbiddenMethodCall/engineWaits")
                        delay(1.seconds)
                    }
                }
            }
        }
    private val rebuilding =
        scope.launch(io) {
            for (ignored in signal) rebuild()
        }

    init {
        changed()
    }

    fun attach(graph: StoredTarget) {
        synchronized(lock) { this.graph = graph }
        changed()
    }

    fun publish(published: PublishedValues?) {
        publications.value = published
        changed()
    }

    internal fun demandChanged(
        opened: Set<StoredRows>,
        closing: Set<StoredRows>,
    ) {
        synchronized(lock) {
            graphQueries += opened.map { it.query }
            graphQueries -= closing.map { it.query }.toSet()
        }
        changed()
    }

    private fun changed() {
        signal.trySend(Unit)
    }

    override suspend fun submit(write: Write): Attempt =
        counted("stored submit") {
            try {
                sending.submit(write)
            } catch (refused: CaptureRefused) {
                Refused(refused.message.orEmpty())
            }
        }

    override suspend fun submit(write: GuardedWrite): Decision =
        counted("stored submit") {
            try {
                sending.submit(write)
            } catch (refused: CaptureRefused) {
                Refused(refused.message.orEmpty())
            }
        }

    /** As [EngineStoredData.settled]. What is admitted after this began is not waited for. */
    suspend fun settled(): Long {
        val admitted = outbox.admittedThrough
        return authoritative.first { it.through >= admitted }.seen
    }

    private fun transport(session: HostedMessagingSession) =
        NatsStoredTransport(
            session.communicator,
            RealmServiceRouteScope(session.organizationId, context.identity.realmId, context.identity.serviceId),
            holding.engine.id.value,
        )

    private suspend fun <T> counted(
        name: String,
        run: suspend () -> T,
    ): T {
        val item = context.host.work.begin(name, currentCoroutineContext()[WorkSubjects]?.subjects)
        return try {
            run()
        } finally {
            item.end()
        }
    }

    /** Keeps a cold read demanded only while it waits. Its graph observer owns continued demand after completion. */
    suspend fun rows(query: StoredPlace): Map<StoredPlace, DataValue> =
        counted("stored read") {
            val retained = RetainedDemand(StoredDemand(places = setOf(query)))
            try {
                current
                    .first {
                        it.ready && it.demand.places.any { covered -> covers(covered, query) } &&
                            it.pending.none { pending -> reaches(query, pending) || reaches(pending, query) }
                    }.values
                    .found(query)
            } finally {
                retained.close()
            }
        }

    suspend fun purge(
        owner: Identity,
        kind: PurgeKind,
    ): Decision =
        counted("stored purge") {
            val key = identities.encode(owner)
            RetainedDemand(StoredDemand(owners = setOf(key))).use {
                val view = current.first { it.ready && key in it.demand.owners }
                val token = view.lifetimes[key] ?: return@counted Refused("The owner no longer exists")
                val previous = StoredLifetime(owner = key, token = token)
                val session =
                    context.host.messaging
                        .filterNotNull()
                        .first()
                val transport =
                    transport(session)
                val decision = transport.purge(previous, kind)
                if (decision == Committed) current.first { it.observedPurge(previous, kind) }
                decision
            }
        }

    /**
     * A call that can be refused waits for the realm, also when only a branch it did not take could refuse it, and so does
     * one whose maker needs what its changes keep.
     */
    private suspend fun capture(
        requires: Boolean,
        call: (StoredCodec) -> DataValue,
    ): EncodedStoredCall {
        val publication = publicationFor(requires, call)
        val codec = publication?.let { StoredCodec(it.catalog, it.bindings) } ?: identities
        val encoded = call(codec)
        val inputs = codec.inputs(encoded)
        val guarded = requires || inputs.changes.any { it.keeps.isNotEmpty() } || publication?.execution?.canRefuse(inputs) == true
        val inputOwners = codec.identities(encoded)
        // Its id stays with the write. Its time only finds which rows the write reads; each prediction runs at the time
        // the outbox admits it.
        val run = WriteRun.first()
        val held = RetainedDemand(StoredDemand())
        var transferred = false
        try {
            val queries = linkedSetOf<StoredPlace>()
            var view = if (guarded) current.first { it.ready } else lastReady.filterNotNull().first()
            while (true) {
                val probed = codec.probe(encoded, view, run, publication) { queries += it }
                // What this server says of itself replaces what it said before unread, so the realm need not send that here.
                val reports = probed.changes.filterValues { it is ServerReport }.keys
                val read = queries - reports.mapTo(hashSetOf(), codec::wire)
                val wanted = StoredDemand(read, inputOwners + queries.flatMapTo(linkedSetOf()) { it.owners })
                held.update(wanted)
                if (view.canPredict(wanted)) {
                    val result = codec.capture(encoded, view, guarded, run, publication).copy(retained = held)
                    result.kept?.let { context.host.sharedArtifacts.keep(it) }
                    if (reports.isNotEmpty()) log.info("A report takes ${result.size()}.")
                    transferred = true
                    return result
                }
                view = awaitInputs(wanted)
            }
        } finally {
            if (!transferred) held.close()
        }
    }

    /**
     * The publication [call] is made in. A guarded call that names no published content, such as a server report, does
     * not wait for the first one. An unguarded call does, because only a publication shows what it predicts.
     */
    private suspend fun publicationFor(
        guarded: Boolean,
        call: (StoredCodec) -> DataValue,
    ): PublishedValues? {
        publications.value?.let { return it }
        if (guarded && !identities.namesPublished(call(identities))) return null
        return publications.filterNotNull().first()
    }

    private suspend fun awaitInputs(wanted: StoredDemand): StoredView =
        current.first { view ->
            if (!view.ready || !view.demand.owners.containsAll(wanted.owners)) return@first false
            val missing = wanted.owners - view.lifetimes.keys
            if (missing.isNotEmpty() && !knownHeld(identities).containsAll(missing)) {
                throw CaptureRefused("A stored owner no longer exists")
            }
            view.canPredict(wanted)
        }

    private fun wanted(
        places: Set<StoredPlace>,
        pending: List<QueuedSubmission>,
    ): StoredDemand {
        val owners =
            pending.flatMapTo(linkedSetOf()) { entry ->
                StoredSubmission.serializer
                    .fromBytes(entry.payload.toByteString())
                    .lifetimes
                    .map { it.owner }
            }
        return synchronized(lock) {
            val allPlaces = graphQueries + places + retained.values.flatMap { it.places }
            val allOwners = owners + retained.values.flatMap { it.owners } + allPlaces.flatMap { it.owners } + knownHeld(identities)
            StoredDemand(allPlaces, allOwners)
        }
    }

    private fun rebuild() {
        val publication = publications.value
        val codec = publication?.let { StoredCodec(it.catalog, it.bindings) }
        val (base, pending, sequence) =
            synchronized(lock) {
                synchronized(outbox) { Triple(committed, outbox.predictions(), outbox.admittedThrough) }
            }
        val places = linkedSetOf<StoredPlace>()
        val unresolved = base.pending.toMutableSet()
        val predicted =
            if (codec == null) {
                identities.predictedUnpublished(base, pending, unresolved) { places += it }
            } else {
                codec.predicted(base, pending, publication, unresolved) { places += it }
            }
        val wanted = wanted(places, pending)
        demand.value = wanted
        // Demand can grow while an installed stream still covers every previously warm read.
        val view = base.copy(values = predicted, pending = unresolved)
        var accepted: List<StoredOutcome>? = null
        val install = {
            synchronized(lock) {
                if (committed !== base || publications.value !== publication || outbox.predictions() != pending) {
                    changed()
                    false
                } else {
                    accepted = told.toList().also { told.clear() }
                    true
                }
            }
        }
        val target = synchronized(lock) { graph }
        if (target == null) {
            if (!install()) return
        } else {
            target.followStored(view, view.demand.places, install)
        }
        accepted?.let { outcomes ->
            current.value = view
            if (view.ready) lastReady.value = view
            visible.value = sequence
            outcomes.forEach(mutableOutcomes::tryEmit)
        }
    }

    private fun admitted(entry: QueuedSubmission) {
        submittedWork.computeIfAbsent(entry.id) {
            val publication = publications.value
            val codec = publication?.let { StoredCodec(it.catalog, it.bindings) }
            val call = StoredSubmission.serializer.fromBytes(entry.payload.toByteString())
            val subjects =
                when {
                    // Only a report of this server is kept apart, and that is for no player.
                    call.call is SubmittedCall.KeptWrapper -> {
                        emptySet()
                    }

                    codec == null -> {
                        null
                    }

                    else -> {
                        val identities = call.lifetimes.map { codec.identity(it.owner).workSubjects }
                        if (identities.isEmpty() || identities.any { it == null }) {
                            null
                        } else {
                            identities.flatMapTo(linkedSetOf()) { it.orEmpty() }
                        }
                    }
                }
            context.host.work.begin("stored submission ${entry.id.sequence}", subjects)
        }
    }

    private fun knownHeld(codec: StoredCodec): Set<DataValue> {
        val identities = holding.claims.keys.flatMapTo(linkedSetOf<Identity>()) { listOf(it, it.protagonist) }
        identities += holding.engine
        return identities.mapTo(linkedSetOf(), codec::encode)
    }

    private inner class RetainedDemand(
        initial: StoredDemand,
    ) : AutoCloseable {
        private var done = false

        init {
            update(initial)
        }

        fun update(wanted: StoredDemand) {
            synchronized(lock) { if (!done) retained[this] = wanted }
            changed()
        }

        override fun close() {
            synchronized(lock) {
                if (done) return
                done = true
                retained.remove(this)
            }
            changed()
        }
    }

    suspend fun stop() =
        withContext(NonCancellable) {
            if (!closed.compareAndSet(false, true)) return@withContext
            var failure: Throwable? = null

            suspend fun cleanup(run: suspend () -> Unit) {
                runCatching { run() }.exceptionOrNull()?.let { problem ->
                    val original = failure
                    if (original == null) {
                        failure = problem
                    } else if (original !== problem) {
                        original.addSuppressed(problem)
                    }
                }
            }
            cleanup { claims.close() }
            cleanup { job.cancelAndJoin() }
            cleanup { sending.stop() }
            signal.close()
            cleanup { withContext(io) { outbox.close() } }
            submittedWork.values.forEach(WorkItem::end)
            submittedWork.clear()
            failure?.let { throw it }
        }
}

internal class CaptureRefused(
    message: String,
) : Exception(message)

/** Whether [query] asks for every row [other] asks for. */
internal fun covers(
    query: StoredPlace,
    other: StoredPlace,
): Boolean = reaches(query, other) && (query.holding == null || query.holding == other.holding)

/** The rows among these that [query] asks for. */
internal fun Map<StoredPlace, DataValue>.found(query: StoredPlace): Map<StoredPlace, DataValue> =
    filter { (row, value) -> reaches(query, row) && (query.holding == null || query.holding == value) }

/** Whether [query] can ask for [row], which depends on what that holds when the query says a value. */
internal fun reaches(
    query: StoredPlace,
    row: StoredPlace,
): Boolean =
    query.declaration == row.declaration && row.path.segments.take(query.path.segments.size) == query.path.segments &&
        query.keys.all { expected ->
            val value = expected.value
            if (expected in row.keys) return@all true
            value is StoredKeyValue.OneWrapper &&
                row.keys.any { key ->
                    val group = key.value
                    key.role == expected.role && group is StoredKeyValue.GroupWrapper && value.value in group.value
                }
        }

internal fun StoredView.observedPurge(
    previous: StoredLifetime,
    kind: PurgeKind,
): Boolean {
    if (!ready || previous.owner !in demand.owners) return false
    val token = lifetimes[previous.owner]
    return when (kind) {
        is PurgeKind.ResetWrapper, PurgeKind.WIPE -> token != null && token != previous.token
        PurgeKind.FORGET -> token == null
        else -> error("Unknown purge kind")
    }
}

/** Only a coherent snapshot can supply absent rows and lifetime tokens during a disconnect. */
internal fun StoredView.canPredict(wanted: StoredDemand): Boolean =
    ready && lifetimes.keys.containsAll(wanted.owners) &&
        wanted.places.all { query ->
            demand.places.any { covers(it, query) } && pending.none { reaches(query, it) || reaches(it, query) }
        }

internal suspend fun Flow<StoredView>.awaitAdmission(owner: DataValue): StoredView =
    first { it.ready && owner in it.demand.owners && owner in it.lifetimes }

package com.typewritermc.engine.stored

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.workSubjects
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.engine.values.StoredRows
import com.typewritermc.identity.Identity
import com.typewritermc.loader.api.HostedDeploymentContext
import com.typewritermc.loader.api.work.countedIn
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.loader.api.work.WorkItem
import java.util.concurrent.ConcurrentHashMap
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Refused
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.Write
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import okio.ByteString.Companion.toByteString
import com.typewritermc.stored.Committed
import skirout.editor.v1.stored.StoredLifetime
import skirout.editor.v1.stored.PurgeKind
import skirout.editor.v1.stored.StoredOwner
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.stored.StoredSubmission
import skirout.editor.v1.type_catalog.DataValue
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.time.Duration.Companion.seconds

/** Delivery enters the same serialized update as claims, publications and provider changes. */
private class StoredTarget(
    val graph: EngineGraph,
    val advance: (() -> Unit) -> Unit,
) {
    fun followStored(view: StoredView, queries: Set<StoredPlace>, install: () -> Boolean = { true }) =
        advance { graph.followStored(view, queries, install) }
}

/** Injectable stored access stays stable while each activation owns the durable file and its workers. */
class EngineStoredData(
    private val context: HostedDeploymentContext,
    private val holding: Holding,
) : Submissions, RuntimeRegistrar, AutoCloseable {
    private val lock = Any()
    private val active = MutableStateFlow<StoredActivation?>(null)
    private val current = MutableStateFlow(StoredView(emptyMap(), emptyMap(), 0, false))
    val values: StateFlow<StoredView> get() = current
    private var graph: StoredTarget? = null
    private var published: PublishedValues? = null
    private val queries = linkedSetOf<StoredRows>()

    context(runtime: RuntimeScope)
    override suspend fun register() {
        check(active.value == null) { "Stored data is already active" }
        val next = withContext(Dispatchers.IO) { StoredActivation(context, runtime.coroutineScope, holding) }
        try {
            runtime.own {
                active.compareAndSet(next, null)
                try { next.stop() } finally { pending() }
            }
            val attached = synchronized(lock) {
                active.value = next
                Triple(graph, published, queries.toSet())
            }
            attached.first?.let(next::attach)
            next.publish(attached.second)
            next.demandChanged(attached.third, emptySet())
            runtime.coroutineScope.launch { next.values.collect { current.value = it } }
        } catch (failure: Throwable) {
            active.compareAndSet(next, null)
            try { next.stop() } catch (cleanup: Throwable) { if (cleanup !== failure) failure.addSuppressed(cleanup) }
            throw failure
        }
    }

    fun attach(graph: EngineGraph, advance: (() -> Unit) -> Unit = { it() }) {
        val target = StoredTarget(graph, advance)
        synchronized(lock) { this.graph = target }
        active.value?.attach(target)
    }

    fun publish(published: PublishedValues?) {
        synchronized(lock) { this.published = published }
        active.value?.publish(published)
    }

    internal fun demandChanged(opened: Set<StoredRows>, closing: Set<StoredRows>) {
        synchronized(lock) { queries += opened; queries -= closing }
        active.value?.demandChanged(opened, closing)
    }

    suspend fun rows(query: StoredPlace): Map<StoredPlace, DataValue> =
        (active.value ?: throw NotLoaded("The stored runtime activation")).rows(query)

    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    internal fun confirmed(place: com.typewritermc.stored.Place) =
        active.flatMapLatest { it?.confirmed(place) ?: emptyFlow() }

    suspend fun purge(owner: Identity, kind: PurgeKind = PurgeKind.RESET): Decision =
        active.value?.purge(owner, kind) ?: Refused("The engine is not active")

    override suspend fun submit(write: Write): Attempt = active.value?.submit(write) ?: Refused("The engine is not active")
    override suspend fun submit(write: GuardedWrite): Decision = active.value?.submit(write) ?: Refused("The engine is not active")

    private fun pending() {
        val view = current.value.copy(ready = false)
        current.value = view
        synchronized(lock) { graph }?.followStored(view, emptySet())
    }

    override fun close() {
        val previous = synchronized(lock) { active.value.also { active.value = null } }
        try { runBlocking(Dispatchers.IO) { previous?.stop() } } finally { pending() }
    }
}

/** Owns one engine's durable submissions, committed follow and predicted view. */
private class StoredActivation(
    private val context: HostedDeploymentContext,
    parent: CoroutineScope,
    private val holding: Holding,
) : Submissions,
    AutoCloseable {
    private val job = Job(parent.coroutineContext.job)
    private val scope = CoroutineScope(parent.coroutineContext + job)
    private val io = Dispatchers.IO.countedIn(context.host.work, "stored IO")
    private val publications = MutableStateFlow<PublishedValues?>(null)
    private val submittedWork = ConcurrentHashMap<SubmissionId, WorkItem>()
    private val outbox = DurableOutbox(
        context.directories.state.resolve("stored-outbox"), capacity = 1024,
        admitted = ::admitted,
        decided = { submittedWork.remove(it)?.end() },
    )
    private val signal = Channel<Unit>(Channel.CONFLATED)
    private val lock = Any()
    private val demand = MutableStateFlow(StoredDemand())
    private val current = MutableStateFlow(StoredView(emptyMap(), emptyMap(), 0, false))
    val values: StateFlow<StoredView> get() = current
    private val authoritative = MutableStateFlow(current.value)
    private var committed: StoredView
        get() = authoritative.value
        set(value) { authoritative.value = value }

    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    fun confirmed(place: com.typewritermc.stored.Place): Flow<Triple<StoredCodec, StoredPlace, StoredView>> =
        publications.flatMapLatest { publication ->
            if (publication == null) return@flatMapLatest emptyFlow()
            val codec = StoredCodec(publication.catalog, publication.bindings)
            val query = codec.wire(place)
            flow {
                val hold = RetainedDemand(StoredDemand(places = setOf(query)))
                try {
                    authoritative.collect { emit(Triple(codec, query, it)) }
                } finally {
                    hold.close()
                }
            }
        }

    private var graph: StoredTarget? = null
    private val graphQueries = linkedSetOf<StoredPlace>()
    private val retained = mutableMapOf<RetainedDemand, StoredDemand>()
    private val closed = AtomicBoolean()
    private val sending =
        EngineSubmissions(
            scope,
            outbox,
            object : StoredCallCodec {
                override suspend fun encode(write: Write) = capture((write as? Changes)?.guarded == true) { it.encode(write) }

                override suspend fun encode(write: GuardedWrite) = capture(true) { it.encode(write) }
            },
            StoredCommitTransport { id, payload ->
                val session =
                    context.host.messaging
                        .filterNotNull()
                        .first()
                NatsStoredTransport(
                    session.communicator,
                    RealmRouteScope(session.organizationId, context.identity.realmId),
                    holding.engine.id.value,
                ).commit(id, payload)
            },
            changed = ::changed,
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
                        NatsStoredTransport(
                            session.communicator,
                            RealmRouteScope(session.organizationId, context.identity.realmId),
                            holding.engine.id.value,
                        ).follow(outbox.engineEpoch, demand)
                            .collect { view ->
                                withContext(io) {
                                    synchronized(lock) {
                                        outbox.cover(view.through)
                                        committed = view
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

    override suspend fun submit(write: Write): Attempt = counted("stored submit") {
        try { sending.submit(write) } catch (refused: CaptureRefused) { Refused(refused.message.orEmpty()) }
    }

    override suspend fun submit(write: GuardedWrite): Decision = counted("stored submit") {
        try { sending.submit(write) } catch (refused: CaptureRefused) { Refused(refused.message.orEmpty()) }
    }

    private suspend fun <T> counted(name: String, run: suspend () -> T): T {
        val item = context.host.work.begin(name, currentCoroutineContext()[WorkSubjects]?.subjects)
        return try { run() } finally { item.end() }
    }

    /** Keeps a cold read demanded only while it waits. Its graph observer owns continued demand after completion. */
    suspend fun rows(query: StoredPlace): Map<StoredPlace, DataValue> = counted("stored read") {
        val retained = RetainedDemand(StoredDemand(places = setOf(query)))
        try {
            current
                .first { it.ready && it.demand.places.any { covered -> covers(covered, query) } &&
                        it.pending.none { pending -> covers(query, pending) || covers(pending, query) } }
                .values
                .filterKeys { covers(query, it) }
        } finally {
            retained.close()
        }
    }

    suspend fun purge(owner: Identity, kind: PurgeKind): Decision = counted("stored purge") {
        val publication = publications.filterNotNull().first()
        val key = StoredCodec(publication.catalog, publication.bindings).encode(owner)
        RetainedDemand(StoredDemand(owners = setOf(key))).use {
            val view = current.first { it.ready && key in it.demand.owners }
            val token = view.lifetimes[key] ?: return@counted Refused("The owner no longer exists")
            val previous = StoredLifetime(owner = key, token = token)
            val session = context.host.messaging.filterNotNull().first()
            val transport = NatsStoredTransport(
                session.communicator,
                RealmRouteScope(session.organizationId, context.identity.realmId),
                holding.engine.id.value,
            )
            val decision = transport.purge(previous, kind)
            if (decision == Committed) current.first { it.observedPurge(previous, kind) }
            decision
        }
    }

    private suspend fun capture(
        guarded: Boolean,
        call: (StoredCodec) -> DataValue,
    ): EncodedStoredCall {
        val publication = publications.filterNotNull().first()
        val codec = StoredCodec(publication.catalog, publication.bindings)
        val encoded = call(codec)
        val held = RetainedDemand(StoredDemand())
        try {
            val queries = linkedSetOf<StoredPlace>()
            while (true) {
                val view = current.first { it.ready }
                codec.probe(encoded, view, publication) { queries += it }
                val owners = queries.flatMapTo(linkedSetOf(), ::owners)
                val wanted = StoredDemand(queries.toSet(), owners)
                held.update(wanted)
                val covered =
                    view.demand.places.let { loaded -> queries.all { query -> loaded.any { covers(it, query) } } } &&
                        view.demand.owners.containsAll(owners)
                if (!covered) {
                    current.first { it.ready && it.demand.places.containsAll(queries) && it.demand.owners.containsAll(owners) }
                    continue
                }
                if (queries.any { query -> view.pending.any { covers(query, it) || covers(it, query) } }) {
                    current.first { next ->
                        next.ready && queries.none { query -> next.pending.any { covers(query, it) || covers(it, query) } }
                    }
                    continue
                }
                val missing = owners.filter { it !in view.lifetimes }
                if (missing.isNotEmpty()) {
                    val eligible = knownHeld(codec)
                    if (missing.any { it !in eligible }) throw CaptureRefused("A stored owner no longer exists")
                    current.first { it.ready && missing.all(it.lifetimes::containsKey) }
                    continue
                }
                return codec.capture(encoded, view, guarded, publication).copy(retained = held)
            }
        } catch (failure: Throwable) {
            held.close()
            throw failure
        }
    }

    private fun rebuild() {
        val publication = publications.value
        val codec = publication?.let { StoredCodec(it.catalog, it.bindings) }
        val (base, pending) = synchronized(lock) { committed to outbox.predictions() }
        val places = linkedSetOf<StoredPlace>()
        val owners = linkedSetOf<DataValue>()
        if (codec != null) {
            pending.forEach { entry ->
                val call = StoredSubmission.serializer.fromBytes(entry.payload.toByteString())
                owners += call.lifetimes.map { it.owner }
            }
        }
        val unresolved = base.pending.toMutableSet()
        val predicted = if (codec == null) base.values else codec.predicted(base, pending, publication, unresolved) { places += it }
        val wanted =
            synchronized(lock) {
                val allPlaces = graphQueries + places + retained.values.flatMap { it.places }
                val allOwners =
                    owners + retained.values.flatMap { it.owners } +
                        allPlaces.flatMap(::owners) + (codec?.let(::knownHeld).orEmpty())
                StoredDemand(allPlaces, allOwners)
            }
        demand.value = wanted
        val ready = base.ready && base.demand == wanted
        val view = base.copy(values = predicted, ready = ready, demand = wanted, pending = unresolved)
        var accepted = false
        val install = {
            synchronized(lock) {
                if (committed !== base || publications.value !== publication || outbox.predictions() != pending) {
                    changed()
                    false
                } else {
                    accepted = true
                    true
                }
            }
        }
        val target = synchronized(lock) { graph }
        if (target == null) {
            if (!install()) return
        } else target.followStored(view, wanted.places, install)
        if (accepted) current.value = view
    }

    private fun admitted(entry: QueuedSubmission) {
        submittedWork.computeIfAbsent(entry.id) {
            val publication = publications.value
            val codec = publication?.let { StoredCodec(it.catalog, it.bindings) }
            val subjects = if (codec == null) null else {
                val call = StoredSubmission.serializer.fromBytes(entry.payload.toByteString())
                val identities = call.lifetimes.map { codec.identity(it.owner).workSubjects }
                if (identities.isEmpty() || identities.any { it == null }) null
                else identities.flatMapTo(linkedSetOf()) { it.orEmpty() }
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

    suspend fun stop() = withContext(NonCancellable) {
        if (!closed.compareAndSet(false, true)) return@withContext
        var failure: Throwable? = null
        suspend fun cleanup(run: suspend () -> Unit) {
            try { run() } catch (problem: Throwable) {
                val original = failure
                if (original == null) failure = problem else if (original !== problem) original.addSuppressed(problem)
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

    override fun close() { runBlocking(io) { stop() } }
}

private class CaptureRefused(
    message: String,
) : Exception(message)

internal fun covers(
    query: StoredPlace,
    row: StoredPlace,
): Boolean =
    query.declaration == row.declaration && query.keys.all { it in row.keys } &&
        row.path.segments.take(query.path.segments.size) == query.path.segments

private fun owners(place: StoredPlace): List<DataValue> =
    place.keys.flatMap { key ->
        when (val owner = key.owner) {
            is StoredOwner.OneWrapper -> listOf(owner.value)
            is StoredOwner.GroupWrapper -> owner.value
            is StoredOwner.Unknown -> error("Unknown stored owner")
        }
    }

internal fun StoredView.observedPurge(previous: StoredLifetime, kind: PurgeKind): Boolean {
    if (!ready || previous.owner !in demand.owners) return false
    val token = lifetimes[previous.owner]
    return when (kind) {
        PurgeKind.RESET -> token != null && token != previous.token
        PurgeKind.FORGET -> token == null
        else -> error("Unknown purge kind")
    }
}

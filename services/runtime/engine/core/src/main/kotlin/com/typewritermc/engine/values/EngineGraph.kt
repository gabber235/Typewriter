package com.typewritermc.engine.values

import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.live.LiveProducers
import com.typewritermc.engine.live.LiveRow
import com.typewritermc.engine.live.LiveSample
import com.typewritermc.engine.session.FollowedRows
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.events.ResourceReader
import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.eval.NoAnswerYet
import com.typewritermc.formula.graph.DemandListener
import com.typewritermc.formula.graph.GraphDemand
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.StaleRevision
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.values.valueChanges
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.live.LiveKey
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withContext
import kotlinx.coroutines.yield
import skirout.editor.v1.stored.StoredPlace
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.time.Duration
import kotlin.time.TimeSource

/**
 * The one tracked graph of an engine deployment over what it runs: the applied publication's values and the sessions it
 * holds ([EngineState]). The engine's own queries read it stored, handlers read it inline through [reader], and its
 * observers' demand reaches [listener], an input closing only once it stayed undemanded for [grace]. It forgets results
 * nothing demands, so it grows with demand, not with everyone who ever played.
 *
 * A publication is one advance over what changed: the rows of each record that differ, so a reader reruns only when a
 * value it read differs. A change of what the engine claims is one advance of the held sessions, and the followed
 * sessions of a protagonist are one advance each time its follow reports a change.
 */
class EngineGraph(
    engine: Engine,
    claims: Map<Session, SessionClaim>,
    grace: Duration,
    listener: DemandListener = DemandListener { _, _ -> },
    time: TimeSource.WithComparableMarks = TimeSource.Monotonic,
    producers: LiveProducers = LiveProducers.NONE,
) {
    @Volatile
    var state: EngineState = EngineState(engine, EngineContent.EMPTY, claims, producers = producers)
        private set

    /** The live values something reads, and those let go since the last advance, whose rows go with the next one. */
    private val openRows = ConcurrentHashMap.newKeySet<LiveKey<*>>()
    private val closedRows = ConcurrentHashMap.newKeySet<LiveKey<*>>()

    /**
     * Asked when a run needs a value that has no answer: gives what this thread can find out at once, and tells whether
     * the graph changed. The thread that owns the players would otherwise wait for the end of its own tick.
     */
    @Volatile
    internal var supply: () -> Boolean = { false }

    private val waiters = mutableMapOf<GraphKey<*>, MutableSet<CompletableDeferred<Unit>>>()
    private val notifications = linkedSetOf<CompletableDeferred<Unit>>()
    private val graph = TrackedGraph(state, demand = GraphDemand(grace, following(listener), forgets = true, time = time))

    /** The entry reader of handlers: values inline, keeping nothing; each formula's check kept. */
    val reader: ResourceReader = readerIn(EmptyCoroutineContext)

    /** The [reader] for what is held to [pin], wherever the handler reads from. */
    internal fun pinned(pin: PublicationPin): ResourceReader = readerIn(pin)

    private fun readerIn(context: CoroutineContext): ResourceReader =
        EntryValueReader(
            object : EntryReads {
                override suspend fun <T> run(block: (QueryReads<EngineState>, QueryReads<EngineState>) -> T): T =
                    withContext(context) { awaitRead { reads -> block(reads, reads) } }
            },
        )

    /** The graph's current revision. */
    val revision: Long get() = graph.revision

    /** Makes [content] the applied publication, in one advance over the inputs it changed. */
    fun publish(content: EngineContent) =
        mutate {
            val before = state
            val next = before.copy(content = content)
            val changed = LinkedHashSet<InputKey<EngineState, *>>()
            changed += AppliedContent
            changed += ContentTypes
            val earlier = before.records
            val later = next.records
            (earlier.keys + later.keys).forEach { resource ->
                val was = earlier[resource]
                val now = later[resource]
                if (was != now) {
                    changed += PublishedRecord(resource)
                    changed += valueChanges(resource, was, now)
                }
            }
            val previousOwners =
                before.content.values
                    ?.owners
                    .orEmpty()
            val owners = content.values?.owners.orEmpty()
            (previousOwners.keys + owners.keys).forEach { resource ->
                if (previousOwners[resource] != owners[resource]) changed += PublishedOwner(resource)
            }
            val exportsBefore =
                before.content.values
                    ?.exports
                    .orEmpty()
            val exportsAfter = content.values?.exports.orEmpty()
            (exportsBefore.keys + exportsAfter.keys).forEach { resource ->
                if (exportsBefore[resource] != exportsAfter[resource] ||
                    (
                        resource in
                            before.content.values
                                ?.variables
                                .orEmpty()
                    ) != (resource in content.values?.variables.orEmpty())
                ) {
                    changed += PublishedExport(resource)
                }
            }
            advance(next, changed)
        }

    /** Makes [claims] the sessions the engine claims; unchanged claims start no revision. */
    fun hold(claims: Map<Session, SessionClaim>) =
        mutate {
            if (claims == state.claims) return@mutate
            val arrivals = state.arrivals.after(state.claims, claims, revision + 1)
            val moved = state.arrivals.changed(arrivals)
            // Whoever comes back is a new connection, so nothing said of them before they left still holds.
            val gone = state.live.keys.filterTo(linkedSetOf()) { key -> key.identities.values.any { it in moved } }
            val changed = linkedSetOf<InputKey<EngineState, *>>(HeldSubjects, HeldClaims)
            moved.mapTo(changed) { Arrival(it) }
            gone.mapTo(changed) { LiveRow(it) }
            advance(state.copy(claims = claims, arrivals = arrivals, live = state.live - gone), changed)
        }

    /**
     * Puts what writers said of [samples] in one advance. A sample of a value nothing reads any more, or of someone who
     * left or came back since it was taken, is dropped.
     */
    internal fun writeLive(samples: Map<LiveKey<*>, LiveSample>) =
        mutate {
            val changed =
                samples.filter { (key, sample) ->
                    val current = state.arrivals.holds(key) && state.arrivals.of(key.identities.values) == sample.arrivals
                    current && key in openRows && state.live[key] != sample.answer
                }
            if (changed.isEmpty()) return@mutate
            advance(
                state.copy(live = state.live + changed.mapValues { it.value.answer }),
                changed.keys.mapTo(linkedSetOf()) { LiveRow(it) },
            )
        }

    /** Follows which live values are read before telling [listener]. */
    private fun following(listener: DemandListener) =
        DemandListener { opened, closed ->
            closed.filterIsInstance<LiveRow<*>>().forEach {
                openRows -= it.key
                closedRows += it.key
            }
            opened.filterIsInstance<LiveRow<*>>().forEach { openRows += it.key }
            listener.changed(opened, closed)
        }

    /**
     * Sets the followed sessions of each protagonist of [rows] in one advance: its rows once its follow caught up, or
     * null once it is no longer followed, so it has no answer again.
     */
    fun follow(rows: Map<Protagonist, FollowedRows?>) =
        mutate {
            if (rows.isEmpty()) return@mutate
            val followed = LinkedHashMap(state.followed)
            rows.forEach { (protagonist, sessions) ->
                if (sessions ==
                    null
                ) {
                    followed.remove(protagonist)
                } else {
                    followed[protagonist] = sessions
                }
            }
            advance(state.copy(followed = followed), rows.keys.mapTo(linkedSetOf()) { FollowedSessions(it) })
        }

    /** Installs committed and predicted facts. Equal query answers keep their consumers quiet. */
    internal fun followStored(
        view: StoredView,
        queries: Set<StoredPlace>,
        accept: () -> Boolean = { true },
    ) = mutate {
        if (!accept()) return@mutate
        val before = state
        val next = before.copy(stored = view, storedQueries = queries)
        val changed =
            (before.storedQueries + queries).map(::StoredRows).filterTo(linkedSetOf()) { key ->
                key.answer(before) != key.answer(next)
            }
        if (next != before) advance(next, changed)
    }

    /** Rechecks only source projections which observed these providers. */
    fun providersChanged(ids: Set<String>) =
        mutate {
            if (ids.isEmpty()) return@mutate
            val versions = state.providerVersions.toMutableMap()
            ids.forEach { versions[it] = Math.incrementExact(versions[it] ?: 0L) }
            advance(state.copy(providerVersions = versions), ids.mapTo(linkedSetOf(), ::ProviderVersion))
        }

    private fun advance(
        next: EngineState,
        changed: Set<InputKey<EngineState, *>>,
    ) {
        step(next, changed)
        // An advance is where a value nobody reads is let go. What it said is not kept: whoever reads it next would take
        // it for the value now. Someone who already does so again gets a new one.
        while (closedRows.isNotEmpty()) {
            val gone = closedRows.toSet()
            closedRows -= gone
            val written = gone.filter { it in state.live }
            if (written.isNotEmpty()) step(state.copy(live = state.live - written.toSet()), written.mapTo(linkedSetOf()) { LiveRow(it) })
        }
    }

    private fun step(
        next: EngineState,
        changed: Set<InputKey<EngineState, *>>,
    ) {
        state = next
        GraphWork.counted(record = { work ->
            work.invalidated().forEach { key -> waiters.remove(key)?.let(notifications::addAll) }
        }, listKeys = true) { work -> graph.advance(next, changed, work) }
    }

    /** Resumes readers after a mutation has released the graph's monitor. */
    private inline fun mutate(block: () -> Unit) {
        val nested = Thread.holdsLock(this)
        try {
            synchronized(this) { block() }
        } finally {
            if (!nested) {
                val ready = synchronized(this) { notifications.toList().also { notifications.clear() } }
                ready.forEach { it.complete(Unit) }
            }
        }
    }

    internal companion object {
        /** External sources must still match when the graph accepts the resolved inputs. */
        suspend fun validateInputs(current: () -> Boolean) {
            currentCoroutineContext()[InputReads]?.validate(current)
        }
    }

    /** Only resolving prerequisites is replayable. The action consuming them runs once outside this scope. */
    internal suspend fun <T> resolveInputs(resolve: suspend () -> T): T {
        while (true) {
            currentCoroutineContext().ensureActive()
            val answer = InputReads(this).use { it.evaluate(resolve) }
            if (answer is RuleAnswer.Ready) return answer.value
            yield()
        }
    }

    /** Retain observed answers, never a graph pin, across a suspension. Check all answers on one revision. */
    private class InputReads(
        val owner: EngineGraph,
    ) : AbstractCoroutineContextElement(Key),
        AutoCloseable {
        companion object Key : CoroutineContext.Key<InputReads>

        private val checks = linkedMapOf<GraphKey<*>, (QueryReads<EngineState>) -> Boolean>()
        private val retained = mutableListOf<AutoCloseable>()
        private val external = mutableListOf<() -> Boolean>()

        fun validate(current: () -> Boolean) {
            synchronized(owner) { external += current }
        }

        private var changed = CompletableDeferred<Unit>()

        fun <T> track(
            query: PendingRead<T>,
            answer: RuleAnswer.Ready<T>,
            demand: AutoCloseable,
            revision: Long,
        ) {
            synchronized(owner) {
                retained += demand
                checks[query] = { it.read(query) == answer }
                owner.waiters.getOrPut(query) { linkedSetOf() }.add(changed)
            }
            if (revision != owner.revision) changed.complete(Unit)
        }

        suspend fun <T> evaluate(resolve: suspend () -> T): RuleAnswer<T> =
            coroutineScope {
                val result = async(this@InputReads, start = CoroutineStart.UNDISPATCHED) { resolve() }
                while (!result.isCompleted) {
                    val invalidated =
                        select {
                            result.onJoin { false }
                            changed.onAwait { true }
                        }
                    if (invalidated && !current()) {
                        result.cancel()
                        return@coroutineScope RuleAnswer.Pending
                    }
                }
                val value = result.await()
                if (current()) RuleAnswer.Ready(value) else RuleAnswer.Pending
            }

        private fun current(): Boolean {
            val observed =
                synchronized(owner) {
                    if (changed.isCompleted) {
                        val previous = changed
                        changed = CompletableDeferred()
                        checks.keys.forEach { key ->
                            val listeners = owner.waiters.getOrPut(key) { linkedSetOf() }
                            listeners.remove(previous)
                            listeners.add(changed)
                        }
                    }
                    checks.values.toList() to external.toList()
                }
            val (fields, sources) = observed
            if (fields.isEmpty()) return sources.all { it() }
            try {
                return GraphWork.counted(record = {}) { work ->
                    val reads = owner.graph.pin(work)
                    fields.all { it(reads) } && sources.all { it() } && reads.revision == owner.revision
                }
            } catch (_: StaleRevision) {
                return false
            }
        }

        override fun close() {
            synchronized(owner) {
                checks.keys.forEach { key ->
                    owner.waiters[key]?.let { listeners ->
                        listeners.remove(changed)
                        if (listeners.isEmpty()) owner.waiters.remove(key)
                    }
                }
            }
            retained.forEach { it.close() }
        }
    }

    /** Keeps a missing input demanded while the caller suspends in place. */
    suspend fun <T> await(key: GraphKey<T>): T = awaitRead { it.read(key) }

    private suspend fun <T> awaitRead(body: (QueryReads<EngineState>) -> T): T {
        val pin = currentCoroutineContext()[PublicationPin]
        // Reading what is applied makes a new publication wake a read that waits for data.
        val query =
            PendingRead { reads ->
                pin?.check(reads.read(AppliedContent))
                body(reads)
            }
        val demand = graph.observe(query)
        val inputs = currentCoroutineContext()[InputReads]?.takeIf { it.owner === this }
        var retained = false
        try {
            while (true) {
                val answer: Pair<RuleAnswer<T>, Long> =
                    try {
                        GraphWork.counted(record = {}) { work ->
                            val reads = graph.pin(work)
                            reads.read(query) to reads.revision
                        }
                    } catch (_: StaleRevision) {
                        continue
                    }
                when (val value = answer.first) {
                    is RuleAnswer.Ready -> {
                        inputs?.track(query, value, demand, answer.second)
                        retained = inputs != null
                        return value.value
                    }

                    RuleAnswer.Pending -> {
                        if (supply()) continue
                    }
                }
                changeAfter(answer.second, query)
            }
        } finally {
            if (!retained) demand.close()
        }
    }

    /** Suspends until [query] may answer otherwise than it did at [revision]. */
    private suspend fun changeAfter(
        revision: Long,
        query: PendingRead<*>,
    ) {
        val changed = CompletableDeferred<Unit>()
        synchronized(this) {
            if (revision != graph.revision) {
                changed.complete(Unit)
            } else {
                waiters.getOrPut(query) { linkedSetOf() }.add(changed)
            }
        }
        try {
            changed.await()
        } finally {
            synchronized(this) {
                waiters[query]?.let { pending -> if (pending.remove(changed) && pending.isEmpty()) waiters.remove(query) }
            }
            changed.cancel()
        }
    }

    /** Reads [key] at the newest revision, stored, as the engine's own queries are. */
    fun <T> read(key: GraphKey<T>): T {
        while (true) {
            try {
                return GraphWork.counted(record = {}) { work -> graph.pin(work).read(key) }
            } catch (_: StaleRevision) {
                // An advance overtook the read: read the newest.
                continue
            }
        }
    }

    /** Keeps [key] and what it reads demanded until the handle closes. */
    fun observe(key: GraphKey<*>): AutoCloseable = graph.observe(key)

    /** Ends the grace of every key undemanded for longer than the grace. */
    fun expire() = mutate { advance(state, emptySet()) }
}

/** A pure leaf evaluation. Missing data stays inside the reader, outside extension exception handlers. */
private class PendingRead<T>(
    val body: (QueryReads<EngineState>) -> T,
) : Query<EngineState, RuleAnswer<T>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): RuleAnswer<T> = answerOf { body(reads) }
}

/** Recovers only missing data. Actual failures remain failures and actual null remains a ready answer. */
internal inline fun <T> answerOf(read: () -> T): RuleAnswer<T> {
    try {
        return RuleAnswer.Ready(read())
    } catch (_: NoAnswerYet) {
        return RuleAnswer.Pending
    }
}

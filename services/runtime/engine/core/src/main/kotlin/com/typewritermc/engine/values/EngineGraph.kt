package com.typewritermc.engine.values

import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.live.LiveProducers
import com.typewritermc.engine.live.LiveRow
import com.typewritermc.engine.live.LiveSample
import com.typewritermc.engine.observation.EngineRows
import com.typewritermc.engine.observation.InterestRows
import com.typewritermc.engine.observation.MirrorsOf
import com.typewritermc.engine.observation.RemoteState
import com.typewritermc.engine.overrides.OverrideAt
import com.typewritermc.engine.overrides.OverridesGoingOn
import com.typewritermc.engine.session.FollowedRows
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.eval.NoAnswerYet
import com.typewritermc.formula.graph.DemandListener
import com.typewritermc.formula.graph.GraphDemand
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.RunRefused
import com.typewritermc.formula.graph.StaleRevision
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.values.valueChanges
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.live.LiveKey
import com.typewritermc.types.Resource
import com.typewritermc.types.toResourceId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withContext
import kotlinx.coroutines.yield
import skirout.editor.v1.stored.StoredPlace
import java.time.Clock
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.time.Instant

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
@Suppress("LongParameterList") // What one engine starts from, and the two clocks its answers and its demand follow.
class EngineGraph(
    engine: Engine,
    claims: Map<Session, SessionClaim>,
    grace: DemandGrace,
    listener: DemandListener = DemandListener { _, _ -> },
    producers: LiveProducers = LiveProducers.NONE,
    remote: RemoteState? = null,
    private val clock: Clock = Clock.systemUTC(),
) : GraphReader {
    @Volatile
    var state: EngineState =
        EngineState(engine, EngineContent.EMPTY, claims, producers = producers, remote = remote, time = clock.second())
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

    /** Samples of ended ticks that reach the graph once the worker finished what it is working out ([writeWaiting]). */
    @Volatile
    private var waiting: Map<LiveKey<*>, LiveSample> = emptyMap()

    /** The view with [waiting] of the current revision, until either changes. */
    private var ahead: ReadView? = null

    /** Resumed by any advance. */
    private val anyChange = linkedSetOf<CompletableDeferred<Unit>>()
    private val waiters = mutableMapOf<GraphKey<*>, MutableSet<CompletableDeferred<Unit>>>()
    private val notifications = linkedSetOf<CompletableDeferred<Unit>>()
    private val graph = TrackedGraph(state, demand = GraphDemand(grace.grace, following(listener), forgets = true, time = grace.time))
    private val now = ReadView(graph, null, 0)

    /** The entry reader of handlers: values inline, keeping nothing; each formula's check kept. */
    val reader: EntryValueReader = readerIn(EmptyCoroutineContext)

    /** The [reader] for what is held to [pin], wherever the handler reads from. */
    internal fun pinned(pin: PublicationPin): EntryValueReader = readerIn(pin)

    private fun readerIn(context: CoroutineContext): EntryValueReader =
        EntryValueReader(
            object : EntryReads {
                override suspend fun <T> run(block: (QueryReads<EngineState>, QueryReads<EngineState>) -> T): T =
                    withContext(context) { awaitRead { reads -> block(reads, reads) } }
            },
            clock,
        )

    /** The graph's current revision. */
    val revision: Long get() = graph.revision

    /** Makes [content] the applied publication, in one advance over the inputs it changed. */
    fun publish(content: EngineContent) =
        mutate {
            val before = state
            val next = before.copy(content = content, publications = before.publications + 1)
            val changed = LinkedHashSet<InputKey<EngineState, *>>()
            changed += AppliedContent
            changed += PublicationCount
            changed += ContentTypes
            changed += ChainsPublished
            changed += PublishedCopies
            val earlier = before.records
            val later = next.records
            before.stays.forget(before.identities - next.identities)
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
                if (exportsBefore[resource] != exportsAfter[resource]) changed += PublishedExport(resource)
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
            val changed = linkedSetOf<InputKey<EngineState, *>>(HeldSubjects, HeldClaims, ConnectedSince)
            moved.mapTo(changed) { Arrival(it) }
            gone.mapTo(changed) { LiveRow(it) }
            state.stays.forget(moved)
            advance(state.copy(claims = claims, arrivals = arrivals, live = state.live - gone), changed)
        }

    /** Makes [overrides] the ones that go on. */
    internal fun goOn(overrides: Set<OverrideAt>) =
        mutate {
            if (overrides != state.goingOn) advance(state.copy(goingOn = overrides), setOf(OverridesGoingOn))
        }

    /**
     * Puts what writers said of [samples] in one advance. A sample of a value nothing reads any more, or of someone who
     * left or came back since it was taken, is dropped.
     */
    internal fun writeLive(samples: Map<LiveKey<*>, LiveSample>) =
        mutate {
            val changed = applicable(samples)
            if (changed.isNotEmpty()) advance(state.with(changed), changed.keys.mapTo(linkedSetOf()) { LiveRow(it) })
            if (waiting.isNotEmpty()) {
                waiting = waiting - samples.keys
                ahead = null
            }
        }

    /**
     * Keeps [samples] for [writeWaiting], the last of each key. An advance would make what the worker is working out start
     * over. Readers do see them: they read at a view that has them ([newest]).
     */
    internal fun writeLater(samples: Map<LiveKey<*>, LiveSample>) =
        synchronized(this) {
            waiting = waiting + samples
            ahead = null
        }

    /** Puts what waited in one advance. False when nothing did. */
    internal fun writeWaiting(): Boolean {
        val samples = waiting
        writeLive(samples)
        return samples.isNotEmpty()
    }

    /** Whether samples wait for the worker. */
    internal val holdsSamples: Boolean get() = waiting.isNotEmpty()

    private fun applicable(samples: Map<LiveKey<*>, LiveSample>): Map<LiveKey<*>, LiveSample> =
        samples.filter { (key, sample) ->
            val current = state.arrivals.holds(key) && state.arrivals.of(key.identities.values) == sample.arrivals
            current && key in openRows && state.live[key] != sample.answer
        }

    private fun EngineState.with(samples: Map<LiveKey<*>, LiveSample>) = copy(live = live + samples.mapValues { it.value.answer })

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

    /** Brings what this engine knows of the others to [next], in one advance over what differs. */
    internal fun observeOthers(change: (RemoteState) -> RemoteState) =
        mutate {
            val before = state.remote ?: return@mutate
            val next = change(before)
            if (next == before) return@mutate
            val changed = linkedSetOf<InputKey<EngineState, *>>()
            if (next.engines != before.engines || next.reachable != before.reachable) changed += EngineRows
            if (next.interests != before.interests) changed += InterestRows
            (before.mirrors.keys + next.mirrors.keys)
                .filter { before.mirrors[it] != next.mirrors[it] }
                .mapTo(changed) { MirrorsOf(it) }
            advance(state.copy(remote = next), changed)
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

    /** Brings [EngineTime] up to date; within the same second it starts no revision. */
    fun tick() =
        mutate {
            if (clock.second() != state.time) advance(state, emptySet())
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

    /** Every step brings the time along, so an answer found again after any change is found at the present. */
    private fun step(
        next: EngineState,
        changes: Set<InputKey<EngineState, *>>,
    ) {
        val second = clock.second()
        val changed = if (second == state.time) changes else changes + EngineTime
        state = next.copy(moment = state.moment + 1, time = second)
        ahead = null
        notifications += anyChange
        anyChange.clear()
        GraphWork.counted(record = { work ->
            work.invalidated().forEach { key -> waiters.remove(key)?.let(notifications::addAll) }
        }, listKeys = true) { work -> graph.advance(state, changed, work) }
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
        var at: ReadView? = null
        while (true) {
            currentCoroutineContext().ensureActive()
            val inputs = InputReads(this, at)
            val answer = inputs.use { it.evaluate(resolve) }
            if (answer is RuleAnswer.Ready) return answer.value
            at = inputs.next
            yield()
        }
    }

    /**
     * Retain observed answers, never a graph pin, across a suspension. All answers are of one moment: they still hold
     * together at the current revision, or they were read at one [view], which holds until anything but a sample changed.
     */
    private class InputReads(
        val owner: EngineGraph,
        /** Where every read of this attempt happens, or null while that is the current revision. */
        @Volatile var view: ReadView?,
    ) : AbstractCoroutineContextElement(Key),
        AutoCloseable {
        companion object Key : CoroutineContext.Key<InputReads>

        private val checks = linkedMapOf<PendingRead<*>, (QueryReads<EngineState>) -> Boolean>()
        private val retained = mutableListOf<AutoCloseable>()
        private val external = mutableListOf<() -> Boolean>()

        /** Where the next attempt reads, once an answer of this one did not fit the earlier ones. */
        var next: ReadView? = null
            private set

        @Volatile
        private var misfit = false

        fun validate(current: () -> Boolean) {
            synchronized(owner) { external += current }
        }

        private var changed = CompletableDeferred<Unit>()

        /** What this attempt read so far, which an answer worked out elsewhere has to fit. */
        fun asked(): List<PendingRead<*>> = synchronized(owner) { checks.keys.toList() }

        fun where(): ReadView = view ?: if (asked().isEmpty()) owner.newest() else owner.now

        suspend fun <T> track(
            query: PendingRead<T>,
            read: Answered<T>,
            demand: AutoCloseable,
        ) {
            synchronized(owner) { retained += demand }
            val at = read.view.takeIf { it !== owner.now }
            if (at !== view && asked().isNotEmpty() && (at == null || !holdsAt(at))) startOver(at)
            view = at
            synchronized(owner) {
                checks[query] = { it.read(query) == read.answer }
                listen(query)
            }
            if (at == null && read.revision != owner.revision) changed.complete(Unit)
        }

        private fun holdsAt(at: ReadView): Boolean {
            val fields = synchronized(owner) { checks.values.toList() }
            return owner.quickly(at) { reads -> fields.all { it(reads) } } == true
        }

        private suspend fun startOver(at: ReadView?): Nothing {
            next = at
            misfit = true
            synchronized(owner) { changed }.complete(Unit)
            awaitCancellation()
        }

        /** Called under the graph's monitor. An answer of a view is not known to the current revision, so any change counts. */
        private fun listen(query: PendingRead<*>) {
            if (view == null) owner.waiters.getOrPut(query) { linkedSetOf() }.add(changed) else owner.anyChange.add(changed)
        }

        suspend fun <T> evaluate(resolve: suspend () -> T): RuleAnswer<T> =
            coroutineScope {
                val result = async(this@InputReads, start = CoroutineStart.UNDISPATCHED) { resolve() }
                while (!result.isCompleted) {
                    val invalidated =
                        select {
                            result.onJoin { false }
                            synchronized(owner) { changed }.onAwait { true }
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
            if (misfit) return false
            val observed =
                synchronized(owner) {
                    if (changed.isCompleted) {
                        unlisten()
                        changed = CompletableDeferred()
                        checks.keys.forEach(::listen)
                    }
                    checks.values.toList() to external.toList()
                }
            val (fields, sources) = observed
            if (fields.isEmpty()) return sources.all { it() }
            view?.let { at -> return at.differsOnlyInSamples(owner.state) && sources.all { it() } }
            return owner.quickly(owner.now) { reads ->
                fields.all { it(reads) } && sources.all { it() } && reads.revision == owner.revision
            } == true
        }

        /** Called under the graph's monitor. */
        private fun unlisten() {
            owner.anyChange -= changed
            checks.keys.forEach { key ->
                owner.waiters[key]?.let { listeners ->
                    listeners.remove(changed)
                    if (listeners.isEmpty()) owner.waiters.remove(key)
                }
            }
        }

        override fun close() {
            synchronized(owner) { unlisten() }
            retained.forEach { it.close() }
        }
    }

    /** Keeps a missing input demanded while the caller suspends in place. */
    suspend fun <T> await(key: GraphKey<T>): T = awaitRead { it.read(key) }

    /**
     * Reads at the newest samples, also those that wait for the worker to finish ([writeLater]). A creator's formula that
     * has to run first runs on the worker that answers readers, and the caller suspends meanwhile.
     */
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
                val read = readHere(query, inputs?.where() ?: newest()) ?: readElsewhere(query, inputs?.asked().orEmpty())
                when (val answer = read.answer) {
                    is RuleAnswer.Ready -> {
                        retained = inputs != null
                        inputs?.track(query, read, demand)
                        return answer.value
                    }

                    RuleAnswer.Pending -> {
                        if (supply()) continue
                    }
                }
                changeAfter(read.revision, query)
            }
        } finally {
            if (!retained) demand.close()
        }
    }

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

    /** What [query] gives at [view] without running a creator's formula, or null when one has to run. */
    private fun <T> readHere(
        query: PendingRead<T>,
        view: ReadView,
    ): Answered<T>? {
        if (view !== now) {
            val ahead = quickly(view) { Answered(it.read(query), view, it.revision) } ?: return null
            if (ahead.answer is RuleAnswer.Ready) return ahead
        }
        // Only what the current revision reads is demanded, so what has no answer yet is asked there.
        return quickly(now) { Answered(it.read(query), now, it.revision) }
    }

    /** As [readHere], running whatever it needs. */
    private fun <T> readFully(
        query: PendingRead<T>,
        view: ReadView,
    ): Answered<T> {
        if (view !== now) {
            val ahead = pinned(view) { Answered(it.read(query), view, it.revision) }
            if (ahead.answer is RuleAnswer.Ready) return ahead
        }
        return pinned(now) { Answered(it.read(query), now, it.revision) }
    }

    private suspend fun <T> readElsewhere(
        query: PendingRead<T>,
        beside: List<PendingRead<*>>,
    ): Answered<T> {
        if (!answers.started) return readFully(query, newest())
        return elsewhere { view ->
            // What the caller read before is brought up to date with it, so the two can be compared at one moment.
            beside.forEach { earlier -> runCatching { readFully(earlier, view) } }
            readFully(query, view)
        }.let { (read, settled) -> if (read.view === now && read.revision == settled.revision) read.at(settled) else read }
    }

    /**
     * Runs [work] on the worker that answers readers, with the view to read at, and gives what the graph was right after.
     * The caller suspends, so the thread that owns the players waits no longer than it wants to.
     */
    internal suspend fun <T> elsewhere(work: (ReadView) -> T): Pair<T, ReadView> = answers.ask(work)

    private val answers = AnswerWorker(::newest, ::snapshot)

    /** From now on readers never run a creator's formula themselves: one worker in [scope] does, inside [during]. */
    internal fun answerOn(
        scope: CoroutineScope,
        during: (() -> Unit) -> Unit,
    ): AutoCloseable = answers.start(scope, during)

    /** Where readers read: the current revision, or that with the samples that wait. */
    private fun newest(): ReadView {
        if (waiting.isEmpty()) return now
        return synchronized(this) {
            ahead ?: run {
                val samples = applicable(waiting)
                if (samples.isEmpty()) {
                    now
                } else {
                    fork(
                        state.with(samples).copy(moment = state.moment + 1),
                        samples.keys.mapTo(linkedSetOf()) { LiveRow(it) },
                    )
                }
            }.also { ahead = it }
        }
    }

    /** The current revision as it is, which no later change reaches. */
    private fun snapshot(): ReadView = synchronized(this) { fork(state, emptySet()) }

    private fun fork(
        next: EngineState,
        changed: Set<InputKey<EngineState, *>>,
    ) = ReadView(graph.fork(next, changed), next, graph.revision)

    /** Reads [key] at the newest revision, stored, as the engine's own queries are. */
    override fun <T> read(key: GraphKey<T>): T = pinned(now) { it.read(key) }

    /** Reads as [read] does, and throws [RunRefused] when a creator's formula would have to run first. */
    internal val quickly: GraphReader =
        object : GraphReader {
            override fun <T> read(key: GraphKey<T>): T = pinned(now, ONLY_QUICK) { it.read(key) }
        }

    /** What [of] makes of [key] where readers read, or no answer while it is not worked out. */
    internal fun <T, R> peek(
        key: GraphKey<T>,
        of: (T) -> R,
    ): RuleAnswer<R> = quickly(newest()) { answerOf { of(it.read(key)) } } ?: RuleAnswer.Pending

    /** What [read] gives at [view], or null when it needs a formula to run or another thread to finish. */
    private fun <T : Any> quickly(
        view: ReadView,
        read: (QueryReads<EngineState>) -> T,
    ): T? {
        try {
            return pinned(view, ONLY_QUICK, read)
        } catch (_: RunRefused) {
            return null
        }
    }

    /** Runs [read] at one revision of [view]; an advance that overtakes it makes it read the newest. */
    private fun <T> pinned(
        view: ReadView,
        runs: ((Query<*, *>) -> Boolean)? = null,
        read: (QueryReads<EngineState>) -> T,
    ): T {
        while (true) {
            atOneRevision(view, runs, read)?.let { return it.value }
        }
    }

    /** What [read] gives, or null when an advance overtook it. */
    private fun <T> atOneRevision(
        view: ReadView,
        runs: ((Query<*, *>) -> Boolean)?,
        read: (QueryReads<EngineState>) -> T,
    ): RuleAnswer.Ready<T>? {
        try {
            return GraphWork.counted(record = {}) { work ->
                RuleAnswer.Ready(read(if (runs == null) view.graph.pin(work) else view.graph.pin(work, runs)))
            }
        } catch (_: StaleRevision) {
            return null
        }
    }

    /** Keeps [key] and what it reads demanded until the handle closes. */
    fun observe(key: GraphKey<*>): AutoCloseable = graph.observe(key)

    /** Ends the grace of every key undemanded for longer than the grace. */
    fun expire() = mutate { advance(state, emptySet()) }
}

/** Recovers only missing data. Actual failures remain failures and actual null remains a ready answer. */
internal inline fun <T> answerOf(read: () -> T): RuleAnswer<T> {
    try {
        return RuleAnswer.Ready(read())
    } catch (_: NoAnswerYet) {
        return RuleAnswer.Pending
    }
}

private fun Clock.second(): Instant = Instant.fromEpochSeconds(Math.floorDiv(millis(), 1_000L))

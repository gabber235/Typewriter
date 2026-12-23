package com.typewritermc.formula.graph

import kotlinx.collections.immutable.PersistentMap
import kotlinx.collections.immutable.PersistentSet
import kotlinx.collections.immutable.mutate
import kotlinx.collections.immutable.persistentHashMapOf
import kotlinx.collections.immutable.persistentHashSetOf
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration

/**
 * A key the graph answers: an [InputKey] it reads from the environment, a [Query] it computes and memoizes, or a
 * [DerivedPart] of a table it derives.
 *
 * A key is the whole definition of what it answers, and the memo map keeps the first key equal to it, so a key holds
 * nothing with a lifetime: no connection, no realm, no session.
 */
sealed interface GraphKey<out T>

/** A fact of the environment. The graph stores no copy of it, only the revision at which it last changed. */
interface InputKey<in E, out T> : GraphKey<T> {
    fun read(environment: E): T
}

/**
 * A computation over other keys. It must be pure over what it reads through [QueryReads]: a read that skips the graph
 * goes stale with no error.
 */
interface Query<in E, out T> : GraphKey<T> {
    context(reads: QueryReads<E>)
    fun compute(): T

    /**
     * The value of this query when it is a member of a group of queries that read each other, whether through one loop or
     * several. Every member of the group takes its own value, whichever member a read met first. The default rethrows,
     * so a cycle is a programming error.
     */
    fun onCycle(members: Set<GraphKey<*>>): T = throw QueryCycle(members)
}

/**
 * Reading the environment directly skips the graph, so the answer goes stale with no error. Only helpers that build
 * tracked readers opt in.
 */
@RequiresOptIn(level = RequiresOptIn.Level.ERROR)
@Retention(AnnotationRetention.BINARY)
@Target(AnnotationTarget.PROPERTY)
annotation class UntrackedEnvironment

/** Reads pinned to one revision. Inside a query, every read records a dependency of that query, also when it throws. */
interface QueryReads<out E> {
    @UntrackedEnvironment
    val environment: E

    val revision: Long

    fun <T> read(key: GraphKey<T>): T

    /** Throws [StaleRevision] once a newer revision exists. Every read calls it; a long loop calls it too. */
    fun ensureCurrent()

    /**
     * Everything [key] reads at this revision, transitively, without entering a key [stopAt] names. It reads [key]
     * first, so its memos are current. The caller depends on [key] and on every key the walk found but did not enter,
     * the inputs and table parts and the results [stopAt] names, so it reads again whenever what the walk finds could
     * change, also below a result that kept its value.
     */
    fun readsOf(
        key: Query<E, *>,
        stopAt: (GraphKey<*>) -> Boolean = { false },
    ): Set<GraphKey<*>>

    /**
     * The rows of [table] under [prefix] that changed after revision [since], up to this revision, each with its value now
     * (null for a row that went), or null when the graph no longer knows that far back. It records a read of
     * [Table.rows] under [prefix] without reading every row, so a change of any of them reruns the reader.
     */
    fun <K : Any, V : Any> changes(
        table: Table<E, K, V>,
        prefix: List<Any> = emptyList(),
        since: Long,
    ): Map<K, V?>?

    /**
     * The keys of [table] under [prefix] whose rows may differ from their rows at revision [since], without deriving a
     * row or recording a read: the rows logged as changed since, and for a derived table also the rows that may have
     * changed and are not derived yet. Null when the graph no longer knows that far back, when the derived table never
     * settled, or for an index, whose keys are known only once it files its source rows.
     */
    fun <K : Any> mayHaveChanged(
        table: Table<E, K, *>,
        prefix: List<Any> = emptyList(),
        since: Long,
    ): Set<K>?

    /**
     * Records a read of [Table.rows] of [table] under [prefix] without reading a row, for a reader that takes those
     * values another way, such as from its environment: a change of any of them reruns the reader, at no cost per row.
     */
    fun follow(
        table: Table<E, *, *>,
        prefix: List<Any> = emptyList(),
    )
}

/** Control flow of the graph. Code between a query and its caller, such as a provider boundary, rethrows it. */
sealed class QueryControl : CancellationException()

/** The revision a read is pinned to is no longer the newest. */
class StaleRevision : QueryControl()

/** A read met a query it may not run, or would have had to wait for another read. */
class RunRefused : QueryControl()

/**
 * A read of a key whose current result is a group the reader is a member of, stored by another read while this one
 * still runs the reader: the reader takes its own recovery value too.
 */
internal class CycleMember(
    val members: Set<GraphKey<*>>,
) : QueryControl()

/** A group of queries that read each other whose members give no recovery value. */
class QueryCycle(
    val members: Set<GraphKey<*>>,
) : IllegalStateException("Queries read each other in a cycle: $members")

data class GraphLimits(
    /** Above this many logged row changes of one table, the oldest are forgotten, and asking that far back answers null. */
    val maxChanges: Int = 100_000,
) {
    init {
        require(maxChanges > 0) { "maxChanges must be positive, got $maxChanges" }
    }
}

/**
 * Inputs, memoized queries, recorded reads and early cutoff over an environment [E], after Salsa and Adapton.
 *
 * Every read a query makes is an edge that remembers the revision at which what it read last changed. An [advance]
 * marks the edges that read a changed input dirty, and the edges that read their readers, up to the first edge already
 * dirty; nothing else is touched. A read of a result without dirty edges returns it as it is. A read of a result with
 * dirty edges cleans them in read order: it brings each dependency up to date and compares the revision it last changed
 * at with the one the edge saw, and reruns the query at the first difference. A rerun with an equal result keeps the
 * revision it last changed at, so propagation stops there.
 *
 * Queries run with no lock of the graph held. A query runs once per revision however many reads ask for it at once: a
 * read that finds another cleaning or computing it at the same revision waits for that result, and a wait that would
 * close a cycle across reads is a cycle, never a deadlock. A run overtaken by a newer revision is thrown away. A chain
 * of any depth runs on [DeepStacks].
 */
class TrackedGraph<E> private constructor(
    initial: Snapshot<E>,
    private val limits: GraphLimits,
    /** Where this graph was forked from, for its base's log, its staleness and a merge; null for a root. */
    private val origin: Origin<E>?,
    book: Book<E>?,
    demand: GraphDemand?,
) {
    /**
     * A graph at [environment]. With [demand], it reports the inputs its observers reach and, when the demand forgets,
     * drops results nothing demands once their grace passed. Without, it keeps every result, as the realm does.
     */
    constructor(
        environment: E,
        limits: GraphLimits = GraphLimits(),
        demand: GraphDemand? = null,
    ) : this(Snapshot(FIRST_REVISION, environment), limits, null, null, demand)

    /** What this graph knows of its demand. A graph built without a demand still follows its observers, with no grace. */
    private val demands = DemandState(demand ?: GraphDemand(Duration.ZERO))

    /** Every result and the edges it read, by key. */
    private var memos: PersistentMap<GraphKey<*>, Memo> = persistentHashMapOf()

    /** The edges that read each key, so an advance finds what a change reaches without looking at anything else. */
    private var readers = Readers()

    /** The edges an advance reached since their reader last ran or was found unchanged. */
    private var marked: PersistentSet<Edge> = persistentHashSetOf()

    /** How many marked edges each key has; a key missing here has none. */
    private var dirty: PersistentMap<GraphKey<*>, Int> = persistentHashMapOf()

    /** Results that are rerun at every revision a reader needs them: failures, and group members whose reads are partial. */
    private var volatiles: PersistentSet<GraphKey<*>> = persistentHashSetOf()

    /** The revision at which each input last read differently and each derived part last changed; a key missing here never changed. */
    private var partChangedAt: PersistentMap<GraphKey<*>, Long> = persistentHashMapOf()

    /** The rows each derived table settled at. */
    private var settled: PersistentMap<EachTable<E, *, *, *>, Settled> = persistentHashMapOf()

    /** The rows each index resolved at. */
    private var indexed: PersistentMap<IndexTable<E, *, *, *, *>, Resolved> = persistentHashMapOf()

    /** The derived tables and indexes each table is the source of, once they settled, so a change of a source row reaches them. */
    private var tablesOver: PersistentMap<Table<E, *, *>, PersistentSet<Table<E, *, *>>> = persistentHashMapOf()

    /** The revision every index was last resolved at; a read at a newer revision resolves them first. */
    @Volatile
    private var resolvedAt = NEVER_CHANGED

    /** Held while this graph resolves its indexes at a revision. */
    private val resolveLock = Any()

    /**
     * Which rows of each table changed when, for [QueryReads.changes]. A fork logs only its own changes and reads the rest
     * from the graph it was forked from, up to where it was forked.
     */
    private val logs = HashMap<Table<E, *, *>, ChangeLog>()

    /** The oldest revision every log still answers from: when the graph was made or last reset. A fork's own log holds all of its revisions. */
    private var logFloor = if (origin == null) initial.revision else Long.MIN_VALUE

    /** What a fork wrote since it was made, which a merge replays onto its base; null for a root. */
    private val journal: Journal<E>? = if (origin == null) null else Journal()

    /**
     * What this graph wrote at its current revision since the first fork was made at it, in order: each fork remembers
     * where the log stood when it was made, and a merge replays what follows onto that fork's bookkeeping. Null when no
     * fork was made at this revision; it ends at the next advance, merge or reset.
     */
    private var written: ArrayList<Write<E>>? = null

    /** The query each read is cleaning or computing now, so a second read of it at the same revision waits for the first. */
    private val flights = HashMap<Query<E, *>, Flight>()

    /** The flight each read waits for, so a wait that would close a cycle of waits is never taken. */
    private val waiting = HashMap<RunningQueries, Flight>()

    /**
     * Guards every swap of the bookkeeping above, of [state] and of [resets]. Never held while a query runs. The
     * bookkeeping is persistent, so a fork takes all of it as it stands in constant time and neither graph sees what the
     * other does afterwards.
     */
    private val maps = Any()

    /** How often this graph was reset, so a fork knows when what it started from is gone. */
    @Volatile
    private var resets = 0L

    /** The revision and its environment, swapped together, so a pinned read sees one consistent state. */
    @Volatile
    private var state: Snapshot<E> = initial

    init {
        book?.let(::take)
    }

    val revision: Long get() = state.revision

    /**
     * Makes [key] a root of this graph's demand, a reader that could run, until the returned handle closes: the key and
     * everything its result reads, as far as the graph computed it, are demanded. A key that is not computed yet
     * reaches nothing beyond itself; once a read computes it, what it read becomes demanded with it.
     */
    fun observe(key: GraphKey<*>): AutoCloseable {
        synchronized(maps) {
            demands.observers.merge(key, 1, Int::plus)
            need(listOf(key))
        }
        demands.deliver()
        val closed = AtomicBoolean()
        return AutoCloseable {
            if (closed.compareAndSet(false, true)) {
                synchronized(maps) {
                    val left = demands.observers.getValue(key) - 1
                    if (left == 0) demands.observers.remove(key) else demands.observers[key] = left
                    unneed(listOf(key))
                }
                demands.deliver()
            }
        }
    }

    /**
     * Starts a revision at the same environment, which ends the grace of every key whose grace passed: an input closes,
     * and in a graph that forgets, a result is dropped. Every [advance] does the same; this is for a graph whose inputs
     * stay still.
     */
    fun expire() = advance(state.environment, emptySet())

    /**
     * Reads pinned to the current revision that store nothing and change no state of the graph: a current result is read
     * as it is, anything else is computed for this read alone, and a table part the graph has not brought up to date is
     * answered from its definition. They throw [StaleRevision] once a newer revision exists.
     */
    fun inline(work: GraphWork): QueryReads<E> = Inline(state, work)

    /**
     * Starts a revision at [environment]. Of [candidates], only keys that read differently from before count as changed,
     * and the edges that reach them are marked on [work]. A fork advances on its own, whatever its base does.
     */
    fun advance(
        environment: E,
        candidates: Set<InputKey<E, *>>,
        work: GraphWork = GraphWork(),
    ) {
        synchronized(maps) {
            val previous = state
            val changed = changedInputs(previous.environment, environment, candidates)
            written = null
            moveTo(Snapshot(previous.revision + 1, environment), changed, work)
            endGraces(work)
        }
        demands.deliver()
    }

    /** Makes [next] this graph's revision, of which [changed] read differently, marking what they reach on [work]. Called under the lock. */
    private fun moveTo(
        next: Snapshot<E>,
        changed: Set<InputKey<E, *>>,
        work: GraphWork,
    ) {
        partChangedAt = partChangedAt.mutate { parts -> changed.forEach { parts[it] = next.revision } }
        markReadersOf(changed, work)
        markVolatiles(work)
        log(changed, next.revision)
        state = next
    }

    /** Forgets every memo, for a change that makes all of them meaningless, such as a new catalog. */
    fun reset(environment: E) {
        synchronized(maps) {
            val demanded = clearNeeds()
            take(Book())
            written = null
            logs.clear()
            resets++
            // The revision keeps rising, so a run that started before the reset can never store.
            state = Snapshot(state.revision + 1, environment)
            logFloor = state.revision
            needAgain(demanded)
        }
        demands.deliver()
    }

    /**
     * Reads pinned to the current revision. They throw [StaleRevision] once a newer revision exists. What they compute,
     * clean and walk is counted on [work].
     */
    fun pin(work: GraphWork): QueryReads<E> = Pinned(state, work)

    /**
     * As [pin], for a caller that must not be held up. A read that would run or recheck a query [runs] says no to, or
     * wait for another read, throws [RunRefused] instead. A current result is always read as it is.
     */
    fun pin(
        work: GraphWork,
        runs: (Query<*, *>) -> Boolean,
    ): QueryReads<E> = Pinned(state, work, runs)

    /**
     * A separate graph at [environment], one revision past this one's current. It takes this graph's results and
     * everything it knows of them as they stand now, in constant time, and marks on [work] the results that read the
     * changed inputs, as an advance would. From then on each graph goes its own way: this one advancing never touches
     * the fork, the fork advances on its own and can be forked again, and nothing the fork computes reaches this graph
     * unless this graph [merge]s it. Only a [reset] of this graph makes the fork's reads throw [StaleRevision].
     */
    fun fork(
        environment: E,
        candidates: Set<InputKey<E, *>>,
        work: GraphWork = GraphWork(),
    ): TrackedGraph<E> =
        synchronized(maps) {
            val current = state
            val changed = changedInputs(current.environment, environment, candidates)
            val position = (written ?: ArrayList<Write<E>>().also { written = it }).size
            val forked = TrackedGraph(current, limits, Origin(this, current.revision, resets, position), book(), demand = null)
            synchronized(forked.maps) { forked.moveTo(Snapshot(current.revision + 1, environment), changed, work) }
            forked
        }

    /** Whether the graph this one was forked from, or one it was forked from, was reset since, so every read throws [StaleRevision]. */
    val stale: Boolean get() = origin?.stale == true

    /**
     * Makes [fork]'s revision this graph's current one when this graph is still at the revision [fork] was made at and
     * was not reset since, however often the fork advanced; [work] lists each result the fork computed and counts the
     * marking. Afterwards this graph is what it would be had it advanced to the fork's environment itself and then
     * computed the fork's results: it takes the fork's bookkeeping as it stands, which already marks what the fork
     * changed, and replays onto it only what this graph wrote since the fork was made, as statements about its own
     * revision that the fork's changes may reach. So a merge costs what this graph did meanwhile, not what the fork
     * changed. Returns false, changing nothing, when [fork] is not a fork of this graph or this graph moved on; the caller
     * then advances as usual.
     */
    fun merge(
        fork: TrackedGraph<E>,
        work: GraphWork = GraphWork(),
    ): Boolean {
        val from = fork.origin ?: return false
        if (from.graph !== this) return false
        synchronized(maps) {
            if (!from.current) return false
            val demanded = clearNeeds()
            synchronized(fork.maps) { adopt(fork, checkNotNull(fork.journal), from.position, work) }
            needAgain(demanded)
        }
        demands.deliver()
        return true
    }

    /**
     * Takes [fork]'s bookkeeping, revision and environment, then replays what this graph wrote after [position] in its
     * write log onto it: the rows and filings it committed, sources first, then the results it stored or found
     * unchanged, each marked where it read what the fork changed. What the fork wrote itself stays the fork's. Called
     * under both locks.
     */
    private fun adopt(
        fork: TrackedGraph<E>,
        journal: Journal<E>,
        position: Int,
        work: GraphWork,
    ) {
        val from = state.revision
        val tail = written?.let { it.subList(position, it.size).toList() }.orEmpty()
        written = null
        val mine = book()
        take(fork.book())
        val resolveAgain = replayTables(tail, mine, fork, journal, work)
        replayResults(tail, mine, journal, work)
        for ((table, theirs) in fork.logs) {
            val log = logs.getOrPut(table) { ChangeLog(logFloor) }
            theirs.entries.forEach { log.add(it, limits.maxChanges) }
            log.floor = maxOf(log.floor, theirs.floor)
        }
        resolvedAt = if (resolveAgain) NEVER_CHANGED else fork.resolvedAt
        this.journal?.absorb(journal)
        state = fork.state
        work.merged(journal.memos.filter { key -> (memos[key]?.computedAt ?: NEVER_CHANGED) > from })
    }

    /**
     * Replays the tables and indexes of [tail] onto the fork's bookkeeping this graph just took, sources first; [mine]
     * is this graph's bookkeeping from before. Each table hands the tables over it the keys whose row now differs from
     * what this graph committed, so a row this graph derived from a source row the merge no longer holds is not kept.
     * Returns whether an index has source rows to file that the fork's last resolve did not see. Called under both locks.
     */
    private fun replayTables(
        tail: List<Write<E>>,
        mine: Book<E>,
        fork: TrackedGraph<E>,
        journal: Journal<E>,
        work: GraphWork,
    ): Boolean {
        val keys = LinkedHashMap<Table<E, *, *>, LinkedHashSet<Any>>()
        val parts = LinkedHashMap<Table<E, *, *>, MutableSet<DerivedPart<E, *>>>()
        for (write in tail) {
            when (write) {
                is Write.Over -> {
                    addTableOver(write.source, write.table)
                }

                is Write.Committed -> {
                    keys.getOrPut(write.table) { LinkedHashSet() }.addAll(write.keys)
                    parts.getOrPut(write.table) { HashSet() }.addAll(write.parts)
                }

                is Write.Result -> {}
            }
        }
        val diverged = HashMap<Table<E, *, *>, Set<Any>>()
        var resolveAgain = false
        for (table in keys.keys.sortedBy { it.depth }) {
            val replay = TableReplay(keys.getValue(table), parts.getValue(table), mine, fork, journal)
            when (table) {
                is EachTable<E, *, *, *> -> {
                    diverged[table] = replayRows(table, replay, diverged[table.source].orEmpty())
                }

                is IndexTable<E, *, *, *, *> -> {
                    val (differ, again) = replayFilings(table, replay, diverged[table.source].orEmpty(), work)
                    diverged[table] = differ
                    resolveAgain = resolveAgain || again
                }

                else -> {}
            }
        }
        return resolveAgain
    }

    /** What a merge replays of one table: the [keys] this graph committed after the fork was made, and the [parts] that changed. */
    private class TableReplay<E>(
        val keys: Set<Any>,
        val parts: Set<DerivedPart<E, *>>,
        val mine: Book<E>,
        val fork: TrackedGraph<E>,
        val journal: Journal<E>,
    )

    /**
     * Replays the rows of [table] this graph derived after the fork was made. A row the fork derived itself (every row of
     * a table it settled in full), or one whose
     * source row [upstream] says differs from what this graph read, stays the fork's, and its parts change at the fork's
     * revision where this graph held another value; any other takes this graph's value, and stays pending only when the
     * fork's own changes reached it. A table the fork never derived takes this graph's state with every row the fork's
     * changes may reach pending. Returns the keys whose row now differs from this graph's, or may. Called under both locks.
     */
    private fun replayRows(
        table: EachTable<E, *, *, *>,
        replay: TableReplay<E>,
        upstream: Set<Any>,
    ): Set<Any> {
        val base =
            replay.mine.tables.settled
                .getValue(table)
        val theirs = settled[table]?.takeUnless { it.whole } ?: return adoptRows(table, replay, upstream, base)
        val ownsAll = table in replay.journal.whole
        val own = replay.journal.rows[table].orEmpty()
        val reached = replay.journal.pended[table].orEmpty()
        var rows = theirs.rows
        val pending = theirs.pending.builder()
        val differ = HashSet<Any>()
        var kept = false
        for (key in replay.keys) {
            val path = table.pathOf(key)
            if (forkKeeps(key, ownsAll, own, upstream)) {
                kept = true
                if (key in theirs.pending || rows[key, path] != base.rows[key, path]) differ += key
                continue
            }
            rows = rows.with(key, path, base.rows[key, path])
            if (key in reached) differ += key else pending -= key
        }
        settled = settled.put(table, theirs.copy(rows = rows, pending = pending.build(), indexes = theirs.indexes + base.indexes))
        replayParts(replay, kept || own.isNotEmpty())
        return differ
    }

    /**
     * Gives [table], which the fork never derived, this graph's state with every row the fork's changes may reach pending,
     * or the whole table pending when a log forgot what the fork changed. Returns the keys whose row may differ. Called
     * under both locks.
     */
    private fun adoptRows(
        table: EachTable<E, *, *, *>,
        replay: TableReplay<E>,
        upstream: Set<Any>,
        base: Settled,
    ): Set<Any> {
        val reached = reachedSourceKeys(table.source, replay.fork)?.plus(upstream)
        val adopted =
            reached?.let { base.copy(pending = base.pending.addAll(it)) } ?: Settled(PathRows(), persistentHashSetOf(), whole = true)
        settled = settled.put(table, adopted)
        replayParts(replay, forkCommitted = false)
        return reached ?: base.rows.keys
    }

    /**
     * Replays the filings of [index] this graph made after the fork was made. A filing the fork made itself (every filing
     * of an index it resolved in full), or one of a
     * source row [upstream] says differs from what this graph read, stays the fork's; any other takes this graph's, and
     * stays pending only when the fork's own changes reached it. The readers of each index row that replay changes are
     * marked, as this graph marked them when it filed, since those marks were made on the bookkeeping the fork replaces.
     * An index the fork never resolved takes this graph's state with every source row the fork's changes may reach
     * pending, to file at the next read. Returns the index keys whose row now differs from this graph's, and whether
     * source rows wait to be filed. Called under both locks.
     */
    private fun replayFilings(
        index: IndexTable<E, *, *, *, *>,
        replay: TableReplay<E>,
        upstream: Set<Any>,
        work: GraphWork,
    ): Pair<Set<Any>, Boolean> {
        val base =
            replay.mine.tables.indexed
                .getValue(index)
        val theirs = indexed[index]?.takeUnless { it.whole } ?: return adoptFilings(index, replay, upstream, base)
        val ownsAll = index in replay.journal.whole
        val own = replay.journal.filed[index].orEmpty()
        val reached = replay.journal.pended[index].orEmpty()
        var state: Resolved = theirs
        val touched = HashMap<Any, Boolean>()
        val kept = HashSet<Any>()
        for (key in replay.keys) {
            if (forkKeeps(key, ownsAll, own, upstream)) {
                if (!theirs.filesAlike(base, key)) {
                    kept.addAll(theirs.filed[key].orEmpty().keys)
                    kept.addAll(base.filed[key].orEmpty().keys)
                }
                continue
            }
            val result = base.failed[key]?.let { Result.failure(it) } ?: Result.success(base.filed[key].orEmpty())
            state = state.file(key, result, touched)
            if (key in reached) state = state.copy(pending = state.pending.add(key))
        }
        indexed = indexed.put(index, state)
        val differ = kept.filterTo(HashSet()) { state.rows[it] != base.rows[it] }
        replayParts(replay, ownsAll || kept.isNotEmpty() || own.isNotEmpty())
        markReplayedFilings(index, touched, healthChanged = state.failed != theirs.failed, work)
        return differ to false
    }

    /**
     * Whether the fork's row or filing at [key] stays in a merge: the fork committed it, as it did every one of a table it
     * settled in full ([ownsAll]) or the ones in [own], or its source row differs from what this graph read ([upstream]).
     */
    private fun forkKeeps(
        key: Any,
        ownsAll: Boolean,
        own: Set<Any>,
        upstream: Set<Any>,
    ): Boolean = ownsAll || key in own || key in upstream

    /** Whether [other] files [key] as this state does: the same rows and the same failure. */
    private fun Resolved.filesAlike(
        other: Resolved,
        key: Any,
    ): Boolean = filed[key] == other.filed[key] && failed[key] == other.failed[key]

    /**
     * Gives [index], which the fork never resolved, this graph's state with every source row the fork's changes may reach
     * pending, or the whole index pending when a log forgot what the fork changed. Returns no differing keys, and whether
     * source rows wait to be filed. Called under both locks.
     */
    private fun adoptFilings(
        index: IndexTable<E, *, *, *, *>,
        replay: TableReplay<E>,
        upstream: Set<Any>,
        base: Resolved,
    ): Pair<Set<Any>, Boolean> {
        val reached = reachedSourceKeys(index.source, replay.fork)?.plus(upstream)
        val whole = Resolved(persistentHashMapOf(), persistentHashMapOf(), persistentHashMapOf(), persistentHashSetOf(), whole = true)
        indexed = indexed.put(index, reached?.let { base.copy(pending = base.pending.addAll(it)) } ?: whole)
        replayParts(replay, forkCommitted = false)
        return emptySet<Any>() to (reached?.isNotEmpty() ?: true)
    }

    /**
     * Marks the readers of each row of [index] the replay [touched] (true where a row appeared or went, so its prefixes'
     * keys changed too), and of the index's health when [healthChanged], as this graph marked them when it filed. Called
     * under the lock.
     */
    private fun markReplayedFilings(
        index: IndexTable<E, *, *, *, *>,
        touched: Map<Any, Boolean>,
        healthChanged: Boolean,
        work: GraphWork,
    ) {
        if (touched.isEmpty() && !healthChanged) return
        val parts = ArrayList<DerivedPart<E, *>>()
        for ((key, appearedOrWent) in touched) {
            parts += IndexRow(index.anyIndex, key)
            for (prefix in index.pathOf(key).prefixes) {
                parts += IndexRows(index.anyIndex, prefix)
                if (appearedOrWent) parts += IndexKeys(index.anyIndex, prefix)
            }
        }
        if (healthChanged) parts += IndexHealth(index)
        markReadersOf(parts, work, touched.keys.map { index to it })
    }

    /**
     * The keys of [source] whose rows may differ in [fork] from this graph's before the fork: each its change log holds,
     * which is the fork's own, and each a derived source still has pending. Null when a log forgot some.
     */
    private fun reachedSourceKeys(
        source: Table<E, *, *>,
        fork: TrackedGraph<E>,
    ): Set<Any>? {
        val log = fork.logs[source]
        if (log != null && log.floor != Long.MIN_VALUE) return null
        val keys = log?.entries?.mapTo(HashSet()) { it.key } ?: HashSet()
        if (source is EachTable<E, *, *, *>) {
            val state = settled[source] ?: return keys
            if (state.whole) return null
            keys.addAll(state.pending)
        }
        return keys
    }

    /**
     * Gives each part of a table this graph changed after the fork was made the revision a reader checks it against. When
     * the fork committed nothing in that table, the part holds what this graph made it, so it takes this graph's revision
     * where that is newer. Otherwise the fork's rows decide it, and it may read differently than this graph's readers saw,
     * so it changes at the fork's revision unless the fork changed it since. Called under the lock.
     */
    private fun replayParts(
        replay: TableReplay<E>,
        forkCommitted: Boolean,
    ) {
        if (replay.parts.isEmpty()) return
        val revision = replay.fork.state.revision
        partChangedAt =
            partChangedAt.mutate { now ->
                for (part in replay.parts) {
                    val base = replay.mine.results.partChangedAt[part] ?: NEVER_CHANGED
                    val theirs = now[part] ?: NEVER_CHANGED
                    if (theirs >= base) continue
                    now[part] = if (forkCommitted) revision else base
                }
            }
    }

    /**
     * Installs each result of [tail] the fork did not store or find unchanged itself, in the order this graph wrote them,
     * and marks each edge that may read differently in the fork than when this graph computed it, then whatever reads a
     * result so marked. A group is decided as a unit, so a member is installed only with every other member, and none of
     * them when the fork decided one itself. Called under both locks.
     */
    private fun replayResults(
        tail: List<Write<E>>,
        mine: Book<E>,
        journal: Journal<E>,
        work: GraphWork,
    ) {
        val keys = LinkedHashSet<GraphKey<*>>()
        for (write in tail) if (write is Write.Result && write.key !in journal.memos) keys += write.key
        val reached = ArrayList<GraphKey<*>>()
        for (key in keys) {
            val memo = mine.results.memos[key] ?: continue
            if (memo.cycle?.all { it in keys } == false) continue
            install(key, memo)
            if (markStaleEdges(key, memo, work) || memo.isVolatile) reached += key
        }
        markReadersOf(reached, work)
    }

    /** Marks each edge of [key]'s [memo] that may read differently now, counting on [work]; true when it marked any. Called under the lock. */
    private fun markStaleEdges(
        key: GraphKey<*>,
        memo: Memo,
        work: GraphWork,
    ): Boolean {
        val stale = memo.edges.filter(::readsDifferently)
        if (stale.isEmpty()) return false
        marked = marked.addAll(stale)
        dirty = dirty.put(key, (dirty[key] ?: 0) + stale.size)
        repeat(stale.size) { work.dirtied(key) }
        return true
    }

    /**
     * Whether [edge]'s dependency may read differently now than when its reader read it: it is marked or volatile, it
     * changed at another revision than the reader saw, or it is a part of a derived table with a row pending under it.
     * Called under the lock.
     */
    private fun readsDifferently(edge: Edge): Boolean {
        val dependency = edge.dependency
        if (dependency in dirty || dependency in volatiles) return true
        if (changedAt(dependency) != edge.seen) return true
        return pendingUnder(dependency)
    }

    /** The revision [dependency] last changed at. Called under the lock. */
    private fun changedAt(dependency: GraphKey<*>): Long =
        when (dependency) {
            is InputKey<*, *>, is DerivedPart<*, *> -> partChangedAt[dependency] ?: NEVER_CHANGED
            is Query<*, *> -> memos[dependency]?.changedAt ?: NEVER_CHANGED
        }

    /** Whether [dependency] is the rows or keys of a derived table with a row pending under its prefix. Called under the lock. */
    private fun pendingUnder(dependency: GraphKey<*>): Boolean {
        val (table, prefix) =
            when (dependency) {
                is DerivedRows<*, *, *, *> -> dependency.table.of<E>() to dependency.prefix
                is DerivedKeys<*, *, *, *> -> dependency.table.of<E>() to dependency.prefix
                else -> return false
            }
        val state = settled[table] ?: return false
        return state.whole || state.pending.any { table.pathOf(it).startsWith(prefix) }
    }

    /** All of this graph's bookkeeping as it stands, for a fork to start from. Called under the lock. */
    private fun book(): Book<E> =
        Book(ResultBook(memos, readers, marked, dirty, volatiles, partChangedAt), TableBook(settled, indexed, tablesOver))

    /** Makes [book] this graph's bookkeeping. Called under the lock. */
    private fun take(book: Book<E>) {
        memos = book.results.memos
        readers = book.results.readers
        marked = book.results.marked
        dirty = book.results.dirty
        volatiles = book.results.volatiles
        partChangedAt = book.results.partChangedAt
        settled = book.tables.settled
        indexed = book.tables.indexed
        tablesOver = book.tables.tablesOver
    }

    /**
     * The keys of [candidates] that read differently at [after] than at [before], a failing read counting as changed, and
     * for each changed [Row] the [Rows] and [Keys] parts it reaches, without reading them.
     */
    private fun changedInputs(
        before: E,
        after: E,
        candidates: Set<InputKey<E, *>>,
    ): Set<InputKey<E, *>> {
        val changed = LinkedHashSet<InputKey<E, *>>()
        for (key in candidates) {
            val old = runCatching { key.read(before) }
            val new = runCatching { key.read(after) }
            if (old == new) continue
            changed += key
            if (key is Row<E, *, *>) {
                val appearedOrWent = old.isFailure || new.isFailure || (old.getOrNull() == null) != (new.getOrNull() == null)
                for (prefix in key.path.prefixes) {
                    changed += Rows(key.table, prefix)
                    if (appearedOrWent) changed += Keys(key.table, prefix)
                }
            }
        }
        return changed
    }

    /** Logs every [Row] of [changed] as changed at [revision], forgetting the oldest entries above the limit. Called under the lock. */
    private fun log(
        changed: Set<InputKey<E, *>>,
        revision: Long,
    ) {
        for (key in changed) {
            if (key !is Row<E, *, *>) continue
            logs.getOrPut(key.table) { ChangeLog(logFloor) }.add(LoggedChange(revision, key.key, key.path), limits.maxChanges)
        }
    }

    /**
     * Marks every edge that reads one of [changed] dirty, and through each reader that had no dirty edge yet, the edges
     * that read that reader. A reader already dirty has dirty readers, so marking stops there. A row of a derived table
     * that may have changed is pending in its table, and the readers of the table's parts over it are marked too. Called
     * under the lock.
     */
    private fun markReadersOf(
        changed: Collection<GraphKey<*>>,
        work: GraphWork,
        rows: Collection<Pair<Table<E, *, *>, Any>> = emptyList(),
    ) {
        val edges = marked.builder()
        val counts = dirty.builder()
        spread(
            changed,
            rows,
            reach = { edge ->
                if (!edges.add(edge)) {
                    false
                } else {
                    work.dirtied(edge.reader)
                    val count = (counts[edge.reader] ?: 0) + 1
                    counts[edge.reader] = count
                    count == 1
                }
            },
            pend = { table, key ->
                journal?.pended?.getOrPut(table) { HashSet() }?.add(key)
                when (table) {
                    is EachTable<E, *, *, *> -> {
                        val state = settled[table]
                        if (state == null || key in state.pending) {
                            false
                        } else {
                            settled = settled.put(table, state.copy(pending = state.pending.add(key)))
                            true
                        }
                    }

                    is IndexTable<E, *, *, *, *> -> {
                        val state = indexed[table]
                        if (state == null || key in state.pending) {
                            false
                        } else {
                            indexed = indexed.put(table, state.copy(pending = state.pending.add(key)))
                            true
                        }
                    }

                    else -> {
                        false
                    }
                }
            },
        )
        marked = edges.build()
        dirty = counts.build()
    }

    /** Marks the readers of every failure and cycle member, which rerun at each revision. Called under the lock. */
    private fun markVolatiles(work: GraphWork) = markReadersOf(volatiles.toList(), work)

    /**
     * Walks what a change of [start] reaches: through each edge [reach] lets on to its reader, and from each row of a
     * derived table that may have changed (a changed source row, a reached or volatile row query), to the table's parts
     * over that row and the tables derived from it. [pend] records such a row and says whether it is new. Called under
     * the lock.
     */
    private fun spread(
        start: Collection<GraphKey<*>>,
        rows: Collection<Pair<Table<E, *, *>, Any>>,
        reach: (Edge) -> Boolean,
        pend: (Table<E, *, *>, Any) -> Boolean,
        part: (DerivedPart<E, *>) -> Unit = {},
    ) = Spread(reach, pend, part).run(start, rows)

    /** One walk of [spread]. */
    private inner class Spread(
        private val reach: (Edge) -> Boolean,
        private val pend: (Table<E, *, *>, Any) -> Boolean,
        private val part: (DerivedPart<E, *>) -> Unit,
    ) {
        private val pending = ArrayDeque<GraphKey<*>>()

        /** Walks from [start], and from each of [rows], a row of a table that changed, to the tables over it. */
        fun run(
            start: Collection<GraphKey<*>>,
            rows: Collection<Pair<Table<E, *, *>, Any>>,
        ) {
            pending += start
            start.forEach(::reached)
            for ((table, key) in rows) tablesOver[table]?.forEach { rowMayChange(it, key) }
            while (pending.isNotEmpty()) {
                for (edge in readers.of(pending.removeLast())) {
                    if (!reach(edge)) continue
                    pending += edge.reader
                    reached(edge.reader)
                }
            }
        }

        /** A changed source row or a reached row query: a row of a derived table may have changed. */
        private fun reached(key: GraphKey<*>) {
            when (key) {
                is Row<*, *, *> -> {
                    tablesOver[key.table as Table<*, *, *>]?.forEach { rowMayChange(it, key.key) }
                }

                is RowOf<*, *, *, *> -> {
                    rowMayChange(key.table.of(), key.key)
                }

                is EntriesOf<*, *, *, *, *> -> {
                    rowMayChange(key.index.ofIndex<E>(), key.key)
                }

                else -> {}
            }
        }

        /**
         * The row under [key] of [table] may have changed. A derived table's parts over it, and the tables derived from
         * it, may have changed with it; an index learns which of its keys changed only when it resolves, and marks them
         * then.
         */
        private fun rowMayChange(
            table: Table<E, *, *>,
            key: Any,
        ) {
            if (!pend(table, key) || table !is EachTable<E, *, *, *>) return
            for (prefix in table.pathOf(key).prefixes) {
                for (derived in listOf(DerivedRows(table.any, prefix), DerivedKeys(table.any, prefix))) {
                    part(derived)
                    pending += derived
                }
            }
            tablesOver[table]?.forEach { rowMayChange(it, key) }
        }
    }

    /**
     * Brings [table] up to date at [frame]'s revision, its source first: derives again the rows pending since it last
     * settled, every row on its first settle, and commits the rows that changed. It records nothing on [frame]'s reader.
     */
    private fun settle(
        table: EachTable<E, *, *, *>,
        frame: Frame,
    ) {
        (table.source as? EachTable<E, *, *, *>)?.let { settle(it, frame) }
        val current = stateOf(table)
        val keys =
            synchronized(maps) {
                ensureCurrent(frame.revision)
                if (current.whole) null else current.pending.toList()
            } ?: sourceKeys(table.source, frame)
        // Nothing to derive: a settled state with nothing pending, but a first settle still commits, so a change of the
        // source reaches the table from now on.
        if (keys.isEmpty() && !current.whole) return
        val quiet = frame.withoutRecording()
        // A source row the table does not cover has no row, decided without a result of its own.
        val covered = keys.filter { key -> fetch(table.any.source.row(key), quiet)?.let { table.any.covers(key, it) } == true }.toHashSet()
        val derived = keys.map { key -> key to if (key in covered) fetch(RowOf(table.any, key), quiet) else null }
        val indexes = covered.flatMapTo(HashSet()) { key -> memoOf(RowOf(table.any, key))?.indexes.orEmpty() }
        commit(table, derived, indexes, frame.revision)
    }

    /**
     * Takes the [derived] rows of [table] at [revision]: for each that changed, its rows, the revisions of the parts over
     * it and the change log. It commits only at the revision the settle started at, and a second settle of the same
     * revision finds every row equal.
     */
    private fun commit(
        table: EachTable<E, *, *, *>,
        derived: List<Pair<Any, Any?>>,
        indexes: Set<IndexTable<*, *, *, *, *>>,
        revision: Long,
    ) = synchronized(maps) {
        ensureCurrent(revision)
        commitRows(table, derived, indexes, revision)
    }

    /**
     * Takes the [derived] rows of [table] as of [revision]: for each that changed, its rows, the revisions of the parts
     * over it and the change log. Called under the lock.
     */
    private fun commitRows(
        table: EachTable<E, *, *, *>,
        derived: List<Pair<Any, Any?>>,
        indexes: Set<IndexTable<*, *, *, *, *>>,
        revision: Long,
    ) {
        journal?.rows?.getOrPut(table) { HashSet() }?.addAll(derived.map { it.first })
        val state = settled.getValue(table)
        if (state.whole) journal?.whole?.add(table)
        val changedParts = ArrayList<DerivedPart<E, *>>()
        var rows = state.rows
        val pending = state.pending.builder()
        val parts = partChangedAt.builder()
        for ((key, row) in derived) {
            pending -= key
            val path = table.pathOf(key)
            val old = rows[key, path]
            if (old == row) continue
            rows = rows.with(key, path, row)
            for (prefix in path.prefixes) {
                parts[DerivedRows(table.any, prefix)] = revision
                changedParts += DerivedRows(table.any, prefix)
                if ((old == null) != (row == null)) {
                    parts[DerivedKeys(table.any, prefix)] = revision
                    changedParts += DerivedKeys(table.any, prefix)
                }
            }
            logs.getOrPut(table) { ChangeLog(logFloor) }.add(LoggedChange(revision, key, path), limits.maxChanges)
        }
        if (state.whole) pending.clear()
        settled = settled.put(table, Settled(rows, pending.build(), whole = false, state.indexes + indexes))
        partChangedAt = parts.build()
        addTableOver(table.source, table)
        written?.add(Write.Committed(table, derived.map { it.first }, changedParts))
    }

    /** Notes that [table] is derived from [source], so a change of a source row reaches it. Called under the lock. */
    private fun addTableOver(
        source: Table<E, *, *>,
        table: Table<E, *, *>,
    ) {
        val over = tablesOver[source] ?: persistentHashSetOf()
        if (table !in over) {
            tablesOver = tablesOver.put(source, over.add(table))
            written?.add(Write.Over(source, table))
        }
    }

    /** Every key of [table] at [frame]'s revision, without recording: a derived table settles first. */
    private fun sourceKeys(
        table: Table<E, *, *>,
        frame: Frame,
    ): Collection<Any> =
        when (table) {
            is InputTable<E, *, *> -> {
                table.readUnder(frame.snapshot.environment, emptyList()).keys
            }

            is EachTable<E, *, *, *> -> {
                settle(table, frame)
                stateOf(table).rows.keys
            }

            is IndexTable<E, *, *, *, *> -> {
                resolvedState(table, frame).rows.keys
            }

            else -> {
                error("A table is an input table, a derived table or an index, not $table")
            }
        }

    /** The settled state of [table] in this graph as it stands; a table nobody settled yet starts with every row to derive. */
    private fun stateOf(table: EachTable<E, *, *, *>): Settled =
        synchronized(maps) {
            settled[table] ?: Settled(PathRows(), persistentHashSetOf(), whole = true).also { settled = settled.put(table, it) }
        }

    /** The value of [part] at [frame]'s revision, from the rows its table settled at or its index resolved. */
    @Suppress("UNCHECKED_CAST")
    private fun <T> derivedPart(
        part: DerivedPart<E, T>,
        frame: Frame,
    ): T =
        when (part) {
            is DerivedRows<*, *, *, *> -> {
                settledRows(part.table.of(), part.prefix, frame) as T
            }

            is DerivedKeys<*, *, *, *> -> {
                settledRows(part.table.of(), part.prefix, frame).keys as T
            }

            is IndexRow<*, *, *, *> -> {
                indexRows(part, frame)[part.key] as T
            }

            is IndexRows<*, *, *, *> -> {
                indexRows(
                    part,
                    frame,
                ).filterKeys {
                    part.table
                        .ofIndex<E>()
                        .pathOf(it)
                        .startsWith(part.prefix)
                } as T
            }

            is IndexKeys<*, *> -> {
                indexRows(
                    part,
                    frame,
                ).keys.filterTo(HashSet()) {
                    part.table
                        .ofIndex<E>()
                        .pathOf(it)
                        .startsWith(part.prefix)
                } as T
            }

            is IndexHealth<*> -> {
                indexRows(part, frame).let { Unit as T }
            }
        }

    /**
     * The value of [part] for an inline read on [frame]: from the rows the graph settled or resolved when they are current
     * at its revision under the part's prefix, and otherwise from the part's definition, each row computed for this read
     * alone. It settles, resolves and commits nothing.
     */
    @Suppress("UNCHECKED_CAST")
    private fun <T> inlinePart(
        part: DerivedPart<E, T>,
        frame: Frame,
    ): T {
        val quiet = frame.withoutRecording()
        return when (part) {
            is DerivedRows<*, *, *, *> -> {
                inlineRows(part.table.of(), part.prefix, quiet) as T
            }

            is DerivedKeys<*, *, *, *> -> {
                inlineRows(part.table.of(), part.prefix, quiet).keys as T
            }

            is IndexRow<*, *, *, *> -> {
                inlineFilings(part.table.ofIndex(), quiet)[part.key] as T
            }

            is IndexRows<*, *, *, *> -> {
                val index = part.table.ofIndex<E>()
                inlineFilings(index, quiet).filterKeys { index.pathOf(it).startsWith(part.prefix) } as T
            }

            is IndexKeys<*, *> -> {
                val index = part.table.ofIndex<E>()
                inlineFilings(index, quiet).keys.filterTo(HashSet()) { index.pathOf(it).startsWith(part.prefix) } as T
            }

            is IndexHealth<*> -> {
                inlineFilings(part.table.ofIndex(), quiet).let { Unit as T }
            }
        }
    }

    /** The rows of [table] under [prefix] for an inline read: settled ones when current, else derived for this read. */
    private fun inlineRows(
        table: EachTable<E, *, *, *>,
        prefix: List<Any>,
        quiet: Frame,
    ): Map<Any, Any> {
        val current =
            synchronized(maps) {
                ensureCurrent(quiet.revision)
                settled[table]?.takeIf { state ->
                    resolvedAt == quiet.revision && !state.whole && state.pending.none { table.pathOf(it).startsWith(prefix) }
                }
            }
        if (current != null) return current.rows.under(prefix) { table.pathOf(it) }
        val rows = LinkedHashMap<Any, Any>()
        for ((key, row) in fetch(table.any.source.rows(prefix), quiet)) {
            if (!table.any.covers(key, row)) continue
            fetch(RowOf(table.any, key), quiet)?.let { rows[key] = it }
        }
        return rows
    }

    /**
     * The rows of [index] for an inline read: resolved ones when current, else filed for this read from every source row.
     * It fails as the index would while a source row's entries fail.
     */
    private fun inlineFilings(
        index: IndexTable<E, *, *, *, *>,
        quiet: Frame,
    ): Map<Any, Map<Any, Any>> {
        val current =
            synchronized(maps) {
                ensureCurrent(quiet.revision)
                indexed[index]?.takeIf { state -> resolvedAt == quiet.revision && !state.whole && state.pending.isEmpty() }
            }
        if (current != null) {
            current.failed.values
                .firstOrNull()
                ?.let { throw it }
            return current.rows
        }
        val rows = LinkedHashMap<Any, MutableMap<Any, Any>>()
        for (key in fetch(index.anyIndex.source.rows(), quiet).keys) {
            for ((filed, value) in fetch(EntriesOf(index.anyIndex, key), quiet)) rows.getOrPut(filed) { LinkedHashMap() }[key] = value
        }
        return rows
    }

    /**
     * Makes each of [keys] demanded once more. A key that becomes demanded opens when it is an input and demands what it
     * is answered from: a result what it read, a table part its source part and the row results under it. Called under
     * the lock.
     */
    private fun need(keys: Collection<GraphKey<*>>) {
        val pending = ArrayDeque(keys)
        while (pending.isNotEmpty()) {
            val key = pending.removeLast()
            val count = (demands.needs[key] ?: 0) + 1
            demands.needs[key] = count
            if (count > 1) continue
            demands.ended.remove(key)
            when (key) {
                is InputKey<*, *> -> demands.opened(key)
                is Query<*, *> -> memos[key]?.let { pending += it.dependencies }
                is DerivedPart<*, *> -> pending += joinPart(key)
            }
        }
    }

    /**
     * Makes each of [keys] demanded once less. A key no longer demanded stops demanding what it is answered from, and
     * starts its grace when it is an open input or, in a graph that forgets, a result. The members of a group of queries
     * that read each other count each other, so a group that only its own members still demand ends as one. Called under
     * the lock.
     */
    private fun unneed(keys: Collection<GraphKey<*>>) {
        val pending = ArrayDeque(keys)
        while (pending.isNotEmpty()) {
            val key = pending.removeLast()
            val count = demands.needs.getValue(key) - 1
            if (count > 0) {
                demands.needs[key] = count
                val group = (key as? Query<*, *>)?.let { memos[it]?.cycle }
                if (group != null && heldOnlyWithin(group)) pending += endGroup(group)
                continue
            }
            demands.needs.remove(key)
            pending += endDemand(key)
        }
    }

    /**
     * Ends the demand of [key], no longer demanded: an open input starts its grace, a result starts its grace in a graph
     * that forgets, and a table part leaves its table. Gives what it was answered from. Called under the lock.
     */
    private fun endDemand(key: GraphKey<*>): Collection<GraphKey<*>> =
        when (key) {
            is InputKey<*, *> -> {
                if (key in demands.open) demands.end(key)
                emptyList()
            }

            is Query<*, *> -> {
                val memo = memos[key]
                if (memo != null && demands.policy.forgets) demands.end(key)
                memo?.dependencies.orEmpty()
            }

            is DerivedPart<*, *> -> {
                demands.partsOf[key.table]?.remove(key)
                demands.members.remove(key).orEmpty()
            }
        }

    /**
     * Whether every demand left on the members of [group] comes from its own members reading each other: no observer
     * and no reader outside the group reaches it any more. Called under the lock.
     */
    private fun heldOnlyWithin(group: Set<GraphKey<*>>): Boolean {
        val within = HashMap<GraphKey<*>, Int>()
        for (member in group) {
            if (member !in demands.needs) continue
            memos[member]?.dependencies?.forEach { if (it in group) within.merge(it, 1, Int::plus) }
        }
        return group.all { member -> (demands.needs[member] ?: 0) == (within[member] ?: 0) }
    }

    /**
     * Ends the demand of every member of [group] at once, as [unneed] ends one key's, and gives what they read outside
     * the group, which each demanded once. Called under the lock.
     */
    private fun endGroup(group: Set<GraphKey<*>>): List<GraphKey<*>> {
        val outside = ArrayList<GraphKey<*>>()
        for (member in group) {
            if (demands.needs.remove(member) == null) continue
            val memo = memos[member] ?: continue
            if (demands.policy.forgets) demands.end(member)
            memo.dependencies.filterTo(outside) { it !in group }
        }
        return outside
    }

    /**
     * Records [part] as demanded and gives what it is answered from: its source's part under the same prefix and every
     * row result under it, the whole source and every filing result for an index, since any source row may file anywhere.
     * Called under the lock.
     */
    private fun joinPart(part: DerivedPart<*, *>): Set<GraphKey<*>> {
        val members = LinkedHashSet<GraphKey<*>>()
        when (val table = part.table) {
            is EachTable<*, *, *, *> -> {
                val each = table.of<E>()
                val prefix = part.prefix
                members += if (part is DerivedKeys<*, *, *, *>) each.any.source.keys(prefix) else each.any.source.rows(prefix)
                keysUnder(each.any.source, prefix).mapNotNullTo(members) { key -> RowOf(each.any, key).takeIf { it in memos } }
            }

            is IndexTable<*, *, *, *, *> -> {
                val index = table.ofIndex<E>()
                members += index.anyIndex.source.rows()
                keysUnder(index.anyIndex.source, emptyList()).mapNotNullTo(members) { key ->
                    EntriesOf(index.anyIndex, key).takeIf {
                        it in
                            memos
                    }
                }
            }
        }
        demands.members[part] = members
        demands.partsOf.getOrPut(part.table) { HashSet() } += part
        return members
    }

    /** The keys of [table] under [prefix] as this graph holds them now, without reading through it. Called under the lock. */
    private fun keysUnder(
        table: Table<E, *, *>,
        prefix: List<Any>,
    ): Collection<Any> =
        when (table) {
            is InputTable<E, *, *> -> {
                table.readUnder(state.environment, prefix).keys
            }

            is EachTable<E, *, *, *> -> {
                settled[table]
                    ?.rows
                    ?.under(prefix) { table.pathOf(it) }
                    ?.keys
                    .orEmpty()
            }

            is IndexTable<E, *, *, *, *> -> {
                indexed[table]
                    ?.rows
                    ?.keys
                    ?.filter { table.pathOf(it).startsWith(prefix) }
                    .orEmpty()
            }

            else -> {
                emptyList()
            }
        }

    /**
     * Follows a result installed at [key] in place of [before] in the demand: a demanded result now demands what it reads
     * now and no longer what only its last result read; a row or filing result that appears under a demanded table part
     * joins it; a result nothing demands starts its grace in a graph that forgets. Called under the lock.
     */
    private fun demandInstalled(
        key: GraphKey<*>,
        before: Memo?,
        memo: Memo,
    ) {
        if (key in demands.needs) {
            if (before?.edges !== memo.edges) {
                val earlier = before?.dependencies.orEmpty()
                val later = memo.dependencies
                need(later - earlier)
                unneed(earlier - later)
            }
        } else if (demands.policy.forgets) {
            demands.end(key)
        }
        if (before == null && demands.partsOf.isNotEmpty()) joinParts(key)
    }

    /** Adds [key], a row or filing result that just appeared, to every demanded part of its table it sits under. Called under the lock. */
    private fun joinParts(key: GraphKey<*>) {
        val (table, path) =
            when (key) {
                is RowOf<*, *, *, *> -> key.table to key.table.of<E>().pathOf(key.key)
                is EntriesOf<*, *, *, *, *> -> key.index to null
                else -> return
            }
        val parts = demands.partsOf[table] ?: return
        for (part in parts) {
            if (path != null && !path.startsWith(part.prefix)) continue
            if (demands.members.getValue(part).add(key)) need(listOf(key))
        }
    }

    /**
     * Ends the grace of every key whose grace passed and that is still not demanded: an input closes, and in a graph that
     * forgets a result is dropped, its readers marked as if it changed, so a kept reader reads it again. Runs as a revision
     * starts, so no read of an older revision can store a result that read what is dropped. Called under the lock.
     */
    private fun endGraces(work: GraphWork) {
        if (demands.ended.isEmpty()) return
        val dropped = ArrayList<GraphKey<*>>()
        val entries = demands.ended.entries.iterator()
        while (entries.hasNext()) {
            val (key, mark) = entries.next()
            if (mark.elapsedNow() < demands.policy.grace) break
            entries.remove()
            if (key !in demands.needs && graceEnded(key)) dropped += key
        }
        if (dropped.isNotEmpty()) markReadersOf(dropped, work)
    }

    /** Closes [key] when it is an input, or drops it when it is a result this graph forgets; true when it was dropped. */
    private fun graceEnded(key: GraphKey<*>): Boolean =
        when (key) {
            is InputKey<*, *> -> false.also { demands.closed(key) }
            is Query<*, *> -> demands.policy.forgets && drop(key)
            is DerivedPart<*, *> -> false
        }

    /** Drops the result of [key] and the edges it read, as if it was never computed. Called under the lock. */
    private fun drop(key: GraphKey<*>): Boolean {
        val memo = memos[key] ?: return false
        memos = memos.remove(key)
        readers = readers.replacing(memo.edges, emptyList())
        if (key in dirty) {
            marked = marked.removeAll(memo.edges)
            dirty = dirty.remove(key)
        }
        volatiles = volatiles.remove(key)
        return true
    }

    /**
     * Forgets what each key is demanded through, for a change that replaces the results it was counted from, and gives
     * the keys that were demanded. [needAgain] counts it again from the observers. Called under the lock.
     */
    private fun clearNeeds(): Set<GraphKey<*>> {
        val demanded = demands.needs.keys.toSet()
        demands.needs.clear()
        demands.members.clear()
        demands.partsOf.clear()
        return demanded
    }

    /**
     * Counts the demand again from the observers over the results this graph holds now, and starts the grace of each key
     * of [before] that is no longer demanded. Called under the lock.
     */
    private fun needAgain(before: Set<GraphKey<*>>) {
        need(demands.observers.flatMap { (key, count) -> List(count) { key } })
        for (key in before) {
            if (key is InputKey<*, *> && key !in demands.needs && key in demands.open) demands.end(key)
        }
        // A merge takes a fork's results whole, never through install, so a graph that forgets starts the grace of every
        // result it does not demand now and was not already waiting out.
        if (demands.policy.forgets) {
            for (key in memos.keys) if (key !in demands.needs && key !in demands.ended) demands.end(key)
        }
    }

    /**
     * The rows of [part]'s index at [frame]'s revision, after recording a read of its health: it fails with the failure of
     * a source row whose entries failed. An index read while an index resolves must be the source of the one resolving.
     */
    private fun indexRows(
        part: DerivedPart<*, *>,
        frame: Frame,
    ): PersistentMap<Any, PersistentMap<Any, Any>> {
        val index = part.table.ofIndex<E>()
        readsNoOtherIndex(setOf(index), part, frame)
        if (part !is IndexHealth<*>) follow(IndexHealth(index), frame)
        val state = resolvedState(index, frame)
        state.failed.values
            .firstOrNull()
            ?.let { throw it }
        return state.rows
    }

    /** The state of [index] in this graph, resolved now when it never was: an index nobody read has no reader to mark. */
    private fun resolvedState(
        index: IndexTable<E, *, *, *, *>,
        frame: Frame,
    ): Resolved {
        if (indexStateOf(index).whole) resolve(index, frame.withoutRecording())
        return indexStateOf(index)
    }

    /**
     * Resolves every index this graph knows with rows pending, sources first, at the first read of [frame]'s revision and
     * before it reads anything else, so the readers of an index row a changed source row starts or stops filing under are
     * marked before anything reads them.
     */
    private fun resolveIndexes(frame: Frame) {
        if (resolvedAt == frame.revision) return
        // One resolve at a time: a second first read waits for it, so nothing reads before the readers of what changed are
        // marked. Never taken under another lock.
        synchronized(resolveLock) {
            if (resolvedAt == frame.revision) return
            val known = synchronized(maps) { indexed.keys.toList() }
            for (index in known.sortedBy { it.depth }) resolve(index, frame)
            synchronized(maps) { if (state.revision == frame.revision) resolvedAt = frame.revision }
        }
    }

    /**
     * Files again the source rows of [index] pending since it last resolved, every row on its first resolve, and commits
     * what changed. A row whose entries fail keeps what it filed before and stays pending, and the index fails until it
     * files again.
     */
    private fun resolve(
        index: IndexTable<E, *, *, *, *>,
        frame: Frame,
    ) {
        val state = indexStateOf(index)
        val keys =
            synchronized(maps) {
                ensureCurrent(frame.revision)
                if (state.resolvedAt == frame.revision) return
                if (state.whole) null else state.pending.toList()
            } ?: sourceKeys(index.source, frame)
        val filing = frame.resolvingIndex(index)
        val entries = keys.map { key -> key to filed { fetch(EntriesOf(index.anyIndex, key), filing) } }
        commitIndex(index, entries, frame.revision, frame.work)
    }

    /**
     * Takes the [entries] of [index]'s source rows at [revision]: updates the index rows each changed, their revisions,
     * health and change log, and marks their readers and the tables over them. Called once per revision; a second
     * resolve of the same revision finds every row equal.
     */
    private fun commitIndex(
        index: IndexTable<E, *, *, *, *>,
        entries: List<Pair<Any, Result<Map<Any, Any>>>>,
        revision: Long,
        work: GraphWork,
    ) {
        synchronized(maps) {
            ensureCurrent(revision)
            commitFilings(index, entries, revision, work, resolvedAt = revision)
        }
    }

    /**
     * Takes the [entries] of [index]'s source rows as of [revision], marks the readers of the rows they changed on [work],
     * and notes the index resolved at [resolvedAt]. Called under the lock.
     */
    private fun commitFilings(
        index: IndexTable<E, *, *, *, *>,
        entries: List<Pair<Any, Result<Map<Any, Any>>>>,
        revision: Long,
        work: GraphWork,
        resolvedAt: Long,
    ) {
        run {
            journal?.filed?.getOrPut(index) { HashSet() }?.addAll(entries.map { it.first })
            val before = indexed.getValue(index)
            if (before.whole) journal?.whole?.add(index)
            addTableOver(index.source, index)
            val touched = HashMap<Any, Boolean>()
            var state = before
            for ((key, result) in entries) state = state.file(key, result, touched)
            val parts = ArrayList<DerivedPart<E, *>>()
            for ((key, appearedOrWent) in touched) {
                val path = index.pathOf(key)
                parts += IndexRow(index.anyIndex, key)
                for (prefix in path.prefixes) {
                    parts += IndexRows(index.anyIndex, prefix)
                    if (appearedOrWent) parts += IndexKeys(index.anyIndex, prefix)
                }
                logs.getOrPut(index) { ChangeLog(logFloor) }.add(LoggedChange(revision, key, path), limits.maxChanges)
            }
            if (state.failed.isNotEmpty() || before.failed.isNotEmpty()) parts += IndexHealth(index)
            partChangedAt = partChangedAt.mutate { changed -> parts.forEach { changed[it] = revision } }
            indexed = indexed.put(index, state.copy(whole = false, resolvedAt = resolvedAt))
            written?.add(Write.Committed(index, entries.map { it.first }, parts))
            markReadersOf(parts, work, touched.keys.map { index to it })
        }
    }

    /** The state of [index] in this graph as it stands; an index nobody resolved yet starts with every source row to file. */
    private fun indexStateOf(index: IndexTable<E, *, *, *, *>): Resolved =
        synchronized(maps) {
            indexed[index]
                ?: Resolved(persistentHashMapOf(), persistentHashMapOf(), persistentHashMapOf(), persistentHashSetOf(), whole = true)
                    .also { indexed = indexed.put(index, it) }
        }

    /** The rows of [table] under [prefix], settled at [frame]'s revision. */
    private fun settledRows(
        table: EachTable<E, *, *, *>,
        prefix: List<Any>,
        frame: Frame,
    ): Map<Any, Any> {
        settle(table, frame.withoutRecording())
        val (rows, indexes) = synchronized(maps) { settled.getValue(table).let { it.rows to it.indexes } }
        readsNoOtherIndex(indexes, table, frame)
        return rows.under(prefix) { table.pathOf(it) }
    }

    private fun <T> fetch(
        key: GraphKey<T>,
        frame: Frame,
    ): T {
        frame.ensureCurrent()
        // Recorded before the read: a caller that catches the read's failure must rerun once the failure clears.
        frame.record(key)
        try {
            @Suppress("UNCHECKED_CAST")
            return when (key) {
                is InputKey<*, *> -> {
                    (key as InputKey<E, T>).read(frame.snapshot.environment)
                }

                is Query<*, *> -> {
                    fetchQuery(key as Query<E, T>, frame)
                }

                is DerivedPart<*, *> -> {
                    if (frame.overlay != null) inlinePart(key as DerivedPart<E, T>, frame) else derivedPart(key as DerivedPart<E, T>, frame)
                }
            }
        } finally {
            frame.saw(key)
        }
    }

    private fun <T> fetchQuery(
        query: Query<E, T>,
        frame: Frame,
    ): T {
        // A read of a query this read is still running, or ran as a member of a group whose first member still runs,
        // closes a loop. It answers with the query's recovery value for the loop found so far; the whole group takes its
        // final values once its first member finishes.
        frame.stack.openVisit(query)?.let { visit -> return query.onCycle(frame.stack.loopTo(visit)) }
        while (true) {
            val found = lookup(query, frame)
            if (found?.current == true) {
                frame.joinCycle(found.memo.cycle)
                readsNoOtherIndex(found.memo.indexes, query, frame)
                @Suppress("UNCHECKED_CAST")
                return found.memo.value as T
            }
            // An inline read claims nothing: claims are state of the graph, and what it computes is its own.
            if (frame.overlay != null) return cleanOrComputeOnStack(query, found, frame)
            if (frame.stack.runs?.invoke(query) == false) throw RunRefused()
            // Null once another read brought the query up to date since this one looked, so it looks again.
            val flight = takeOff(query, found?.memo, frame) ?: continue
            try {
                return cleanOrComputeOnStack(query, found, frame)
            } finally {
                land(query, flight)
            }
        }
    }

    /**
     * Claims [query] for [frame]'s read and returns the claim, or waits until the read that claimed it at this revision
     * lands and returns null. It also returns null when the graph no longer holds [found], what this read is about to
     * clean: storing another result clears the marks of the one before, which would then look unchanged. A wait that
     * would close a cycle of waits, where the claiming read waits for this one directly or through others, is not
     * taken: this read cleans or computes the query itself, so the cycle comes back to this read's own stack and is a
     * cycle there, never a deadlock. No other read can hold a claim while this graph resolves its indexes at a
     * revision, since every read waits for that before it starts, so the resolve never waits.
     */
    private fun takeOff(
        query: Query<E, *>,
        found: Memo?,
        frame: Frame,
    ): Flight? {
        val reader = frame.stack
        val claimed =
            synchronized(maps) {
                ensureCurrent(frame.revision)
                if (memos[query] !== found) return null
                val claimed = flights[query]
                // A claim of an older revision belongs to a read that can no longer store.
                if (claimed == null || claimed.revision != frame.revision) {
                    return Flight(reader, frame.revision).also { flights[query] = it }
                }
                if (waitsFor(claimed.owner, reader)) return Flight.UNCLAIMED
                if (reader.runs != null) throw RunRefused()
                waiting[reader] = claimed
                claimed
            }
        try {
            claimed.landed.await()
        } finally {
            synchronized(maps) { waiting.remove(reader) }
        }
        return null
    }

    /** Whether [owner] waits for [reader], directly or through the reads it waits for. Called under the lock. */
    private fun waitsFor(
        owner: RunningQueries,
        reader: RunningQueries,
    ): Boolean {
        val seen = HashSet<RunningQueries>()
        var next: RunningQueries? = owner
        while (next != null && seen.add(next)) {
            if (next === reader) return true
            next = waiting[next]?.owner
        }
        return false
    }

    /** Ends [flight], whatever its read did, and lets the reads that wait for it look again. */
    private fun land(
        query: Query<E, *>,
        flight: Flight,
    ) {
        synchronized(maps) { flights.remove(query, flight) }
        flight.landed.countDown()
    }

    /**
     * Cleans or computes [query] with it on the read's stack, and settles where its result goes: a query in no group stores
     * it; a member of a group whose first member still runs keeps it open and answers what it found, which only other
     * members read; and the first member of a group, once it finishes, gives every member its recovery value. So every
     * member computes in full and reads everything it would read alone, which finds the whole group of queries that read
     * each other, after Tarjan, and not only the first loop met.
     */
    private fun <T> cleanOrComputeOnStack(
        query: Query<E, T>,
        found: Found?,
        frame: Frame,
    ): T {
        // Pushed before cleaning too, so a dependency that reads back while it is cleaned closes a loop, never an unbounded
        // recursion.
        val running = frame.push(query)
        val visit = frame.stack.innermost
        try {
            // Cleaning recurses as deep as computing, so both run on a sufficient stack.
            val ran =
                runCatching { onSufficientStack(running.depth) { cleanOrCompute(query, found?.memo, running, visit) } }
                    .getOrElse { failure ->
                        when (failure) {
                            is CycleMember -> {
                                throw failure
                            }

                            is QueryControl -> {
                                frame.stack.drop(visit)
                                throw failure
                            }

                            // Its own failure, which failing stored; a group still gives it its recovery value.
                            else -> {
                                Ran(null, running.edges(query), null, failure)
                            }
                        }
                    }
            return settle(query, visit, ran, found?.memo, running, frame)
        } catch (member: CycleMember) {
            frame.stack.drop(visit)
            if (query !in member.members) throw member
            // It stopped at its first read of the group, so its reads are partial and it reruns when next needed.
            val recovered = recover(query, member.members, found?.memo, running.edges(query), frame, partial = true)
            frame.joinCycle(member.members)
            return recovered
        } finally {
            frame.pop()
        }
    }

    /** Stores, keeps open or groups what [query] ran to, as [cleanOrComputeOnStack] says. */
    private fun <T> settle(
        query: Query<E, T>,
        visit: Visit,
        ran: Ran,
        before: Memo?,
        running: Frame,
        frame: Frame,
    ): T {
        if (visit.isMember) {
            // Its reader is in the group too and takes the value it ends with, its recovery value, whatever it computed
            // or however it failed, so what the reader reads next never depends on which member the read met first.
            visit.finished = Finished(query, before, ran.edges)
            return query.onCycle(frame.stack.loopFrom(visit.low))
        }
        val group = frame.stack.close(visit)
        if (group == null) {
            ran.memo?.let { store(query, it, running) }
            return ran.result<T>().also { readsNoOtherIndex(memoOf(query)?.indexes.orEmpty(), query, frame) }
        }
        val members = group.mapTo(LinkedHashSet(group.size)) { it.key }
        group.forEach { member ->
            if (member !== visit) {
                val finished = checkNotNull(member.finished) { "A member of a group finished before its first member" }
                @Suppress("UNCHECKED_CAST")
                attempt { recover(finished.query as Query<E, Any?>, members, finished.before, finished.edges, frame) }
            }
        }
        return recover(query, members, before, ran.edges, frame)
    }

    /**
     * Stores the recovery value of [query] as a member of the group of [members], with the reads [edges] it made, which
     * are [partial] when it did not run in full. An equal recovery value keeps the revision it last changed at, so readers
     * outside the group stop there. A recovery that fails stores the failure.
     */
    private fun <T> recover(
        query: Query<E, T>,
        members: Set<GraphKey<*>>,
        before: Memo?,
        edges: List<Edge>,
        frame: Frame,
        partial: Boolean = false,
    ): T {
        val recovered =
            runCatching { query.onCycle(members) }.getOrElse { failure ->
                if (failure !is QueryControl) storeFailed(query, edges, frame)
                throw failure
            }
        val changedAt = if (before != null && before.cycle != null && before.value == recovered) before.changedAt else frame.revision
        store(query, Memo(recovered, edges, members, changedAt, frame.revision, indexes = indexesOf(edges), partial = partial), frame)
        return recovered
    }

    /** Cleans [memo], or the whole group it is a member of, or reruns [query], returning what it gives without storing it. */
    private fun <T> cleanOrCompute(
        query: Query<E, T>,
        memo: Memo?,
        running: Frame,
        visit: Visit,
    ): Ran {
        // An inline read never cleans: finding a result unchanged clears its marks, which is state of the graph.
        if (running.overlay != null) return compute(query, running)
        if (memo != null && !memo.isVolatile) cleaned(query, memo, running, visit)?.let { return it }
        return rerun(query, memo, running)
    }

    /** Runs [query]'s compute, from its earlier value when it updates one. */
    private fun <T> rerun(
        query: Query<E, T>,
        memo: Memo?,
        running: Frame,
    ): Ran {
        if (query is IncrementalQuery<E, T> && memo != null && !memo.isVolatile && memo.value !== FAILED) {
            @Suppress("UNCHECKED_CAST")
            return compute(query, running) { query.update(memo.value as T, memo.computedAt) }
        }
        return compute(query, running)
    }

    /**
     * What [memo], or the whole group it is a member of, gives when nothing it read changed, or null when [query] must
     * run. A clean that met a loop does not count, since cleaning is not reading: the query runs, as [afterLoop] says.
     */
    private fun <T> cleaned(
        query: Query<E, T>,
        memo: Memo,
        running: Frame,
        visit: Visit,
    ): Ran? {
        val group = memo.cycle
        val before = running.stack.reachOf(visit)
        val looked = ArrayList<GraphKey<*>>()
        val unchanged = if (group != null) cleanGroup(query, group, running) else clean(memo, running, looked)
        if (running.stack.entangles(visit)) return afterLoop(query, memo, running, visit, before, looked.takeIf { group == null })
        return when {
            !unchanged -> {
                null
            }

            group != null -> {
                keepGroup(query, memo, group, running)
            }

            else -> {
                // Two reads may clean one memo at once; only the one that clears its marks counts, so counts are repeatable.
                if (storeCleaned(query, memo, running)) running.work.cleaned(query)
                Ran(memo.value, memo.edges, null)
            }
        }
    }

    /**
     * Runs [query]'s compute and gives what it gives with the memo to store. An equal earlier value keeps the revision it
     * last changed at.
     */
    private fun <T> compute(
        query: Query<E, T>,
        running: Frame,
        body: context(QueryReads<E>) () -> T = { query.compute() },
    ): Ran {
        val before = memoOf(query)
        running.work.computed(query, kept = origin == null && running.overlay == null)
        val value = failing(query, running) { body(running) }
        val changedAt = before?.takeIf { !it.isVolatile && it.value == value }?.changedAt ?: running.revision
        val edges = running.edges(query)
        return Ran(value, edges, Memo(value, edges, null, changedAt, running.revision, indexes = indexesOf(edges)))
    }

    /**
     * Runs [query] after its clean met a loop. When the run reads every dependency the clean [looked] at, each loop the
     * clean met goes through reads the run made too, so what the clean found stands and the run's reads join it: a clean
     * that meets a loop deep down a long chain finds the loop once, not again at every level it cleaned through. When
     * the run reads less, or fails, or the clean was of a whole group ([looked] is null), the read forgets what the clean
     * found and null says the query runs again, finding the group from what it reads now.
     */
    private fun <T> afterLoop(
        query: Query<E, T>,
        memo: Memo,
        running: Frame,
        visit: Visit,
        before: Reach,
        looked: List<GraphKey<*>>?,
    ): Ran? {
        val ran =
            looked?.let {
                runCatching { rerun(query, memo, running) }.getOrElse { failure -> if (failure is QueryControl) throw failure else null }
            }
        if (ran != null && ran.edges.mapTo(HashSet()) { it.dependency }.containsAll(looked)) return ran
        running.stack.rewind(visit, before)
        running.forget()
        return null
    }

    /**
     * True when no dirty edge of [memo] reads a dependency that changed since the edge saw it, adding each dependency it
     * looks at to [looked]. Dirty edges are cleaned in read order, as compute reads, so a branch the query no longer takes
     * is never brought up to date for nothing. A dependency that fails counts as changed, so the caller recomputes and
     * meets the failure itself.
     */
    private fun clean(
        memo: Memo,
        frame: Frame,
        looked: MutableList<GraphKey<*>>,
    ): Boolean =
        cleanEdges(memo) { true }.all { edge ->
            looked += edge.dependency
            unchanged(edge, frame)
        }

    /**
     * True when no member of [group] read anything outside the group that changed since: then each member would read
     * what it read before and the group stays as it is, so an edit that never reaches it reruns none of it. Every member
     * ran in full, so its reads outside the group are all it depends on; reads inside the group give recovery values,
     * which change only with the group. A member that was stored apart since, or whose reads are partial, means the
     * group must be found again, and so does another member this read is still running: it is finding the group again
     * already, so [query] is in what it finds.
     */
    private fun cleanGroup(
        query: Query<E, *>,
        group: Set<GraphKey<*>>,
        frame: Frame,
    ): Boolean {
        if (group.any { it != query && frame.stack.openVisit(it) != null }) return false
        val members =
            group.map { key ->
                frame.work.walked(key)
                @Suppress("UNCHECKED_CAST")
                lookup(key as Query<E, *>, frame)?.memo?.takeIf { it.cycle === group && !it.isVolatile } ?: return false
            }
        val unchanged = members.all { member -> cleanEdges(member) { it.dependency !in group }.all { unchanged(it, frame) } }
        // Cleaning one member's reads can run another member anew, which then reads otherwise than the group did.
        return unchanged && group.zip(members).all { (key, member) -> memoOf(key) === member }
    }

    /** The dirty edges of [memo] that [accept] takes, read under the lock. */
    private inline fun cleanEdges(
        memo: Memo,
        crossinline accept: (Edge) -> Boolean,
    ): List<Edge> = synchronized(maps) { memo.edges.filter { it in marked && accept(it) } }

    /** Whether the dependency [edge] read is brought up to date without failing and has not changed since the edge saw it. */
    private fun unchanged(
        edge: Edge,
        frame: Frame,
    ): Boolean {
        val dependency = edge.dependency
        // Cleaning is not reading, so it records nothing on the running query.
        val failure =
            when (dependency) {
                is Query<*, *> -> attempt { fetch(dependency, frame.withoutRecording()) }
                is DerivedPart<*, *> -> attempt { bringCurrent(dependency, frame.withoutRecording()) }
                is InputKey<*, *> -> null
            }
        return failure == null && changedAtOf(dependency) == edge.seen
    }

    /** Keeps every member of [group] as it is, clearing their marks, and gives [query]'s value. */
    private fun <T> keepGroup(
        query: Query<E, T>,
        memo: Memo,
        group: Set<GraphKey<*>>,
        running: Frame,
    ): Ran {
        group.forEach { key -> memoOf(key)?.let { member -> storeCleaned(key, member, running) } }
        running.work.cleaned(query)
        return Ran(memo.value, memo.edges, null)
    }

    /** Settles the table of [part], so its revision is current at [frame]'s revision; an index resolved before any read. */
    private fun bringCurrent(
        part: DerivedPart<*, *>,
        frame: Frame,
    ) {
        val table = part.table
        if (table is EachTable<*, *, *, *>) settle(table.of(), frame)
    }

    /**
     * Fails when [frame] files an index and [read], which read [indexes], read an index other than that index's source:
     * an index resolves before anything reads, so an index read while filing could be one not resolved yet. It holds for
     * a result reused as it is just as for one computed now.
     */
    private fun readsNoOtherIndex(
        indexes: Set<IndexTable<*, *, *, *, *>>,
        read: Any,
        frame: Frame,
    ) {
        val resolving = frame.resolving ?: return
        val other = indexes.firstOrNull { it != resolving.source } ?: return
        error("An index reads no index but its source: $resolving read $other through $read")
    }

    /** The indexes the reads of [edges] read, directly or through the results and derived tables they read. */
    private fun indexesOf(edges: List<Edge>): Set<IndexTable<*, *, *, *, *>> {
        var found: MutableSet<IndexTable<*, *, *, *, *>>? = null
        for (edge in edges) {
            val more =
                when (val dependency = edge.dependency) {
                    is Query<*, *> -> {
                        memoOf(dependency)?.indexes.orEmpty()
                    }

                    is DerivedPart<*, *> -> {
                        when (val table = dependency.table) {
                            is IndexTable<*, *, *, *, *> -> setOf(table)
                            is EachTable<*, *, *, *> -> synchronized(maps) { settled[table]?.indexes }.orEmpty()
                            else -> emptySet()
                        }
                    }

                    is InputKey<*, *> -> {
                        emptySet()
                    }
                }
            if (more.isNotEmpty()) (found ?: HashSet<IndexTable<*, *, *, *, *>>().also { found = it }) += more
        }
        return found ?: emptySet()
    }

    /** The revision at which [key] last changed, as far as this graph knows it now. */
    @Suppress("UNCHECKED_CAST")
    private fun changedAtOf(key: GraphKey<*>): Long =
        when (key) {
            is InputKey<*, *>, is DerivedPart<*, *> -> partChangedAtOf(key)
            is Query<*, *> -> memoOf(key)?.changedAt ?: NEVER_CHANGED
        }

    private fun readsOf(
        key: Query<E, *>,
        stopAt: (GraphKey<*>) -> Boolean,
        frame: Frame,
    ): Set<GraphKey<*>> {
        fetch(key, frame)
        val found = LinkedHashSet<GraphKey<*>>()
        val pending = ArrayDeque<Query<E, *>>(listOf(key))
        while (pending.isNotEmpty()) {
            for (dependency in currentDependencies(pending.removeLast(), frame)) {
                @Suppress("UNCHECKED_CAST")
                if (!found.add(dependency)) continue
                frame.work.walked(dependency)
                if (dependency is Query<*, *> && !stopAt(dependency)) pending += dependency as Query<E, *> else follow(dependency, frame)
            }
        }
        return found
    }

    /**
     * The direct dependencies of [query] at the frame's revision. A query that fails keeps the reads it made before it
     * failed.
     */
    private fun currentDependencies(
        query: Query<E, *>,
        frame: Frame,
    ): List<GraphKey<*>> {
        frame.ensureCurrent()
        lookup(query, frame)?.takeIf { it.current }?.let { found -> return found.memo.edges.map { it.dependency } }
        attempt { fetch(query, frame.walking()) }
        return (frame.overlay?.memos?.get(query) ?: memoOf(query))?.edges?.map { it.dependency }.orEmpty()
    }

    /**
     * The memo of [key] and whether it is current at [revision]: no dirty edge, and for a failure or a member whose reads
     * are partial, computed at [revision]. A failure is never current, so a read tries again.
     */
    private fun lookup(
        key: Query<E, *>,
        frame: Frame,
    ): Found? {
        frame.overlay?.memos?.get(key)?.let { memo ->
            ensureCurrent(frame.revision)
            return Found(memo, memo.value !== FAILED)
        }
        val revision = frame.revision
        return synchronized(maps) {
            ensureCurrent(revision)
            memos[key]?.let { memo ->
                // An inline read resolves no index, and only resolving marks the readers of an index row that changed.
                val resolved = frame.overlay == null || memo.indexes.isEmpty() || resolvedAt == revision
                Found(memo, resolved && isCurrent(key, memo, revision))
            }
        }
    }

    /** Called under the lock. */
    private fun isCurrent(
        key: GraphKey<*>,
        memo: Memo,
        revision: Long,
    ): Boolean {
        if (memo.value === FAILED || key in dirty) return false
        if (memo.isVolatile && memo.computedAt != revision) return false
        return true
    }

    private fun memoOf(key: GraphKey<*>): Memo? = synchronized(maps) { memos[key] }

    private fun partChangedAtOf(key: GraphKey<*>): Long = synchronized(maps) { partChangedAt[key] } ?: NEVER_CHANGED

    /**
     * Clears the marks of [memo] found unchanged at the frame's revision. advance and reset swap the revision under the
     * same lock, so a clean overtaken by an advance never clears a mark of the newer revision. Returns whether it cleared
     * any.
     */
    private fun storeCleaned(
        key: GraphKey<*>,
        memo: Memo,
        frame: Frame,
    ): Boolean =
        synchronized(maps) {
            ensureCurrent(frame.revision)
            if (memos[key] !== memo || key !in dirty) return false
            journal?.memos?.add(key)
            written?.add(Write.Result(key))
            marked = marked.removeAll(memo.edges)
            dirty = dirty.remove(key)
            true
        }

    /** The only write of a computed memo. advance and reset swap the revision under the same lock, so a stale run never stores. */
    private fun store(
        key: GraphKey<*>,
        memo: Memo,
        frame: Frame,
    ) {
        frame.overlay?.let { overlay ->
            overlay.memos[key] = memo
            return
        }
        synchronized(maps) {
            ensureCurrent(frame.revision)
            install(key, memo)
        }
    }

    /** Puts [memo], none of whose edges is marked, in place of whatever [key] held. Called under the lock. */
    private fun install(
        key: GraphKey<*>,
        memo: Memo,
    ) {
        val before = memos[key]
        journal?.memos?.add(key)
        written?.add(Write.Result(key))
        memos = memos.put(key, memo)
        if (before != null && key in dirty) {
            marked = marked.removeAll(before.edges)
            dirty = dirty.remove(key)
        }
        if (before?.edges !== memo.edges) readers = readers.replacing(before?.edges.orEmpty(), memo.edges)
        volatiles = if (memo.isVolatile) volatiles.add(key) else volatiles.remove(key)
        demandInstalled(key, before, memo)
    }

    /**
     * Runs [body], and stores [query] as failed when [body] fails with a failure of its own: never current, so the next
     * read tries again, and changed at this revision, so a reader that saw it reruns once it clears, even when the value it
     * returns to equals the old one. The failure keeps the reads it made, so an advance still reaches it.
     */
    private inline fun <T> failing(
        query: Query<E, *>,
        running: Frame,
        body: () -> T,
    ): T =
        runCatching(body).getOrElse { failure ->
            if (failure !is QueryControl) {
                storeFailed(query, running.edges(query), running)
            }
            throw failure
        }

    /** Stores [query] as failed at [revision] with the reads [edges] it made, unless the graph moved on. */
    private fun storeFailed(
        query: Query<E, *>,
        edges: List<Edge>,
        frame: Frame,
    ) {
        val revision = frame.revision
        frame.overlay?.let { overlay ->
            overlay.memos[query] = Memo(FAILED, edges, null, revision, revision)
            return
        }
        synchronized(maps) {
            if (state.revision == revision && origin?.stale != true) {
                install(query, Memo(FAILED, edges, null, revision, revision, indexes = indexesOf(edges)))
            }
        }
    }

    /**
     * What [QueryReads.changes] answers on [frame]: it records a read of the rows under [prefix], then lists the keys
     * logged since. A fork answers its base's log up to where it was forked, and its own. The two locks
     * are taken one after the other, never nested, since merge nests them the other way.
     */
    private fun <K : Any, V : Any> changes(
        table: Table<E, K, V>,
        prefix: List<Any>,
        since: Long,
        frame: Frame,
    ): Map<K, V?>? {
        followRows(table, prefix, frame)
        // An inline read keeps no derived rows to answer from, so it reads in full, as when the log forgot.
        if (frame.overlay != null) return null
        val own =
            synchronized(maps) {
                ensureCurrent(frame.revision)
                if (since < logFloor) return null
                val log = logs[table]
                if (log == null) emptyList() else log.since(since, prefix) ?: return null
            }
        val inherited = origin?.let { it.graph.logged(table, prefix, since, it.revision) ?: return null }.orEmpty()
        ensureCurrent(frame.revision)
        @Suppress("UNCHECKED_CAST")
        return (inherited + own).associateWith { rowNow(table, it as K, frame) } as Map<K, V?>
    }

    /** What [QueryReads.mayHaveChanged] answers at [revision]. A fork adds its base's log, as [changes] does. */
    @Suppress("UNCHECKED_CAST")
    private fun <K : Any> mayHaveChanged(
        table: Table<E, K, *>,
        prefix: List<Any>,
        since: Long,
        revision: Long,
    ): Set<K>? {
        if (table is IndexTable<E, *, *, *, *>) return null
        val pending = (table as? EachTable<E, *, *, *>)?.let(::stateOf)
        val own =
            synchronized(maps) {
                ensureCurrent(revision)
                if (since < logFloor || pending?.whole == true) return null
                val log = logs[table]
                val logged = if (log == null) emptyList() else log.since(since, prefix) ?: return null
                logged + pending?.pending.orEmpty().filter { (table as EachTable<E, *, *, *>).pathOf(it).startsWith(prefix) }
            }
        val inherited = origin?.let { it.graph.logged(table, prefix, since, it.revision) ?: return null }.orEmpty()
        ensureCurrent(revision)
        return (inherited + own).toSet() as Set<K>
    }

    /** What [QueryReads.follow] does on [frame]: a derived table settles first, then the read of its rows is recorded. */
    private fun followRows(
        table: Table<E, *, *>,
        prefix: List<Any>,
        frame: Frame,
    ) {
        when {
            frame.overlay != null -> {}

            table is EachTable<E, *, *, *> -> {
                settle(table, frame.withoutRecording())
            }

            table is IndexTable<E, *, *, *, *> -> {
                readsNoOtherIndex(setOf(table), table.rows(prefix), frame)
                resolvedState(table, frame)
            }

            else -> {}
        }
        frame.work.read(table.rows(prefix))
        follow(table.rows(prefix), frame)
    }

    /** Records a read of [part] on [frame] without reading its value. */
    private fun follow(
        part: GraphKey<*>,
        frame: Frame,
    ) {
        frame.ensureCurrent()
        frame.record(part)
        frame.saw(part)
    }

    /** The row of [table] under [key] now, read without recording: a read of its rows covers it. */
    @Suppress("UNCHECKED_CAST")
    private fun <K : Any, V : Any> rowNow(
        table: Table<E, K, V>,
        key: K,
        frame: Frame,
    ): V? =
        when (table) {
            is InputTable<E, K, V> -> table.read(frame.snapshot.environment, key)
            is EachTable<E, *, *, *> -> synchronized(maps) { settled.getValue(table).rows[key, table.pathOf(key)] } as V?
            is IndexTable<E, *, *, *, *> -> synchronized(maps) { indexed.getValue(table).rows[key] } as V?
            else -> error("A table is an input table, a derived table or an index, not $table")
        }

    /**
     * The keys of [table] under [prefix] this graph, and the graphs it was forked from up to where it was forked, logged
     * after [since] and up to [until], oldest first, or null when it no longer knows that far back.
     */
    private fun logged(
        table: Table<E, *, *>,
        prefix: List<Any>,
        since: Long,
        until: Long,
    ): List<Any>? {
        val own =
            synchronized(maps) {
                val log = logs[table]
                when {
                    since < logFloor -> null
                    log == null -> emptyList()
                    else -> log.since(since, prefix, until)
                }
            } ?: return null
        val inherited = origin?.let { it.graph.logged(table, prefix, since, minOf(until, it.revision)) ?: return null }.orEmpty()
        return inherited + own
    }

    private fun ensureCurrent(revision: Long) {
        if (state.revision != revision || origin?.stale == true) throw StaleRevision()
    }

    /** Every [STACK_SEGMENT] nested queries, and at the first query on a thread outside the pool, the next one runs on a fresh large stack. */
    private inline fun <T> onSufficientStack(
        depth: Int,
        crossinline body: () -> T,
    ): T = if (depth % STACK_SEGMENT != 0 && DeepStacks.isCurrent()) body() else DeepStacks.run { body() }

    /** Where a fork was made: from [graph] at its [revision], after it was reset [resets] times. */
    private class Origin<E>(
        val graph: TrackedGraph<E>,
        val revision: Long,
        val resets: Long,
        /** How much of [graph]'s write log the fork already holds: what [graph] wrote at [revision] before the fork was made. */
        val position: Int,
    ) {
        /** Whether [graph], or a graph it was forked from, was reset since, so what the fork started from is gone. */
        val stale: Boolean get() = graph.resets != resets || graph.origin?.stale == true

        /** Whether [graph] is still where the fork was made, so a merge takes effect. Read under [graph]'s lock. */
        val current: Boolean get() = graph.state.revision == revision && !stale
    }

    /** Reads at [snapshot] counting on [work], each through the frame [frame] gives. */
    private abstract inner class ReadsAt(
        val snapshot: Snapshot<E>,
        val work: GraphWork,
    ) : QueryReads<E> {
        @UntrackedEnvironment
        override val environment: E get() = snapshot.environment

        override val revision: Long get() = snapshot.revision

        /** The frame a read through these reads runs on. */
        protected abstract fun frame(): Frame

        override fun <T> read(key: GraphKey<T>): T {
            work.read(key)
            try {
                return fetch(key, frame())
            } finally {
                demands.deliver()
            }
        }

        override fun ensureCurrent() = ensureCurrent(snapshot.revision)

        override fun readsOf(
            key: Query<E, *>,
            stopAt: (GraphKey<*>) -> Boolean,
        ): Set<GraphKey<*>> = readsOf(key, stopAt, frame())

        override fun <K : Any, V : Any> changes(
            table: Table<E, K, V>,
            prefix: List<Any>,
            since: Long,
        ): Map<K, V?>? = changes(table, prefix, since, frame())

        // Listing is a read: the indexes come up to date first, as for any read, so every row a change reaches is marked.
        override fun <K : Any> mayHaveChanged(
            table: Table<E, K, *>,
            prefix: List<Any>,
            since: Long,
        ): Set<K>? = frame().let { frame -> if (frame.overlay != null) null else mayHaveChanged(table, prefix, since, frame.revision) }

        override fun follow(
            table: Table<E, *, *>,
            prefix: List<Any>,
        ) = followRows(table, prefix, frame())
    }

    /** What a pinned [QueryReads] hands out: each read starts with an empty stack of running queries. */
    private inner class Pinned(
        snapshot: Snapshot<E>,
        work: GraphWork,
        private val runs: ((Query<*, *>) -> Boolean)? = null,
    ) : ReadsAt(snapshot, work) {
        /** A frame with no reader, after the graph resolved its indexes at this revision. */
        override fun frame(): Frame = Frame(snapshot, RunningQueries(runs = runs), null, work, null).also(::resolveIndexes)
    }

    /**
     * What an inline [QueryReads] hands out: each read starts with an empty stack, resolves no index, and keeps what it
     * computes in one overlay these reads share, never in the graph.
     */
    private inner class Inline(
        snapshot: Snapshot<E>,
        work: GraphWork,
    ) : ReadsAt(snapshot, work) {
        private val overlay = Overlay()

        override fun frame(): Frame = Frame(snapshot, RunningQueries(overlay), null, work, null)
    }

    /**
     * One step of a read: the queries running above it, where the running query records its reads and what each one saw,
     * if it does, and the query whose direct read this is, if any.
     */
    private inner class Frame(
        snapshot: Snapshot<E>,
        val stack: RunningQueries,
        private val recorded: LinkedHashMap<GraphKey<*>, Long>?,
        work: GraphWork,
        private val reader: Query<E, *>?,
        /** The index whose rows are filing on this frame, if any: it reads no index but its source. */
        val resolving: IndexTable<E, *, *, *, *>? = null,
    ) : ReadsAt(snapshot, work) {
        override fun frame(): Frame = this

        /** Where an inline read keeps what it computes; null for a read that stores in the graph. */
        val overlay: Overlay? get() = stack.overlay

        val depth: Int get() = stack.size

        fun record(key: GraphKey<*>) {
            recorded?.putIfAbsent(key, NEVER_CHANGED)
        }

        /** Remembers the revision at which [key] last changed, as the read just met it. */
        fun saw(key: GraphKey<*>) {
            if (recorded != null) recorded[key] = changedAtOf(key)
        }

        /** The edges of [query]'s reads, in read order, each with what it saw. */
        fun edges(query: Query<E, *>): List<Edge> = recorded?.map { (key, seen) -> Edge(query, key, seen) }.orEmpty()

        /** The frame of [query] running on top of this one. */
        fun push(query: Query<E, *>): Frame {
            stack.enter(query)
            return Frame(snapshot, stack, LinkedHashMap(), work, query, resolving)
        }

        fun pop() = stack.leave()

        /** Forgets the reads recorded so far, for a query that runs again from the start. */
        fun forget() {
            recorded?.clear()
        }

        /** The same reader, recording nothing: cleaning a dependency is not reading it. */
        fun withoutRecording(): Frame = Frame(snapshot, stack, null, work, reader, resolving)

        /** The frame the rows of [index] file on, recording nothing. */
        fun resolvingIndex(index: IndexTable<E, *, *, *, *>): Frame = Frame(snapshot, stack, null, work, reader, index)

        /** No reader: a walk of what a query read visits keys that query did not read directly. */
        fun walking(): Frame = Frame(snapshot, stack, null, work, null, resolving)

        /** A reader that is a member of [cycle] takes its own recovery value too. */
        fun joinCycle(cycle: Set<GraphKey<*>>?) {
            val reader = reader ?: return
            if (cycle != null && reader in cycle) throw CycleMember(cycle)
        }
    }

    private companion object {
        const val FIRST_REVISION = 1L
        const val NEVER_CHANGED = 0L
        const val STACK_SEGMENT = 32
    }
}

/**
 * The rows a derived table settled at, and the keys whose rows may have changed since. [whole] holds until its first
 * settle, which derives every row. Immutable, so a fork shares it with its base until either changes it.
 */
private data class Settled(
    val rows: PathRows,
    val pending: PersistentSet<Any>,
    val whole: Boolean,
    /** The indexes any of its rows ever read; it only grows, so a reader of the table is never judged too lightly. */
    val indexes: Set<IndexTable<*, *, *, *, *>> = emptySet(),
)

/**
 * What a fork wrote since it was made, so a merge keeps it as the fork's and replays its base's own writes only around
 * it. Only the fork's lock reads or writes it.
 */
private class Journal<E> {
    /** The keys of each derived table the fork derived. */
    val rows = HashMap<EachTable<E, *, *, *>, MutableSet<Any>>()

    /** The source keys of each index the fork filed. */
    val filed = HashMap<IndexTable<E, *, *, *, *>, MutableSet<Any>>()

    /** Every result the fork stored or found unchanged. */
    val memos = HashSet<GraphKey<*>>()

    /** The rows of each derived table and the source rows of each index the fork's own changes reached. */
    val pended = HashMap<Table<E, *, *>, MutableSet<Any>>()

    /** The derived tables and indexes the fork settled or resolved in full, whose every row is therefore its own. */
    val whole = HashSet<Table<E, *, *>>()

    /** Adds what [other] wrote, a fork this graph merged, to what this graph wrote. */
    fun absorb(other: Journal<E>) {
        other.rows.forEach { (table, keys) -> rows.getOrPut(table) { HashSet() }.addAll(keys) }
        other.filed.forEach { (index, keys) -> filed.getOrPut(index) { HashSet() }.addAll(keys) }
        memos += other.memos
        other.pended.forEach { (table, keys) -> pended.getOrPut(table) { HashSet() }.addAll(keys) }
        whole += other.whole
    }
}

/** One entry of a graph's write log, for a merge to replay onto a fork made before it. */
private sealed interface Write<E> {
    /** A result stored, or found unchanged, under [key]. */
    class Result<E>(
        val key: GraphKey<*>,
    ) : Write<E>

    /** The rows of a derived table, or the source rows of an index, committed under [keys], changing [parts]. */
    class Committed<E>(
        val table: Table<E, *, *>,
        val keys: List<Any>,
        val parts: List<DerivedPart<E, *>>,
    ) : Write<E>

    /** [table] found to derive from [source]. */
    class Over<E>(
        val source: Table<E, *, *>,
        val table: Table<E, *, *>,
    ) : Write<E>
}

/** All the bookkeeping of a graph, persistent, so a fork takes it as it stands in constant time. */
private class Book<E>(
    val results: ResultBook = ResultBook(),
    val tables: TableBook<E> = TableBook(),
)

/** The bookkeeping of stored results: each result, who reads what, which edges are marked, and when each part last changed. */
private class ResultBook(
    val memos: PersistentMap<GraphKey<*>, Memo> = persistentHashMapOf(),
    val readers: Readers = Readers(),
    val marked: PersistentSet<Edge> = persistentHashSetOf(),
    val dirty: PersistentMap<GraphKey<*>, Int> = persistentHashMapOf(),
    val volatiles: PersistentSet<GraphKey<*>> = persistentHashSetOf(),
    val partChangedAt: PersistentMap<GraphKey<*>, Long> = persistentHashMapOf(),
)

/** The bookkeeping of derived tables: the rows of each, the filings of each index, and which tables derive from each. */
private class TableBook<E>(
    val settled: PersistentMap<EachTable<E, *, *, *>, Settled> = persistentHashMapOf(),
    val indexed: PersistentMap<IndexTable<E, *, *, *, *>, Resolved> = persistentHashMapOf(),
    val tablesOver: PersistentMap<Table<E, *, *>, PersistentSet<Table<E, *, *>>> = persistentHashMapOf(),
)

/**
 * The rows of a derived table, grouped by the first element of their path, which names what they belong to, such as a
 * resource, so a read under a prefix looks only at the rows of its group, not at every row of the table. Persistent, so a
 * fork shares its base's rows until it changes them.
 */
private class PathRows(
    private val groups: PersistentMap<Any, PersistentMap<Any, Any>> = persistentHashMapOf(),
) {
    /** The row under [key], which sits at [path]. */
    operator fun get(
        key: Any,
        path: List<Any>,
    ): Any? = groups[path.group]?.get(key)

    /** These rows with [row] under [key], which sits at [path], or without it when [row] is null. */
    fun with(
        key: Any,
        path: List<Any>,
        row: Any?,
    ): PathRows {
        val group = path.group
        val before = groups[group] ?: persistentHashMapOf()
        val after = if (row == null) before.remove(key) else before.put(key, row)
        return PathRows(if (after.isEmpty()) groups.remove(group) else groups.put(group, after))
    }

    /** The key of every row. */
    val keys: Set<Any> get() = groups.values.flatMapTo(LinkedHashSet()) { it.keys }

    /** The rows whose path, as [pathOf] gives it, starts with [prefix]. */
    fun under(
        prefix: List<Any>,
        pathOf: (Any) -> List<Any>,
    ): Map<Any, Any> =
        if (prefix.isEmpty()) {
            groups.values.fold(LinkedHashMap()) { all, group -> all.apply { putAll(group) } }
        } else {
            groups[prefix.first()].orEmpty().filterKeys { pathOf(it).startsWith(prefix) }
        }

    private val List<Any>.group: Any get() = firstOrNull() ?: Unit
}

/**
 * The rows an index resolved at: index rows by key, what each source row [filed], the source rows whose entries
 * [failed], and the source keys pending since. [whole] holds until its first resolve, which files every source row.
 * Immutable, so a fork shares it with its base until either changes it.
 */
private data class Resolved(
    val rows: PersistentMap<Any, PersistentMap<Any, Any>>,
    val filed: PersistentMap<Any, Map<Any, Any>>,
    val failed: PersistentMap<Any, Throwable>,
    val pending: PersistentSet<Any>,
    val whole: Boolean,
    val resolvedAt: Long = NO_REVISION,
) {
    /**
     * These rows with what the source row under [key] files now: on a failure, it keeps what it filed and the row stays
     * pending; else it moves out of the index rows it left and into the ones it joined, noting in [touched] each index
     * key whose row changed and whether it appeared or went.
     */
    fun file(
        key: Any,
        result: Result<Map<Any, Any>>,
        touched: MutableMap<Any, Boolean>,
    ): Resolved {
        val entries = result.getOrElse { failure -> return copy(failed = failed.put(key, failure)) }
        val old = filed[key].orEmpty()
        if (old == entries) return copy(failed = failed.remove(key), pending = pending.remove(key))
        var rows = rows
        for (indexKey in old.keys + entries.keys) {
            if (old[indexKey] == entries[indexKey]) continue
            val before = rows[indexKey]
            val after =
                entries[indexKey]?.let { (before ?: persistentHashMapOf()).put(key, it) } ?: before?.remove(key)?.takeIf { it.isNotEmpty() }
            rows = if (after == null) rows.remove(indexKey) else rows.put(indexKey, after)
            touched[indexKey] = touched[indexKey] == true || (before == null) != (after == null)
        }
        return copy(
            rows = rows,
            filed = if (entries.isEmpty()) filed.remove(key) else filed.put(key, entries),
            failed = failed.remove(key),
            pending = pending.remove(key),
        )
    }
}

/** No revision yet. */
private const val NO_REVISION = -1L

/** Runs [body], the entries of one source row, holding its own failure as the result; graph control flow passes through. */
private inline fun filed(body: () -> Map<*, *>): Result<Map<Any, Any>> {
    @Suppress("UNCHECKED_CAST")
    val result = runCatching(body) as Result<Map<Any, Any>>
    val failure = result.exceptionOrNull()
    if (failure != null && (failure !is Exception || failure is CancellationException || failure is InterruptedException)) throw failure
    return result
}

@Suppress("UNCHECKED_CAST")
private val <E> IndexTable<E, *, *, *, *>.anyIndex: IndexTable<E, Any, Any, Any, Any> get() = this as IndexTable<E, Any, Any, Any, Any>

/** Where the index row under [key] sits in this index. */
private fun <E> IndexTable<E, *, *, *, *>.pathOf(key: Any): List<Any> = anyIndex.path(key)

@Suppress("UNCHECKED_CAST")
private fun <E> Table<*, *, *>.ofIndex(): IndexTable<E, *, *, *, *> = this as IndexTable<E, *, *, *, *>

/** How many indexes sit below this one through its sources; an index resolves after the ones below it. */
private val IndexTable<*, *, *, *, *>.depth: Int get() = (source as? IndexTable<*, *, *, *, *>)?.depth?.plus(1) ?: 0

/** How many derived tables and indexes sit below this table through its sources; a merge replays sources first. */
private val Table<*, *, *>.depth: Int
    get() =
        when (this) {
            is EachTable<*, *, *, *> -> source.depth + 1
            is IndexTable<*, *, *, *, *> -> (source as Table<*, *, *>).depth + 1
            else -> 0
        }

/** The table with its type arguments let go, for the keys the graph builds from untyped rows. */
@Suppress("UNCHECKED_CAST")
private val <E> EachTable<E, *, *, *>.any: EachTable<E, Any, Any, Any> get() = this as EachTable<E, Any, Any, Any>

/** Where the row under [key] sits in this table. */
private fun <E> EachTable<E, *, *, *>.pathOf(key: Any): List<Any> = any.path(key)

@Suppress("UNCHECKED_CAST")
private fun <E> EachTable<*, *, *, *>.of(): EachTable<E, *, *, *> = this as EachTable<E, *, *, *>

/** One row of a table that changed at [revision], with where it sits. */
private class LoggedChange(
    val revision: Long,
    val key: Any,
    val path: List<Any>,
)

/** The rows of one table that changed, oldest first. It knows every change after [floor], the revision of the last one it forgot. */
private class ChangeLog(
    var floor: Long,
) {
    val entries = ArrayDeque<LoggedChange>()

    fun add(
        entry: LoggedChange,
        limit: Int,
    ) {
        entries.addLast(entry)
        while (entries.size > limit) floor = entries.removeFirst().revision
    }

    /**
     * The keys under [prefix] that changed after [since] and up to [until], oldest first, or null when this log forgot some
     * of them.
     */
    fun since(
        since: Long,
        prefix: List<Any>,
        until: Long = Long.MAX_VALUE,
    ): List<Any>? {
        if (since < floor) return null
        val after = entries.asReversed().takeWhile { it.revision > since }
        return after.asReversed().filter { it.revision <= until && it.path.startsWith(prefix) }.map { it.key }
    }
}

/** A revision and the environment it reads. */
private class Snapshot<E>(
    val revision: Long,
    val environment: E,
)

/** The value of a memo whose query failed with a failure of its own. */
private object FAILED

/** The result of a lookup: a memo, and whether it is current at the revision asked about. */
private class Found(
    val memo: Memo,
    val current: Boolean,
)

/**
 * One read a query made: of [dependency], which last changed at revision [seen] when [reader] read it. Immutable and
 * equal only to itself, so the graph marks it by holding it in a set, and a fork shares it with its base.
 */
private class Edge(
    val reader: GraphKey<*>,
    val dependency: GraphKey<*>,
    val seen: Long,
)

/**
 * The edges that read each key. Most keys have one reader, held as the edge itself; a few are held in a list, which is
 * cheap to copy; past [LISTED] a persistent set, so changing the readers of a key that many results read, such as a table
 * every resource reads, stays cheap. Immutable, so a fork shares it with its base until either changes it.
 */
private class Readers(
    // An edge equals only itself, so a set or a list finds it by identity.
    private val byKey: PersistentMap<GraphKey<*>, Any> = persistentHashMapOf(),
) {
    /** The edges that read [key]. */
    fun of(key: GraphKey<*>): Collection<Edge> =
        @Suppress("UNCHECKED_CAST")
        when (val held = byKey[key]) {
            null -> emptyList()
            is Edge -> listOf(held)
            else -> held as Collection<Edge>
        }

    /** These readers without [removed] and with [added]. */
    fun replacing(
        removed: List<Edge>,
        added: List<Edge>,
    ): Readers {
        if (removed.isEmpty() && added.isEmpty()) return this
        val edited = byKey.builder()
        removed.forEach { edited.remove(it) }
        added.forEach { edited.add(it) }
        return Readers(edited.build())
    }

    private fun MutableMap<GraphKey<*>, Any>.add(edge: Edge) {
        val key = edge.dependency
        @Suppress("UNCHECKED_CAST")
        when (val held = this[key]) {
            null -> {
                this[key] = edge
            }

            is Edge -> {
                if (held !== edge) this[key] = listOf(held, edge)
            }

            is PersistentSet<*> -> {
                this[key] = (held as PersistentSet<Edge>).add(edge)
            }

            else -> {
                val listed = held as List<Edge>
                when {
                    listed.any { it === edge } -> Unit
                    listed.size < LISTED -> this[key] = listed + edge
                    else -> this[key] = persistentHashSetOf<Edge>().addAll(listed).add(edge)
                }
            }
        }
    }

    private fun MutableMap<GraphKey<*>, Any>.remove(edge: Edge) {
        val key = edge.dependency

        @Suppress("UNCHECKED_CAST")
        val rest: Collection<Edge> =
            when (val held = this[key]) {
                null -> return
                is Edge -> if (held === edge) emptyList() else return
                is PersistentSet<*> -> (held as PersistentSet<Edge>).remove(edge)
                else -> (held as List<Edge>).filter { it !== edge }
            }
        when (rest.size) {
            0 -> this.remove(key)
            1 -> this[key] = rest.first()
            else -> this[key] = rest
        }
    }

    private companion object {
        /** The most readers held in a list before a key's readers move to a set. */
        const val LISTED = 8
    }
}

/** Immutable, and stamped with its own revisions. */
private data class Memo(
    val value: Any?,
    /** Direct, in read order. */
    val edges: List<Edge>,
    /**
     * The members of the group this result recovered in, in the order the graph met them, one set every member shares;
     * null when it is no group's.
     */
    val cycle: Set<GraphKey<*>>?,
    val changedAt: Long,
    /** The revision its value and edges were last computed at. */
    val computedAt: Long,
    /** The indexes it read, directly or through what it read, so filing an index cannot reuse it unseen. */
    val indexes: Set<IndexTable<*, *, *, *, *>> = emptySet(),
    /** A group member that took the group's recovery value before it read everything, so its edges are not all it reads. */
    val partial: Boolean = false,
) {
    /** A failure or a member whose reads are partial, rerun at every revision a reader needs it. */
    val isVolatile: Boolean get() = value === FAILED || partial
}

/** One read cleaning or computing a query at [revision]; [landed] opens once it stops, whatever it did. */
private class Flight(
    val owner: RunningQueries,
    val revision: Long,
) {
    val landed = CountDownLatch(1)

    companion object {
        /** The flight of a read that runs a query it did not claim, so it lands nothing another read waits for. */
        val UNCLAIMED = Flight(RunningQueries(), NO_REVISION)
    }
}

/**
 * The queries running in one read, innermost last, and the open visits of its search for groups of queries that read
 * each other, after Tarjan: every query this read met that still runs, or finished as a member of a group whose first
 * member still runs, in the order met. A read of an open visit closes a loop. A read moves between threads only by
 * handing off and waiting, so it needs no lock. An inline read keeps what it computes in its [overlay], never in the
 * graph. With [runs] it never waits for another read and runs only what that allows.
 */
private class RunningQueries(
    val overlay: Overlay? = null,
    val runs: ((Query<*, *>) -> Boolean)? = null,
) {
    private val calls = ArrayList<Visit>()
    private val open = ArrayList<Visit>()
    private val visits = HashMap<GraphKey<*>, Visit>()
    private var met = 0

    val size: Int get() = calls.size

    /** The visit of the innermost running query. */
    val innermost: Visit get() = calls.last()

    /** The open visit of [key], or null when this read is not in the middle of it. */
    fun openVisit(key: GraphKey<*>): Visit? = visits[key]

    fun enter(key: GraphKey<*>) {
        val visit = Visit(key, met++)
        calls += visit
        open += visit
        visits[key] = visit
    }

    /** Ends the innermost running query; its caller reaches as far back as it reached. */
    fun leave() {
        val visit = calls.removeLast()
        calls.lastOrNull()?.reached(visit.low)
    }

    /**
     * The innermost running query read [visit], which is open, so the two are in one group. Returns the loop found so
     * far, as [loopFrom] gives it.
     */
    fun loopTo(visit: Visit): Set<GraphKey<*>> {
        // A loop through other queries leaves them open above [visit], which marks it already; only a query that reads
        // itself needs the mark, and marking only then keeps a loop met while cleaning from marking a caller below it.
        if (innermost === visit) visit.looped = true
        innermost.reached(visit.number)
        return loopFrom(visit.number)
    }

    /**
     * The keys of the open visits numbered [number] or later, in the order met: the loop found so far. A view, made
     * without copying, so a deep chain does not copy its members once per member; it holds while the group is open,
     * which is as long as a value made from it is read, since every member takes a new recovery value when it closes.
     */
    fun loopFrom(number: Int): Set<GraphKey<*>> {
        val first = open.binarySearch { it.number.compareTo(number) }
        check(first >= 0) { "A loop to a visit that is no longer open" }
        return OpenLoop(open, visits, first, open.size)
    }

    /** How far [visit] reached so far, to [rewind] to. */
    fun reachOf(visit: Visit): Reach = Reach(visit.low, visit.looped)

    /** Forgets what [visit] met since [reach], and every visit opened after it. */
    fun rewind(
        visit: Visit,
        reach: Reach,
    ) {
        val index = open.binarySearch { it.number.compareTo(visit.number) }
        open.subList(index + 1, open.size).also { dropped -> dropped.forEach { visits.remove(it.key) } }.clear()
        visit.low = reach.low
        visit.looped = reach.looped
    }

    /** Whether [visit] met a loop: it is in a group, or a member of one finished above it. */
    fun entangles(visit: Visit): Boolean = visit.isMember || visit.looped || open.last() !== visit

    /**
     * Closes [visit], the first of its group, with the members above it: the group in the order met, or null when it is
     * alone and read no loop back to itself.
     */
    fun close(visit: Visit): List<Visit>? {
        val group = from(visit).toList()
        drop(visit)
        return group.takeIf { it.size > 1 || visit.looped }
    }

    /** Forgets [visit] and every visit opened after it, as a read that stops forgets what it found. */
    fun drop(visit: Visit) {
        val index = open.binarySearch { it.number.compareTo(visit.number) }
        if (index < 0) return
        open.subList(index, open.size).also { dropped -> dropped.forEach { visits.remove(it.key) } }.clear()
    }

    private fun from(visit: Visit): List<Visit> {
        val index = open.binarySearch { it.number.compareTo(visit.number) }
        check(index >= 0) { "A loop to a visit that is no longer open" }
        return open.subList(index, open.size)
    }
}

/** The keys of [open] from [first] up to [end], each still open in [visits], as [RunningQueries.loopFrom] gives them. */
private class OpenLoop(
    private val open: List<Visit>,
    private val visits: Map<GraphKey<*>, Visit>,
    private val first: Int,
    private val end: Int,
) : AbstractSet<GraphKey<*>>() {
    private val from = open[first].number
    private val to = open[end - 1].number

    override val size: Int get() = end - first

    override fun contains(element: GraphKey<*>): Boolean = visits[element]?.number?.let { it in from..to } == true

    override fun iterator(): Iterator<GraphKey<*>> = (first until end).asSequence().map { open[it].key }.iterator()
}

/** One query met in a read, numbered in the order met, and the lowest number it reached through what it read. */
private class Visit(
    val key: GraphKey<*>,
    val number: Int,
) {
    var low = number

    /** A read of this query reached it while it was open, so it is in a group even when alone. */
    var looped = false

    /** What a member of a group ran to, kept until the group's first member gives it its recovery value. */
    var finished: Finished? = null

    /** It reached a query met before it that is still open, so it belongs to that query's group. */
    val isMember: Boolean get() = low < number

    fun reached(number: Int) {
        if (number < low) low = number
    }
}

/** How far a visit reached: the lowest number, and whether a read reached it while it was open. */
private class Reach(
    val low: Int,
    val looped: Boolean,
)

/** A member of an open group: its query, the memo it had before and the reads it made. */
private class Finished(
    val query: Query<*, *>,
    val before: Memo?,
    val edges: List<Edge>,
)

/**
 * What one run gave: its value or its own [failure], the reads it made, and the memo to store when it stands alone;
 * none for a memo cleaned in place or a failure, which is stored already.
 */
private class Ran(
    private val value: Any?,
    val edges: List<Edge>,
    val memo: Memo?,
    private val failure: Throwable? = null,
) {
    /** The value, or the failure thrown again. */
    @Suppress("UNCHECKED_CAST")
    fun <T> result(): T = if (failure != null) throw failure else value as T
}

/**
 * Runs [body] and returns its failure, or null when it succeeded. Graph control flow, cancellation, interruption and
 * errors are rethrown; only a query's own failure is returned.
 */
private inline fun attempt(body: () -> Unit): Exception? {
    val failure = runCatching(body).exceptionOrNull() ?: return null
    if (failure !is Exception || failure is CancellationException || failure is InterruptedException) throw failure
    return failure
}

/**
 * What one inline read computed: results it answers itself, kept only while its reads run and never in the graph, so an
 * inline read changes no state of the graph. Reads of one inline [QueryReads] share it, so each result runs once.
 */
private class Overlay {
    val memos: MutableMap<GraphKey<*>, Memo> = java.util.concurrent.ConcurrentHashMap()
}

/** The keys this result read, each once. */
private val Memo.dependencies: Set<GraphKey<*>> get() = edges.mapTo(LinkedHashSet()) { it.dependency }

/** The prefix a part of a table covers: its own, or every row for a part of an index, which any source row may file into. */
private val DerivedPart<*, *>.prefix: List<Any>
    get() =
        when (this) {
            is DerivedRows<*, *, *, *> -> prefix
            is DerivedKeys<*, *, *, *> -> prefix
            else -> emptyList()
        }

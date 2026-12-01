package com.typewritermc.formula.graph

import kotlinx.collections.immutable.PersistentMap
import kotlinx.collections.immutable.persistentHashMapOf
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import kotlin.coroutines.cancellation.CancellationException

/**
 * A key the graph answers: an [InputKey] it reads from the environment, a [Query] it computes and memoizes, or a
 * [DerivedPart] of a table it derives.
 *
 * A key is the whole definition of what it answers, and the memo map keeps the first key equal to it, so a key holds
 * nothing with a lifetime: no connection, no realm, no session.
 */
sealed interface GraphKey<out T>

/** A fact of the environment. The graph stores no copy of it, only the revision at which it last changed. */
interface InputKey<E, out T> : GraphKey<T> {
    fun read(environment: E): T
}

/**
 * A computation over other keys. It must be pure over what it reads through [QueryReads]: a read that skips the graph
 * goes stale with no error.
 */
interface Query<E, out T> : GraphKey<T> {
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
interface QueryReads<E> {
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
    /** The graph this one was forked from, read through for what the fork's overlay does not reach; null for a root. */
    private val base: ForkBase<E>?,
) {
    constructor(
        environment: E,
        limits: GraphLimits = GraphLimits(),
    ) : this(Snapshot(FIRST_REVISION, environment), limits, null)

    /** Every result and the edges it read, by key. A fork holds only its own. */
    private val memos = HashMap<GraphKey<*>, Memo>()

    /** The edges that read each key, so an advance finds what a change reaches without looking at anything else. */
    private val readers = Readers()

    /** How many dirty edges each key has; a key missing here has none. */
    private val dirty = HashMap<GraphKey<*>, Int>()

    /** Results that are rerun at every revision a reader needs them: failures, and group members whose reads are partial. */
    private val volatiles = HashSet<GraphKey<*>>()

    /**
     * The revision at which each input last read differently and each derived part last changed; a key missing here never
     * changed, or for a fork, did not change in it.
     */
    private val partChangedAt = HashMap<GraphKey<*>, Long>()

    /**
     * The store [sequence] at which each derived table last settled rows or each index last resolved them. A table settles
     * within a revision too, rows still pending, so a fork made earlier in that revision tells by this whether a result
     * over the table was stored from rows the fork may derive otherwise.
     */
    private val settledSequence = HashMap<Table<E, *, *>, Long>()

    /** The rows each derived table settled at. A fork holds the tables it read, copied from its base when first read. */
    private val settled = HashMap<EachTable<E, *, *, *>, Settled>()

    /** The rows each index resolved at. A fork holds a copy of every index of its base, resolved when it was made. */
    private val indexed = HashMap<IndexTable<E, *, *, *, *>, Resolved>()

    /** The revision every index was last resolved at; a read at a newer revision resolves them first. */
    @Volatile
    private var resolvedAt = NEVER_CHANGED

    /** Held while this graph resolves its indexes at a revision. */
    private val resolveLock = Any()

    /** What resolving its indexes changed in a fork, for the base that merges it to mark. */
    private val resolvedChanges = ArrayList<DerivedChanges<E>>()

    /** The derived tables and indexes each table is the source of, once they settled, so a change of a source row reaches them. */
    private val tablesOver = HashMap<Table<E, *, *>, MutableSet<Table<E, *, *>>>()

    /** Which rows of each table changed when, for [QueryReads.changes]. A fork logs only its own changes. */
    private val logs = HashMap<Table<E, *, *>, ChangeLog>()

    /**
     * The oldest revision every log still answers from: when the graph was made or last reset. A fork's own log holds all
     * of its one revision, so its base alone decides how far back the fork answers.
     */
    private var logFloor = if (base == null) initial.revision else Long.MIN_VALUE

    /** Rises with every memo stored or cleaned, so a fork tells results it saw when it was made from later ones. */
    private var sequence = 0L

    /** The query each read is cleaning or computing now, so a second read of it at the same revision waits for the first. */
    private val flights = HashMap<Query<E, *>, Flight>()

    /** The flight each read waits for, so a wait that would close a cycle of waits is never taken. */
    private val waiting = HashMap<RunningQueries, Flight>()

    /** Guards every map above, [sequence], and every swap of [state] and [resets]. Never held while a query runs. */
    private val maps = Any()

    /** How often this graph was reset, so a fork knows when what it started from is gone. */
    @Volatile
    private var resets = 0L

    /** The revision and its environment, swapped together, so a pinned read sees one consistent state. */
    @Volatile
    private var state: Snapshot<E> = initial

    val revision: Long get() = state.revision

    /**
     * Starts a revision at [environment]. Of [candidates], only keys that read differently from before count as changed,
     * and the edges that reach them are marked on [work]. A fork does not advance; fork the base again instead.
     */
    fun advance(
        environment: E,
        candidates: Set<InputKey<E, *>>,
        work: GraphWork = GraphWork(),
    ) {
        check(base == null) { "A fork does not advance; fork its base again" }
        synchronized(maps) {
            val previous = state
            val next = previous.revision + 1
            val changed = changedInputs(previous.environment, environment, candidates)
            for (key in changed) {
                partChangedAt[key] = next
            }
            markReadersOf(changed, work)
            markVolatiles(work)
            log(changed, next)
            state = Snapshot(next, environment)
        }
    }

    /** Forgets every memo, for a change that makes all of them meaningless, such as a new catalog. */
    fun reset(environment: E) {
        synchronized(maps) {
            memos.clear()
            readers.clear()
            dirty.clear()
            volatiles.clear()
            partChangedAt.clear()
            settledSequence.clear()
            settled.clear()
            indexed.clear()
            tablesOver.clear()
            logs.clear()
            resets++
            // The revision keeps rising, so a run that started before the reset can never store.
            state = Snapshot(state.revision + 1, environment)
            logFloor = state.revision
        }
    }

    /**
     * Reads pinned to the current revision. They throw [StaleRevision] once a newer revision exists. What they compute,
     * clean and walk is counted on [work].
     */
    fun pin(work: GraphWork): QueryReads<E> = Pinned(state, work)

    /**
     * A separate graph at [environment], one revision past this one's current, valid only while this graph stays at that
     * revision: once this graph advances or is reset, every read of the fork throws [StaleRevision], and a caller that
     * still needs [environment] forks again. It copies nothing. Making it marks, on [work], the results of this graph
     * that read the changed inputs; every other result of this graph it reads as it is. Nothing it computes reaches
     * this graph unless this graph [merge]s it, so work that lists its keys lists none of it until then.
     */
    fun fork(
        environment: E,
        candidates: Set<InputKey<E, *>>,
        work: GraphWork = GraphWork(),
    ): TrackedGraph<E> {
        val forked =
            synchronized(maps) {
                check(base == null) { "A fork is not forked again; fork its base" }
                val current = state
                val changed = changedInputs(current.environment, environment, candidates)
                val next = Snapshot(current.revision + 1, environment)
                val pending = HashMap<Table<E, *, *>, MutableSet<Any>>()
                val cone = coneOf(changed, pending, work)
                val forked =
                    TrackedGraph(
                        next,
                        limits,
                        ForkBase(this, ForkPoint(current.revision, resets, sequence), changed, cone, pending, statesAtFork()),
                    )
                synchronized(forked.maps) {
                    changed.forEach { forked.partChangedAt[it] = next.revision }
                    forked.log(changed, next.revision)
                }
                forked
            }
        return forked
    }

    /**
     * Whether [fork] was forked from this graph at its current revision, with no reset since. Once this graph moves on,
     * the fork's reads throw [StaleRevision]; so a caller that keeps a fork forks again once this is false, and only a
     * fork for which this is true can be [merge]d.
     */
    fun isCurrentFork(fork: TrackedGraph<E>): Boolean {
        val from = fork.base ?: return false
        return from.graph === this && synchronized(maps) { !from.moved }
    }

    /**
     * Makes [fork]'s revision this graph's next one, keeping every result it computed, when this graph is still at the
     * revision [fork] started from and was not reset since; [work] lists each result the fork computed. So work done
     * on a fork of what becomes this graph's next state is not done again. Returns false, changing nothing, when [fork] is
     * not a fork of this graph or this graph moved on; the caller then advances as usual. The edges the fork's changes
     * reach are marked on [work], as an advance marks them.
     */
    fun merge(
        fork: TrackedGraph<E>,
        work: GraphWork = GraphWork(),
    ): Boolean {
        val from = fork.base ?: return false
        if (from.graph !== this) return false
        synchronized(maps) {
            if (from.moved) return false
            val adopted = synchronized(fork.maps) { Adopted(fork) }
            val next = adopted.state
            for (key in from.changed) partChangedAt[key] = next.revision
            markReadersOf(from.changed, work)
            adopted.resolvedChanges.forEach { markReadersOf(it.parts, work, it.rows) }
            derivedBesideFork(from, adopted).forEach { changes ->
                changes.parts.forEach { partChangedAt[it] = next.revision }
                markReadersOf(changes.parts, work, changes.rows)
            }
            markVolatiles(work)
            log(from.changed, next.revision)
            adopt(adopted)
            resolvedAt = adopted.resolvedAt
            val own = adopted.memos
            for ((key, memo) in own) install(key, memo, memo.edges.count { it.dirty })
            state = next
            work.merged(own.filterValues { it.computedAt > from.at.revision }.keys)
        }
        return true
    }

    /**
     * The rows of derived tables and indexes this graph settled or resolved after [from]'s fork was made that the fork
     * holds otherwise. A fork derives from the copy it took, so what it changed is relative to that copy; rows this graph
     * derived again after the copy can differ from the fork's although the fork never touched them, and the merge takes
     * the fork's. Each such table is compared on the keys this graph logged at the fork's revision, every key when the log
     * no longer reaches it. Called under the lock.
     */
    private fun derivedBesideFork(
        from: ForkBase<E>,
        adopted: Adopted,
    ): List<DerivedChanges<E>> =
        adopted.indexed.mapNotNull { (index, theirs) -> indexBesideFork(from, index, theirs) } +
            adopted.settled.mapNotNull { (table, theirs) -> tableBesideFork(from, table, theirs) }

    /** The keys of [table] to compare against a fork made at [from], or null when this graph settled it no later. */
    private fun keysBesideFork(
        from: ForkBase<E>,
        table: Table<E, *, *>,
        all: () -> Collection<Any>,
    ): List<Any>? {
        if ((settledSequence[table] ?: return null) <= from.at.sequence) return null
        return logs[table]?.since(from.at.revision - 1, emptyList())?.distinct() ?: all().toList()
    }

    /** The rows of [index] where this graph and a fork made at [from] resolved it differently, as [theirs]. */
    private fun indexBesideFork(
        from: ForkBase<E>,
        index: IndexTable<E, *, *, *, *>,
        theirs: Resolved,
    ): DerivedChanges<E>? {
        val mine = indexed[index] ?: return null
        val keys = keysBesideFork(from, index) { mine.rows.keys + theirs.rows.keys } ?: return null
        val differing = keys.filter { mine.rows[it] != theirs.rows[it] }
        if (differing.isEmpty()) return null
        val parts = ArrayList<DerivedPart<E, *>>()
        for (key in differing) {
            parts += IndexRow(index.anyIndex, key)
            for (prefix in index.pathOf(key).prefixes) {
                parts += IndexRows(index.anyIndex, prefix)
                parts += IndexKeys(index.anyIndex, prefix)
            }
        }
        return DerivedChanges(parts, differing.map { index to it })
    }

    /** The rows of [table] where this graph and a fork made at [from] settled it differently, as [theirs]. */
    private fun tableBesideFork(
        from: ForkBase<E>,
        table: EachTable<E, *, *, *>,
        theirs: Settled,
    ): DerivedChanges<E>? {
        val mine = settled[table] ?: return null
        val keys = keysBesideFork(from, table) { mine.rows.keys + theirs.rows.keys } ?: return null
        val parts = ArrayList<DerivedPart<E, *>>()
        val differing = ArrayList<Any>()
        for (key in keys) {
            val path = table.pathOf(key)
            val before = mine.rows[key, path]
            val after = theirs.rows[key, path]
            if (before == after) continue
            differing += key
            for (prefix in path.prefixes) {
                parts += DerivedRows(table.any, prefix)
                if ((before == null) != (after == null)) parts += DerivedKeys(table.any, prefix)
            }
        }
        return if (differing.isEmpty()) null else DerivedChanges(parts, differing.map { table to it })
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
    ) = spread(
        changed,
        rows,
        reach = { edge ->
            if (edge.dirty) {
                false
            } else {
                edge.dirty = true
                work.dirtied(edge.reader)
                dirty.merge(edge.reader, 1, Int::plus) == 1
            }
        },
        pend = { table, key ->
            when (table) {
                is EachTable<E, *, *, *> -> settled[table]?.pending?.add(key) == true
                is IndexTable<E, *, *, *, *> -> indexed[table]?.pending?.add(key) == true
                else -> false
            }
        },
    )

    /** Marks the readers of every failure and cycle member, which rerun at each revision. Called under the lock. */
    private fun markVolatiles(work: GraphWork) = markReadersOf(volatiles.toList(), work)

    /**
     * A copy of the state of each derived table and index that kept rows: what a fork made now starts from, whatever this
     * graph derives later. Rows are persistent, so a copy costs the pending rows. Called under the lock.
     */
    private fun statesAtFork(): ForkStates =
        ForkStates(
            settled.filterValues { !it.whole }.mapValues { (_, state) -> state.copy() },
            indexed.filterValues { !it.whole }.mapValues { (_, state) -> state.copy() },
        )

    /**
     * Every key whose result read one of [changed], directly or through other results or derived tables, at this graph's
     * revision, with the derived parts over them; the rows of derived tables it reaches go to [pending]. Called under the
     * lock.
     */
    private fun coneOf(
        changed: Set<InputKey<E, *>>,
        pending: MutableMap<Table<E, *, *>, MutableSet<Any>>,
        work: GraphWork,
    ): MutableSet<GraphKey<*>> {
        val cone = HashSet<GraphKey<*>>()
        spread(
            changed,
            emptyList(),
            reach = { edge -> cone.add(edge.reader).also { if (it) work.dirtied(edge.reader) } },
            pend = { table, key -> pending.getOrPut(table) { HashSet() }.add(key) },
            part = { cone += it },
        )
        return cone
    }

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
        val state = settled.getValue(table)
        if (derived.isNotEmpty()) settledSequence[table] = ++sequence
        if (!state.indexes.containsAll(indexes)) state.indexes += indexes
        tablesOver.getOrPut(table.source) { HashSet() } += table
        for ((key, row) in derived) {
            state.pending -= key
            val path = table.pathOf(key)
            val old = state.rows[key, path]
            if (old == row) continue
            state.rows = state.rows.with(key, path, row)
            for (prefix in path.prefixes) {
                partChangedAt[DerivedRows(table.any, prefix)] = revision
                if ((old == null) != (row == null)) partChangedAt[DerivedKeys(table.any, prefix)] = revision
            }
            logs.getOrPut(table) { ChangeLog(logFloor) }.add(LoggedChange(revision, key, path), limits.maxChanges)
        }
        if (state.whole) state.pending.clear()
        state.whole = false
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

    /**
     * The settled state of [table] in this graph. A fork copies its base's when it first needs it, with the rows its
     * overlay reaches pending; a table nobody settled yet starts with every row to derive. The base's lock is never taken
     * under this graph's own.
     */
    private fun stateOf(table: EachTable<E, *, *, *>): Settled {
        synchronized(maps) { settled[table] }?.let { return it }
        val fork = base
        val inherited = fork?.stateOf(table)?.also { it.pending.addAll(fork.pending[table].orEmpty()) }
        val fresh = inherited ?: Settled(PathRows(), HashSet(), whole = true)
        return synchronized(maps) { settled.getOrPut(table) { fresh } }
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
        val failed = synchronized(maps) { state.failed }
        failed.values.firstOrNull()?.let { throw it }
        return synchronized(maps) { state.rows }
    }

    /** The state of [index] in this graph, resolved now when it never was: an index nobody read has no reader to mark. */
    private fun resolvedState(
        index: IndexTable<E, *, *, *, *>,
        frame: Frame,
    ): Resolved {
        val state = indexStateOf(index)
        if (synchronized(maps) { state.whole }) resolve(index, frame.withoutRecording())
        return state
    }

    /**
     * Resolves every index this graph knows with rows pending, sources first, at the first read of [frame]'s revision and
     * before it reads anything else, so the readers of an index row a changed source row starts or stops filing under are
     * marked before anything reads them.
     */
    private fun resolveIndexes(frame: Frame) {
        if (resolvedAt == frame.revision) return
        // One resolve at a time: a second first read waits for it, so nothing reads before the readers of what changed are
        // marked, or in a fork, before the base results that read it joined the cone. Never taken under another lock.
        synchronized(resolveLock) {
            if (resolvedAt == frame.revision) return
            val known = synchronized(maps) { indexed.keys.toList() } + base?.indexes().orEmpty()
            for (index in known.distinct().sortedBy { it.depth }) resolve(index, frame)
            synchronized(maps) { if (state.revision == frame.revision) resolvedAt = frame.revision }
        }
    }

    /**
     * Files again the source rows of [index] pending since it last resolved, every row on its first resolve, and commits
     * what changed. A row whose entries fail keeps what it filed before and stays pending, and the index fails until it
     * files again. In a fork, the base results that read what changed join the fork's cone.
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
        val changes = commitIndex(index, entries, frame.revision, frame.work)
        base?.extend(changes)
    }

    /**
     * Takes the [entries] of [index]'s source rows at [revision]: updates the index rows each changed, their revisions,
     * health and change log, marks their readers and the tables over them, and returns what changed. Called once per
     * revision; a second resolve of the same revision finds every row equal.
     */
    private fun commitIndex(
        index: IndexTable<E, *, *, *, *>,
        entries: List<Pair<Any, Result<Map<Any, Any>>>>,
        revision: Long,
        work: GraphWork,
    ): DerivedChanges<E> =
        synchronized(maps) {
            ensureCurrent(revision)
            val state = indexed.getValue(index)
            tablesOver.getOrPut(index.source) { HashSet() } += index
            val failedBefore = state.failed
            val touched = HashMap<Any, Boolean>()
            for ((key, result) in entries) state.file(key, result, touched)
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
            if (state.failed.isNotEmpty() || failedBefore.isNotEmpty()) parts += IndexHealth(index)
            parts.forEach { partChangedAt[it] = revision }
            if (entries.isNotEmpty()) settledSequence[index] = ++sequence
            state.whole = false
            state.resolvedAt = revision
            val changes = DerivedChanges(parts, touched.keys.map { index to it })
            if (base == null) markReadersOf(changes.parts, work, changes.rows) else resolvedChanges += changes
            changes
        }

    /** The state of [index] in this graph; a fork copies its base's with the rows its overlay reaches pending. */
    private fun indexStateOf(index: IndexTable<E, *, *, *, *>): Resolved {
        synchronized(maps) { indexed[index] }?.let { return it }
        val fork = base
        val inherited = fork?.indexStateOf(index)
        return synchronized(maps) {
            indexed.getOrPut(index) {
                (inherited ?: Resolved(persistentHashMapOf(), persistentHashMapOf(), persistentHashMapOf(), HashSet(), whole = true))
                    .also { it.pending.addAll(fork?.pending?.get(index).orEmpty()) }
            }
        }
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

    /** Takes [adopted] into this graph: the tables the fork settled, their revisions and change logs. Called under the lock. */
    private fun adopt(adopted: Adopted) {
        settled.putAll(adopted.settled)
        indexed.putAll(adopted.indexed)
        for ((key, revision) in adopted.parts) partChangedAt[key] = revision
        for ((table, log) in adopted.logs) {
            val into = logs.getOrPut(table) { ChangeLog(logFloor) }
            log.entries.forEach { into.add(it, limits.maxChanges) }
        }
        for ((source, tables) in adopted.tablesOver) tablesOver.getOrPut(source) { HashSet() } += tables
    }

    /** What a merge takes from a fork, read under the fork's lock. */
    private inner class Adopted(
        fork: TrackedGraph<E>,
    ) {
        val state = fork.state
        val memos = HashMap(fork.memos)
        val settled = HashMap(fork.settled)
        val indexed = HashMap(fork.indexed)
        val resolvedAt = fork.resolvedAt
        val resolvedChanges = fork.resolvedChanges.toList()
        val parts = fork.partChangedAt.filterKeys { it is DerivedPart<*, *> }
        val logs = fork.logs.filterKeys { it !is InputTable<*, *, *> }
        val tablesOver = fork.tablesOver.mapValues { (_, tables) -> tables.toSet() }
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
                is InputKey<*, *> -> (key as InputKey<E, T>).read(frame.snapshot.environment)
                is Query<*, *> -> fetchQuery(key as Query<E, T>, frame)
                is DerivedPart<*, *> -> derivedPart(key as DerivedPart<E, T>, frame)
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
            val found = lookup(query, frame.revision)
            if (found?.current == true) {
                frame.joinCycle(found.memo.cycle)
                readsNoOtherIndex(found.memo.indexes, query, frame)
                @Suppress("UNCHECKED_CAST")
                return found.memo.value as T
            }
            // Null once this read waited for another that brought the query up to date, so it looks again.
            val flight = takeOff(query, frame) ?: continue
            try {
                return cleanOrComputeOnStack(query, found, frame)
            } finally {
                land(query, flight)
            }
        }
    }

    /**
     * Claims [query] for [frame]'s read and returns the claim, or waits until the read that claimed it at this revision
     * lands and returns null. A wait that would close a cycle of waits, where the claiming read waits for this one
     * directly or through others, is not taken: this read cleans or computes the query itself, so the cycle comes back
     * to this read's own stack and is a cycle there, never a deadlock. No other read can hold a claim while this graph
     * resolves its indexes at a revision, since every read waits for that before it starts, so the resolve never waits.
     */
    private fun takeOff(
        query: Query<E, *>,
        frame: Frame,
    ): Flight? {
        val reader = frame.stack
        val claimed =
            synchronized(maps) {
                ensureCurrent(frame.revision)
                val claimed = flights[query]
                // A claim of an older revision belongs to a read that can no longer store.
                if (claimed == null || claimed.revision != frame.revision) {
                    return Flight(reader, frame.revision).also { flights[query] = it }
                }
                if (waitsFor(claimed.owner, reader)) return Flight.UNCLAIMED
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
                if (failure !is QueryControl) storeFailed(query, edges, frame.revision)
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
        running.work.computed(query, kept = base == null)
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
     * already, so [query] is in what it finds. A fork takes its own copy of each member the base has.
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
                lookup(key as Query<E, *>, frame.revision)?.memo?.takeIf { it.cycle === group && !it.isVolatile } ?: return false
            }
        return members.all { member -> cleanEdges(member) { it.dependency !in group }.all { unchanged(it, frame) } }
    }

    /** The dirty edges of [memo] that [accept] takes, read under the lock. */
    private inline fun cleanEdges(
        memo: Memo,
        crossinline accept: (Edge) -> Boolean,
    ): List<Edge> = synchronized(maps) { memo.edges.filter { it.dirty && accept(it) } }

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
        lookup(query, frame.revision)?.takeIf { it.current }?.let { found -> return found.memo.edges.map { it.dependency } }
        attempt { fetch(query, frame.walking()) }
        return memoOf(query)?.edges?.map { it.dependency }.orEmpty()
    }

    /**
     * The memo of [key] and whether it is current at [revision]: no dirty edge, and for a
     * failure or a member whose reads are partial, computed at [revision]. A failure is never current, so a read tries again. A fork finds
     * its own memo, or one of its base's it can use as it is, or copies the base's with the edges its overlay reaches
     * marked dirty.
     */
    private fun lookup(
        key: Query<E, *>,
        revision: Long,
    ): Found? {
        val fork = base
        synchronized(maps) {
            ensureCurrent(revision)
            memos[key]?.let { memo -> return Found(memo, isCurrent(key, memo, revision)) }
        }
        if (fork == null) return null
        fork.usableMemo(key)?.let { return Found(it, true) }
        val copy = fork.copyOf(key) ?: return null
        synchronized(maps) {
            ensureCurrent(revision)
            memos[key]?.let { memo -> return Found(memo, isCurrent(key, memo, revision)) }
            install(key, copy, copy.edges.count { it.dirty })
            return Found(copy, false)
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

    /** The memo of [key] this graph reads: its own, or for a fork, its base's when the fork can use it as it is. */
    private fun memoOf(key: GraphKey<*>): Memo? = synchronized(maps) { memos[key] } ?: base?.usableMemo(key)

    private fun partChangedAtOf(key: GraphKey<*>): Long =
        synchronized(maps) { partChangedAt[key] } ?: base?.partChangedAt(key) ?: NEVER_CHANGED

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
            if (memos[key] !== memo) return false
            memo.edges.forEach { it.dirty = false }
            memos[key] = memo.copy(sequence = ++sequence)
            dirty.remove(key) != null
        }

    /** The only write of a computed memo. advance and reset swap the revision under the same lock, so a stale run never stores. */
    private fun store(
        key: GraphKey<*>,
        memo: Memo,
        frame: Frame,
    ) {
        synchronized(maps) {
            ensureCurrent(frame.revision)
            install(key, memo, 0)
        }
    }

    /** Puts [memo] in place of whatever [key] held, with [dirtyEdges] of its edges marked. Called under the lock. */
    private fun install(
        key: GraphKey<*>,
        memo: Memo,
        dirtyEdges: Int,
    ) {
        val before = memos.put(key, memo.copy(sequence = ++sequence))
        if (before?.edges !== memo.edges) {
            before?.edges?.forEach(readers::remove)
            memo.edges.forEach(readers::add)
        }
        if (dirtyEdges > 0) dirty[key] = dirtyEdges else dirty.remove(key)
        if (memo.isVolatile) volatiles += key else volatiles -= key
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
                storeFailed(query, running.edges(query), running.revision)
            }
            throw failure
        }

    /** Stores [query] as failed at [revision] with the reads [edges] it made, unless the graph moved on. */
    private fun storeFailed(
        query: Query<E, *>,
        edges: List<Edge>,
        revision: Long,
    ) {
        synchronized(maps) {
            if (state.revision == revision && base?.moved != true) {
                install(query, Memo(FAILED, edges, null, revision, revision, indexes = indexesOf(edges)), 0)
            }
        }
    }

    /**
     * What [QueryReads.changes] answers on [frame]: it records a read of the rows under [prefix], then lists the keys
     * logged since. A fork answers its base's log, which cannot change while the fork is valid, and its own. The two locks
     * are taken one after the other, never nested, since merge nests them the other way.
     */
    private fun <K : Any, V : Any> changes(
        table: Table<E, K, V>,
        prefix: List<Any>,
        since: Long,
        frame: Frame,
    ): Map<K, V?>? {
        followRows(table, prefix, frame)
        val own =
            synchronized(maps) {
                ensureCurrent(frame.revision)
                if (since < logFloor) return null
                val log = logs[table]
                if (log == null) emptyList() else log.since(since, prefix) ?: return null
            }
        val inherited = if (base == null) emptyList() else base.graph.logged(table, prefix, since) ?: return null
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
        val inherited = if (base == null) emptyList() else base.graph.logged(table, prefix, since) ?: return null
        ensureCurrent(revision)
        return (inherited + own).toSet() as Set<K>
    }

    /** What [QueryReads.follow] does on [frame]: a derived table settles first, then the read of its rows is recorded. */
    private fun followRows(
        table: Table<E, *, *>,
        prefix: List<Any>,
        frame: Frame,
    ) {
        when (table) {
            is EachTable<E, *, *, *> -> {
                settle(table, frame.withoutRecording())
            }

            is IndexTable<E, *, *, *, *> -> {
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

    /** The keys of [table] under [prefix] this graph logged after [since], oldest first, or null when it no longer knows that far back. */
    private fun logged(
        table: Table<E, *, *>,
        prefix: List<Any>,
        since: Long,
    ): List<Any>? =
        synchronized(maps) {
            val log = logs[table]
            when {
                since < logFloor -> null
                log == null -> emptyList()
                else -> log.since(since, prefix)
            }
        }

    private fun ensureCurrent(revision: Long) {
        if (state.revision != revision || base?.moved == true) throw StaleRevision()
    }

    /** Every [STACK_SEGMENT] nested queries, and at the first query on a thread outside the pool, the next one runs on a fresh large stack. */
    private inline fun <T> onSufficientStack(
        depth: Int,
        crossinline body: () -> T,
    ): T = if (depth % STACK_SEGMENT != 0 && DeepStacks.isCurrent()) body() else DeepStacks.run { body() }

    /** Where the base stood when a fork was made: its [revision], how often it was [resets], and its store [sequence]. */
    private data class ForkPoint(
        val revision: Long,
        val resets: Long,
        val sequence: Long,
    )

    /**
     * What a fork knows of the graph it was forked from [at]: the inputs its overlay changed, and the [cone] of
     * results that read them when it was made. The base cannot advance while the fork is valid, so each of its results is
     * a true statement about the fork's revision too, unless it reads the overlay. A result the base had no dirty edge on
     * when the fork was made and has not touched since reads the overlay exactly when it is in the cone; one the base
     * stored or cleaned since is judged by its dependencies, since its edges are what it reads now.
     *
     * Each derived table and index starts from [states], the base's as it stood when the fork was made: the base may derive
     * rows it still had pending later, by its own environment, which the fork derives by its own. One the base kept no
     * rows of then is derived whole by the fork, which reads none of its parts from the base, since the cone reaches only
     * the tables the base kept rows of.
     */
    private class ForkBase<E>(
        val graph: TrackedGraph<E>,
        val at: ForkPoint,
        val changed: Set<InputKey<E, *>>,
        /** Grows only while the fork resolves its indexes at its first read, before that read or any other reads on. */
        val cone: MutableSet<GraphKey<*>>,
        /** The rows of each derived table and index the overlay may change; grows like [cone]. */
        val pending: MutableMap<Table<E, *, *>, MutableSet<Any>>,
        /** The base's derived tables and indexes that kept rows, as they stood when the fork was made. */
        private val states: ForkStates,
    ) {
        private val usable = ConcurrentHashMap<GraphKey<*>, Verdict>()

        /** Whether the base advanced or was reset since the fork was made, so the fork's reads no longer hold. */
        val moved: Boolean get() = graph.state.revision != at.revision || graph.resets != at.resets

        fun memoOf(key: GraphKey<*>): Memo? = synchronized(graph.maps) { graph.memos[key] }

        fun partChangedAt(key: GraphKey<*>): Long = synchronized(graph.maps) { graph.partChangedAt[key] } ?: NEVER_CHANGED

        /** Whether the base settled or resolved rows of [part]'s table after the fork was made. */
        private fun changedSince(part: DerivedPart<*, *>): Boolean =
            synchronized(graph.maps) { graph.settledSequence[part.table] }?.let { it > at.sequence } == true

        /** The indexes the base knew when the fork was made. */
        @Suppress("UNCHECKED_CAST")
        fun indexes(): List<IndexTable<E, *, *, *, *>> = states.indexed.keys.map { it as IndexTable<E, *, *, *, *> }

        /** A copy of the base's state of [index], or null when the base had not resolved it when the fork was made. */
        fun indexStateOf(index: IndexTable<E, *, *, *, *>): Resolved? = states.indexed[index]?.copy()

        /** Adds to the cone the base results that read what the fork's indexes changed, and the derived rows over it. */
        fun extend(changes: DerivedChanges<E>) =
            synchronized(graph.maps) {
                cone += changes.parts
                graph.spread(
                    changes.parts,
                    changes.rows,
                    reach = { edge -> cone.add(edge.reader) },
                    pend = { table, key -> pending.getOrPut(table) { HashSet() }.add(key) },
                    part = { cone += it },
                )
            }

        /** A copy of the base's settled state of [table], or null when the base had not settled it when the fork was made. */
        fun stateOf(table: EachTable<E, *, *, *>): Settled? = states.settled[table]?.copy()

        /**
         * The base's memo of [key] for the fork, with fresh edges marked dirty where the base marked them or the overlay
         * reaches, or null when the base stored it over a table it settled after the fork was made: the fork may derive those
         * rows otherwise, and within one revision no check of revisions can tell, so the fork computes it anew.
         */
        fun copyOf(key: GraphKey<*>): Memo? =
            synchronized(graph.maps) {
                val memo = graph.memos[key] ?: return@synchronized null
                if (memo.edges.any { (it.dependency as? DerivedPart<*, *>)?.let(::changedSince) == true }) return@synchronized null
                memo.copyFor(key) { edge -> edge.dirty || !usableDependency(edge.dependency) }
            }

        fun usableDependency(key: GraphKey<*>): Boolean =
            when (key) {
                is InputKey<*, *> -> key !in changed
                is DerivedPart<*, *> -> key !in cone && states.kept(key.table) && !changedSince(key)
                is Query<*, *> -> usable(key) && heldAsNow(key)
            }

        /** True when a result of the base's for [key] is the fork's result too, so the fork reads it as it is. */
        fun usable(key: GraphKey<*>): Boolean = usableMemo(key) != null

        /**
         * The base's memo of [key] the fork reads as it is, or null when the fork computes its own. The fork holds the very
         * memo it judged from then on: the base may store another within its revision, from rows the fork derives
         * otherwise, so the fork never takes a later one unjudged.
         */
        fun usableMemo(key: GraphKey<*>): Memo? {
            usable[key]?.let { return it.memo.takeIf { _ -> it.usable } }
            // Depth first, dependencies before the result that read them, without recursion, so a long chain fits.
            val pending = ArrayDeque<GraphKey<*>>(listOf(key))
            while (pending.isNotEmpty()) {
                val next = pending.last()
                if (usable.containsKey(next)) {
                    pending.removeLast()
                    continue
                }
                val (memo, judged) = judge(next)
                if (memo == null || judged != null) {
                    usable.putIfAbsent(next, Verdict(memo, judged == true))
                    pending.removeLast()
                    continue
                }
                val dependencies = memo.edges.map { it.dependency }.filter { it is Query<*, *> }
                val unjudged = dependencies.filter { !usable.containsKey(it) }
                if (unjudged.isEmpty()) {
                    val verdict = memo.edges.all { usableDependency(it.dependency) }
                    usable.putIfAbsent(next, Verdict(memo, verdict))
                    pending.removeLast()
                } else {
                    pending += unjudged
                }
            }
            return usable.getValue(key).let { if (it.usable) it.memo else null }
        }

        /**
         * Whether the result the fork holds for [key] is the one the base holds now, by value: a result the base stored
         * since read the base's, so the fork may read it as it is only when the two agree.
         */
        private fun heldAsNow(key: GraphKey<*>): Boolean {
            val held = usable[key]?.takeIf { it.usable }?.memo ?: return false
            val now = synchronized(graph.maps) { graph.memos[key] } ?: return false
            return now.value === held.value || now.value == held.value
        }

        /**
         * The base's memo of [key] and the answer for it that needs no look at its dependencies, or null when they decide.
         * A group member the base stored since the fork was made is not reused: its dependencies loop back to it, so they
         * cannot decide first.
         */
        private fun judge(key: GraphKey<*>): Pair<Memo?, Boolean?> =
            synchronized(graph.maps) {
                val memo = graph.memos[key] ?: return@synchronized null to false
                memo to
                    when {
                        memo.isVolatile || memo.value === FAILED || key in graph.dirty -> false
                        memo.sequence <= at.sequence -> key !in cone
                        memo.cycle != null -> false
                        else -> null
                    }
            }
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
            return fetch(key, frame())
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
        ): Set<K>? = mayHaveChanged(table, prefix, since, frame().revision)

        override fun follow(
            table: Table<E, *, *>,
            prefix: List<Any>,
        ) = followRows(table, prefix, frame())
    }

    /** What a pinned [QueryReads] hands out: each read starts with an empty stack of running queries. */
    private inner class Pinned(
        snapshot: Snapshot<E>,
        work: GraphWork,
    ) : ReadsAt(snapshot, work) {
        /** A frame with no reader, after the graph resolved its indexes at this revision. */
        override fun frame(): Frame = Frame(snapshot, RunningQueries(), null, work, null).also(::resolveIndexes)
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
 * settle, which derives every row. Only its graph's lock reads or writes it; [rows] is persistent, so a fork copies it
 * for nothing.
 */
private class Settled(
    var rows: PathRows,
    val pending: MutableSet<Any>,
    var whole: Boolean,
    /** The indexes any of its rows ever read; it only grows, so a reader of the table is never judged too lightly. */
    var indexes: Set<IndexTable<*, *, *, *, *>> = emptySet(),
) {
    fun copy(): Settled = Settled(rows, HashSet(pending), whole, indexes)
}

/** The states of a graph's derived tables and indexes that kept rows, as a fork found them when it was made. */
private class ForkStates(
    val settled: Map<EachTable<*, *, *, *>, Settled>,
    val indexed: Map<IndexTable<*, *, *, *, *>, Resolved>,
) {
    /** Whether the base kept rows of [table] when the fork was made. */
    fun kept(table: Table<*, *, *>): Boolean = table in settled || table in indexed
}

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
 * Only its graph's lock reads or writes it.
 */
private class Resolved(
    var rows: PersistentMap<Any, PersistentMap<Any, Any>>,
    var filed: PersistentMap<Any, Map<Any, Any>>,
    var failed: PersistentMap<Any, Throwable>,
    val pending: MutableSet<Any>,
    var whole: Boolean,
) {
    var resolvedAt = NO_REVISION

    fun copy(): Resolved = Resolved(rows, filed, failed, HashSet(pending), whole)

    /**
     * Takes what the source row under [key] files now: on a failure, keeps what it filed and the row stays pending; else
     * moves it out of the index rows it left and into the ones it joined, noting in [touched] each index key whose row
     * changed and whether it appeared or went.
     */
    fun file(
        key: Any,
        result: Result<Map<Any, Any>>,
        touched: MutableMap<Any, Boolean>,
    ) {
        val entries =
            result.getOrElse { failure ->
                failed = failed.put(key, failure)
                return
            }
        failed = failed.remove(key)
        pending -= key
        val old = filed[key].orEmpty()
        if (old == entries) return
        filed = if (entries.isEmpty()) filed.remove(key) else filed.put(key, entries)
        for (indexKey in old.keys + entries.keys) {
            if (old[indexKey] == entries[indexKey]) continue
            val before = rows[indexKey]
            val after =
                entries[indexKey]?.let { (before ?: persistentHashMapOf()).put(key, it) } ?: before?.remove(key)?.takeIf { it.isNotEmpty() }
            rows = if (after == null) rows.remove(indexKey) else rows.put(indexKey, after)
            touched[indexKey] = touched[indexKey] == true || (before == null) != (after == null)
        }
    }
}

/** What one resolve of an index, or a merge, changed: the parts whose revision moved, and the rows, for the tables over them. */
private class DerivedChanges<E>(
    val parts: List<DerivedPart<E, *>>,
    val rows: List<Pair<Table<E, *, *>, Any>>,
)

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

    /** The keys under [prefix] that changed after [since], oldest first, or null when this log forgot some of them. */
    fun since(
        since: Long,
        prefix: List<Any>,
    ): List<Any>? {
        if (since < floor) return null
        val after = entries.asReversed().takeWhile { it.revision > since }
        return after.asReversed().filter { it.path.startsWith(prefix) }.map { it.key }
    }
}

/** A revision and the environment it reads. */
private class Snapshot<E>(
    val revision: Long,
    val environment: E,
)

/** The value of a memo whose query failed with a failure of its own. */
private object FAILED

/** Whether a fork can read its base's [memo] of a key as it is; the fork holds that memo from then on. */
private class Verdict(
    val memo: Memo?,
    val usable: Boolean,
)

/** The result of a lookup: a memo, and whether it is current at the revision asked about. */
private class Found(
    val memo: Memo,
    val current: Boolean,
)

/**
 * One read a query made: of [dependency], which last changed at revision [seen] when [reader] read it. [dirty] says an
 * advance reached it since; only the graph's lock reads or writes it.
 */
private class Edge(
    val reader: GraphKey<*>,
    val dependency: GraphKey<*>,
    val seen: Long,
) {
    var dirty = false
}

/**
 * The edges that read each key, in the order they were added. Most keys have one reader, held as the edge itself; a few
 * are held in a list, which is cheap to scan; past [LISTED] a set, so removing a reader of a key that many results read,
 * such as a table every resource reads, stays constant time. Only the graph's lock reads or writes it.
 */
private class Readers {
    // An edge equals only itself, so a set or a list finds it by identity.
    private val byKey = HashMap<GraphKey<*>, Any>()

    /** The edges that read [key]. */
    fun of(key: GraphKey<*>): Collection<Edge> =
        @Suppress("UNCHECKED_CAST")
        when (val held = byKey[key]) {
            null -> emptyList()
            is Edge -> listOf(held)
            else -> held as Collection<Edge>
        }

    fun add(edge: Edge) {
        val key = edge.dependency
        @Suppress("UNCHECKED_CAST")
        when (val held = byKey[key]) {
            null -> {
                byKey[key] = edge
            }

            is Edge -> {
                if (held !== edge) {
                    byKey[key] =
                        ArrayList<Edge>(LISTED).apply {
                            add(held)
                            add(edge)
                        }
                }
            }

            is ArrayList<*> -> {
                val listed = held as ArrayList<Edge>
                when {
                    edge in listed -> Unit
                    listed.size < LISTED -> listed += edge
                    else -> byKey[key] = LinkedHashSet<Edge>(listed).apply { add(edge) }
                }
            }

            else -> {
                (held as MutableSet<Edge>) += edge
            }
        }
    }

    fun remove(edge: Edge) {
        val key = edge.dependency
        @Suppress("UNCHECKED_CAST")
        when (val held = byKey[key]) {
            null -> {
                Unit
            }

            is Edge -> {
                if (held === edge) byKey.remove(key)
            }

            else -> {
                val edges = held as MutableCollection<Edge>
                edges.remove(edge)
                when (edges.size) {
                    0 -> byKey.remove(key)
                    1 -> byKey[key] = edges.first()
                }
            }
        }
    }

    fun clear() = byKey.clear()

    private companion object {
        /** The most readers held in a list before a key's readers move to a set. */
        const val LISTED = 8
    }
}

/** Immutable apart from its edges' marks, and stamped with its own revisions. */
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
    /** The graph's sequence when it was stored or last cleaned. */
    val sequence: Long = 0,
    /** The indexes it read, directly or through what it read, so filing an index cannot reuse it unseen. */
    val indexes: Set<IndexTable<*, *, *, *, *>> = emptySet(),
    /** A group member that took the group's recovery value before it read everything, so its edges are not all it reads. */
    val partial: Boolean = false,
) {
    /** A failure or a member whose reads are partial, rerun at every revision a reader needs it. */
    val isVolatile: Boolean get() = value === FAILED || partial

    /** A copy for a fork, read by [reader], with fresh edges marked dirty where [marked] says. */
    fun copyFor(
        reader: GraphKey<*>,
        marked: (Edge) -> Boolean,
    ): Memo = copy(edges = edges.map { edge -> Edge(reader, edge.dependency, edge.seen).also { it.dirty = marked(edge) } })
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
 * handing off and waiting, so it needs no lock.
 */
private class RunningQueries {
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

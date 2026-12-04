package com.typewritermc.formula.graph

import kotlinx.collections.immutable.PersistentMap
import kotlinx.collections.immutable.persistentHashMapOf

/**
 * A family of rows, each under a key. A key's [path] orders it, so a reader can read every row or every key under a
 * prefix of paths. A reader reads a table only through its three parts: one [row], the [rows] under a prefix, or the
 * [keys] under a prefix, and the graph knows which parts a change reaches without reading them.
 */
interface Table<in E, K : Any, V : Any> {
    /** Where [key] sits: a reader of a prefix of this path reads its row. One segment, the key itself, by default. */
    fun path(key: K): List<Any> = listOf(key)

    /** The row under [key], null when there is none. Changes only when that row's value does. */
    fun row(key: K): GraphKey<V?>

    /** Every row whose path starts with [prefix]. Changes when any of them changes, appears or goes. */
    fun rows(prefix: List<Any> = emptyList()): GraphKey<Map<K, V>>

    /** The keys whose path starts with [prefix]. Changes only when a row under it appears or goes, never for a value. */
    fun keys(prefix: List<Any> = emptyList()): GraphKey<Set<K>>
}

/**
 * A table the environment holds. The graph keeps no copy of a row, only the revision at which each part last changed
 * and a log of which keys changed when. An advance names the rows that may have changed as [Row] candidates.
 */
interface InputTable<in E, K : Any, V : Any> : Table<E, K, V> {
    /** The row under [key] at [environment], or null when there is none. */
    fun read(
        environment: E,
        key: K,
    ): V?

    /** Every row at [environment] whose path starts with [prefix]. Reading the rows or keys under a prefix costs what this costs. */
    fun readUnder(
        environment: E,
        prefix: List<Any>,
    ): Map<K, V>

    override fun row(key: K): GraphKey<V?> = Row(this, key)

    override fun rows(prefix: List<Any>): GraphKey<Map<K, V>> = Rows(this, prefix)

    override fun keys(prefix: List<Any>): GraphKey<Set<K>> = Keys(this, prefix)
}

/**
 * A table the graph derives from [source], row by row: its row under a key is [derive] of the source's row under that
 * key, and absent where the source has none or [derive] gives null. A row may read anything else too; it is a query
 * of its own, so it is derived again only when what it read changed. The graph keeps the derived rows, and a read of
 * the rows or keys under a prefix first derives the rows that may have changed since, and only those.
 *
 * Like every key, a derived table is the whole definition of what it answers, so equal tables are one table.
 */
interface EachTable<in E, K : Any, S : Any, V : Any> : Table<E, K, V> {
    val source: Table<E, K, S>

    /**
     * Whether the source's [row] under [key] can give a row at all, decided from the two alone with no reads. A source
     * row it leaves out has no row and costs the graph no result, so a table that speaks at few of its source's rows
     * stays as small as those rows.
     */
    fun covers(
        key: K,
        row: S,
    ): Boolean = true

    /** The row under [key] given the source's [row], or null to leave it out. Pure over what it reads through the graph. */
    context(reads: QueryReads<E>)
    fun derive(
        key: K,
        row: S,
    ): V?

    override fun path(key: K): List<Any> = source.path(key)

    override fun row(key: K): GraphKey<V?> = RowOf(this, key)

    override fun rows(prefix: List<Any>): GraphKey<Map<K, V>> = DerivedRows(this, prefix)

    override fun keys(prefix: List<Any>): GraphKey<Set<K>> = DerivedKeys(this, prefix)
}

/** One row of an input [table], null when it has none. */
data class Row<E, K : Any, V : Any>(
    val table: InputTable<E, K, V>,
    val key: K,
) : InputKey<E, V?> {
    override fun read(environment: E): V? = table.read(environment, key)

    /** Where this row sits in its table. */
    internal val path: List<Any> get() = table.path(key)
}

/** Every row of an input [table] whose path starts with [prefix]. */
data class Rows<E, K : Any, V : Any>(
    val table: InputTable<E, K, V>,
    val prefix: List<Any> = emptyList(),
) : InputKey<E, Map<K, V>> {
    override fun read(environment: E): Map<K, V> = table.readUnder(environment, prefix)
}

/** The keys of an input [table] whose path starts with [prefix]. */
data class Keys<E, K : Any>(
    val table: InputTable<E, K, *>,
    val prefix: List<Any> = emptyList(),
) : InputKey<E, Set<K>> {
    override fun read(environment: E): Set<K> = LinkedHashSet(table.readUnder(environment, prefix).keys)
}

/** One row of a derived [table]: the source's row under [key], derived. */
data class RowOf<E, K : Any, S : Any, V : Any>(
    val table: EachTable<E, K, S, V>,
    val key: K,
) : Query<E, V?> {
    context(reads: QueryReads<E>)
    override fun compute(): V? = reads.read(table.source.row(key))?.takeIf { table.covers(key, it) }?.let { table.derive(key, it) }
}

/**
 * An index of [source]: each source row files under keys of its own choosing, such as its name, and the index row under
 * a key holds every source row filed there, by source key. A reader of an index row is told when a source row starts or
 * stops filing under that key, also a key nothing filed under before, which no edge of the source could tell it.
 *
 * The graph resolves an index at the first read of each revision, before any other read, from the source rows that may
 * have changed, so its rows are known when anything reads them. [entries] therefore reads no index, except the rows of
 * its [source] when that is an index too: an index over an index resolves after it.
 */
interface IndexTable<in E, SK : Any, S : Any, K : Any, V : Any> : Table<E, K, Map<SK, V>> {
    val source: Table<E, SK, S>

    /** The keys the source row under [key] files under, each with what it files there. Reads no index but its source. */
    context(reads: QueryReads<E>)
    fun entries(
        key: SK,
        row: S,
    ): Map<K, V>

    override fun row(key: K): GraphKey<Map<SK, V>?> = IndexRow(this, key)

    override fun rows(prefix: List<Any>): GraphKey<Map<K, Map<SK, V>>> = IndexRows(this, prefix)

    override fun keys(prefix: List<Any>): GraphKey<Set<K>> = IndexKeys(this, prefix)
}

/** What the source row under [key] files in [index]: nothing where the source has no row. */
data class EntriesOf<E, SK : Any, S : Any, K : Any, V : Any>(
    val index: IndexTable<E, SK, S, K, V>,
    val key: SK,
) : Query<E, Map<K, V>> {
    context(reads: QueryReads<E>)
    override fun compute(): Map<K, V> = reads.read(index.source.row(key))?.let { index.entries(key, it) }.orEmpty()
}

/** A part of a derived table or an index, which the graph answers from the rows it settled or resolved. */
sealed interface DerivedPart<E, T> : GraphKey<T> {
    val table: Table<E, *, *>
}

/** Every row of a derived [table] whose path starts with [prefix]. */
data class DerivedRows<E, K : Any, S : Any, V : Any>(
    override val table: EachTable<E, K, S, V>,
    val prefix: List<Any> = emptyList(),
) : DerivedPart<E, Map<K, V>>

/** The keys of a derived [table] whose path starts with [prefix]. */
data class DerivedKeys<E, K : Any, S : Any, V : Any>(
    override val table: EachTable<E, K, S, V>,
    val prefix: List<Any> = emptyList(),
) : DerivedPart<E, Set<K>>

/** One row of an [index][table]: every source row filed under [key], or null when none is. */
data class IndexRow<E, SK : Any, K : Any, V : Any>(
    override val table: IndexTable<E, SK, *, K, V>,
    val key: K,
) : DerivedPart<E, Map<SK, V>?>

/** Every row of an [index][table] whose path starts with [prefix]. */
data class IndexRows<E, SK : Any, K : Any, V : Any>(
    override val table: IndexTable<E, SK, *, K, V>,
    val prefix: List<Any> = emptyList(),
) : DerivedPart<E, Map<K, Map<SK, V>>>

/** The keys of an [index][table] whose path starts with [prefix]. */
data class IndexKeys<E, K : Any>(
    override val table: IndexTable<E, *, *, K, *>,
    val prefix: List<Any> = emptyList(),
) : DerivedPart<E, Set<K>>

/**
 * Whether every source row of an [index][table] filed without failing. Every read of the index reads it too, so a
 * reader fails while a source row's entries fail, and reruns once they file again.
 */
internal data class IndexHealth<E>(
    override val table: IndexTable<E, *, *, *, *>,
) : DerivedPart<E, Unit>

/**
 * A query that can bring its last result up to date instead of computing from nothing. The graph calls [update] in
 * place of [compute] when it holds a result of this query and something the query read changed; [since] is the
 * revision that result was computed at, for [QueryReads.changes]. [update] reads what it needs again: its reads
 * replace the last ones, as a compute's would.
 */
interface IncrementalQuery<E, T> : Query<E, T> {
    context(reads: QueryReads<E>)
    fun update(
        prior: T,
        since: Long,
    ): T
}

/**
 * A reduction of the rows of [table] under [prefix] that applies only the rows changed since its last result: [remove]
 * takes a row's old value out and [add] puts its new value in. Its result keeps the rows it reduced, so it can take a
 * changed row's old value out.
 */
interface Fold<E, K : Any, V : Any, A> : IncrementalQuery<E, Folded<K, V, A>> {
    val table: Table<E, K, V>
    val prefix: List<Any> get() = emptyList()

    /** The reduction of no rows. */
    val empty: A

    fun add(
        total: A,
        key: K,
        row: V,
    ): A

    fun remove(
        total: A,
        key: K,
        row: V,
    ): A

    context(reads: QueryReads<E>)
    override fun compute(): Folded<K, V, A> {
        val rows = reads.read(table.rows(prefix))
        return Folded(rows.entries.fold(empty) { total, (key, row) -> add(total, key, row) }, persistentHashMapOf<K, V>().putAll(rows))
    }

    context(reads: QueryReads<E>)
    override fun update(
        prior: Folded<K, V, A>,
        since: Long,
    ): Folded<K, V, A> {
        val changed = reads.changes(table, prefix, since) ?: return compute()
        var total = prior.total
        var rows = prior.rows
        for ((key, row) in changed) {
            rows[key]?.let { old -> total = remove(total, key, old) }
            rows = if (row == null) rows.remove(key) else rows.put(key, row)
            if (row != null) total = add(total, key, row)
        }
        return Folded(total, rows)
    }
}

/**
 * What a [Fold] gives: the reduction. It keeps the rows it reduced for the next update, but equals another by [total]
 * alone, so a reader sees a change only when the reduction changed, and comparing costs nothing per row.
 */
class Folded<K : Any, V : Any, A> internal constructor(
    val total: A,
    internal val rows: PersistentMap<K, V>,
) {
    override fun equals(other: Any?): Boolean = other is Folded<*, *, *> && other.total == total

    override fun hashCode(): Int = total.hashCode()

    override fun toString(): String = "Folded($total)"
}

/** Whether this path lies under [prefix]. */
internal fun List<Any>.startsWith(prefix: List<Any>): Boolean = size >= prefix.size && subList(0, prefix.size) == prefix

/** Every prefix of this path, the empty one first and the whole path last. */
internal val List<Any>.prefixes: List<List<Any>> get() = (0..size).map { take(it) }

/**
 * Follows the rows of [table] under [prefix] from outside the graph, such as a pass that publishes findings. Each [poll]
 * reports what changed since the last poll: the changed rows, or every row on the first poll and once the graph no
 * longer knows what changed that far back. A poll costs the rows that changed, and a derived table derives only those.
 */
class Watch<E, K : Any, V : Any>(
    val table: Table<E, K, V>,
    val prefix: List<Any> = emptyList(),
) {
    /** The revision of the last poll whose report was taken, or null before the first. */
    private var polledAt: Long? = null

    /**
     * The keys whose rows the next poll could report, without deriving any: what [QueryReads.mayHaveChanged] lists since
     * the last taken poll, or, before the first or once the graph no longer knows, every key of a derived table's source
     * and of any other table. A poller that reads those rows apart first, such as in parallel, leaves the poll nothing to
     * derive.
     */
    fun candidates(reads: QueryReads<E>): WatchCandidates<K> {
        val since = synchronized(this) { polledAt?.takeIf { it <= reads.revision } }
        since?.let { reads.mayHaveChanged(table, prefix, it) }?.let { return WatchCandidates(it, whole = false) }
        @Suppress("UNCHECKED_CAST")
        val keyed = (table as? EachTable<E, K, *, *>)?.source as Table<E, K, *>? ?: table
        return WatchCandidates(reads.read(keyed.keys(prefix)), whole = true)
    }

    /**
     * What changed under [prefix] since the last poll [take] took, read at [reads]' revision. [take] applies the report and
     * says whether it took it; a report it did not take, as by a pass a newer revision overtook, is reported again with
     * what changed since on the next poll. The watch is locked only while [take] runs, never while the poll reads. A poll
     * at a revision older than the last taken one reports every row, so a watch never reports a change backwards as if it
     * were forwards.
     */
    fun poll(
        reads: QueryReads<E>,
        take: (WatchReport<K, V>) -> Boolean = { true },
    ): WatchReport<K, V> {
        val since = synchronized(this) { polledAt?.takeIf { it <= reads.revision } }
        val changed = since?.let { reads.changes(table, prefix, it) }
        val report = if (changed != null) WatchReport.Changed(changed) else WatchReport.Whole(reads.read(table.rows(prefix)))
        synchronized(this) { if (take(report)) polledAt = reads.revision }
        return report
    }
}

/**
 * The keys whose rows a [Watch.poll] could report: some of them changed or may have; when [whole], they are every key
 * there may be a row under, so a row under any other key went.
 */
data class WatchCandidates<K : Any>(
    val keys: Set<K>,
    val whole: Boolean,
)

/** What one [Watch.poll] reports. */
sealed interface WatchReport<out K : Any, out V : Any> {
    /** The rows that changed since the last poll, each with its value now, null for a row that went. */
    data class Changed<K : Any, V : Any>(
        val rows: Map<K, V?>,
    ) : WatchReport<K, V>

    /** Every row now, in place of what changed. */
    data class Whole<K : Any, V : Any>(
        val rows: Map<K, V>,
    ) : WatchReport<K, V>
}

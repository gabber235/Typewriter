package com.typewritermc.formula.graph

import kotlinx.collections.immutable.PersistentMap
import kotlinx.collections.immutable.persistentHashMapOf

/**
 * A family of rows, each under a key. A key's [path] orders it, so a reader can read every row or every key under a
 * prefix of paths. A reader reads a table only through its three parts: one [row], the [rows] under a prefix, or the
 * [keys] under a prefix, and the graph knows which parts a change reaches without reading them.
 */
interface Table<E, K : Any, V : Any> {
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
interface InputTable<E, K : Any, V : Any> : Table<E, K, V> {
    /** The row under [key] at [environment], or null when there is none. */
    fun read(
        environment: E,
        key: K,
    ): V?

    /** Every row at [environment]. Reading the rows or keys under a prefix costs what this costs. */
    fun readAll(environment: E): Map<K, V>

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
interface EachTable<E, K : Any, S : Any, V : Any> : Table<E, K, V> {
    val source: Table<E, K, S>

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
    override fun read(environment: E): Map<K, V> = table.readAll(environment).filterKeys { table.path(it).startsWith(prefix) }
}

/** The keys of an input [table] whose path starts with [prefix]. */
data class Keys<E, K : Any>(
    val table: InputTable<E, K, *>,
    val prefix: List<Any> = emptyList(),
) : InputKey<E, Set<K>> {
    override fun read(environment: E): Set<K> =
        table.readAll(environment).keys.filterTo(LinkedHashSet()) { table.path(it).startsWith(prefix) }
}

/** One row of a derived [table]: the source's row under [key], derived. */
data class RowOf<E, K : Any, S : Any, V : Any>(
    val table: EachTable<E, K, S, V>,
    val key: K,
) : Query<E, V?> {
    context(reads: QueryReads<E>)
    override fun compute(): V? = reads.read(table.source.row(key))?.let { table.derive(key, it) }
}

/** A part of a derived table under a prefix, which the graph answers from the rows it settled. */
sealed interface DerivedPart<E, T> : GraphKey<T> {
    val table: EachTable<E, *, *, *>
    val prefix: List<Any>
}

/** Every row of a derived [table] whose path starts with [prefix]. */
data class DerivedRows<E, K : Any, S : Any, V : Any>(
    override val table: EachTable<E, K, S, V>,
    override val prefix: List<Any> = emptyList(),
) : DerivedPart<E, Map<K, V>>

/** The keys of a derived [table] whose path starts with [prefix]. */
data class DerivedKeys<E, K : Any, S : Any, V : Any>(
    override val table: EachTable<E, K, S, V>,
    override val prefix: List<Any> = emptyList(),
) : DerivedPart<E, Set<K>>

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

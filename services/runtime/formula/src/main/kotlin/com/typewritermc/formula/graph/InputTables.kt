package com.typewritermc.formula.graph

/**
 * A family of rows the environment holds, each under a key. A key's [path] orders it, so a reader can read every row or
 * every key under a prefix of paths. The graph keeps no copy of a row, only the revision at which each part last changed
 * and a log of which keys changed when.
 *
 * An advance names the rows that may have changed as [Row] candidates; from them the graph knows which [Rows] and [Keys]
 * parts changed without reading them.
 */
interface InputTable<E, K : Any, V : Any> {
    /** The row under [key] at [environment], or null when there is none. */
    fun row(
        environment: E,
        key: K,
    ): V?

    /** Every row at [environment]. Reading the rows or keys under a prefix costs what this costs. */
    fun rows(environment: E): Map<K, V>

    /** Where [key] sits: a reader of a prefix of this path reads its row. One segment, the key itself, by default. */
    fun path(key: K): List<Any> = listOf(key)
}

/** One row of [table], null when it has none. Changes only when that row's value does. */
data class Row<E, K : Any, V : Any>(
    val table: InputTable<E, K, V>,
    val key: K,
) : InputKey<E, V?> {
    override fun read(environment: E): V? = table.row(environment, key)

    /** Where this row sits in its table. */
    internal val path: List<Any> get() = table.path(key)

    /**
     * The parts a change of this row reaches: the rows under every prefix of its path, and when the row [appearedOrWent],
     * the keys under every prefix too.
     */
    internal fun reached(appearedOrWent: Boolean): List<InputKey<E, *>> {
        val path = path
        return (0..path.size).flatMap { length ->
            val prefix = path.take(length)
            if (appearedOrWent) listOf(Rows(table, prefix), Keys(table, prefix)) else listOf(Rows(table, prefix))
        }
    }
}

/** Every row of [table] whose path starts with [prefix]. Changes when any of them changes, appears or goes. */
data class Rows<E, K : Any, V : Any>(
    val table: InputTable<E, K, V>,
    val prefix: List<Any> = emptyList(),
) : InputKey<E, Map<K, V>> {
    override fun read(environment: E): Map<K, V> = table.rows(environment).filterKeys { table.path(it).startsWith(prefix) }
}

/** The keys of [table] whose path starts with [prefix]. Changes only when a row under it appears or goes, never for a value. */
data class Keys<E, K : Any>(
    val table: InputTable<E, K, *>,
    val prefix: List<Any> = emptyList(),
) : InputKey<E, Set<K>> {
    override fun read(environment: E): Set<K> = table.rows(environment).keys.filterTo(LinkedHashSet()) { table.path(it).startsWith(prefix) }
}

/** Whether this path lies under [prefix]. */
internal fun List<Any>.startsWith(prefix: List<Any>): Boolean = size >= prefix.size && subList(0, prefix.size) == prefix

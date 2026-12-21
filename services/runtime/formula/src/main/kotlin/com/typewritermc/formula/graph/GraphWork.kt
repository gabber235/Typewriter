package com.typewritermc.formula.graph

import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong

/**
 * The work reads and advances did on a graph, counted for whoever pinned or advanced it by the [kind] of key each step
 * touched, so an operation can say what it cost in graph steps instead of time, and which kinds of query that work went
 * to. Reads of one pin may run on several threads at once, so the counts are atomic. Outside this module work is made
 * only by [counted], which always hands it to a recorder, so no count is dropped unseen.
 *
 * Work asked to list its keys also keeps each result the graph gained through it, in order: one computed on a graph
 * that is no fork, also a rerun that gave an equal result, and each one a merged fork computed. A fork is scratch until
 * it is merged, so what a fork computes is listed by the merge that keeps it.
 */
class GraphWork
    @PublishedApi
    internal constructor(
        listKeys: Boolean = false,
    ) {
        private val byKind = ConcurrentHashMap<String, Tally>()
        private val gained: MutableList<GraphKey<*>>? = if (listKeys) ArrayList() else null
        private val invalid: MutableSet<GraphKey<*>>? = if (listKeys) linkedSetOf() else null

        @Volatile
        private var closed = false

        /** What the reads and advances did so far, over every kind of key. */
        fun counts(): Counts = byKind.values.map(Tally::counts).fold(Counts()) { sum, it -> sum + it }

        /** What the reads and advances did so far, per [kind] of key. */
        fun countsByKind(): Map<String, Counts> = byKind.mapValues { (_, tally) -> tally.counts() }

        /** Each result the graph gained through this work so far, in order. Fails for work not asked to list its keys. */
        fun recomputed(): List<GraphKey<*>> {
            val keys = checkNotNull(gained) { "This work was not asked to list the keys it recomputed." }
            return synchronized(keys) { keys.toList() }
        }

        /** The results whose dependencies this work invalidated, with each result listed once. */
        fun invalidated(): Set<GraphKey<*>> {
            val keys = checkNotNull(invalid) { "This work was not asked to list invalidated keys." }
            return synchronized(keys) { keys.toSet() }
        }

        /** [key] ran its compute; [kept] when the graph it ran on is no fork, so the graph gained its result. */
        internal fun computed(
            key: GraphKey<*>,
            kept: Boolean,
        ) {
            tallyOf(key).computed.incrementAndGet()
            if (kept) gain(listOf(key))
        }

        /** A merge kept the results of [keys], which a fork computed and counted on the work that read it. */
        internal fun merged(keys: Collection<GraphKey<*>>) {
            check(!closed) { CLOSED }
            gain(keys)
        }

        internal fun cleaned(key: GraphKey<*>) = tallyOf(key).cleaned.incrementAndGet()

        internal fun dirtied(key: GraphKey<*>) {
            tallyOf(key).dirtied.incrementAndGet()
            invalid?.let { keys -> synchronized(keys) { keys += key } }
        }

        internal fun walked(key: GraphKey<*>) = tallyOf(key).walked.incrementAndGet()

        internal fun read(key: GraphKey<*>) = tallyOf(key).read.incrementAndGet()

        private fun gain(keys: Collection<GraphKey<*>>) {
            val list = gained ?: return
            synchronized(list) { list += keys }
        }

        private fun tallyOf(key: GraphKey<*>): Tally {
            check(!closed) { CLOSED }
            return byKind.computeIfAbsent(key.kind) { Tally() }
        }

        /** Ends the counting: what reads do on this work from now on fails instead of going uncounted. */
        @PublishedApi
        internal fun close() {
            closed = true
        }

        private class Tally {
            val computed = AtomicLong()
            val cleaned = AtomicLong()
            val dirtied = AtomicLong()
            val walked = AtomicLong()
            val read = AtomicLong()

            fun counts() = Counts(computed.get(), cleaned.get(), dirtied.get(), walked.get(), read.get())
        }

        private operator fun Counts.plus(other: Counts) =
            Counts(
                computed + other.computed,
                cleaned + other.cleaned,
                dirtied + other.dirtied,
                walked + other.walked,
                read + other.read,
            )

        companion object {
            private const val CLOSED = "This work was already recorded, so nothing more can count on it."

            /**
             * Runs [block] on fresh work and hands that work to [record] once [block] ends, also when it fails. The work
             * is closed first, so a read that kept it past [block] fails instead of counting what [record] never sees.
             * With [listKeys], the work also lists each result the graph gained through it.
             */
            inline fun <T> counted(
                record: (GraphWork) -> Unit,
                listKeys: Boolean = false,
                block: (GraphWork) -> T,
            ): T {
                val work = GraphWork(listKeys)
                try {
                    return block(work)
                } finally {
                    work.close()
                    record(work)
                }
            }
        }

        data class Counts(
            /** Queries that ran their compute, also when the result turned out equal. */
            val computed: Long = 0,
            /** Results a change marked that were found unchanged without running their compute, each once per revision. */
            val cleaned: Long = 0,
            /** Edges an advance marked as possibly changed, each once until a read cleans it. */
            val dirtied: Long = 0,
            /** Keys a walk of what a query read visited. */
            val walked: Long = 0,
            /**
             * Reads a caller or a running query made through the graph, each one, also of a memo already current, so a
             * loop over many keys inside one compute costs what it reads.
             */
            val read: Long = 0,
        )
    }

/**
 * What kind of key this is, the one name work counts and telemetry use for it: the simple name of its class, or
 * `anonymous` for a class that has none. A part of a table names its table too, as `RowOf(ScopeSaid)`, so work on one
 * table counts apart from another's.
 */
val GraphKey<*>.kind: String
    get() {
        val table = tableOf(this) ?: return javaClass.simpleName.ifEmpty { "anonymous" }
        return tableKinds.computeIfAbsent(table) { ConcurrentHashMap() }.computeIfAbsent(javaClass) {
            "${javaClass.simpleName}(${table.javaClass.simpleName.ifEmpty { "anonymous" }})"
        }
    }

/** The table [key] is a part of, if it is one. */
private fun tableOf(key: GraphKey<*>): Any? =
    when (key) {
        is Row<*, *, *> -> key.table
        is Rows<*, *, *> -> key.table
        is Keys<*, *> -> key.table
        is RowOf<*, *, *, *> -> key.table
        is EntriesOf<*, *, *, *, *> -> key.index
        is DerivedPart<*, *> -> key.table
        else -> null
    }

/** The kind of each part of each table, built once, so counting a step builds no name. */
private val tableKinds = ConcurrentHashMap<Any, ConcurrentHashMap<Class<*>, String>>()

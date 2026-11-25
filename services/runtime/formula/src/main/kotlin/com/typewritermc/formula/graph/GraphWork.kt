package com.typewritermc.formula.graph

import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong

/**
 * The work reads and advances did on a graph, counted for whoever pinned or advanced it by the kind of key each step
 * touched, so an operation can say what it cost in graph steps instead of time, and which kinds of query that work went
 * to. Reads of one pin may run on several threads at once, so the counts are atomic. Outside this module work is made only by [counted], which
 * always hands it to a recorder, so no count is dropped unseen.
 */
class GraphWork
    @PublishedApi
    internal constructor() {
        private val byKind = ConcurrentHashMap<Class<*>, Tally>()

        @Volatile
        private var closed = false

        /** What the reads and advances did so far, over every kind of key. */
        fun counts(): Counts = byKind.values.map(Tally::counts).fold(Counts()) { sum, it -> sum + it }

        /** What the reads and advances did so far, per kind of key: the simple name of the key's class. */
        fun countsByKind(): Map<String, Counts> =
            buildMap {
                byKind.forEach { (kind, tally) ->
                    merge(kind.simpleName.ifEmpty { "anonymous" }, tally.counts()) { a, b -> a + b }
                }
            }

        internal fun computed(key: GraphKey<*>) = tallyOf(key).computed.incrementAndGet()

        internal fun cleaned(key: GraphKey<*>) = tallyOf(key).cleaned.incrementAndGet()

        internal fun dirtied(key: GraphKey<*>) = tallyOf(key).dirtied.incrementAndGet()

        internal fun walked(key: GraphKey<*>) = tallyOf(key).walked.incrementAndGet()

        internal fun read(key: GraphKey<*>) = tallyOf(key).read.incrementAndGet()

        private fun tallyOf(key: GraphKey<*>): Tally {
            check(!closed) { "This work was already recorded, so nothing more can count on it." }
            return byKind.computeIfAbsent(key.javaClass) { Tally() }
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
            /**
             * Runs [block] on fresh work and hands that work to [record] once [block] ends, also when it fails. The work
             * is closed first, so a read that kept it past [block] fails instead of counting what [record] never sees.
             */
            inline fun <T> counted(
                record: (GraphWork) -> Unit,
                block: (GraphWork) -> T,
            ): T {
                val work = GraphWork()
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

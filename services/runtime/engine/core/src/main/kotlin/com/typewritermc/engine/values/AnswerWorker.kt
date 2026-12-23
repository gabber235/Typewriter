package com.typewritermc.engine.values

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch

/**
 * Works out for readers what they may not run themselves. Everything asked while it is busy is one next batch at one
 * view, so a formula slower than its readers runs once for all of them.
 *
 * It holds no more than its readers wait for: one that gives up, such as a decision whose tick has no time left, takes
 * its question back, and only the one being worked out right now still ends.
 */
internal class AnswerWorker(
    private val newest: () -> ReadView,
    private val snapshot: () -> ReadView,
) {
    private val lock = Any()
    private val waiting = LinkedHashSet<Ask<*>>()

    /** What the running batch took, until its readers are answered. */
    private val taken = LinkedHashSet<Ask<*>>()
    private val asked = Channel<Unit>(Channel.CONFLATED)
    private var asks = 0L
    private var closed = false

    @Volatile
    var started = false
        private set

    /** Runs [work] at the newest view, and gives what the graph was right after with it. Until then the caller suspends. */
    suspend fun <T> ask(work: (ReadView) -> T): Pair<T, ReadView> {
        val ask =
            synchronized(lock) {
                if (closed) throw stopped()
                Ask(++asks, work).also { waiting += it }
            }
        asked.trySend(Unit)
        try {
            return ask.done.await()
        } finally {
            synchronized(lock) {
                waiting -= ask
                taken -= ask
            }
        }
    }

    /** Answers in [scope] until that ends or the handle closes. Each batch runs inside [during]. */
    fun start(
        scope: CoroutineScope,
        during: (() -> Unit) -> Unit,
    ): AutoCloseable {
        started = true
        val answering = scope.launch { for (each in asked) during(::answer) }
        // The worker may be stuck in a formula when the engine stops. Whoever waits for it must not be.
        val watching =
            scope.launch(start = CoroutineStart.UNDISPATCHED) {
                try {
                    awaitCancellation()
                } finally {
                    close()
                }
            }
        return AutoCloseable {
            answering.cancel()
            watching.cancel()
            close()
        }
    }

    private fun answer() {
        // What is asked from here on may need newer samples than this view has.
        val last = synchronized(lock) { waiting.lastOrNull() }?.number ?: return
        val view = newest()
        while (true) {
            val ask = take(last) ?: break
            ask.run(view)
        }
        val settled = snapshot()
        synchronized(lock) { taken.toList() }.forEach { it.finish(settled) }
    }

    /** The next question up to [last] that someone still waits for. */
    private fun take(last: Long): Ask<*>? =
        synchronized(lock) {
            waiting.firstOrNull()?.takeIf { it.number <= last }?.also {
                waiting -= it
                taken += it
            }
        }

    private fun close() {
        val left =
            synchronized(lock) {
                closed = true
                waiting + taken
            }
        left.forEach { it.done.completeExceptionally(stopped()) }
    }

    private fun stopped() = CancellationException("This engine stopped")

    private class Ask<T>(
        val number: Long,
        private val work: (ReadView) -> T,
    ) {
        val done = CompletableDeferred<Pair<T, ReadView>>()
        private var result: Result<T>? = null

        fun run(view: ReadView) {
            result = runCatching { work(view) }
        }

        fun finish(settled: ReadView) {
            checkNotNull(result).fold({ done.complete(it to settled) }, done::completeExceptionally)
        }
    }
}

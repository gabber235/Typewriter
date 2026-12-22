package com.typewritermc.engine.paper.utils

import com.github.shynixn.mccoroutine.bukkit.asyncDispatcher
import com.github.shynixn.mccoroutine.bukkit.minecraftDispatcher
import com.typewritermc.core.utils.TypewriterDispatcher
import com.typewritermc.engine.paper.logger
import com.typewritermc.engine.paper.plugin
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.logging.Level
import kotlin.coroutines.CoroutineContext
import kotlin.time.Duration
import kotlin.time.TimeMark
import kotlin.time.TimeSource

/**
 * Queues the blocks dispatched to the server thread, so that [blockServerThread] can run them while
 * the Bukkit scheduler is blocked. Otherwise the scheduler runs them, one task per block.
 */
private object ServerThreadQueue : CoroutineDispatcher() {
    private val scheduler = plugin.minecraftDispatcher[CoroutineDispatcher]!!
    private val pending = ConcurrentLinkedQueue<Runnable>()
    private val added = Channel<Unit>(Channel.CONFLATED)

    override fun isDispatchNeeded(context: CoroutineContext): Boolean = scheduler.isDispatchNeeded(context)

    override fun dispatch(context: CoroutineContext, block: Runnable) {
        pending.add(block)
        added.trySend(Unit)
        scheduler.dispatch(context) { pending.poll()?.run() }
    }

    suspend fun runPending(until: TimeMark): Nothing {
        while (true) {
            while (until.hasNotPassedNow()) (pending.poll() ?: break).run()
            added.receive()
        }
    }
}

private object PaperTickedAsyncDispatcher : TypewriterDispatcher(plugin.asyncDispatcher)
private object PaperSyncDispatcher : TypewriterDispatcher(ServerThreadQueue)

val Dispatchers.Sync: CoroutineDispatcher get() = PaperSyncDispatcher
val Dispatchers.TickedAsync: CoroutineDispatcher get() = PaperTickedAsyncDispatcher

/**
 * Blocks the server thread until [block] completes. Use it in event handlers whose work has to be
 * done before the event returns, and call it from the server thread.
 *
 * Coroutines on [Dispatchers.Sync] keep running during the wait, so [block] can wait for a coroutine
 * that needs the server thread. With [runBlocking] that is a deadlock. Tasks that Paper queues for
 * the server thread do not run, so a [org.bukkit.entity.Entity.teleportAsync] cannot complete.
 *
 * @param timeout the longest time to block. After that, [block] continues on [Dispatchers.Sync], and
 * a failure is logged because no caller is left to receive it.
 * @return true if [block] completed within the timeout.
 * @throws Throwable what [block] threw, if it failed within the timeout.
 */
fun blockServerThread(timeout: Duration, block: suspend () -> Unit): Boolean = runBlocking {
    val deadline = TimeSource.Monotonic.markNow() + timeout
    val work = CoroutineScope(Dispatchers.Sync).async(start = CoroutineStart.UNDISPATCHED) { block() }
    val runner = launch { ServerThreadQueue.runPending(deadline) }
    val finished = withTimeoutOrNull(timeout) { work.await() } != null
    runner.cancel()
    if (!finished) work.logFailure()
    finished
}

private fun Deferred<Unit>.logFailure() = invokeOnCompletion { cause ->
    if (cause == null || cause is CancellationException) return@invokeOnCompletion
    logger.log(Level.SEVERE, "A block that ran past the server thread timeout failed", cause)
}

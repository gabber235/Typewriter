package com.typewritermc.engine.live

import com.typewritermc.discovery.runExtension
import com.typewritermc.live.LiveKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import java.util.logging.Level
import java.util.logging.Logger

/**
 * Works out again what depends on live values, on one worker, so a formula never costs the thread that owns the players
 * more than its samples.
 *
 * Requests that come while the worker is busy are one next pass. Samples that come meanwhile wait and reach the graph
 * together before that pass, the last of each key: each change of the graph makes a running read start over, so a
 * criterion slower than a tick would otherwise never finish.
 */
internal class Rechecks(
    private val revision: () -> Long,
    private val commit: (Map<LiveKey<*>, LiveSample>) -> Unit,
) : AutoCloseable {
    private val requested = Channel<Unit>(Channel.CONFLATED)
    private val handOff = Any()
    private var busy = false
    private val waiting = LinkedHashMap<LiveKey<*>, LiveSample>()
    private var worker: Job? = null

    /** The graph revision everything was worked out for. What changed after it may still open a key. */
    @Volatile
    var settled: Long = -1
        private set

    /** Asks for a pass over the newest graph. It never waits, so a listener inside the graph may call it. */
    fun request() {
        requested.trySend(Unit)
    }

    /**
     * Puts [samples] in the graph and asks for a pass. While one runs, only a key that has no value yet ([known] says
     * not) goes in at once, since someone may wait for it.
     */
    fun commit(
        samples: Map<LiveKey<*>, LiveSample>,
        known: (LiveKey<*>) -> Boolean,
    ) {
        if (samples.isEmpty()) return
        synchronized(handOff) {
            val later = if (busy) samples.filterKeys(known) else emptyMap()
            val now = samples - later.keys
            waiting -= now.keys
            waiting += later
            if (now.isNotEmpty()) commit(now)
        }
        request()
    }

    /** Starts the worker in [scope]. Each pass runs [steps] in order; one that fails is reported and holds up no other. */
    fun start(
        scope: CoroutineScope,
        steps: List<() -> Unit>,
    ) {
        worker =
            scope.launch {
                for (request in requested) {
                    do {
                        synchronized(handOff) { busy = true }
                        pass(steps)
                    } while (takeWaiting())
                }
            }
        request()
    }

    /** Puts what waited in the graph. False, and no longer busy, when nothing did. */
    private fun takeWaiting(): Boolean =
        synchronized(handOff) {
            busy = waiting.isNotEmpty()
            if (busy) {
                commit(waiting.toMap())
                waiting.clear()
            }
            busy
        }

    private suspend fun pass(steps: List<() -> Unit>) {
        val from = revision()
        steps.forEach { isolated(it) }
        settled = from
    }

    private suspend fun isolated(step: () -> Unit) {
        try {
            runExtension(step) { failure -> log.log(Level.WARNING, "Working out live values failed.", failure) }
        } catch (cancelled: CancellationException) {
            // A writer that was cancelled ends its own work, never this worker.
            currentCoroutineContext().ensureActive()
            log.log(Level.WARNING, "A live writer was cancelled.", cancelled)
        }
    }

    override fun close() {
        worker?.cancel()
        requested.close()
    }

    private companion object {
        val log: Logger = Logger.getLogger(Rechecks::class.java.name)
    }
}

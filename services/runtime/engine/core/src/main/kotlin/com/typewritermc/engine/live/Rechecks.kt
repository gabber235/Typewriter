package com.typewritermc.engine.live

import com.typewritermc.discovery.runExtension
import com.typewritermc.engine.values.EngineGraph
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
 * Requests that come while the worker is busy are one next pass. Samples that come meanwhile reach the graph together
 * before that pass, the last of each key: each change of the graph makes a running read start over, so a criterion
 * slower than a tick would otherwise never finish. Whoever reads meanwhile does see them ([EngineGraph.writeLater]).
 */
internal class Rechecks(
    private val graph: EngineGraph,
) : AutoCloseable {
    private val requested = Channel<Unit>(Channel.CONFLATED)
    private val handOff = Any()

    /** How many are working something out that a change of the graph would make start over. */
    private var busy = 0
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
     * Puts [samples] in the graph and asks for a pass. While something is worked out, only a key that has no value yet
     * goes in at once, since someone may wait for it.
     */
    fun commit(samples: Map<LiveKey<*>, LiveSample>) {
        if (samples.isEmpty()) return
        synchronized(handOff) {
            val later = if (busy > 0) samples.filterKeys { it in graph.state.live } else emptyMap()
            graph.writeLater(later)
            graph.writeLive(samples - later.keys)
        }
        request()
    }

    /**
     * Runs [work], which reads the graph for someone else, without samples making it start over. When samples wait
     * already it reads a view that has them, which nothing makes start over, and must not hold them up any longer.
     */
    fun during(work: () -> Unit) {
        val counted = synchronized(handOff) { !graph.holdsSamples.also { if (!it) busy++ } }
        try {
            work()
        } finally {
            if (counted && ended()) request()
        }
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
                        synchronized(handOff) { busy++ }
                        pass(steps)
                    } while (ended())
                }
            }
        request()
    }

    /** Puts what waited in the graph once nothing is worked out any more. False when nothing went in. */
    private fun ended(): Boolean = synchronized(handOff) { --busy == 0 && graph.writeWaiting() }

    private suspend fun pass(steps: List<() -> Unit>) {
        val from = graph.revision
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

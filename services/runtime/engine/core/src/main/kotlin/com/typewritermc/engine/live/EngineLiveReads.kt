package com.typewritermc.engine.live

import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.events.RuleAnswer
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveReads
import com.typewritermc.live.orNull
import kotlinx.coroutines.withTimeoutOrNull
import java.util.logging.Logger
import kotlin.time.Duration.Companion.seconds

/** A run reads the graph's values. */
internal class EngineLiveReads(
    private val graph: EngineGraph,
) : LiveReads {
    override fun <T : Live> peek(key: LiveKey<T>): RuleAnswer<T?> = graph.peek(LiveValue(key)) { it.orNull() }

    /** A value on another engine is waited for only so long, as that engine may be gone. The run is skipped without it. */
    override suspend fun <T : Live> read(key: LiveKey<T>): T? {
        if (graph.state.remote == null || graph.state.arrivals.holds(key)) return graph.await(LiveValue(key)).orNull()
        // This wait bounds a read of the graph, which counts no work.
        @Suppress("ForbiddenMethodCall/engineWaits")
        val answer = withTimeoutOrNull(ELSEWHERE_WITHIN) { graph.await(LiveValue(key)) }
        if (answer == null) log.warning("No engine answered within $ELSEWHERE_WITHIN for the live value of ${key.identities}.")
        return answer?.orNull()
    }

    private companion object {
        val ELSEWHERE_WITHIN = 1.seconds
        val log: Logger = Logger.getLogger(EngineLiveReads::class.java.name)
    }
}

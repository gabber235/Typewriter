package com.typewritermc.engine.live

import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.answerOf
import com.typewritermc.events.RuleAnswer
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveReads
import com.typewritermc.live.orNull

/** A run reads the graph's values. On the thread that owns the players a missing one is written on the spot. */
internal class EngineLiveReads(
    private val graph: EngineGraph,
    private val writers: LiveWriters,
) : LiveReads {
    override fun <T : Live> peek(key: LiveKey<T>): RuleAnswer<T?> = answerOf { graph.read(LiveValue(key)).orNull() }

    override suspend fun <T : Live> read(key: LiveKey<T>): T? {
        writers.writeMissing(key)
        return graph.await(LiveValue(key)).orNull()
    }
}

package com.typewritermc.engine.evidence

import com.typewritermc.engine.live.ComputedLive
import com.typewritermc.engine.live.LiveRow
import com.typewritermc.engine.values.EngineState
import com.typewritermc.evidence.Inspection
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Key
import com.typewritermc.types.TypewriterType

/**
 * The [sequence] of the newest record of an open [inspection] on [engine]: a hint to read again. It has a value only while
 * the inspection is open. Other engines can see it, so it names neither the viewer nor the player.
 */
@TypewriterType(id = "3f0a9c52-8d1b-7e46-b2c7-61f4d08e5a93")
data class EvidenceAdvanced(
    @Key val engine: Engine,
    @Key val inspection: Inspection,
    val sequence: Long,
) : Live

/** The event runtime writes the value at the end of a tick, and only while something reads it. */
class NewestEvidence : ComputedLive<EvidenceAdvanced> {
    override val declaration: String = DECLARATION

    override fun query(key: LiveKey<EvidenceAdvanced>): Query<EngineState, LiveAnswer<EvidenceAdvanced>> = Newest(key)

    internal companion object {
        val DECLARATION: String = EvidenceAdvancedLiveShape().declaration
    }
}

private data class Newest(
    val key: LiveKey<EvidenceAdvanced>,
) : Query<EngineState, LiveAnswer<EvidenceAdvanced>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<EvidenceAdvanced> = reads.read(LiveRow(key))
}

package com.typewritermc.engine.values

import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.stored.Place
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredReads

/** A provider snapshot records reads on the source query. An invocation may suspend on the same addresses. */
internal class EngineStoredReads private constructor(
    private val graph: EngineGraph?,
    private val reads: QueryReads<EngineState>?,
) : StoredReads {
    constructor(graph: EngineGraph) : this(graph, null)
    constructor(reads: QueryReads<EngineState>) : this(null, reads)

    private fun codec(): StoredCodec {
        val content = reads?.read(AppliedContent) ?: checkNotNull(graph).read(AppliedContent)
        val values = content.values ?: throw NotLoaded("The applied publication")
        return StoredCodec(values.catalog, values.bindings)
    }

    override fun peek(place: Place): RuleAnswer<Stored?> =
        answerOf {
            val codec = codec()
            val wire = codec.wire(place)
            val rows = reads?.read(StoredRows(wire)) ?: checkNotNull(graph).read(StoredRows(wire))
            rows[wire]?.let(codec::record)
        }

    override suspend fun read(place: Place): Stored? {
        val graph = checkNotNull(graph) { "Source projections use snapshots only" }
        val wire = codec().wire(place)
        val row = graph.await(StoredRows(wire))[wire] ?: return null
        return codec().record(row)
    }
}

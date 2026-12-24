package com.typewritermc.engine.values

import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.TrackedGraph

/** Gives current answers of the engine graph. */
internal interface GraphReader {
    fun <T> read(key: GraphKey<T>): T
}

/**
 * A query that runs a formula a creator wrote, which may take any time. Only a worker runs one: whoever decides or
 * handles an event reads its current answer or suspends until the worker has it.
 */
internal interface MayBeSlow

/** What a reader may run itself: whatever costs no more than reading. */
internal val ONLY_QUICK: (Query<*, *>) -> Boolean = { it !is MayBeSlow }

/** Where a read happens: the graph as it moves on, or a fork of it at [state] that stays as it is. */
internal class ReadView(
    val graph: TrackedGraph<EngineState>,
    private val state: EngineState?,
    /** The revision of the engine graph a fork was made at. */
    val revision: Long,
) {
    /**
     * Whether [other] has the publication, claims and stored data of this view. A handler of an ended tick may decide on
     * that tick's samples, never on content or a session that is no longer here.
     */
    fun differsOnlyInSamples(other: EngineState): Boolean = state?.withoutSamples() == other.withoutSamples()

    /** Every sample also starts a new moment. */
    private fun EngineState.withoutSamples() = copy(live = emptyMap(), moment = 0)
}

/** An [answer] with where it was read. */
internal class Answered<T>(
    val answer: RuleAnswer<T>,
    val view: ReadView,
    val revision: Long,
) {
    fun at(view: ReadView) = Answered(answer, view, revision)
}

/** A pure leaf evaluation. Missing data stays inside the reader, outside extension exception handlers. */
internal class PendingRead<T>(
    val body: (QueryReads<EngineState>) -> T,
) : Query<EngineState, RuleAnswer<T>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): RuleAnswer<T> = answerOf { body(reads) }
}

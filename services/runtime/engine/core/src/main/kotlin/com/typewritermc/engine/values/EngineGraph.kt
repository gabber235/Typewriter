package com.typewritermc.engine.values

import com.typewritermc.engine.events.EngineContent
import com.typewritermc.events.EntryReader
import com.typewritermc.formula.graph.DemandListener
import com.typewritermc.formula.graph.GraphDemand
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.StaleRevision
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.values.valueChanges
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Session
import kotlin.time.Duration
import kotlin.time.TimeSource

/**
 * The one tracked graph of an engine deployment over what it runs: the applied publication's values and the sessions it
 * holds ([EngineState]). Derives and the engine's own queries read it tracked, handlers read it inline through
 * [reader], and its observers' demand reaches [listener], an input closing only once it stayed undemanded for [grace].
 * It forgets results nothing demands, so it grows with demand, not with everyone who ever played.
 *
 * A publication is one advance over what changed: the rows of each record that differ, so a derive reruns only when a
 * value it read differs. A change of what the engine holds is one advance of the held sessions.
 */
class EngineGraph(
    engine: Engine,
    held: Set<Session>,
    grace: Duration,
    listener: DemandListener = DemandListener { _, _ -> },
    time: TimeSource.WithComparableMarks = TimeSource.Monotonic,
) {
    @Volatile
    var state: EngineState = EngineState(engine, EngineContent.EMPTY, held)
        private set

    private val graph = TrackedGraph(state, demand = GraphDemand(grace, listener, forgets = true, time = time))

    /** The entry reader of handlers: values inline, keeping nothing; each formula's check kept. */
    val reader: EntryReader =
        EntryValueReader(
            object : EntryReads {
                override fun <T> run(block: (QueryReads<EngineState>, QueryReads<EngineState>) -> T): T {
                    while (true) {
                        try {
                            // The graph's step counts go to no recorder yet; the engine reports handler times, not graph steps.
                            return GraphWork.counted(record = {}) { work -> block(graph.inline(work), graph.pin(work)) }
                        } catch (_: StaleRevision) {
                            // A publication or a change of what the engine holds overtook the read: read the newest.
                            continue
                        }
                    }
                }
            },
        )

    /** Makes [content] the applied publication, in one advance over the inputs it changed. */
    @Synchronized
    fun publish(content: EngineContent) {
        val before = state
        val next = before.copy(content = content)
        val changed = LinkedHashSet<InputKey<EngineState, *>>()
        changed += AppliedContent
        changed += ContentTypes
        val earlier = before.records
        val later = next.records
        (earlier.keys + later.keys).forEach { resource ->
            // Only a record a publication holds is read, so one demanded but not loaded yet is never asked here.
            val was = if (resource in earlier) earlier[resource] else null
            val now = if (resource in later) later[resource] else null
            if (was != now) {
                changed += PublishedRecord(resource)
                changed += valueChanges(resource, was, now)
            }
        }
        advance(next, changed)
    }

    /** Makes [held] the sessions the engine holds. */
    @Synchronized
    fun hold(held: Set<Session>) = advance(state.copy(held = held), setOf(HeldSubjects))

    private fun advance(
        next: EngineState,
        changed: Set<InputKey<EngineState, *>>,
    ) {
        state = next
        GraphWork.counted(record = {}) { work -> graph.advance(next, changed, work) }
    }

    /** Reads [keys] at the current revision, stored, as the engine's own queries are. */
    fun <T> read(key: GraphKey<T>): T = GraphWork.counted(record = {}) { work -> graph.pin(work).read(key) }

    /** Keeps [key] and what it reads demanded until the handle closes. */
    fun observe(key: GraphKey<*>): AutoCloseable = graph.observe(key)

    /** Ends the grace of every key undemanded for longer than the grace. */
    @Synchronized
    fun expire() = GraphWork.counted(record = {}) { work -> graph.advance(state, emptySet(), work) }
}

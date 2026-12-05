package com.typewritermc.engine.values

import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.session.FollowedRows
import com.typewritermc.engine.session.SessionClaim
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
import com.typewritermc.identity.Protagonist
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
 * value it read differs. A change of what the engine claims is one advance of its claims, and the followed sessions of
 * protagonists that loaded together are one advance.
 */
class EngineGraph(
    engine: Engine,
    claims: Map<Session, SessionClaim>,
    grace: Duration,
    listener: DemandListener = DemandListener { _, _ -> },
    time: TimeSource.WithComparableMarks = TimeSource.Monotonic,
) {
    @Volatile
    var state: EngineState = EngineState(engine, EngineContent.EMPTY, claims)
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

    /** The graph's current revision. */
    val revision: Long get() = graph.revision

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
        val exportsBefore =
            before.content.values
                ?.exports
                .orEmpty()
        val exportsAfter = content.values?.exports.orEmpty()
        (exportsBefore.keys + exportsAfter.keys).forEach { resource ->
            if (exportsBefore[resource] != exportsAfter[resource]) changed += PublishedExport(resource)
        }
        advance(next, changed)
    }

    /** Makes [claims] the sessions the engine claims. */
    @Synchronized
    fun hold(claims: Map<Session, SessionClaim>) = advance(state.copy(claims = claims), setOf(ClaimedSessions, HeldSubjects))

    /**
     * Sets the followed sessions of each protagonist of [rows] in one advance: its rows once its follow caught up, or
     * null once it is no longer followed, so it has no answer again.
     */
    @Synchronized
    fun follow(rows: Map<Protagonist, FollowedRows?>) {
        if (rows.isEmpty()) return
        val followed = LinkedHashMap(state.followed)
        rows.forEach { (protagonist, sessions) -> if (sessions == null) followed.remove(protagonist) else followed[protagonist] = sessions }
        advance(state.copy(followed = followed), rows.keys.mapTo(linkedSetOf()) { FollowedSessions(it) })
    }

    private fun advance(
        next: EngineState,
        changed: Set<InputKey<EngineState, *>>,
    ) {
        state = next
        GraphWork.counted(record = {}) { work -> graph.advance(next, changed, work) }
    }

    /** Reads [key] at the newest revision, stored, as the engine's own queries are. */
    fun <T> read(key: GraphKey<T>): T {
        while (true) {
            try {
                return GraphWork.counted(record = {}) { work -> graph.pin(work).read(key) }
            } catch (_: StaleRevision) {
                // An advance overtook the read: read the newest.
                continue
            }
        }
    }

    /** Keeps [key] and what it reads demanded until the handle closes. */
    fun observe(key: GraphKey<*>): AutoCloseable = graph.observe(key)

    /** Whether some observer demands [key] now. */
    fun demands(key: GraphKey<*>): Boolean = graph.demands(key)

    /** Ends the grace of every key undemanded for longer than the grace. */
    @Synchronized
    fun expire() = GraphWork.counted(record = {}) { work -> graph.advance(state, emptySet(), work) }
}

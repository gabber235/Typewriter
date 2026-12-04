package com.typewritermc.formula.graph

import java.util.concurrent.ConcurrentLinkedQueue
import kotlin.time.ComparableTimeMark
import kotlin.time.Duration
import kotlin.time.TimeSource

/**
 * Told which inputs became demanded and which stopped being demanded, so a source or a key value follow can open and
 * close what feeds them. Calls arrive one at a time, in the order the graph decided them, never under a graph lock, so
 * a listener may read or advance the graph.
 */
fun interface DemandListener {
    fun changed(
        opened: Set<InputKey<*, *>>,
        closed: Set<InputKey<*, *>>,
    )
}

/**
 * How a graph treats demand. A key is demanded while a path of recorded reads leads to it from an observed root
 * ([TrackedGraph.observe]): the observed key itself, what its result read, what those results read, and through a
 * derived table or an index the source parts and row results it is answered from. Once a key stops being demanded it
 * waits out [grace], measured on [time], and only then is an input reported closed to [listener] and, in a graph that
 * [forgets], a result dropped. A key demanded again within its grace never closes. A graph that forgets also drops a
 * result nothing demanded once its grace after it was stored passed, so its results stay as many as its demand.
 */
data class GraphDemand(
    val grace: Duration,
    val listener: DemandListener = DemandListener { _, _ -> },
    val forgets: Boolean = false,
    val time: TimeSource.WithComparableMarks = TimeSource.Monotonic,
)

/**
 * What one graph knows of its demand: how many observers and demanded readers reach each key, what each demanded table
 * part is answered from, which inputs the listener holds open, and when each key stopped being demanded. Only the graph
 * that owns it changes it, under its lock; a fork starts with none.
 */
internal class DemandState(
    val policy: GraphDemand,
) {
    /** How many observers each observed key has. */
    val observers = HashMap<GraphKey<*>, Int>()

    /** How many observers and demanded readers reach each demanded key; a key missing here is not demanded. */
    val needs = HashMap<GraphKey<*>, Int>()

    /** What each demanded part of a derived table or an index is answered from, counted in [needs]. */
    val members = HashMap<DerivedPart<*, *>, MutableSet<GraphKey<*>>>()

    /** The demanded parts of each derived table and index, so a row result that appears under one joins its demand. */
    val partsOf = HashMap<Table<*, *, *>, MutableSet<DerivedPart<*, *>>>()

    /** The inputs the listener was told are open. */
    val open = HashSet<InputKey<*, *>>()

    /** When each key stopped being demanded, oldest first: an open input to close, or a result to forget. */
    val ended = LinkedHashMap<GraphKey<*>, ComparableTimeMark>()

    /** Opened (true) and closed (false) inputs in the order decided, waiting to reach the listener. */
    private val outbox = ConcurrentLinkedQueue<Pair<InputKey<*, *>, Boolean>>()

    /** Held while one caller hands the outbox to the listener, so calls never overlap or reorder. */
    private val delivery = Any()

    fun opened(key: InputKey<*, *>) {
        if (open.add(key)) outbox += key to true
    }

    fun closed(key: InputKey<*, *>) {
        if (open.remove(key)) outbox += key to false
    }

    /** Marks [key] as no longer demanded from now, after anything it was marked with before. */
    fun end(key: GraphKey<*>) {
        ended.remove(key)
        ended[key] = policy.time.markNow()
    }

    /**
     * Hands what the graph decided so far to the listener, as one net change: an input opened and closed again since
     * the last call is left out. Called with no graph lock held.
     */
    fun deliver() {
        if (outbox.isEmpty()) return
        synchronized(delivery) {
            val opened = LinkedHashSet<InputKey<*, *>>()
            val closed = LinkedHashSet<InputKey<*, *>>()
            while (true) {
                val (key, open) = outbox.poll() ?: break
                if (open) {
                    if (!closed.remove(key)) opened += key
                } else if (!opened.remove(key)) {
                    closed += key
                }
            }
            if (opened.isNotEmpty() || closed.isNotEmpty()) policy.listener.changed(opened, closed)
        }
    }
}

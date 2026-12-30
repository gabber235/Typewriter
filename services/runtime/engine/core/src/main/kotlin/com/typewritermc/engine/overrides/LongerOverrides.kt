package com.typewritermc.engine.overrides

import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.EngineTime
import com.typewritermc.engine.values.HeldSubjects
import com.typewritermc.formula.execution.duringOf
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Place
import com.typewritermc.types.toSkir
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Clock
import java.time.Instant
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaDuration
import kotlin.time.toKotlinDuration

/** An [override] on the row at [place]. */
data class OverrideAt(
    val override: ResourceIdentity<*>,
    val place: Place,
)

/** The overrides that go on for a while where their During holds, or did until just now. */
internal data object OverridesGoingOn : InputKey<EngineState, Set<OverrideAt>> {
    override fun read(environment: EngineState): Set<OverrideAt> = environment.goingOn
}

/**
 * Lets an override go on for its Keep Longer after its During stopped holding. The graph already says that it goes on while
 * During still holds, so nobody reads the value without it in between. A row it is no longer about, such as that of a player
 * who left, ends at once. [again] asks for the next look when the time of one is over.
 */
internal class LongerOverrides(
    private val graph: EngineGraph,
    private val clock: Clock,
    private val scope: CoroutineScope,
    private val again: () -> Unit,
) : AutoCloseable {
    private val observing = graph.observe(DuringLonger)

    /** When each one ends, or null while its During holds. */
    private var ends = emptyMap<OverrideAt, Instant?>()
    private var waiting: Waiting? = null

    /** Looks again which ones go on. Only the worker that works out live values calls it. */
    fun settle() {
        val now = clock.instant()
        val during = graph.read(DuringLonger)
        val next = LinkedHashMap<OverrideAt, Instant?>()
        for ((longer, rows) in during) {
            // Without rows it is not worked out yet, so what was known counts.
            if (rows == null) next += known(longer, now)
            rows?.forEach { (place, holds) ->
                val at = OverrideAt(longer.override, place)
                val end = if (holds) null else endOf(at, longer, now)
                if (holds || end != null) next[at] = end
            }
        }
        ends = next
        graph.goOn(next.keys)
        lookAgainAt(next.values.filterNotNull().minOrNull(), now)
    }

    private fun known(
        longer: Longer,
        now: Instant,
    ) = ends.filter { (at, end) -> at.override == longer.override && (end == null || now < end) }

    /** When [at] ends now that its During does not hold, or null when it is over or never went on. */
    private fun endOf(
        at: OverrideAt,
        longer: Longer,
        now: Instant,
    ): Instant? {
        if (at !in ends) return null
        return (ends[at] ?: (now + longer.by.toJavaDuration())).takeIf { now < it }
    }

    private fun lookAgainAt(
        end: Instant?,
        now: Instant,
    ) {
        if (waiting?.until == end) return
        waiting?.job?.cancel()
        waiting =
            end?.let {
                val left =
                    java.time.Duration
                        .between(now, it)
                        .toKotlinDuration()
                Waiting(it, scope.launch { askAfter(left) })
            }
    }

    /** Asks once [left] is over, and goes on asking until it is let go, since a clock that was set back is not there yet. */
    private suspend fun askAfter(left: Duration) {
        var wait = left
        while (true) {
            // Nobody waits for this. The override goes on meanwhile.
            @Suppress("ForbiddenMethodCall/engineWaits")
            delay(wait)
            again()
            wait = ASKED_AGAIN
        }
    }

    override fun close() {
        observing.close()
        waiting?.job?.cancel()
    }

    private class Waiting(
        val until: Instant,
        val job: Job,
    )

    private companion object {
        val ASKED_AGAIN = 1.seconds
    }
}

/** An [override] that goes on for [by] after its During. */
private data class Longer(
    val override: ResourceIdentity<*>,
    val variable: skirout.kernel.v1.resource_id.ResourceId,
    val by: Duration,
)

/** Whether the During of each override that goes on longer holds, for each row it is about. Null is one that is not worked out yet. */
private data object DuringLonger : Query<EngineState, Map<Longer, Map<Place, Boolean>?>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<Longer, Map<Place, Boolean>?> {
        val longer = reads.read(LongerPublished)
        if (longer.isEmpty()) return emptyMap()
        val players = reads.read(HeldSubjects).filterIsInstanceTo(linkedSetOf<Protagonist>())
        return longer.associateWith { reads.read(DuringRows(it, players)) }
    }
}

private data object LongerPublished : Query<EngineState, List<Longer>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<Longer> =
        reads.read(EntriesOf(OverrideEntry::class, null)).mapNotNull {
            val entry = it.entry as OverrideEntry<*>
            if (entry.keepLonger > Duration.ZERO) Longer(it.id, entry.variable.target.toSkir(), entry.keepLonger) else null
        }
}

private data class DuringRows(
    val longer: Longer,
    val players: Set<Protagonist>,
) : Query<EngineState, Map<Place, Boolean>?> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<Place, Boolean>? = known { duringOf(longer.override, longer.variable, players) { reads.read(EngineTime) } }
}

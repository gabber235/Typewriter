package com.typewritermc.engine.delivery

import kotlinx.coroutines.CompletableDeferred
import java.time.Clock
import java.time.Instant
import kotlin.time.Duration
import kotlin.time.toJavaDuration

/** Bounds of an [Occurrences] table. */
data class OccurrenceLimits(
    /** How far a clock of another process may be from this one. A record outlives its deadline by this much. */
    val margin: Duration,
    /** The furthest deadline a new occurrence may have, before the margin. */
    val horizon: Duration,
    val capacity: Int,
)

/** What a caller of [Occurrences.join] gets. */
sealed interface Joined<out R> {
    /** The caller runs the occurrence and completes [result]. */
    data class First<R>(
        val result: CompletableDeferred<R>,
    ) : Joined<R>

    /** The same occurrence is running or ran. */
    data class Again<R>(
        val result: CompletableDeferred<R>,
    ) : Joined<R>

    /** The id was used with other content. */
    data object Reused : Joined<Nothing>

    data object Expired : Joined<Nothing>

    data object Saturated : Joined<Nothing>
}

/**
 * The occurrences one run of an engine took, so an occurrence that arrives again joins the first instead of running
 * twice. A record stays until no valid retry can arrive. A full table refuses new occurrences and never forgets a valid
 * one. Time never goes back here: an occurrence that was too late once stays too late when the wall clock is set back.
 */
class Occurrences<K : Any, I : Any, R>(
    private val limits: OccurrenceLimits,
    private val clock: Clock,
) {
    private val records = HashMap<K, Record<I, R>>()
    private var latest = Instant.MIN

    @Synchronized
    fun join(
        id: K,
        input: I,
        deadline: Instant,
    ): Joined<R> {
        val now = maxOf(latest, clock.instant()).also { latest = it }
        val margin = limits.margin.toJavaDuration()
        records[id]?.let { return if (it.input == input) Joined.Again(it.result) else Joined.Reused }
        if (now.isAfter(deadline)) return Joined.Expired
        // A deadline out of range would hold its record for longer than the table is sized for.
        if (deadline.isAfter(now.plus(limits.horizon.toJavaDuration()).plus(margin))) return Joined.Expired
        if (records.size >= limits.capacity) records.values.removeAll { now.isAfter(it.deadline.plus(margin)) }
        if (records.size >= limits.capacity) return Joined.Saturated
        val result = CompletableDeferred<R>()
        records[id] = Record(input, deadline, result)
        return Joined.First(result)
    }

    private class Record<I, R>(
        val input: I,
        val deadline: Instant,
        val result: CompletableDeferred<R>,
    )
}

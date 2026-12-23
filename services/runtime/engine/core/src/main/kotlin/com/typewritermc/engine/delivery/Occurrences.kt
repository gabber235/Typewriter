package com.typewritermc.engine.delivery

import kotlinx.coroutines.CompletableDeferred
import java.security.MessageDigest
import java.time.Clock
import java.time.Instant
import java.util.HexFormat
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

/** One occurrence the table took. Whoever got it as [Joined.First] completes both, also when it fails. */
class Occurrence<R> {
    /** Complete once the occurrence has its place in the order, or is known not to need one. */
    val admitted: CompletableDeferred<Unit> = CompletableDeferred()
    val result: CompletableDeferred<R> = CompletableDeferred()
}

/** What a caller of [Occurrences.join] gets. */
sealed interface Joined<out R> {
    /** The caller runs the occurrence. */
    data class First<R>(
        val occurrence: Occurrence<R>,
    ) : Joined<R>

    /**
     * The same occurrence is running or ran. Until it is admitted, a caller must not tell its sender that it runs: the
     * sender would send the next one, which could then be admitted first.
     */
    data class Again<R>(
        val occurrence: Occurrence<R>,
    ) : Joined<R>

    /** The id was used with other content. */
    data object Reused : Joined<Nothing>

    data object Expired : Joined<Nothing>

    data object Saturated : Joined<Nothing>
}

/**
 * The occurrences one run of an engine took, so an occurrence that arrives again joins the first instead of running
 * twice. A record keeps the [fingerprint][fingerprintOf] of its content, not the content, and stays until no valid retry
 * can arrive. A full table refuses new occurrences and never forgets a valid one. Time never goes back here: an
 * occurrence that was too late once stays too late when the wall clock is set back.
 */
class Occurrences<K : Any, R>(
    private val limits: OccurrenceLimits,
    private val clock: Clock,
) {
    private val records = HashMap<K, Record<R>>()
    private var latest = Instant.MIN

    /** What [join] gives for an occurrence the table has already, or null for a new one, which is not taken. */
    @Synchronized
    fun find(
        id: K,
        fingerprint: String,
    ): Joined<R>? = records[id]?.let { if (it.fingerprint == fingerprint) Joined.Again(it.occurrence) else Joined.Reused }

    @Synchronized
    fun join(
        id: K,
        fingerprint: String,
        deadline: Instant,
    ): Joined<R> {
        val now = maxOf(latest, clock.instant()).also { latest = it }
        val margin = limits.margin.toJavaDuration()
        find(id, fingerprint)?.let { return it }
        if (now.isAfter(deadline)) return Joined.Expired
        // A deadline out of range would hold its record for longer than the table is sized for.
        if (deadline.isAfter(now.plus(limits.horizon.toJavaDuration()).plus(margin))) return Joined.Expired
        if (records.size >= limits.capacity) records.values.removeAll { now.isAfter(it.deadline.plus(margin)) }
        if (records.size >= limits.capacity) return Joined.Saturated
        val occurrence = Occurrence<R>()
        records[id] = Record(fingerprint, deadline, occurrence)
        return Joined.First(occurrence)
    }

    private class Record<R>(
        val fingerprint: String,
        val deadline: Instant,
        val occurrence: Occurrence<R>,
    )
}

/** Tells two requests apart by their encoded [content], at a fixed size however large they are. */
fun fingerprintOf(content: ByteArray): String = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(content))

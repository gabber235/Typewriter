package com.typewritermc.engine.stored

import skirout.editor.v1.stored.StoredOutcome
import java.util.UUID

/** A complete answer for one requested demand set at an atomic point in the changed stream. */
data class StoredSnapshot<K, V>(
    val epoch: UUID,
    val sequence: Long,
    val values: Map<K, V>,
    val through: Long,
    val seen: Long = 0,
)

/**
 * A stream step. Null removes an address. Empty changes also carry heartbeats and decision progress. [outcomes] tell what
 * was decided up to this step, once. [seen] is the last change of the realm it covers.
 */
data class StoredBatch<K, V>(
    val epoch: UUID,
    val sequence: Long,
    val changes: Map<K, V?>,
    val through: Long,
    val outcomes: List<StoredOutcome> = emptyList(),
    val seen: Long = 0,
)

class FollowRequest<K> internal constructor(
    internal val number: Long,
    val demand: Set<K>,
)

enum class BatchAcceptance { Buffered, Applied, Duplicate, Reload }

/**
 * Installs snapshots with concurrent pushes, rejecting obsolete demand and broken stream continuity. Last answers
 * remain available while ready is false so the owner can retain a valid display while requesting a new snapshot.
 */
class StoredFollow<K, V>(
    private val bufferCapacity: Int = 256,
    private val heartbeatNanos: Long = 15_000_000_000,
    private val accepts: (Set<K>, K) -> Boolean = { demand, key -> key in demand },
) {
    private var request = FollowRequest<K>(0, emptySet())
    private var epoch: UUID? = null
    private var sequence = 0L
    private var lastHeartbeat: Long? = null
    private var installing = false
    private val buffered = mutableListOf<StoredBatch<K, V>>()
    private val outcomes = mutableListOf<StoredOutcome>()

    /** The outcomes of steps [values] does not cover yet. The realm tells them once, so they outlive a broken stream. */
    private val waiting = linkedMapOf<Pair<UUID, Long>, List<StoredOutcome>>()

    /** The latest steps whose outcomes were told, so a step delivered again tells nothing. */
    private val told = linkedSetOf<Pair<UUID, Long>>()

    @Volatile var values: Map<K, V> = emptyMap()
        private set

    @Volatile var coveredDemand: Set<K> = emptySet()
        private set

    @Volatile var coveredThrough: Long = 0
        private set

    /** The last change of the realm [values] covers. */
    @Volatile var coveredSeen: Long = 0
        private set

    @Volatile var ready: Boolean = false
        private set

    init {
        require(bufferCapacity > 0 && heartbeatNanos > 0)
    }

    /** Subscribe to pushes before starting the matching snapshot request. */
    @Synchronized fun begin(demand: Set<K>): FollowRequest<K> {
        request = FollowRequest(Math.incrementExact(request.number), demand.toSet())
        values = values.filterKeys { accepts(request.demand, it) }
        coveredDemand = if (ready) coveredDemand.intersect(request.demand) else emptySet()
        installing = true
        buffered.clear()
        return request
    }

    @Synchronized fun install(
        expected: FollowRequest<K>,
        snapshot: StoredSnapshot<K, V>,
        now: Long,
    ): Boolean {
        if (expected !== request || !installing) return false
        require(snapshot.sequence >= 0 && snapshot.through >= 0)
        if (buffered.any { it.epoch != snapshot.epoch && it.epoch != epoch }) {
            invalidate()
            return false
        }
        val following = buffered.filter { it.epoch == snapshot.epoch && it.sequence > snapshot.sequence }
        var next = snapshot.sequence
        var through = snapshot.through
        var seen = snapshot.seen
        val result = snapshot.values.filterKeys { accepts(request.demand, it) }.toMutableMap()
        for (batch in following) {
            if (batch.epoch != snapshot.epoch || batch.sequence != next + 1 || batch.through < through) {
                invalidate()
                return false
            }
            apply(result, batch)
            next = batch.sequence
            through = batch.through
            seen = batch.seen
        }
        if (obsolete(snapshot.epoch, next, through)) {
            invalidate()
            return false
        }
        values = result.toMap()
        coveredDemand = request.demand
        // A renewal reads the rows after everything the streams before it told, so nothing waits any longer.
        waiting.keys.toList().forEach(::tell)
        epoch = snapshot.epoch
        sequence = next
        coveredThrough = through
        coveredSeen = seen
        lastHeartbeat = now
        buffered.clear()
        installing = false
        ready = true
        return true
    }

    @Synchronized fun push(
        batch: StoredBatch<K, V>,
        now: Long,
    ): BatchAcceptance {
        require(batch.sequence >= 0 && batch.through >= 0)
        val step = batch.epoch to batch.sequence
        if (batch.outcomes.isNotEmpty() && step !in told) waiting[step] = batch.outcomes
        if (installing) {
            val acceptance = buffer(batch)
            if (acceptance != BatchAcceptance.Buffered || !ready) return acceptance
            if (batch.epoch != epoch) return acceptance
        }
        return pushCurrent(batch, now)
    }

    private fun pushCurrent(
        batch: StoredBatch<K, V>,
        now: Long,
    ): BatchAcceptance {
        if (!ready || batch.epoch != epoch) {
            invalidate()
            return BatchAcceptance.Reload
        }
        if (batch.sequence <= sequence) return BatchAcceptance.Duplicate
        if (batch.sequence != sequence + 1 || batch.through < coveredThrough) {
            invalidate()
            return BatchAcceptance.Reload
        }
        values = values.toMutableMap().also { apply(it, batch) }.toMap()
        tell(batch.epoch to batch.sequence)
        sequence = batch.sequence
        coveredThrough = batch.through
        coveredSeen = batch.seen
        lastHeartbeat = now
        return BatchAcceptance.Applied
    }

    private fun tell(step: Pair<UUID, Long>) {
        outcomes += waiting.remove(step) ?: return
        told += step
        if (told.size > bufferCapacity) told.remove(told.first())
    }

    /** The outcomes [values] covers that were not taken before. */
    @Synchronized fun takeOutcomes(): List<StoredOutcome> = outcomes.toList().also { outcomes.clear() }

    private fun obsolete(
        stream: UUID,
        next: Long,
        through: Long,
    ): Boolean = through < coveredThrough || (stream == epoch && next < sequence)

    private fun buffer(batch: StoredBatch<K, V>): BatchAcceptance {
        if (buffered.size == bufferCapacity) {
            invalidate()
            return BatchAcceptance.Reload
        }
        // Repeated broker deliveries consume no additional buffer and cannot advance the prefix.
        if (buffered.lastOrNull()?.let { it.epoch == batch.epoch && it.sequence == batch.sequence } == true) {
            return BatchAcceptance.Duplicate
        }
        buffered += batch
        return BatchAcceptance.Buffered
    }

    private fun apply(
        target: MutableMap<K, V>,
        batch: StoredBatch<K, V>,
    ) {
        batch.changes.forEach { (key, value) ->
            if (accepts(request.demand, key)) {
                if (value == null) target.remove(key) else target[key] = value
            }
        }
    }

    @Synchronized fun checkHeartbeat(now: Long) {
        if (ready && lastHeartbeat?.let { now - it >= heartbeatNanos } == true) invalidate()
    }

    /** Disconnects and owner changes require a fresh snapshot even if no sequence gap was observed. */
    @Synchronized fun invalidate() {
        ready = false
        installing = false
        buffered.clear()
        lastHeartbeat = null
    }
}

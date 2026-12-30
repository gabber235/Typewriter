package com.typewritermc.engine.evidence

import com.typewritermc.evidence.EvidenceCount
import com.typewritermc.evidence.EvidenceGap
import com.typewritermc.evidence.EvidencePage
import com.typewritermc.evidence.EvidenceRecord
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.identity.EngineId
import com.typewritermc.types.ResourceId
import skirout.editor.v1.evidence.EvidenceCursor
import skirout.editor.v1.type_catalog.ValueLocation
import java.time.Instant
import java.util.TreeMap
import java.util.concurrent.atomic.AtomicLong

/** One thing the runtime did, apart from when and for which occurrence. Equal ones are counted together. */
internal data class Observed(
    val event: String,
    val step: EvidenceStep,
    val entry: ResourceId?,
    val rule: String?,
    val reason: String?,
    val engine: EngineId?,
    val link: ValueLocation? = null,
)

/** The counts of one lane and, while it is inspected, its records. [EngineEvidence] guards it. */
internal class LaneEvidence(
    private val limits: EvidenceLimits,
    private val recorder: String,
) {
    private class Count(
        var times: Long,
        var last: Instant,
    )

    /** From the one that happened longest ago to the last. */
    private val counts = LinkedHashMap<Observed, Count>()
    private var forgotten = 0L
    var window: RecordWindow? = null

    fun count(
        observed: Observed,
        at: Instant,
    ) {
        val key = if (observed.engine == null) observed else observed.copy(engine = null)
        val count = counts.remove(key) ?: Count(0, at)
        count.times++
        count.last = at
        counts[key] = count
        if (counts.size > limits.counts) {
            counts.remove(counts.keys.first())
            forgotten++
        }
    }

    fun page(
        records: List<EvidenceRecord>,
        next: EvidenceCursor,
        more: Boolean,
        gap: EvidenceGap,
        expires: Instant,
        now: Instant,
    ) = EvidencePage(
        records = records,
        recorder = recorder,
        next = next,
        more = more,
        gap = gap,
        counts =
            counts.map { (what, it) ->
                EvidenceCount(what.event, what.step, what.entry, what.rule, what.reason, it.times, it.last, what.link)
            },
        forgottenCounts = forgotten,
        expires = expires,
        now = now,
    )
}

/**
 * The records of one inspected lane in order, at most [capacity]. When it is full, the kind of record there is most of
 * loses its oldest, so a rule that runs every tick never pushes out one rare refusal.
 */
internal class RecordWindow(
    private val id: String,
    private val capacity: Int,
) {
    private val records = TreeMap<Long, Pair<Observed, EvidenceRecord>>()
    private val kinds = HashMap<Observed, ArrayDeque<Long>>()

    /** The sequence of the last record, also when nothing is kept. */
    private val sequence = AtomicLong()
    val newest: Long get() = sequence.get()

    /** A busy collector could not accept this observation. Its sequence still appears as a gap. */
    fun miss() {
        sequence.incrementAndGet()
    }

    /** When recording ends unless somebody reads again. */
    var until: Instant = Instant.MIN

    fun add(
        observed: Observed,
        record: (Long) -> EvidenceRecord,
    ) {
        if (records.size == capacity) evict()
        val number = sequence.incrementAndGet()
        records[number] = observed to record(number)
        kinds.getOrPut(observed) { ArrayDeque() } += number
    }

    private fun evict() {
        val (kind, kept) = kinds.entries.maxWith(compareBy({ it.value.size }, { -it.value.first() }))
        records.remove(kept.removeFirst())
        if (kept.isEmpty()) kinds.remove(kind)
    }

    fun page(
        after: EvidenceCursor?,
        limit: Int,
        lane: LaneEvidence,
        expires: Instant,
        now: Instant,
    ): EvidencePage {
        val through = newest
        val goesOn = after?.window == id
        val from = if (goesOn) after.sequence.coerceIn(0, through) else 0
        val rest = records.tailMap(from, false)
        val page = rest.values.take(limit).map { it.second }
        val more = page.size < rest.size
        val last = if (more) page.last().sequence else through
        val lost = last - from - page.size
        val gap =
            when {
                after != null && !goesOn -> EvidenceGap.Restarted
                lost > 0 -> EvidenceGap.Evicted(lost)
                else -> EvidenceGap.None
            }
        return lane.page(page, EvidenceCursor(window = id, sequence = last), more, gap, expires, now)
    }
}

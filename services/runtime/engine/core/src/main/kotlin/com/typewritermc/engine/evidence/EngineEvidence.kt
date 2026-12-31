package com.typewritermc.engine.evidence

import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.evidence.EvidenceLane
import com.typewritermc.evidence.EvidenceRecord
import com.typewritermc.evidence.Inspection
import com.typewritermc.evidence.InspectionAccess
import com.typewritermc.evidence.InspectionAnswer
import com.typewritermc.evidence.InspectionRequest
import com.typewritermc.evidence.Inspections
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.evidence.EVIDENCE_KEPT
import skirout.editor.v1.evidence.EvidenceCursor
import java.time.Clock
import java.time.Instant
import java.util.Collections
import java.util.UUID
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference
import java.util.concurrent.locks.ReentrantLock
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.concurrent.withLock
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaDuration

/** How much evidence one engine keeps. What does not fit is dropped and counted, and never delays the game. */
data class EvidenceLimits(
    /** Detailed records per inspected lane. */
    val records: Int = EVIDENCE_KEPT.records,
    /** Open inspections, including every viewer sharing a lane. Each keeps at most [records] records. */
    val inspections: Int = 32,
    /** Lanes one viewer inspects at once, so one viewer cannot take every window. */
    val perViewer: Int = 4,
    /** Different things counted per lane. */
    val counts: Int = 128,
    /** Lanes with counts. The one untouched for longest makes room, unless it is inspected. */
    val lanes: Int = 512,
    /** Causes named per occurrence. */
    val causes: Int = 16,
    /** How long recording stays on after a read. */
    val lease: Duration = 30.seconds,
    /** How long the newest record told to a follower stands before a newer one is told. */
    val hint: Duration = 250.milliseconds,
) {
    init {
        require(records > 1 && inspections > 0 && perViewer > 0 && counts > 0 && causes > 0) { "Evidence needs some room." }
        require(lanes > inspections) { "Every inspected lane needs counts too." }
    }
}

/**
 * What the event runtime of one engine run did, as it did it. The engine runs on [service], which the broker proves to
 * every engine this one sends an event to.
 *
 * Counts are always kept. Detailed records are kept only while a lane is inspected: a permitted [read] opens it for the
 * [EvidenceLimits.lease], and it ends once nobody permitted reads any more. Recording reads nothing of the game, runs no
 * extension code and drops detail on contention instead of waiting for a reader.
 */
class EngineEvidence(
    private val service: OccurrenceSource.Service,
    private val activation: EngineActivation,
    private val access: List<InspectionAccess> = emptyList(),
    internal val limits: EvidenceLimits = EvidenceLimits(),
    private val clock: Clock = Clock.systemUTC(),
) : Inspections {
    private val raised = AtomicLong()

    /** Readers may wait for a consistent page. Gameplay writers only try once. */
    private val lock = ReentrantLock()
    private val lanes = LinkedHashMap<EvidenceLane, LaneEvidence>(16, LOAD, true)
    private val open = HashMap<InspectionRequest, OpenInspection>()

    /** Replaced on open and close. A tick can sample cursors and count gaps without waiting for a page. */
    @Volatile
    private var active = emptyMap<Inspection, OpenInspection>()

    /** Called without the lock whenever an inspected lane got a record or an inspection ended. */
    @Volatile
    internal var moved: () -> Unit = {}

    /** An id for an occurrence this engine raises. */
    internal fun nextId(action: Boolean = false): OccurrenceId =
        OccurrenceId(if (action) OccurrenceSource.RealmHost else service, activation.id, "local-${raised.incrementAndGet()}")

    /** Whether this run of the engine raised [id]. Of an id, only its source is proven, so another service never passes for it. */
    internal fun raisedHere(id: OccurrenceId): Boolean =
        id.run == activation.id && (id.source == service || id.source == OccurrenceSource.RealmHost)

    internal fun occurrence(
        id: OccurrenceId,
        about: Identity?,
        what: OccurrenceName,
        causes: Causes = Causes.NONE,
    ): OccurrenceEvidence = OccurrenceEvidence(this, id, about, what, causes)

    internal fun add(
        lane: EvidenceLane,
        observed: Observed,
        by: OccurrenceEvidence,
    ) {
        val at = clock.instant()
        if (!lock.tryLock()) {
            val current = active.values.firstOrNull { it.lane == lane && it.until > at } ?: return
            current.window.miss()
            moved()
            return
        }
        try {
            val into = lanes.getOrPut(lane) { LaneEvidence(limits, activation.id) }
            roomForLanes()
            into.count(observed, at)
            val window = into.window?.takeIf { it.until > at } ?: return
            window.add(observed) { EvidenceRecord(it, at, observed, by) }
        } finally {
            lock.unlock()
        }
        moved()
    }

    override suspend fun read(
        viewer: Session,
        lane: EvidenceLane,
        after: EvidenceCursor?,
        limit: Int,
    ): InspectionAnswer = read(InspectionRequest(viewer, lane), after, limit, null)

    /** A fresh panel grant replaces the previous inspection, even if its close is still in flight. */
    suspend fun readForPanel(
        viewer: Session,
        lane: EvidenceLane,
        after: EvidenceCursor?,
        limit: Int,
        grant: String,
    ): InspectionAnswer = read(InspectionRequest(viewer, lane), after, limit, grant)

    private suspend fun read(
        request: InspectionRequest,
        after: EvidenceCursor?,
        limit: Int,
        grant: String?,
    ): InspectionAnswer {
        val before = lock.withLock { open[request] }
        val allowed = permits(request)
        var changed = false
        val answer =
            lock.withLock {
                val current = open[request]
                // A newer grant could have taken over, or a close could have ended this one while permission was checked.
                if (current !== before && (current == null || current.grant != grant)) return InspectionAnswer.NotPermitted
                if (!allowed || (current != null && current.grant != grant)) changed = end(listOf(request))
                if (!allowed) InspectionAnswer.NotPermitted else page(request, after, limit.coerceIn(1, Inspections.MOST_RECORDS), grant)
            }
        if (changed) moved()
        return answer
    }

    /** A delayed close from the panel may only end the inspection it was sent for. */
    fun close(inspection: Inspection) {
        val ended =
            lock.withLock {
                val request = open.entries.firstOrNull { it.value.id == inspection }?.key ?: return
                end(listOf(request))
            }
        if (ended) moved()
    }

    /** Ends the inspections nobody read for the lease. */
    internal fun expire() {
        if (!lock.tryLock()) return
        val changed =
            try {
                endExpired(clock.instant())
            } finally {
                lock.unlock()
            }
        if (changed) moved()
    }

    /**
     * The newest record of each inspection asked for, null for one that is not open. It changes at most once per
     * [EvidenceLimits.hint], and at once when an inspection ends.
     */
    internal fun newest(inspections: Collection<Inspection>): Map<Inspection, Long?> {
        if (inspections.isEmpty()) return emptyMap()
        val now = clock.instant()
        val current = active
        var pending = false
        val result =
            inspections.associateWith { asked ->
                val watch = current[asked]?.takeIf { it.until > now } ?: return@associateWith null
                val newest = watch.window.newest
                watch.tell(newest, now).also { if (it != newest) pending = true }
            }
        if (pending) moved()
        return result
    }

    private fun page(
        request: InspectionRequest,
        after: EvidenceCursor?,
        limit: Int,
        grant: String?,
    ): InspectionAnswer {
        val now = clock.instant()
        endExpired(now)
        if (request !in open && !roomFor(request)) return InspectionAnswer.Saturated
        val lane = lanes.getOrPut(request.lane) { LaneEvidence(limits, activation.id) }
        val until = now.plus(limits.lease.toJavaDuration())
        val inspection =
            open.getOrPut(request) {
                val window = lane.window ?: RecordWindow(UUID.randomUUID().toString(), limits.records).also { lane.window = it }
                OpenInspection(request.lane, window, grant, until).also { active = active + (it.id to it) }
            }
        inspection.until = until
        inspection.window.until = until
        roomForLanes()
        return InspectionAnswer.Page(inspection.window.page(after, limit, lane, until, now), inspection.id)
    }

    private fun roomFor(request: InspectionRequest): Boolean =
        open.size < limits.inspections && open.keys.count { it.viewer.protagonist == request.viewer.protagonist } < limits.perViewer

    private fun endExpired(now: Instant): Boolean = end(open.filterValues { it.until <= now }.keys.toList())

    /** Ends [requests] and drops the records of a lane nobody inspects any more. */
    private fun end(requests: List<InspectionRequest>): Boolean {
        val ended =
            requests.filter { request ->
                val removed = open.remove(request) ?: return@filter false
                active = active - removed.id
                true
            }
        ended.forEach { (_, lane) ->
            val until = open.filterKeys { it.lane == lane }.values.maxOfOrNull { it.until }
            lanes[lane]?.apply { if (until == null) window = null else window?.until = until }
        }
        return ended.isNotEmpty()
    }

    private fun roomForLanes() {
        if (lanes.size <= limits.lanes) return
        val eldest = lanes.entries.firstOrNull { it.value.window == null } ?: return
        lanes.remove(eldest.key)
    }

    /** Whether every part permits [request] now. */
    suspend fun permits(request: InspectionRequest): Boolean {
        if (access.isEmpty()) return false
        return try {
            // The caller waits for its answer and holds nothing of the game.
            @Suppress("ForbiddenMethodCall/engineWaits")
            withTimeoutOrNull(CHECK_WITHIN) { access.all { it.permits(request) } } ?: false
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Exception,
        ) {
            if (failure is CancellationException) currentCoroutineContext().ensureActive()
            log.log(Level.WARNING, "A permission check of an inspection failed and refuses it.", failure)
            false
        }
    }

    private class Hint(
        val sequence: Long,
        val at: Instant,
    )

    private inner class OpenInspection(
        val lane: EvidenceLane,
        val window: RecordWindow,
        val grant: String?,
        @Volatile var until: Instant,
    ) {
        val id = Inspection(UUID.randomUUID().toString())
        private val told = AtomicReference<Hint?>()

        fun tell(
            newest: Long,
            now: Instant,
        ): Long {
            val prior = told.get()
            if (prior != null && (prior.sequence >= newest || now.isBefore(prior.at.plus(limits.hint.toJavaDuration())))) {
                return prior.sequence
            }
            if (told.compareAndSet(prior, Hint(newest, now))) return newest
            return checkNotNull(told.get()).sequence
        }
    }

    private companion object {
        const val LOAD = 0.75f
        val CHECK_WITHIN = 5.seconds
        val log: Logger = Logger.getLogger(EngineEvidence::class.java.name)
    }
}

/** Whose evidence what happened to [this] is. */
internal val Identity?.lane: EvidenceLane
    get() =
        when (this) {
            is Protagonist -> EvidenceLane.Player(this)
            is Session -> EvidenceLane.Player(protagonist)
            else -> EvidenceLane.Engine
        }

/** The occurrences that led to one, at most a few of them by name. */
internal class Causes(
    val known: Set<OccurrenceId>,
    val more: Int = 0,
) {
    fun and(
        other: Causes,
        most: Int,
    ): Causes {
        val all = known + other.known
        val kept = if (all.size > most) all.take(most).toSet() else all
        return Causes(Collections.unmodifiableSet(kept), more + other.more + all.size - kept.size)
    }

    companion object {
        val NONE = Causes(emptySet())
    }
}

private fun EvidenceRecord(
    sequence: Long,
    at: Instant,
    observed: Observed,
    by: OccurrenceEvidence,
) = EvidenceRecord(
    sequence = sequence,
    at = at,
    occurrence = by.id,
    causes = by.causes.known,
    moreCauses = by.causes.more,
    event = observed.event,
    step = observed.step,
    entry = observed.entry,
    rule = observed.rule,
    reason = observed.reason,
    engine = observed.engine,
    publication = by.what.publication,
    link = observed.link,
    declaration = by.what.declaration,
    root = by.what.root,
)

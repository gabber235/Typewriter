package com.typewritermc.engine.delivery

import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.Lineage
import com.typewritermc.engine.events.seen
import com.typewritermc.engine.events.stillHolds
import com.typewritermc.engine.evidence.OccurrenceEvidence
import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Context
import com.typewritermc.events.Delivered
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.evidence.EvidenceReasons
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.flow.StateFlow
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventAvailability
import java.time.Clock
import java.time.Instant

/** What the event runtime gives delivery: the subject of an event, and one run of it on this engine. */
internal interface EventTarget {
    /** What this engine applied last, which is what a step of another engine is looked up in. */
    val published: EngineContent

    fun subjectOf(event: Event): Identity?

    /** One new occurrence for a send, before choosing its destinations. */
    fun raised(
        event: Event,
        lineage: Lineage,
        action: Boolean,
    ): OccurrenceEvidence

    /** [delivery] runs nothing here, because of [why]. */
    fun refused(
        delivery: Delivery,
        why: Delivered.Failed,
    )

    /**
     * Queues [delivery] as a chain and tells how it ended. [guard] runs as the chain starts, right before any rule, and
     * what it returns is the outcome instead.
     */
    fun deliver(
        delivery: Delivery,
        guard: suspend () -> Delivered.Failed?,
    ): Deferred<Delivered>

    /** Waits until what rules read here covers [change] of the realm. */
    suspend fun awaitStored(change: Long)

    /** Why no rule here would run for [delivery] now, or null when one could. Runs none and resolves no value for one. */
    suspend fun idleReason(delivery: Delivery): Delivered.Failed?
}

/** One event for this engine to run. */
internal data class Delivery(
    val occurrence: OccurrenceId,
    val event: Event,
    val subject: Identity?,
    val origin: Origin?,
    /** The holds of this engine the event is for, by claim id. None for an event about the engine itself. */
    val claims: Map<Session, String>,
    /** The publication the event is for: the chain runs only against it, and so does what it starts. */
    val publication: String?,
    val deadline: Instant,
    /** Every holder of the subject got the event, so what its rules emit about the same subject stays on each. */
    val everywhere: Boolean,
    /** What the chain brings along when [event] is the next step of one, null for an event by itself. */
    val brought: Context? = null,
)

/**
 * The checks every delivery passes before this engine runs it, whether its sender is this engine or another. They
 * hold at admission, and those that may change while the chain is queued hold again when it starts.
 */
internal class Admission(
    private val holding: Holding,
    private val target: EventTarget,
    private val actions: ExposedActions,
    private val clock: Clock,
    private val stopping: StateFlow<Boolean>,
) {
    private val waits = Waits(clock, stopping)

    /**
     * Queues [delivery], or gives why not at once. It is for its [claims][Delivery.claims] only: a session that is gone when the chain starts gets nothing, also when it is held again by then.
     */
    fun admit(delivery: Delivery): Deferred<Delivered> {
        val refusal =
            when {
                stopping.value -> STOPPING
                else -> outdated(delivery) ?: return target.deliver(delivery) { refusalAtStart(delivery) }
            }
        target.refused(delivery, refusal)
        return CompletableDeferred(refusal)
    }

    /**
     * Whether [delivery], which a user asked for, would run if it was admitted now. It queues nothing, so what holds now
     * is asked again when the delivery itself comes.
     */
    suspend fun check(delivery: Delivery): EventAvailability {
        if (stopping.value) return STOPPING.toAvailability()
        // As for a delivery: what a permission check is asked about is still there, before and after it.
        outdated(delivery)?.let { return it.toAvailability() }
        if (delivery.occurrence.source != OccurrenceSource.RealmHost || !actions.exposes(delivery.event)) {
            return unavailable(EmitRefusal.NOT_EXPOSED)
        }
        if (!permitted(delivery)) return unavailable(EmitRefusal.NOT_PERMITTED)
        val refusal = target.idleReason(delivery) ?: outdated(delivery)
        return refusal?.toAvailability() ?: EventAvailability.AVAILABLE
    }

    /** Whether every connection a chain runs for is still the same, so the chain may go on about it. */
    fun mayGoOn(claims: Map<Session, String>): Boolean = holding.stillHolds(claims)

    private suspend fun refusalAtStart(delivery: Delivery): Delivered.Failed? {
        // Permission is asked only for a target that is still there, and asking takes time, so both hold again after it.
        outdated(delivery)?.let { return it }
        val seen = delivery.brought?.seen ?: 0
        if (seen > 0) {
            waits.behind(delivery.deadline) { target.awaitStored(seen) }?.let { return it }
            outdated(delivery)?.let { return it }
        }
        if (delivery.occurrence.source != OccurrenceSource.RealmHost) return null
        return if (permitted(delivery)) outdated(delivery) else NOT_PERMITTED
    }

    /** Why [delivery] came too late: past its deadline, or after the holds it was sent for. */
    private fun outdated(delivery: Delivery): Delivered.Failed? =
        when {
            delivery.isLate() -> EXPIRED
            !holding.stillHolds(delivery.claims) -> MOVED
            else -> null
        }

    private suspend fun permitted(delivery: Delivery): Boolean {
        val request = ActionRequest(delivery.origin ?: return false, delivery.subject ?: return false)
        return actions.permits(delivery.event, request)
    }

    private fun Delivery.isLate() = clock.instant().isAfter(deadline)
}

/** The outcome of an event whose session left its engine, or connected to it again, before the event could start there. */
internal val MOVED = failed("session_moved", "The session is no longer on the engine the event was sent to.")
internal val EXPIRED = failed("expired", "The event reached the engine too late.")
internal val STOPPING = failed("engine_stopping", "The engine is stopping.")
internal val BEHIND = failed(EvidenceReasons.DATA_BEHIND, "What the chain stored did not reach the engine in time.")
private val NOT_PERMITTED = failed("not_permitted", "The user may not send the event.")

internal fun unavailable(refusal: EmitRefusal): EventAvailability = EventAvailability.RefusedWrapper(refusal)

internal fun Delivered.Failed.toAvailability(): EventAvailability = unavailable(EmitRefusal.FailedWrapper(reason.toWire()))

internal fun failed(
    code: String,
    message: String,
) = Delivered.Failed(EventReason(code, message))

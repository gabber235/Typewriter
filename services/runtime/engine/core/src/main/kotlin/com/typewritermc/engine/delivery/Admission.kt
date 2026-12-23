package com.typewritermc.engine.delivery

import com.typewritermc.engine.events.Holding
import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Delivered
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.flow.StateFlow
import java.time.Clock
import java.time.Instant

/** What the event runtime gives delivery: the subject of an event, and one run of it on this engine. */
internal interface EventTarget {
    fun subjectOf(event: Event): Identity?

    /**
     * Queues [delivery] as a chain and tells how it ended. [guard] runs as the chain starts, right before any rule, and
     * what it returns is the outcome instead.
     */
    fun deliver(
        delivery: Delivery,
        guard: suspend () -> Delivered.Failed?,
    ): Deferred<Delivered>
}

/** One event for this engine to run. */
internal data class Delivery(
    val event: Event,
    val subject: Identity?,
    val origin: Origin?,
    /** The publication the event is for: the chain runs only against it, and so does what it starts. */
    val publication: String?,
    val deadline: Instant,
    /** A user asked for it, so running it needs permission. */
    val action: Boolean,
    /** Every holder of the subject got the event, so what its rules emit about the same subject stays on each. */
    val everywhere: Boolean,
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
    /**
     * Queues [delivery], which was sent here for the [claims] of this engine, or gives why not at once. It is for those
     * claims only: a session that is gone when the chain starts gets nothing, also when it is held again by then.
     */
    fun admit(
        delivery: Delivery,
        claims: Map<Session, String>,
    ): Deferred<Delivered> {
        val refusal =
            when {
                stopping.value -> STOPPING
                else -> outdated(delivery, claims) ?: return target.deliver(delivery) { refusalAtStart(delivery, claims) }
            }
        return CompletableDeferred(refusal)
    }

    private suspend fun refusalAtStart(
        delivery: Delivery,
        claims: Map<Session, String>,
    ): Delivered.Failed? {
        // Permission is asked only for a target that is still there, and asking takes time, so both hold again after it.
        outdated(delivery, claims)?.let { return it }
        if (!delivery.action) return null
        return if (permitted(delivery)) outdated(delivery, claims) else NOT_PERMITTED
    }

    /** Why [delivery] came too late: past its deadline, or after the holds it was sent for. */
    private fun outdated(
        delivery: Delivery,
        claims: Map<Session, String>,
    ): Delivered.Failed? =
        when {
            delivery.isLate() -> EXPIRED
            !holding.stillHolds(claims) -> MOVED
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
private val NOT_PERMITTED = failed("not_permitted", "The user may not send the event.")

internal fun failed(
    code: String,
    message: String,
) = Delivered.Failed(EventReason(code, message))

/** Whether this engine still has exactly the holds in [claims], by claim id. */
private fun Holding.stillHolds(claims: Map<Session, String>): Boolean {
    val now = this.claims
    return claims.all { (session, claim) -> now[session]?.id == claim }
}

/** Whether this session is [subject] or a session of it. */
internal fun Session.isOf(subject: Identity?): Boolean = this == subject || protagonist == subject

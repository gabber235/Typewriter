package com.typewritermc.engine.delivery

import com.typewritermc.engine.events.Holding
import com.typewritermc.events.Delivered
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.event.DeliverEventRequest
import skirout.editor.v1.event.DeliverEventResponse
import skirout.editor.v1.event.DeliveryRefusal
import skirout.editor.v1.event.EventDelivery
import java.time.Clock
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** What the event runtime gives delivery: the subject of an event, and one run of it on this engine. */
internal interface EventTarget {
    fun subjectOf(event: Event): Identity?

    /** Queues [event] as a chain and tells how it ended. With a [publication], it only runs while that one is applied. */
    fun deliver(
        event: Event,
        origin: Origin?,
        publication: String?,
    ): Deferred<Delivered>
}

/**
 * The events other engines send this run of the engine. A delivery is admitted once: it must name this [activation], and
 * a delivery that arrives again joins the first. Only then is a new one checked against what the engine holds now, so a
 * retry after the player moved away still finds its result. A delivery that fails a check has that as its outcome.
 */
internal class EventInbox(
    private val activation: EngineActivation,
    private val holding: Holding,
    private val codec: StoredCodec,
    private val target: EventTarget,
    limits: OccurrenceLimits,
    clock: Clock,
) {
    private val occurrences = Occurrences<Pair<String, String>, EventDelivery, Delivered>(limits, clock)

    suspend fun handle(request: DeliverEventRequest): DeliverEventResponse =
        when (request) {
            DeliverEventRequest.DESCRIBE -> DeliverEventResponse.ActivationWrapper(activation.id)
            is DeliverEventRequest.DeliverWrapper -> deliver(request.value.delivery, request.value.waitMilliseconds.milliseconds)
            else -> error("Unknown request to an event inbox")
        }

    private suspend fun deliver(
        delivery: EventDelivery,
        wait: Duration,
    ): DeliverEventResponse {
        if (delivery.activation != activation.id) return refused(DeliveryRefusal.ACTIVATION_CHANGED)
        val result =
            when (val joined = occurrences.join(delivery.sender to delivery.occurrence, delivery, delivery.deadline)) {
                is Joined.First -> joined.result.also { admit(delivery, it) }
                is Joined.Again -> joined.result
                Joined.Reused -> return refused(DeliveryRefusal.REUSED)
                Joined.Expired -> return refused(DeliveryRefusal.EXPIRED)
                Joined.Saturated -> return refused(DeliveryRefusal.SATURATED)
            }

        // The chain is the work and is counted; this only waits to answer its sender.
        @Suppress("ForbiddenMethodCall/engineWaits")
        val outcome =
            if (result.isCompleted) result.await() else withTimeoutOrNull(wait.coerceIn(Duration.ZERO, MOST_WAIT)) { result.await() }
        return outcome?.let { DeliverEventResponse.FinishedWrapper(it.toWire()) } ?: DeliverEventResponse.RUNNING
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    private fun admit(
        delivery: EventDelivery,
        result: CompletableDeferred<Delivered>,
    ) {
        val event =
            try {
                codec.event(delivery.event)
            } catch (
                @Suppress("TooGenericExceptionCaught") failure: Exception,
            ) {
                log.log(Level.WARNING, "An engine sent an event this engine cannot read.", failure)
                result.complete(failed("unreadable_event", "The engine cannot read the event."))
                return
            }
        val refusal = refusal(delivery, target.subjectOf(event))
        if (refusal != null) {
            result.complete(refusal)
            return
        }
        val origin = delivery.origin?.toSession()?.let { Origin(it, it.protagonist.principal) }
        val running = target.deliver(event, origin, delivery.publication)
        running.invokeOnCompletion { failure -> result.complete(if (failure == null) running.getCompleted() else Delivered.Unknown) }
    }

    private fun refusal(
        delivery: EventDelivery,
        subject: Identity?,
    ): Delivered.Failed? {
        val claims = delivery.claims.associate { it.session.toSession() to it.claim }
        val addressed =
            delivery.destinations.any { it.value == holding.engine.id.value } &&
                if (subject is Engine) {
                    subject == holding.engine && claims.isEmpty()
                } else {
                    claims.isNotEmpty() &&
                        claims.keys.all { it.isOf(subject) }
                }
        return when {
            !addressed -> failed("wrong_destination", "The event is not about this engine or a session it was sent for.")
            !holding.stillHolds(claims) -> MOVED
            else -> null
        }
    }

    private fun refused(refusal: DeliveryRefusal) = DeliverEventResponse.RefusedErrorWrapper(refusal)

    private companion object {
        val MOST_WAIT = 30.seconds
        val log: Logger = Logger.getLogger(EventInbox::class.java.name)
    }
}

/** The outcome of an event whose session left its engine before the event was admitted there. */
internal val MOVED = failed("session_moved", "The session is no longer on the engine the event was sent to.")

internal fun failed(
    code: String,
    message: String,
) = Delivered.Failed(EventReason(code, message))

/** Whether this engine still has exactly the holds in [claims], by claim id. */
internal fun Holding.stillHolds(claims: Map<Session, String>): Boolean {
    val now = this.claims
    return claims.all { (session, claim) -> now[session]?.id == claim }
}

private fun Session.isOf(subject: Identity?): Boolean = this == subject || protagonist == subject

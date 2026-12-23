package com.typewritermc.engine.delivery

import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.isOf
import com.typewritermc.events.Delivered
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
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/**
 * One event of one [run] of an engine. The broker proved the [sender]; the rest is its own word and only tells its events
 * apart, so nobody can join or block an event of another service.
 */
internal data class OccurrenceId(
    val sender: Sender,
    val run: String,
    val occurrence: String,
)

/**
 * The events other engines send this run of the engine. A delivery is admitted once: it must name this [activation], and
 * a delivery that arrives again joins the first. Only then is a new one checked against what the engine holds now, so a
 * retry after the player moved away still finds its result. A delivery that fails a check has that as its outcome.
 *
 * What the realm's host sends is what a user asked for, so running it needs permission.
 */
internal class EventInbox(
    private val activation: EngineActivation,
    private val holding: Holding,
    private val codec: StoredCodec,
    private val target: EventTarget,
    private val admission: Admission,
    private val occurrences: Occurrences<OccurrenceId, Delivered>,
) {
    suspend fun handle(
        sender: Sender,
        request: DeliverEventRequest,
    ): DeliverEventResponse =
        when (request) {
            DeliverEventRequest.DESCRIBE -> DeliverEventResponse.ActivationWrapper(activation.id)
            is DeliverEventRequest.DeliverWrapper -> deliver(sender, request.value.delivery, request.value.waitMilliseconds.milliseconds)
            else -> error("Unknown request to an event inbox")
        }

    private suspend fun deliver(
        sender: Sender,
        delivery: EventDelivery,
        wait: Duration,
    ): DeliverEventResponse {
        if (delivery.activation != activation.id) return refused(DeliveryRefusal.ACTIVATION_CHANGED)
        val fingerprint = fingerprintOf(EventDelivery.serializer.toBytes(delivery).toByteArray())
        val id = OccurrenceId(sender, delivery.sender, delivery.occurrence)
        val result =
            when (val joined = occurrences.join(id, fingerprint, delivery.deadline)) {
                is Joined.First -> joined.occurrence.also { admit(sender, delivery, it) }.result
                is Joined.Again -> joined.occurrence.also { it.admitted.await() }.result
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

    /** Gives [occurrence] its place and its result, whatever happens here: nobody else ever would. */
    @OptIn(ExperimentalCoroutinesApi::class)
    private fun admit(
        sender: Sender,
        delivery: EventDelivery,
        occurrence: Occurrence<Delivered>,
    ) {
        var running: Deferred<Delivered>? = null
        try {
            running = receive(sender, delivery)
        } finally {
            // A failure in there may have come after the chain was queued.
            if (running == null) occurrence.result.complete(Delivered.Unknown)
            occurrence.admitted.complete(Unit)
        }
        running.invokeOnCompletion { failure ->
            occurrence.result.complete(if (failure == null) running.getCompleted() else Delivered.Unknown)
        }
    }

    private fun receive(
        sender: Sender,
        delivery: EventDelivery,
    ): Deferred<Delivered> {
        val event = delivery.read("the event") { codec.event(this.event) } ?: return refusal(UNREADABLE)
        val claims =
            delivery.read("who the event is for") { claims.associate { it.session.toSession() to it.claim } }
                ?: return refusal(INVALID)
        val caused =
            delivery.origin?.let { origin ->
                delivery.read("who caused the event") { origin.toSession() }
                    ?: return refusal(INVALID)
            }
        val subject = target.subjectOf(event)
        if (!isFor(delivery, subject, claims.keys)) return refusal(MISADDRESSED)
        return admission.admit(
            Delivery(
                event = event,
                subject = subject,
                origin = caused?.let { Origin(it, it.protagonist.principal) },
                claims = claims,
                publication = delivery.publication,
                deadline = delivery.deadline,
                action = sender == Sender.RealmHost,
                everywhere = delivery.destinations.size > 1,
            ),
        )
    }

    /** What [read] gets from this delivery, or null when another engine wrote something this one cannot take. */
    private fun <T : Any> EventDelivery.read(
        what: String,
        read: EventDelivery.() -> T,
    ): T? =
        try {
            read()
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Exception,
        ) {
            log.log(Level.WARNING, "Cannot read $what in a delivery of another engine.", failure)
            null
        }

    private fun isFor(
        delivery: EventDelivery,
        subject: Identity?,
        sessions: Set<Session>,
    ): Boolean =
        delivery.destinations.any { it.value == holding.engine.id.value } &&
            if (subject is Engine) {
                subject == holding.engine && sessions.isEmpty()
            } else {
                sessions.isNotEmpty() && sessions.all { it.isOf(subject) }
            }

    private fun refusal(outcome: Delivered.Failed): Deferred<Delivered> = CompletableDeferred(outcome)

    private fun refused(refusal: DeliveryRefusal) = DeliverEventResponse.RefusedErrorWrapper(refusal)

    private companion object {
        val MOST_WAIT = 30.seconds
        val UNREADABLE = failed("unreadable_event", "The engine cannot read the event.")
        val INVALID = failed("invalid_delivery", "The engine cannot read who the event is for.")
        val MISADDRESSED = failed("wrong_destination", "The event is not about this engine or a session it was sent for.")
        val log: Logger = Logger.getLogger(EventInbox::class.java.name)
    }
}

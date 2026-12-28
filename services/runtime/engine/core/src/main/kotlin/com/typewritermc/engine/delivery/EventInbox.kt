package com.typewritermc.engine.delivery

import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.isOf
import com.typewritermc.events.Context
import com.typewritermc.events.Delivered
import com.typewritermc.events.Event
import com.typewritermc.events.Origin
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.evidence.OccurrenceSource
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
import skirout.editor.v1.event.DeliveredContent
import skirout.editor.v1.event.DeliveryRefusal
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventDelivery
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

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
    private val steps = StepCodec(codec)

    suspend fun handle(
        sender: OccurrenceSource,
        request: DeliverEventRequest,
    ): DeliverEventResponse =
        when (request) {
            DeliverEventRequest.DESCRIBE -> DeliverEventResponse.ActivationWrapper(activation.id)
            is DeliverEventRequest.DeliverWrapper -> deliver(sender, request.value.delivery, request.value.waitMilliseconds.milliseconds)
            is DeliverEventRequest.CheckWrapper -> check(sender, request.value)
            else -> error("Unknown request to an event inbox")
        }

    /** Whether this engine would run [delivery] now. It gets no place among the occurrences, as nothing happens. */
    private suspend fun check(
        sender: OccurrenceSource,
        delivery: EventDelivery,
    ): DeliverEventResponse {
        if (delivery.activation != activation.id) return refused(DeliveryRefusal.ACTIVATION_CHANGED)
        if (!delivery.hasValidIds()) return DeliverEventResponse.CheckedWrapper(INVALID_IDS.toAvailability())
        val id = OccurrenceId(sender, delivery.sender, delivery.occurrence)
        val availability =
            when (val read = read(id, delivery)) {
                is Read.Ready -> {
                    admission.check(read.delivery)
                }

                is Read.Refused -> {
                    (read.outcome as? Delivered.Failed)?.takeIf { it != UNREADABLE }?.toAvailability()
                        ?: unavailable(EmitRefusal.NOT_EXPOSED)
                }
            }
        return DeliverEventResponse.CheckedWrapper(availability)
    }

    private suspend fun deliver(
        sender: OccurrenceSource,
        delivery: EventDelivery,
        wait: Duration,
    ): DeliverEventResponse {
        if (delivery.activation != activation.id) return refused(DeliveryRefusal.ACTIVATION_CHANGED)
        if (!delivery.hasValidIds()) return DeliverEventResponse.FinishedWrapper(INVALID_IDS.toWire())
        val fingerprint = fingerprintOf(EventDelivery.serializer.toBytes(delivery).toByteArray())
        val id = OccurrenceId(sender, delivery.sender, delivery.occurrence)
        val result =
            when (val joined = occurrences.join(id, fingerprint, delivery.deadline)) {
                is Joined.First -> joined.occurrence.also { admit(id, delivery, it) }.result
                is Joined.Again -> joined.occurrence.also { it.admitted.await() }.result
                Joined.Reused -> return refused(DeliveryRefusal.REUSED)
                Joined.Expired -> return refused(DeliveryRefusal.EXPIRED)
                Joined.Saturated -> return refused(DeliveryRefusal.SATURATED)
            }
        return answer(result, wait)
    }

    /** The chain is counted as work. This wait only bounds when we answer its sender. */
    private suspend fun answer(
        result: Deferred<Delivered>,
        wait: Duration,
    ): DeliverEventResponse {
        @Suppress("ForbiddenMethodCall/engineWaits")
        val outcome =
            if (result.isCompleted) result.await() else withTimeoutOrNull(wait.coerceIn(Duration.ZERO, MOST_WAIT)) { result.await() }
        return outcome?.let { DeliverEventResponse.FinishedWrapper(it.toWire()) } ?: DeliverEventResponse.RUNNING
    }

    private fun EventDelivery.hasValidIds(): Boolean =
        sender.isDeliveryId() && occurrence.isDeliveryId() && publication?.isDeliveryId() != false

    /** Gives [occurrence] its place and its result, whatever happens here: nobody else ever would. */
    @OptIn(ExperimentalCoroutinesApi::class)
    private fun admit(
        id: OccurrenceId,
        delivery: EventDelivery,
        occurrence: Occurrence<Delivered>,
    ) {
        var running: Deferred<Delivered>? = null
        try {
            running = receive(id, delivery)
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
        id: OccurrenceId,
        delivery: EventDelivery,
    ): Deferred<Delivered> =
        when (val read = read(id, delivery)) {
            is Read.Ready -> admission.admit(read.delivery)
            is Read.Refused -> CompletableDeferred(read.outcome)
        }

    private fun read(
        id: OccurrenceId,
        delivery: EventDelivery,
    ): Read {
        val content = delivery.read("the event") { contentOf(id) } ?: return Read.Refused(UNREADABLE)
        // Nothing runs without the entry of a step, so another engine of its player may still take it.
        val event = content.event ?: return Read.Refused(Delivered.NotHandled)
        val claims =
            delivery.read("who the event is for") { claims.associate { it.session.toSession() to it.claim } }
                ?: return Read.Refused(INVALID)
        val caused =
            delivery.origin?.let { origin ->
                delivery.read("who caused the event") { origin.toSession() }
                    ?: return Read.Refused(INVALID)
            }
        val causedBy =
            delivery.causedBy?.let { principal ->
                delivery.read("who caused the chain") { principal.toPrincipal() } ?: return Read.Refused(INVALID)
            }
        val subject = target.subjectOf(event)
        if (!isFor(delivery, subject, claims.keys)) return Read.Refused(MISADDRESSED)
        return Read.Ready(
            Delivery(
                occurrence = id,
                event = event,
                subject = subject,
                origin = caused?.let { Origin(it, it.protagonist.principal) },
                claims = claims,
                publication = delivery.publication,
                deadline = delivery.deadline,
                everywhere = delivery.destinations.size > 1,
                causedBy = causedBy,
                brought = content.brought,
            ),
        )
    }

    private fun EventDelivery.contentOf(id: OccurrenceId): Content =
        when (val content = content) {
            is DeliveredContent.EventWrapper -> Content(codec.event(content.value))
            is DeliveredContent.StepWrapper -> steps.decode(content.value, id, target.published).let { Content(it?.event, it?.brought) }
            else -> error("Unknown content of a delivery.")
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

    private fun refused(refusal: DeliveryRefusal) = DeliverEventResponse.RefusedErrorWrapper(refusal)

    /** What another engine wrote, once it is known to be for this one. */
    private sealed interface Read {
        class Ready(
            val delivery: Delivery,
        ) : Read

        class Refused(
            val outcome: Delivered,
        ) : Read
    }

    /** The [event] of a delivery, none for a step this publication has no entry for, and what a chain [brought] for a step. */
    private class Content(
        val event: Event?,
        val brought: Context? = null,
    )

    private companion object {
        val MOST_WAIT = 30.seconds
        val UNREADABLE = failed("unreadable_event", "The engine cannot read the event.")
        val INVALID_IDS = failed("invalid_delivery", "The engine cannot read the delivery identifiers.")
        val INVALID = failed("invalid_delivery", "The engine cannot read who the event is for.")
        val MISADDRESSED = failed("wrong_destination", "The event is not about this engine or a session it was sent for.")
        val log: Logger = Logger.getLogger(EventInbox::class.java.name)
    }
}

/** Identifiers are retained in the delivery ledger and can recur many times in one page of evidence. */
fun String.isDeliveryId(): Boolean = length in 1..MAX_ID_LENGTH && isNotBlank()

private const val MAX_ID_LENGTH = 128

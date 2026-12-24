package com.typewritermc.engine.panel

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.delivery.Joined
import com.typewritermc.engine.delivery.Lanes
import com.typewritermc.engine.delivery.Occurrence
import com.typewritermc.engine.delivery.OccurrenceLimits
import com.typewritermc.engine.delivery.Occurrences
import com.typewritermc.engine.delivery.fingerprintOf
import com.typewritermc.engine.delivery.isDeliveryId
import com.typewritermc.engine.delivery.serveEach
import com.typewritermc.engine.delivery.toSession
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.held
import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.eventEmit
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.event.DestinationOutcome
import skirout.editor.v1.event.EmitEventRequest
import skirout.editor.v1.event.EmitEventResponse
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventAvailability
import skirout.editor.v1.event.EventTarget
import skirout.editor.v1.type_catalog.DataValue
import java.time.Clock
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration.Companion.seconds
import skirout.kernel.v1.session_id.EngineId as WireEngineId
import skirout.kernel.v1.session_id.SessionId as WireSessionId

/**
 * Sends the events panel users act with. The user is the one the broker bound into the subject, never a value of the
 * request, and the tab must be a session this engine holds of that user. Only events a part exposes are sent, and only
 * when it permits this user, which the engine that runs the event asks once more. A click sent again joins the first, and
 * one bound to an earlier run of this engine is refused, because that run may have sent it. A click that is refused is
 * forgotten, so it takes no room from others.
 *
 * The clicks of one user are sent in the order they arrived. Nobody waits for another click's result.
 *
 * A tab may also ask whether a click would be sent and run now. That passes the same checks and sends nothing, and no
 * click relies on the answer.
 *
 * Built once by the panel engine's wiring: each parameter is one collaborator.
 */
@Suppress("LongParameterList")
class EventGateway(
    private val activation: EngineActivation,
    private val holding: Holding,
    private val delivery: EngineDelivery,
    private val messaging: StateFlow<HostedMessagingSession?>,
    private val realm: String,
    private val clock: Clock = Clock.systemUTC(),
    limits: OccurrenceLimits = EngineDelivery.INBOX,
) : RuntimeRegistrar {
    private val clicks = Occurrences<Pair<String, String>, EmitEventResponse>(limits, clock)
    private val lanes = Lanes()
    private val checking = Semaphore(CHECKS)

    /** Answers the panel until cancelled. */
    suspend fun serve(): Nothing =
        messaging.serveEach(PARALLELISM) { session ->
            val scope = RealmRouteScope(session.organizationId, realm)
            communicatorRoutes {
                unaryInOrder(scope.eventEmit, PARALLELISM, arrived = { lanes.enter(it.userId) }) { turn, call ->
                    handle(call.address.userId, call.request, turn)
                }
            }
        }

    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.coroutineScope.launch { serve() }
    }

    private suspend fun handle(
        user: String,
        request: EmitEventRequest,
        turn: Lanes.Turn,
    ): EmitEventResponse =
        when (request) {
            EmitEventRequest.OPEN -> EmitEventResponse.createOpened(gateway = activation.id, now = clock.instant())
            is EmitEventRequest.EmitWrapper -> emit(user, request.value, turn)
            is EmitEventRequest.CheckWrapper -> EmitEventResponse.CheckedWrapper(check(user, request.value, turn))
            else -> error("Unknown request to the event gateway")
        }

    private suspend fun emit(
        user: String,
        click: EmitEventRequest.Emit,
        turn: Lanes.Turn,
    ): EmitEventResponse {
        turn.await()
        val taken = take(user, click)
        // A click that is sent has its place by now, so the next one of the user may take its own.
        turn.leave()
        return when (taken) {
            is Taken.Refused -> {
                refused(taken.refusal)
            }

            is Taken.Sent -> {
                // The send is counted as work; this only waits to answer the tab.
                @Suppress("ForbiddenMethodCall/engineWaits")
                withTimeoutOrNull(ANSWER_WITHIN) { taken.result.await() } ?: EmitEventResponse.RUNNING
            }
        }
    }

    /** Whether [asked] would be sent and run now, asked of the engines a click would go to. */
    private suspend fun check(
        user: String,
        asked: EmitEventRequest.Check,
        turn: Lanes.Turn,
    ): EventAvailability {
        // It is no click, so the clicks of the user need not wait for it.
        turn.leave()
        // The panel asks again on its own, so more questions than this only take room from clicks.
        if (!checking.tryAcquire()) return EventAvailability.RefusedWrapper(EmitRefusal.SATURATED)
        try {
            // A question starts no work, so nothing has to count its wait.
            @Suppress("ForbiddenMethodCall/engineWaits")
            return withTimeoutOrNull(ANSWER_WITHIN) {
                when (val checked = check(user, asked.tab, asked.event, asked.target, asked.publication)) {
                    is Checked.Refused -> {
                        EventAvailability.RefusedWrapper(checked.refusal)
                    }

                    is Checked.Allowed -> {
                        val (event, subject, to, origin) = checked.action
                        delivery.check(event, subject, to, origin, asked.publication, ANSWER_WITHIN)
                    }
                }
            } ?: EventAvailability.RefusedWrapper(failed("check_timeout", "The server did not answer in time."))
        } finally {
            checking.release()
        }
    }

    /** Sends [click] unless it was sent before or may not be. Only a click that is sent is remembered. */
    private suspend fun take(
        user: String,
        click: EmitEventRequest.Emit,
    ): Taken {
        if (click.gateway != activation.id) return Taken.Refused(EmitRefusal.GATEWAY_CHANGED)
        val id = user to click.occurrence
        val fingerprint =
            fingerprintOf(
                EmitEventRequest.Emit.serializer
                    .toBytes(click)
                    .toByteArray(),
            )
        // Before the checks, as a retry must find its result also when the click would no longer be allowed.
        clicks.find(id, fingerprint)?.let { return it.taken() }
        if (!click.occurrence.isDeliveryId()) {
            return Taken.Refused(failed("invalid_request", "The request has no valid id."))
        }
        val action =
            when (val checked = check(user, click.tab, click.event, click.target, click.publication)) {
                is Checked.Allowed -> checked.action
                is Checked.Refused -> return Taken.Refused(checked.refusal)
            }
        val joined = clicks.join(id, fingerprint, click.deadline)
        if (joined is Joined.First) send(action, click, joined.occurrence)
        return joined.taken()
    }

    /** What every click and every question about one must pass here. */
    private suspend fun check(
        user: String,
        tabId: WireSessionId,
        value: DataValue,
        target: EventTarget,
        publication: String?,
    ): Checked {
        // A blank tab is no session at all.
        val tab =
            tabId.value
                .takeIf(String::isNotBlank)
                ?.let { Session(Protagonist(PrincipalId(PrincipalId.USER, user)), SessionId(it)) }
        if (tab == null || tab !in holding.held) return Checked.Refused(EmitRefusal.UNKNOWN_TAB)
        if (publication?.isDeliveryId() == false) {
            return Checked.Refused(failed("invalid_request", "The request names no valid publication."))
        }
        val event = exposedEvent(value)
        val subject = event?.let(delivery::subjectOf)
        if (event == null || subject == null) return Checked.Refused(EmitRefusal.NOT_EXPOSED)
        val to = target.toSendTo(subject) ?: return Checked.Refused(failed("invalid_request", "The request names no valid target."))
        val origin = Origin(tab, tab.protagonist.principal)
        if (!delivery.permits(event, ActionRequest(origin, subject))) return Checked.Refused(EmitRefusal.NOT_PERMITTED)
        return Checked.Allowed(Action(event, subject, to, origin))
    }

    private fun failed(
        code: String,
        message: String,
    ): EmitRefusal = EmitRefusal.FailedWrapper(EventReason(code, message).toWire())

    /** Sends [action] and gives [occurrence] its result, whatever happens here: a retry waits for it. */
    @OptIn(ExperimentalCoroutinesApi::class)
    private fun send(
        action: Action,
        click: EmitEventRequest.Emit,
        occurrence: Occurrence<EmitEventResponse>,
    ) {
        var sent: Deferred<SendResult>? = null
        try {
            sent =
                delivery.send(action.event, action.subject, action.to, action.origin, click.publication, click.deadline, action = true)
        } finally {
            if (sent == null) occurrence.result.complete(INTERNAL_ERROR)
            occurrence.admitted.complete(Unit)
        }
        sent.invokeOnCompletion { failure ->
            occurrence.result.complete(if (failure == null) sent.getCompleted().toWire() else INTERNAL_ERROR)
        }
    }

    private fun exposedEvent(value: DataValue): Event? =
        try {
            delivery.read(value).takeIf(delivery::exposes)
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Exception,
        ) {
            log.log(Level.FINE, "A panel sent an event this engine cannot read.", failure)
            null
        }

    /** An event a user may send, and whom it is for. */
    private data class Action(
        val event: Event,
        val subject: Identity,
        val to: SendTo,
        val origin: Origin,
    )

    private sealed interface Checked {
        class Allowed(
            val action: Action,
        ) : Checked

        class Refused(
            val refusal: EmitRefusal,
        ) : Checked
    }

    private sealed interface Taken {
        /** The click was sent, now or before. */
        class Sent(
            val result: Deferred<EmitEventResponse>,
        ) : Taken

        class Refused(
            val refusal: EmitRefusal,
        ) : Taken
    }

    private fun Joined<EmitEventResponse>.taken(): Taken =
        when (this) {
            is Joined.First -> Taken.Sent(occurrence.result)
            is Joined.Again -> Taken.Sent(occurrence.result)
            Joined.Reused -> Taken.Refused(EmitRefusal.REUSED)
            Joined.Expired -> Taken.Refused(EmitRefusal.EXPIRED)
            Joined.Saturated -> Taken.Refused(EmitRefusal.SATURATED)
        }

    private companion object {
        const val PARALLELISM = 256

        /** Leaves most of the room of [PARALLELISM] to clicks. */
        const val CHECKS = 64
        val INTERNAL_ERROR = EmitEventResponse.createInternalError()

        /** Below the panel's request timeout, so a slow event answers running rather than nothing. */
        val ANSWER_WITHIN = 5.seconds
        val log: Logger = Logger.getLogger(EventGateway::class.java.name)
    }
}

private fun refused(refusal: EmitRefusal) = EmitEventResponse.RefusedErrorWrapper(refusal)

/** Null for a target this engine does not know or a session that cannot exist. */
private fun EventTarget.toSendTo(subject: Identity): SendTo? =
    when (this) {
        is EventTarget.SelectedWrapper -> {
            runCatching { value.toSession() }.getOrNull()?.let { selected ->
                if (selected.protagonist == subject) SendTo.Connection(selected) else SendTo.Single
            }
        }

        EventTarget.SINGLE -> {
            SendTo.Single
        }

        EventTarget.EVERY -> {
            SendTo.Every
        }

        is EventTarget.SessionWrapper -> {
            runCatching { value.toSession() }.getOrNull()?.let { SendTo.Connection(it) }
        }

        else -> {
            null
        }
    }

private fun SendResult.toWire(): EmitEventResponse =
    when (this) {
        is SendResult.Answered -> {
            EmitEventResponse.DeliveredWrapper(
                outcomes.map { (to, outcome) ->
                    DestinationOutcome(
                        engine = WireEngineId(value = to.engine.value),
                        sessions = to.sessions.map { it.toWire() },
                        outcome = outcome.toWire(),
                    )
                },
            )
        }

        SendResult.NotHandled -> {
            EmitEventResponse.NOT_HANDLED
        }

        is SendResult.Ambiguous -> {
            refused(EmitRefusal.AmbiguousWrapper(candidates.map { it.toWire() }))
        }

        is SendResult.Refused -> {
            refused(EmitRefusal.FailedWrapper(reason.toWire()))
        }
    }

package com.typewritermc.engine.panel

import com.typewritermc.authoring.boundPaths
import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.authoring.FieldEdits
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
import com.typewritermc.events.Delivered
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.identity.EngineId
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
import skirout.editor.v1.authoring.FieldEditAsk
import skirout.editor.v1.event.DestinationOutcome
import skirout.editor.v1.event.EmitEventRequest
import skirout.editor.v1.event.EmitEventResponse
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventAvailability
import skirout.editor.v1.event.EventTarget
import skirout.editor.v1.event.FieldEditOutcome
import skirout.editor.v1.type_catalog.DataValue
import java.time.Clock
import java.time.Instant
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
 * An edit is a click whose event names one saved field. The engine that runs the event only gives the value: this
 * gateway checks that the user may still ask and saves it for them against what they saw. No engine ever gets a right to
 * write. What this run remembers ends with it, so an edit made for an earlier run is refused as any click is: that run may
 * have asked a server already. The realm can tell whether a value was saved, never whether a server was asked. So once a
 * request may have arrived, the panel never binds its ask to another run, and only the user can ask anew.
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
    private val edits: FieldEdits,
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
            is EmitEventRequest.EmitWrapper -> act(user, request.value.toClick(), turn)
            is EmitEventRequest.EditWrapper -> act(user, request.value.toClick(), turn)
            is EmitEventRequest.CheckWrapper -> EmitEventResponse.CheckedWrapper(check(user, request.value, turn))
            else -> error("Unknown request to the event gateway")
        }

    private suspend fun act(
        user: String,
        click: Click,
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
        click: Click,
    ): Taken {
        if (click.gateway != activation.id) return Taken.Refused(EmitRefusal.GATEWAY_CHANGED)
        val id = user to click.occurrence
        // Before the checks, as a retry must find its result also when the click would no longer be allowed.
        clicks.find(id, click.fingerprint)?.let { return it.taken() }
        if (!click.occurrence.isDeliveryId()) {
            return Taken.Refused(failed("invalid_request", "The request has no valid id."))
        }
        val action =
            when (val checked = check(user, click.tab, click.event, click.target, click.publication)) {
                is Checked.Allowed -> checked.action
                is Checked.Refused -> return Taken.Refused(checked.refusal)
            }
        fieldRefusal(click, action)?.let { return it }
        val joined = clicks.join(id, click.fingerprint, click.deadline)
        if (joined is Joined.First) send(action, click, joined.occurrence)
        return joined.taken()
    }

    private fun fieldRefusal(
        click: Click,
        action: Action,
    ): Taken.Refused? {
        val fields = click.event.boundPaths().size
        if (click.ask == null && fields > 0) return Taken.Refused(NEEDS_EDIT)
        if (click.ask != null && fields != 1) return Taken.Refused(ONE_FIELD)
        if (click.ask != null && action.to == SendTo.Every) return Taken.Refused(ONE_SERVER)
        return null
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

    /** Sends [action] and gives [occurrence] its result, whatever happens here: a retry waits for it. */
    private fun send(
        action: Action,
        click: Click,
        occurrence: Occurrence<EmitEventResponse>,
    ) {
        var following = false
        try {
            val sent =
                delivery.send(action.event, action.subject, action.to, action.origin, click.publication, click.deadline, action = true)
            if (click.ask == null) {
                sent.answers(occurrence) { it.toWire() }
            } else {
                edits.start(action.subject) { fill(action, click.ask, sent.await()) }.answers(occurrence) { it }
            }
            following = true
        } finally {
            if (!following) occurrence.result.complete(INTERNAL_ERROR)
            occurrence.admitted.complete(Unit)
        }
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    private fun <Sent> Deferred<Sent>.answers(
        occurrence: Occurrence<EmitEventResponse>,
        response: (Sent) -> EmitEventResponse,
    ) = invokeOnCompletion { failure ->
        occurrence.result.complete(if (failure == null) response(getCompleted()) else INTERNAL_ERROR)
    }

    /** Saves what the one engine in [result] gave, if it gave a value. Nothing was saved before this. */
    private suspend fun fill(
        action: Action,
        ask: FieldEditAsk,
        result: SendResult,
    ): EmitEventResponse {
        if (result !is SendResult.Answered) return result.toWire()
        val (from, delivered) = result.outcomes.entries.single()
        val outcome =
            when (delivered) {
                is Delivered.Filled -> save(action, ask, from.engine, delivered)
                is Delivered.Unavailable -> FieldEditOutcome.UnavailableWrapper(delivered.reason.toWire())
                is Delivered.Denied -> FieldEditOutcome.DeniedWrapper(delivered.reason.toWire())
                is Delivered.Failed -> FieldEditOutcome.FailedWrapper(delivered.reason.toWire())
                Delivered.Done, Delivered.NotHandled -> unfilled("no_value", "Nothing on the server gave a value for the field.")
                Delivered.Unknown -> unfilled("no_answer", "The server stopped answering. Nothing was saved.")
            }
        return EmitEventResponse.EditedWrapper(outcome)
    }

    /** The value took its time, so the user must still be there and still be allowed to ask for it. */
    private suspend fun save(
        action: Action,
        ask: FieldEditAsk,
        engine: EngineId,
        filled: Delivered.Filled,
    ): FieldEditOutcome {
        if (action.origin.session !in holding.held ||
            !delivery.permits(action.event, ActionRequest(action.origin, action.subject))
        ) {
            return FieldEditOutcome.DeniedWrapper(EventReason("not_permitted", "The user may not send the event any more.").toWire())
        }
        return edits.save(action.origin.principal.id, ask, engine, filled)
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

    /** One request to act. With an [ask] it is an edit of the field its event names. */
    private class Click(
        val gateway: String,
        val occurrence: String,
        val tab: WireSessionId,
        val event: DataValue,
        val target: EventTarget,
        val publication: String?,
        val deadline: Instant,
        val ask: FieldEditAsk?,
        /** Of the whole request, so an id stands for one click only. */
        val fingerprint: String,
    )

    private fun EmitEventRequest.Emit.toClick(): Click {
        val bytes = EmitEventRequest.Emit.serializer.toBytes(this)
        val sent = fingerprintOf(bytes.toByteArray())
        return Click(gateway, occurrence, tab, event, target, publication, deadline, ask = null, fingerprint = sent)
    }

    private fun EmitEventRequest.Edit.toClick(): Click {
        val bytes = EmitEventRequest.Edit.serializer.toBytes(this)
        val sent = fingerprintOf(bytes.toByteArray())
        return Click(gateway, ask.key, tab, ask.event, target, publication, deadline, ask, fingerprint = sent)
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
        val ONE_FIELD = failed("invalid_request", "An edit needs an event that names one field.")
        val NEEDS_EDIT = failed("invalid_request", "An event that names a field is sent as an edit.")
        val ONE_SERVER = failed("invalid_request", "One server gives the value of an edit.")

        /** Below the panel's request timeout, so a slow event answers running rather than nothing. */
        val ANSWER_WITHIN = 5.seconds
        val log: Logger = Logger.getLogger(EventGateway::class.java.name)
    }
}

private fun failed(
    code: String,
    message: String,
): EmitRefusal = EmitRefusal.FailedWrapper(EventReason(code, message).toWire())

private fun unfilled(
    code: String,
    message: String,
): FieldEditOutcome = FieldEditOutcome.FailedWrapper(EventReason(code, message).toWire())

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

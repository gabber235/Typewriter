package com.typewritermc.engine.panel

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.delivery.Joined
import com.typewritermc.engine.delivery.Occurrences
import com.typewritermc.engine.delivery.serveEach
import com.typewritermc.engine.delivery.toSession
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.held
import com.typewritermc.events.Event
import com.typewritermc.events.ExposedEvents
import com.typewritermc.events.Origin
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.eventEmit
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.event.DestinationOutcome
import skirout.editor.v1.event.EmitEventRequest
import skirout.editor.v1.event.EmitEventResponse
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventTarget
import java.time.Clock
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration.Companion.seconds
import skirout.kernel.v1.session_id.EngineId as WireEngineId

/**
 * Sends the events panel users act with. The user is the one the broker bound into the subject, never a value of the
 * request, and the tab must be a session this engine holds of that user. Only [exposed] events are sent. A click sent
 * again joins the first, and one bound to an earlier run of this engine is refused, because that run may have sent it.
 *
 * Built once by the panel engine's wiring: each parameter is one collaborator.
 */
@Suppress("LongParameterList")
class EventGateway(
    private val activation: EngineActivation,
    private val holding: Holding,
    private val delivery: EngineDelivery,
    exposed: List<ExposedEvents>,
    private val messaging: StateFlow<HostedMessagingSession?>,
    private val realm: String,
    private val clock: Clock = Clock.systemUTC(),
) : RuntimeRegistrar {
    private val exposed = exposed.flatMapTo(hashSetOf()) { it.events }
    private val clicks = Occurrences<Pair<String, String>, EmitEventRequest.Emit, EmitEventResponse>(EngineDelivery.INBOX, clock)

    /** Answers the panel until cancelled. */
    suspend fun serve(): Nothing =
        messaging.serveEach { session ->
            val scope = RealmRouteScope(session.organizationId, realm)
            communicatorRoutes { unary(scope.eventEmit, PARALLELISM) { call -> handle(call.address.userId, call.request) } }
        }

    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.coroutineScope.launch { serve() }
    }

    private suspend fun handle(
        user: String,
        request: EmitEventRequest,
    ): EmitEventResponse =
        when (request) {
            EmitEventRequest.OPEN -> EmitEventResponse.createOpened(gateway = activation.id, now = clock.instant())
            is EmitEventRequest.EmitWrapper -> emit(user, request.value)
            else -> error("Unknown request to the event gateway")
        }

    private suspend fun emit(
        user: String,
        click: EmitEventRequest.Emit,
    ): EmitEventResponse {
        if (click.gateway != activation.id) return refused(EmitRefusal.GATEWAY_CHANGED)
        val result =
            when (val joined = clicks.join(user to click.occurrence, click, click.deadline)) {
                is Joined.First -> joined.result.also { start(user, click, it) }
                is Joined.Again -> joined.result
                Joined.Reused -> return refused(EmitRefusal.REUSED)
                Joined.Expired -> return refused(EmitRefusal.EXPIRED)
                Joined.Saturated -> return refused(EmitRefusal.SATURATED)
            }
        // The engine that runs the event counts it as work; this only waits to answer the tab.
        @Suppress("ForbiddenMethodCall/engineWaits")
        return withTimeoutOrNull(ANSWER_WITHIN) { result.await() } ?: EmitEventResponse.RUNNING
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    private fun start(
        user: String,
        click: EmitEventRequest.Emit,
        result: CompletableDeferred<EmitEventResponse>,
    ) {
        val tab = Session(Protagonist(PrincipalId(PrincipalId.USER, user)), SessionId(click.tab.value))
        if (tab !in holding.held) {
            result.complete(refused(EmitRefusal.UNKNOWN_TAB))
            return
        }
        val event = exposedEvent(click)
        val subject = event?.let(delivery::subjectOf)
        val to = click.target.toSendTo()
        if (event == null || subject == null || to == null) {
            result.complete(refused(EmitRefusal.NOT_EXPOSED))
            return
        }
        val sent = delivery.send(event, subject, to, Origin(tab, tab.protagonist.principal), click.publication, click.deadline)
        sent.invokeOnCompletion { failure ->
            if (failure == null) result.complete(sent.getCompleted().toWire()) else result.completeExceptionally(failure)
        }
    }

    private fun exposedEvent(click: EmitEventRequest.Emit): Event? =
        try {
            delivery.read(click.event).takeIf { it::class in exposed }
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Exception,
        ) {
            log.log(Level.FINE, "A panel sent an event this engine cannot read.", failure)
            null
        }

    private companion object {
        const val PARALLELISM = 256

        /** Below the panel's request timeout, so a slow event answers running rather than nothing. */
        val ANSWER_WITHIN = 5.seconds
        val log: Logger = Logger.getLogger(EventGateway::class.java.name)
    }
}

private fun refused(refusal: EmitRefusal) = EmitEventResponse.RefusedErrorWrapper(refusal)

private fun EventTarget.toSendTo(): SendTo? =
    when (this) {
        EventTarget.SINGLE -> SendTo.Single
        EventTarget.EVERY -> SendTo.Every
        is EventTarget.SessionWrapper -> SendTo.Connection(value.toSession())
        else -> null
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

        is SendResult.Ambiguous -> {
            refused(EmitRefusal.AmbiguousWrapper(candidates.map { it.toWire() }))
        }

        is SendResult.Refused -> {
            refused(EmitRefusal.FailedWrapper(reason.toWire()))
        }
    }

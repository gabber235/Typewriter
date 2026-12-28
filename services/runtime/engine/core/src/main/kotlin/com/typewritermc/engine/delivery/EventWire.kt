package com.typewritermc.engine.delivery

import com.typewritermc.events.Delivered
import com.typewritermc.events.EventReason
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.EngineActionAddress
import com.typewritermc.protocol.transport.generated.EngineEventAddress
import com.typewritermc.protocol.transport.generated.engineAction
import com.typewritermc.protocol.transport.generated.engineEvent
import com.typewritermc.services.libs.communicator.result.CommunicationError
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutes
import com.typewritermc.services.libs.communicator.router.RouterOptions
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.communicator.transfer.TransferSide
import com.typewritermc.services.libs.communicator.transfer.TransferTooLarge
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.withContext
import skirout.editor.v1.event.DeliverEventRequest
import skirout.editor.v1.event.DeliverEventResponse
import skirout.editor.v1.event.EventOutcome
import skirout.editor.v1.event.FilledField
import kotlin.time.Duration
import skirout.editor.v1.event.EventReason as WireReason
import skirout.editor.v1.event.Session as WireSession
import skirout.kernel.v1.principal_id.PrincipalId as WirePrincipalId
import skirout.kernel.v1.session_id.SessionId as WireSessionId

/** What one exchange with an engine's inbox proved. */
internal sealed interface Exchange {
    data class Answer(
        val response: DeliverEventResponse,
    ) : Exchange

    /** No inbox received the request. */
    data object NotReceived : Exchange

    /** The inbox may have received the request. */
    data object Lost : Exchange

    /** The request can never be sent, now or later. This one reached no inbox. */
    data class Refused(
        val cause: Throwable,
    ) : Exchange
}

/** Reaches the inboxes of the engines of [realm], as [service], through the messaging session the host lends now. */
internal class EventWire(
    private val messaging: StateFlow<HostedMessagingSession?>,
    private val realm: String,
    private val service: String,
) {
    /** Sends [request] to [engine]. The broker lets only the host of the realm send an [action]. */
    suspend fun exchange(
        engine: EngineId,
        action: Boolean,
        request: DeliverEventRequest,
        timeout: Duration,
    ): Exchange {
        val session = messaging.value ?: return Exchange.NotReceived
        val result =
            if (action) {
                val scope = RealmRouteScope(session.organizationId, realm)
                val address = EngineActionAddress(scope, engine.value)
                session.communicator.request(scope.engineAction(engine.value), address, request, timeout = timeout)
            } else {
                val scope = RealmServiceRouteScope(session.organizationId, realm, service)
                val address = EngineEventAddress(scope, engine.value)
                session.communicator.request(scope.engineEvent(engine.value), address, request, timeout = timeout)
            }
        return when (result) {
            is CommunicationResult.Success -> {
                Exchange.Answer(result.value)
            }

            is CommunicationResult.Failure -> {
                result.error.proves()
            }
        }
    }

    /** Answers requests to [engine] with [handle] through every messaging session, until cancelled. */
    suspend fun serve(
        engine: EngineId,
        handle: suspend (OccurrenceSource, DeliverEventRequest) -> DeliverEventResponse,
    ): Nothing =
        messaging.serveEach(2 * INBOX_PARALLELISM) { session ->
            val scope = RealmRouteScope(session.organizationId, realm)
            communicatorRoutes {
                unary(scope.engineEvent(engine.value), INBOX_PARALLELISM) { call ->
                    handle(OccurrenceSource.Service(call.address.scope.serviceId), call.request)
                }
                unary(scope.engineAction(engine.value), INBOX_PARALLELISM) { call -> handle(OccurrenceSource.RealmHost, call.request) }
            }
        }

    private companion object {
        /** Most calls only wait for an outcome, so many run beside each other. Events and actions each have this many. */
        const val INBOX_PARALLELISM = 256
    }
}

/** What a failed request proves about the one it was for. */
internal fun CommunicationError.proves(): Exchange {
    val cause = cause
    return when {
        this is CommunicationError.NoResponders -> Exchange.NotReceived

        this is CommunicationError.Encode -> Exchange.Refused(this.cause)

        // A reply that is too large comes from an inbox that took the request.
        cause is TransferTooLarge && cause.side == TransferSide.REQUEST -> Exchange.Refused(cause)

        else -> Exchange.Lost
    }
}

/**
 * Serves the routes [routes] gives for each messaging session, one session at a time, until cancelled. At most [calls]
 * run at once: these routes mostly wait, and the router's own default would let a few waiting calls hold up all others.
 */
suspend fun StateFlow<HostedMessagingSession?>.serveEach(
    calls: Int,
    routes: (HostedMessagingSession) -> CommunicatorRoutes,
): Nothing =
    collectLatest { session ->
        if (session == null) return@collectLatest
        coroutineScope {
            val router = session.communicator.createRouter(routes(session), this, RouterOptions(maxInFlight = calls))
            val started = router.start()
            check(started == RouterResult.Success) { "The event router could not start: $started" }
            try {
                awaitCancellation()
            } finally {
                withContext(NonCancellable) { router.stop() }
            }
        }
    }

fun Session.toWire(): WireSession =
    WireSession(
        protagonist = protagonist.principal.toWire(),
        id = WireSessionId(value = id.value),
    )

fun WireSession.toSession(): Session = Session(Protagonist(protagonist.toPrincipal()), SessionId(id.value))

fun PrincipalId.toWire(): WirePrincipalId = WirePrincipalId(kind = kind, id = id)

fun WirePrincipalId.toPrincipal(): PrincipalId = PrincipalId(kind, id)

fun EventReason.toWire(): WireReason = WireReason(code = code, message = message)

fun Delivered.toWire(): EventOutcome =
    when (this) {
        Delivered.Done -> EventOutcome.DONE
        is Delivered.Filled -> EventOutcome.FilledWrapper(FilledField(at = at, type = expected, value = value))
        is Delivered.Unavailable -> EventOutcome.UnavailableWrapper(reason.toWire())
        is Delivered.Denied -> EventOutcome.DeniedWrapper(reason.toWire())
        Delivered.NotHandled -> EventOutcome.NOT_HANDLED
        is Delivered.Failed -> EventOutcome.FailedWrapper(reason.toWire())
        Delivered.Unknown -> EventOutcome.UNCERTAIN
    }

/** An outcome this engine does not know may have been any, so it is unknown. */
internal fun EventOutcome.toDelivered(): Delivered =
    when (this) {
        EventOutcome.DONE -> Delivered.Done
        is EventOutcome.FilledWrapper -> Delivered.Filled(value.at, value.type, value.value)
        is EventOutcome.UnavailableWrapper -> Delivered.Unavailable(EventReason(value.code, value.message))
        is EventOutcome.DeniedWrapper -> Delivered.Denied(EventReason(value.code, value.message))
        EventOutcome.NOT_HANDLED -> Delivered.NotHandled
        is EventOutcome.FailedWrapper -> Delivered.Failed(EventReason(value.code, value.message))
        else -> Delivered.Unknown
    }

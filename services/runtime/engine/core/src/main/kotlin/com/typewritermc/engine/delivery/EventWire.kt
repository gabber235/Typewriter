package com.typewritermc.engine.delivery

import com.typewritermc.events.Delivered
import com.typewritermc.events.EventReason
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.EngineEventAddress
import com.typewritermc.protocol.transport.generated.engineEvent
import com.typewritermc.services.libs.communicator.result.CommunicationError
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutes
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.withContext
import skirout.editor.v1.event.DeliverEventRequest
import skirout.editor.v1.event.DeliverEventResponse
import skirout.editor.v1.event.EventOutcome
import kotlin.time.Duration
import skirout.editor.v1.event.EventReason as WireReason
import skirout.kernel.v1.session_id.PrincipalId as WirePrincipalId
import skirout.kernel.v1.session_id.Protagonist as WireProtagonist
import skirout.kernel.v1.session_id.Session as WireSession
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
}

/** Reaches the inboxes of the engines of [realm] through the messaging session the host lends now. */
internal class EventWire(
    private val messaging: StateFlow<HostedMessagingSession?>,
    private val realm: String,
) {
    suspend fun exchange(
        engine: EngineId,
        request: DeliverEventRequest,
        timeout: Duration,
    ): Exchange {
        val session = messaging.value ?: return Exchange.NotReceived
        val scope = RealmRouteScope(session.organizationId, realm)
        val address = EngineEventAddress(scope, engine.value)
        return when (val result = session.communicator.request(scope.engineEvent(engine.value), address, request, timeout = timeout)) {
            is CommunicationResult.Success -> {
                Exchange.Answer(result.value)
            }

            is CommunicationResult.Failure -> {
                when (result.error) {
                    is CommunicationError.NoResponders, is CommunicationError.Encode -> Exchange.NotReceived
                    else -> Exchange.Lost
                }
            }
        }
    }

    /** Answers requests to [engine] with [handle] through every messaging session, until cancelled. */
    suspend fun serve(
        engine: EngineId,
        handle: suspend (DeliverEventRequest) -> DeliverEventResponse,
    ): Nothing =
        messaging.serveEach { session ->
            val scope = RealmRouteScope(session.organizationId, realm)
            communicatorRoutes {
                unaryAt(scope.engineEvent(engine.value), EngineEventAddress(scope, engine.value), INBOX_PARALLELISM) { call ->
                    handle(call.request)
                }
            }
        }

    private companion object {
        /** Most calls only wait for an outcome, so many run beside each other. */
        const val INBOX_PARALLELISM = 256
    }
}

/** Serves the routes [routes] gives for each messaging session, one session at a time, until cancelled. */
suspend fun StateFlow<HostedMessagingSession?>.serveEach(routes: (HostedMessagingSession) -> CommunicatorRoutes): Nothing =
    collectLatest { session ->
        if (session == null) return@collectLatest
        coroutineScope {
            val router = session.communicator.createRouter(routes(session), this)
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
        protagonist = WireProtagonist(principal = WirePrincipalId(kind = protagonist.principal.kind, id = protagonist.principal.id)),
        id = WireSessionId(value = id.value),
    )

fun WireSession.toSession(): Session =
    Session(Protagonist(PrincipalId(protagonist.principal.kind, protagonist.principal.id)), SessionId(id.value))

fun EventReason.toWire(): WireReason = WireReason(code = code, message = message)

fun Delivered.toWire(): EventOutcome =
    when (this) {
        Delivered.Done -> EventOutcome.DONE
        is Delivered.Denied -> EventOutcome.DeniedWrapper(reason.toWire())
        Delivered.NotHandled -> EventOutcome.NOT_HANDLED
        is Delivered.Failed -> EventOutcome.FailedWrapper(reason.toWire())
        Delivered.Unknown -> EventOutcome.UNCERTAIN
    }

/** An outcome this engine does not know may have been any, so it is unknown. */
internal fun EventOutcome.toDelivered(): Delivered =
    when (this) {
        EventOutcome.DONE -> Delivered.Done
        is EventOutcome.DeniedWrapper -> Delivered.Denied(EventReason(value.code, value.message))
        EventOutcome.NOT_HANDLED -> Delivered.NotHandled
        is EventOutcome.FailedWrapper -> Delivered.Failed(EventReason(value.code, value.message))
        else -> Delivered.Unknown
    }

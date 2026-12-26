package com.typewritermc.engine.paper

import com.typewritermc.authoring.boundPaths
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.events.Event
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.protocol.transport.OrganizationActorRouteScope
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.generated.eventEmit
import com.typewritermc.protocol.transport.generated.organizationPresence
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import skirout.editor.v1.authoring.FieldEditAsk
import skirout.editor.v1.event.EmitEventRequest
import skirout.editor.v1.event.EmitEventResponse
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventTarget
import skirout.editor.v1.type_catalog.FieldValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.view.ViewRefusal
import skirout.editor.v1.view.WatchViewResponse
import skirout.editor.v1.view.WatchedValues
import skirout.kernel.v1.record_id.RecordId
import skirout.kernel.v1.record_id.RecordIdKey
import skirout.kernel.v1.session_id.SessionId
import skirout.organization.v1.presence.PresenceEvent
import skirout.organization.v1.presence.PresenceLocation
import java.util.UUID
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource
import kotlin.time.toJavaDuration

/** Opens a panel tab of the stack's author during [body]. */
suspend fun <T> openPanelTab(body: suspend StackTab.() -> T): T = StackAuthor.shared().tab().open(body)

/**
 * An open panel tab of the stack's author, as the panel is one: it reports its presence and acts through the event
 * gateway of the stack's panel engine. Other tabs of the author are other sessions.
 */
class StackTab internal constructor(
    private val stack: StackConnection,
    private val organization: String,
    private val realm: String,
    private val userId: String,
    private val codec: StoredCodec,
    private val author: StackAuthor,
) {
    val id: String = UUID.randomUUID().toString()
    private val actor = RealmActorRouteScope(organization, realm, userId)

    /** The author as the panel engine knows them. */
    val user: Protagonist = Protagonist(PrincipalId(PrincipalId.USER, userId))
    private val location =
        PresenceLocation.createRealm(realmId = RecordId(table = "service", key = RecordIdKey.StringWrapper(realm)))

    /** Keeps the tab open during [body], once the panel engine answers it. */
    internal suspend fun <T> open(body: suspend StackTab.() -> T): T =
        coroutineScope {
            val presence = launch { report() }
            try {
                body()
            } finally {
                presence.cancel()
                publish(PresenceEvent.createLeft(sessionId = id))
            }
        }

    /**
     * Sends [event] as one click of tab [tab], this one by default, and gives what the gateway finally says. A tab whose
     * first heartbeat the engine has not taken yet is unknown to it, so that answer is asked again for a while.
     */
    suspend fun emit(
        event: Event,
        tab: String = id,
        waitForTab: Boolean = tab == id,
        target: EventTarget = EventTarget.SINGLE,
    ): EmitEventResponse {
        val opened = request(EmitEventRequest.OPEN) as EmitEventResponse.OpenedWrapper
        val click =
            EmitEventRequest.createEmit(
                gateway = opened.value.gateway,
                occurrence = UUID.randomUUID().toString(),
                tab = SessionId(value = tab),
                event = codec.encode(event),
                target = target,
                publication = null,
                deadline = opened.value.now.plus(LIMIT.toJavaDuration()),
            )
        return answerTo(click, waitForTab)
    }

    /**
     * Asks the server of [event]'s player to fill the one field [event] names, as the author who sees what is saved there
     * now, and gives what became of the field.
     */
    suspend fun fill(event: Event): EmitEventResponse {
        val opened = request(EmitEventRequest.OPEN) as EmitEventResponse.OpenedWrapper
        val asked = codec.encode(event)
        val into = asked.boundPaths().single().location
        val click =
            EmitEventRequest.createEdit(
                gateway = opened.value.gateway,
                tab = SessionId(value = id),
                target = EventTarget.SINGLE,
                publication = null,
                deadline = opened.value.now.plus(LIMIT.toJavaDuration()),
                ask = FieldEditAsk(key = UUID.randomUUID().toString(), basis = author.seen(into), event = asked),
            )
        return answerTo(click, waitForTab = true)
    }

    /** The value of [type] the Realm holds at [at] now, published or not. */
    suspend fun saved(
        at: ValueLocation,
        type: TypeDefinitionId,
    ): Any = codec.decode(type, checkNotNull(author.saved(at)) { "The Realm holds no value at $at" })

    /** The final answer to [click], which joins itself each time it is sent again. */
    private suspend fun answerTo(
        click: EmitEventRequest,
        waitForTab: Boolean,
    ): EmitEventResponse {
        val started = TimeSource.Monotonic.markNow()
        while (true) {
            val answer = request(click)
            val again = answer == EmitEventResponse.RUNNING || (waitForTab && answer == UNKNOWN_TAB)
            if (!again || started.elapsedNow() > LIMIT) return answer
            delay(POLL)
        }
    }

    /** Sends [event] about the author themself as a click of this tab, whichever other tabs of theirs are open. */
    suspend fun emitAsSelf(event: Event): EmitEventResponse =
        emit(event, target = EventTarget.SessionWrapper(Session(user, com.typewritermc.identity.SessionId(id)).toWire()))

    /** Opens a pane of this tab that accepts the picks [event] during [body], and hears all the panel engine tells it. */
    suspend fun <T> pane(
        event: TypeDefinitionId,
        body: suspend StackPane.() -> T,
    ): T = pane(listOf(event), emptyList(), body)

    /** Opens a pane of this tab that shows the live values of [type] whose keys are [bound] during [body]. */
    suspend fun <T> pane(
        type: TypeDefinitionId,
        bound: Map<String, Identity>,
        body: suspend StackPane.() -> T,
    ): T {
        val keys = bound.map { (name, identity) -> FieldValue(name = name, value = codec.encode(identity)) }
        return pane(emptyList(), listOf(WatchedValues(id = "values", type = type, bound = keys)), body)
    }

    private suspend fun <T> pane(
        events: List<TypeDefinitionId>,
        values: List<WatchedValues>,
        body: suspend StackPane.() -> T,
    ): T =
        coroutineScope {
            val started = TimeSource.Monotonic.markNow()
            while (true) {
                val pane = StackPane(stack, actor, id, codec)
                val hearing = launch { pane.hear(events, values) }
                val answer = pane.opened.await()
                if (answer is WatchViewResponse.OpenedWrapper) {
                    val renewing = launch { pane.renew() }
                    try {
                        return@coroutineScope pane.body()
                    } finally {
                        renewing.cancel()
                        hearing.cancel()
                    }
                }
                hearing.cancel()
                val unknown = answer == WatchViewResponse.RefusedErrorWrapper(ViewRefusal.UNKNOWN_TAB)
                check(unknown && started.elapsedNow() < LIMIT) { "the pane got $answer" }
                delay(POLL)
            }
            @Suppress("UNREACHABLE_CODE")
            error("The loop returns or throws")
        }

    private suspend fun report() {
        var sequence = 1L
        while (true) {
            publish(PresenceEvent.createActive(sessionId = id, sequence = sequence++, location = location))
            delay(HEARTBEAT)
        }
    }

    private suspend fun publish(event: PresenceEvent) {
        val actor = OrganizationActorRouteScope(organization, userId)
        stack.communicator.publish(actor.organizationPresence, actor, event)
    }

    private suspend fun request(request: EmitEventRequest): EmitEventResponse =
        when (val result = stack.communicator.request(actor.eventEmit, actor, request)) {
            is CommunicationResult.Success -> result.value
            is CommunicationResult.Failure -> error("the tab's request to the panel engine failed: ${result.error}")
        }

    companion object {
        val UNKNOWN_TAB: EmitEventResponse = EmitEventResponse.RefusedErrorWrapper(EmitRefusal.UNKNOWN_TAB)
        private val LIMIT = 1.minutes
        private val HEARTBEAT = 5.seconds
        private val POLL = 250.milliseconds
    }
}

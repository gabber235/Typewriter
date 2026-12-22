package com.typewritermc.engine.panel

import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.events.Delivered
import com.typewritermc.events.ExposedEvents
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.generated.eventEmit
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import skirout.editor.v1.event.DestinationOutcome
import skirout.editor.v1.event.EmitEventRequest
import skirout.editor.v1.event.EmitEventResponse
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventTarget
import kotlin.time.Duration.Companion.seconds
import kotlin.time.toJavaDuration
import skirout.kernel.v1.session_id.EngineId as WireEngineId
import skirout.kernel.v1.session_id.SessionId as WireSessionId

/** What a panel user may send, on virtual time: a tab of the user on the panel engine and a player on a game engine. */
val EventGatewayTest by testSuite {
    test("GATEWAY-1 a click sent twice runs once on the player's engine, and both get its result") {
        val panel = GatewayHarness.start(testScope)
        val click = panel.click("hello")

        val answers = List(2) { panel.request("user", click) }

        val outcome =
            DestinationOutcome(
                engine = WireEngineId(value = "engine-a"),
                sessions = listOf(panel.player.toWire()),
                outcome = Delivered.Done.toWire(),
            )
        answers shouldBe List(2) { EmitEventResponse.DeliveredWrapper(listOf(outcome)) }
        panel.game.heard shouldBe listOf("hello")
    }

    test("GATEWAY-2 another user cannot send as the tab of this one") {
        val panel = GatewayHarness.start(testScope)

        panel.request("intruder", panel.click("hello")) shouldBe EmitEventResponse.RefusedErrorWrapper(EmitRefusal.UNKNOWN_TAB)

        panel.game.heard shouldBe emptyList()
    }

    test("GATEWAY-3 an event no part exposes is refused") {
        val panel = GatewayHarness.start(testScope, exposed = emptyList())

        panel.request("user", panel.click("hello")) shouldBe EmitEventResponse.RefusedErrorWrapper(EmitRefusal.NOT_EXPOSED)

        panel.game.heard shouldBe emptyList()
    }

    test("GATEWAY-4 a click bound to an earlier run of the gateway is refused") {
        val panel = GatewayHarness.start(testScope)

        panel.request("user", panel.click("hello", gateway = "earlier")) shouldBe
            EmitEventResponse.RefusedErrorWrapper(EmitRefusal.GATEWAY_CHANGED)

        panel.game.heard shouldBe emptyList()
    }
}

private class GatewayHarness(
    val sessions: SessionHarness,
    val game: DeliveryEngine,
    val player: Session,
    private val gateway: String,
) {
    fun click(
        message: String,
        gateway: String = this.gateway,
    ): EmitEventRequest =
        EmitEventRequest.createEmit(
            gateway = gateway,
            occurrence = "click",
            tab = WireSessionId(value = "tab"),
            event = DeliveryEngine.CODEC.encode(Said(player.protagonist, message)),
            target = EventTarget.SINGLE,
            publication = null,
            deadline =
                sessions.store
                    .clock()
                    .instant()
                    .plus(10.seconds.toJavaDuration()),
        )

    suspend fun request(
        user: String,
        request: EmitEventRequest,
    ): EmitEventResponse {
        val messaging = sessions.messaging(inbox = "_INBOX.$user.0123456789abcdef0123456789abcdef.")
        val actor = RealmActorRouteScope(messaging.organizationId, sessions.realm, user)
        return messaging.communicator
            .request(actor.eventEmit, actor, request)
            .shouldBeInstanceOf<CommunicationResult.Success<EmitEventResponse>>()
            .value
    }

    companion object {
        suspend fun start(
            scope: TestScope,
            exposed: List<ExposedEvents> =
                listOf(
                    object : ExposedEvents {
                        override val events = setOf(Said::class)
                    },
                ),
        ): GatewayHarness {
            val sessions = SessionHarness(KeyValueStore.Memory(scope)).apply { createBucket() }
            val panel = DeliveryEngine.start(sessions, "panel")
            val game = DeliveryEngine.start(sessions, "engine-a")
            val player = sessions.player()
            sessions.joined(panel.engine, Session(Protagonist(PrincipalId(PrincipalId.USER, "user")), SessionId("tab")))
            sessions.joined(game.engine, player)
            val activation = EngineActivation(panel.engine.activation)
            val gateway =
                EventGateway(
                    activation,
                    panel.engine.keeper,
                    panel.delivery,
                    exposed,
                    panel.messaging,
                    sessions.realm,
                    sessions.store.clock(),
                )
            sessions.store.scope.launch { gateway.serve() }
            sessions.store.settle()
            return GatewayHarness(sessions, game, player, activation.id)
        }
    }
}

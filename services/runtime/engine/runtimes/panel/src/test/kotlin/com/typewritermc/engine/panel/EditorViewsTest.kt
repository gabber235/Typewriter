package com.typewritermc.engine.panel

import com.typewritermc.engine.audiences.InAudience
import com.typewritermc.engine.audiences.InAudienceDefinition
import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.shared
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Announced
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.views.OwnRememberedTarget
import com.typewritermc.engine.views.RememberedTarget
import com.typewritermc.engine.views.RememberedTargetDefinition
import com.typewritermc.engine.views.RememberedTargetLiveShape
import com.typewritermc.events.EnginePart
import com.typewritermc.events.Event
import com.typewritermc.events.ExposedLive
import com.typewritermc.events.ExposedPick
import com.typewritermc.events.Origin
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.generated.viewWatch
import com.typewritermc.services.libs.communicator.contract.WatchMessage
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.delay
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.view.FollowState
import skirout.editor.v1.view.ViewChanged
import skirout.editor.v1.view.ViewRefusal
import skirout.editor.v1.view.WatchViewRequest
import skirout.editor.v1.view.WatchViewResponse
import skirout.editor.v1.view.WatchedValues
import kotlin.time.Duration.Companion.seconds
import skirout.kernel.v1.session_id.SessionId as WireSessionId

/** Which pane hears what a player picks, on virtual time: a tab of the user on the panel engine and a player in the game. */
val EditorViewsTest by testSuite {
    test("VIEW-1 a pick reaches only the pane that follows the player, from when it asked to") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.open("other pane")

        panel.pick("before following", "1")
        panel.follow("inspector")
        panel.pick("here", "2")

        panel.picks("inspector") shouldBe listOf("2" to "here")
        panel.picks("other pane") shouldBe emptyList()
        panel.follows("inspector") shouldBe listOf(FollowState.FollowingWrapper(panel.player.toWire()))
    }

    test("VIEW-2 a pick counts only when the player's server vouches for the followed connection") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")

        panel.pick("another connection", "1", origin = Session(panel.player.protagonist, SessionId("another connection")))
        panel.pick("nobody vouches", "2", origin = null)
        panel.pick("here", "3")

        panel.picks("inspector") shouldBe listOf("3" to "here")
    }

    test("VIEW-3 a pane opened after a reload hears no earlier pick, and follows again once it asks") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")
        panel.pick("first", "1")
        panel.close("inspector")
        panel.pick("while closed", "2")

        panel.open("inspector again")
        panel.pick("before asking", "3")
        panel.follow("inspector again")
        panel.pick("second", "4")

        panel.picks("inspector again") shouldBe listOf("4" to "second")
    }

    test("VIEW-4 a pane that takes over the follow hears the next pick, and the one before it hears none") {
        val panel = ViewHarness.start(testScope)
        panel.open("first")
        panel.open("second")
        panel.follow("first")

        panel.follow("second")
        panel.pick("here", "1")

        panel.picks("first") shouldBe emptyList()
        panel.picks("second") shouldBe listOf("1" to "here")
        panel.follows("first").last() shouldBe FollowState.NONE
    }

    test("VIEW-26 a pane that stops following hears no pick anymore, until it follows again") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")
        panel.pick("while following", "1")

        panel.unfollow("inspector")
        panel.pick("after stopping", "2")

        panel.picks("inspector") shouldBe listOf("1" to "while following")
        panel.follows("inspector").last() shouldBe FollowState.NONE
        panel.watchesLeft() shouldBe 0

        panel.follow("inspector")
        panel.pick("following again", "3")
        panel.picks("inspector") shouldBe listOf("1" to "while following", "3" to "following again")
    }

    test("VIEW-5 a pick whose check outlasts its pane opens nothing in the pane that replaced it") {
        val panel = ViewHarness.start(testScope)
        panel.open("first")
        panel.follow("first")
        panel.permission = { delay(1.seconds).let { true } }

        panel.pick("late", "1")
        panel.close("first")
        panel.permission = { true }
        panel.open("second")
        panel.follow("second")
        panel.sessions.store.advance(2.seconds)

        panel.picks("first") shouldBe emptyList()
        panel.picks("second") shouldBe emptyList()
    }

    test("VIEW-6 two equal picks are two picks") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")

        panel.pick("here", "1")
        panel.pick("here", "2")

        panel.picks("inspector") shouldBe listOf("1" to "here", "2" to "here")
    }

    test("VIEW-7 a user who may not have the picks anymore loses the view before the next one") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")
        panel.permission = { false }

        panel.pick("here", "1")

        panel.picks("inspector") shouldBe emptyList()
        panel.denied("inspector") shouldBe true
        panel.renew("inspector") shouldBe refused(ViewRefusal.UNKNOWN_VIEW)
        panel.watchesLeft() shouldBe 0
    }

    test("VIEW-8 a player who leaves ends the follow, also once they are back") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")

        panel.leaveServer()
        panel.sessions.joined(panel.game.engine, panel.player)
        panel.pick("after", "1")

        panel.picks("inspector") shouldBe emptyList()
        panel.watchesLeft() shouldBe 0
        panel.follows("inspector").last().reason shouldBe "player_left"
    }

    test("VIEW-9 another user, a closed tab and an earlier run of the engine are refused and open nothing") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")

        panel.request("intruder", panel.follows("inspector", panel.gateway)) shouldBe refused(ViewRefusal.UNKNOWN_TAB)
        panel.request("user", panel.follows("inspector", "earlier")) shouldBe refused(ViewRefusal.GATEWAY_CHANGED)
        panel.closeTab()
        panel.request("user", panel.follows("inspector", panel.gateway)) shouldBe refused(ViewRefusal.UNKNOWN_TAB)

        panel.watchesLeft() shouldBe 0
    }

    test("VIEW-10 a follow ends with the session of its tab") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")

        panel.closeTab()

        panel.watchesLeft() shouldBe 0
    }

    test("VIEW-11 a pane that stops renewing ends, and one that renews goes on") {
        val panel = ViewHarness.start(testScope)
        panel.open("silent")
        panel.open("renewed")
        repeat(4) {
            panel.sessions.store.advance(10.seconds)
            panel.renew("renewed") shouldBe WatchViewResponse.RenewedWrapper(0L)
        }

        panel.ended("silent") shouldBe "not_renewed"
        panel.ended("renewed") shouldBe null
    }

    test("VIEW-12 an event no part exposes is refused, whatever the tab asks for") {
        val panel = ViewHarness.start(testScope)
        val announced = panel.typeOf(Announced(Engine(EngineId("engine-a")), "hello"))

        panel.request("user", panel.opens("inspector", listOf(announced))) shouldBe refused(ViewRefusal.NotPermittedWrapper(announced))
    }

    test("VIEW-14 a live value no part exposes is refused and never watched, though this engine knows it") {
        val panel = ViewHarness.start(testScope)
        val hidden = InAudienceDefinition.id
        DeliveryEngine.CODEC.classOf(hidden) shouldBe InAudience::class
        val asked = WatchedValues(id = "value", type = hidden, bound = emptyList())

        panel.request("user", panel.opens("inspector", emptyList(), listOf(asked))) shouldBe
            refused(ViewRefusal.NotPermittedWrapper(hidden))
        panel.watchesLeft() shouldBe 0
    }

    test("VIEW-22 a rejoin with the same Minecraft session id ends the follow even when no watch saw the gap") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")
        panel.game.engine.online
            .quit(panel.player)
        panel.sessions.joined(panel.game.engine, panel.player)
        panel.pick("after rejoin", "1")

        panel.picks("inspector") shouldBe emptyList()
        panel.follows("inspector").last().reason shouldBe "player_left"
    }

    test("VIEW-21 renewal tells a quiet pane the last number even when the last pick went missing") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")
        panel.pick("last", "1")
        panel.renew("inspector") shouldBe WatchViewResponse.RenewedWrapper(2L)
    }

    test("VIEW-19 a rejected duplicate view leaves no jobs behind on the deployment") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        val deployment = panel.sessions.store.scope.coroutineContext.job
        val before = deployment.children.count()
        repeat(5) {
            panel.request("user", panel.opens("inspector", panel.picked)) shouldBe refused(ViewRefusal.UNKNOWN_VIEW)
        }
        deployment.children.count() shouldBe before
    }

    test("VIEW-13 the id of a closed pane opens nothing again, also when the request to open arrives after the close") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.close("inspector")
        panel.close("overtaken")

        listOf("inspector", "overtaken").map { panel.request("user", panel.opens(it, panel.picked)) } shouldBe
            List(2) { refused(ViewRefusal.UNKNOWN_VIEW) }
    }

    test("VIEW-15 a player whose server has no tool that picks is not followed, and the pane says why") {
        val panel = ViewHarness.start(testScope, onServer = emptyList())
        panel.open("inspector")

        panel.follow("inspector")

        panel.follows("inspector").map { it.reason } shouldBe listOf("nothing_to_follow")
    }

    test("VIEW-17 a player who left is not said to lack a tool") {
        val panel = ViewHarness.start(testScope, onServer = emptyList())
        panel.open("inspector")
        panel.leaveServer()

        panel.follow("inspector")

        panel.follows("inspector").map { it.reason } shouldBe listOf("player_unreachable")
    }

    test("VIEW-24 a follow waits for a player who moves to another server, whichever server is first to tell") {
        listOf<suspend (ViewHarness, DeliveryEngine) -> Unit>(
            { panel, next ->
                panel.game.engine.online
                    .quit(panel.player)
                panel.settle()
                panel.sessions.joined(next.engine, panel.player)
            },
            { panel, next ->
                panel.sessions.joined(next.engine, panel.player)
                panel.settle()
                panel.game.engine.online
                    .quit(panel.player)
            },
        ).forEach { move ->
            val old = plainSource(Said::class)
            val new = plainSource(Said::class)
            val panel = ViewHarness.start(testScope, onServer = listOf(shared(Said::class), old))
            val next = DeliveryEngine.start(panel.sessions, "engine-b", parts = listOf(shared(Said::class), new))
            panel.open("inspector")
            panel.follow("inspector")
            old.fire(Said(panel.player.protagonist, "before"), panel.origin)
            panel.sessions.store.advance(1.seconds)

            move(panel, next)
            panel.sessions.store.advance(3.seconds)
            new.fire(Said(panel.player.protagonist, "after"), panel.origin)
            panel.sessions.store.advance(1.seconds)

            panel.picks("inspector").map { it.second } shouldBe listOf("before", "after")
            panel.follows("inspector") shouldBe listOf(FollowState.FollowingWrapper(panel.player.toWire()))
        }
    }

    test("VIEW-25 a player who moves to a server without a tool that picks ends the follow with that reason") {
        val panel = ViewHarness.start(testScope, onServer = listOf(shared(Said::class), plainSource(Said::class)))
        val next = DeliveryEngine.start(panel.sessions, "engine-b")
        panel.open("inspector")
        panel.follow("inspector")

        panel.sessions.joined(next.engine, panel.player)
        panel.sessions.store.advance(3.seconds)

        panel.follows("inspector").last().reason shouldBe "nothing_to_follow"
    }

    test("VIEW-23 a tab watches the remembered choice of its own user only, asked again at every renewal") {
        val panel = ViewHarness.start(testScope)
        val own = Protagonist(PrincipalId(PrincipalId.USER, "user"))
        val other = Protagonist(PrincipalId(PrincipalId.USER, "someone else"))
        val foreign = mapOf("user" to other)

        listOf(emptyMap(), foreign).map { panel.request("user", panel.opens("refused", emptyList(), listOf(remembered(it)))) } shouldBe
            List(2) { refused(ViewRefusal.NotPermittedWrapper(RememberedTargetDefinition.id)) }
        panel.watchesLeft() shouldBe 0

        panel
            .request("user", panel.opens("own", emptyList(), listOf(remembered(mapOf("user" to own)))))
            .shouldBeInstanceOf<WatchViewResponse.OpenedWrapper>()
        panel.watchesLeft() shouldBe 1
        panel.renew("own").shouldBeInstanceOf<WatchViewResponse.RenewedWrapper>()
        panel.keyChecks shouldBe listOf(emptyMap(), foreign, mapOf("user" to own), mapOf("user" to own))
    }
}

/** Asks for whom a user chose, of the users [bound] names. */
private fun remembered(bound: Map<String, Protagonist>) =
    WatchedValues(
        id = "remembered",
        type = RememberedTargetDefinition.id,
        bound = bound.map { (name, user) -> FieldValue(name = name, value = DeliveryEngine.CODEC.encode(user)) },
    )

private class ViewHarness(
    val sessions: SessionHarness,
    val panel: DeliveryEngine,
    val game: DeliveryEngine,
    val player: Session,
    val gateway: String,
    val observations: FakeObservations,
) {
    val tab: Session = Session(Protagonist(PrincipalId(PrincipalId.USER, "user")), SessionId("tab"))
    val origin: Origin = Origin(player, player.protagonist.principal)
    val picked: List<TypeDefinitionId> = listOf(typeOf(Said(player.protagonist, "")))

    /** Whether the user may have a pick, as the exposing part answers now. */
    var permission: suspend () -> Boolean = { true }
    private val changes = mutableListOf<ViewChanged>()

    /** The keys each check of the remembered choice was asked about. */
    val keyChecks = mutableListOf<Map<String, Identity>>()

    suspend fun settle() = sessions.store.settle()

    suspend fun open(view: String): WatchViewResponse.Opened =
        request("user", opens(view, picked)).shouldBeInstanceOf<WatchViewResponse.OpenedWrapper>().value

    suspend fun follow(view: String) {
        request("user", follows(view, gateway)) shouldBe WatchViewResponse.DONE
        sessions.store.advance(1.seconds)
    }

    suspend fun unfollow(view: String) {
        request("user", about(view, WatchViewRequest.Action.createUnfollow(gateway = gateway))) shouldBe WatchViewResponse.DONE
        sessions.store.advance(1.seconds)
    }

    suspend fun close(view: String) {
        request("user", about(view, WatchViewRequest.Action.createClose(gateway = gateway))) shouldBe WatchViewResponse.DONE
    }

    suspend fun renew(view: String): WatchViewResponse {
        val renewal = WatchViewRequest.Action.createRenew(gateway = gateway)
        return request("user", about(view, renewal))
    }

    /** The user's tab ends its session. */
    suspend fun closeTab() {
        panel.engine.online.quit(tab)
        settle()
    }

    /** The player leaves the game, and nobody holds their connection anymore. */
    suspend fun leaveServer() {
        game.engine.online.quit(player)
        sessions.store.advance(SessionHarness.DEMAND_GRACE * 2)
    }

    suspend fun pick(
        what: String,
        occurrence: String,
        origin: Session? = player,
    ) {
        observations.raise(Said(player.protagonist, what), player.protagonist, origin, occurrence)
        settle()
    }

    fun picks(view: String): List<Pair<String, String>> =
        of(view).filterIsInstance<ViewChanged.Change.PickedWrapper>().map {
            it.value.occurrence to (DeliveryEngine.CODEC.event(it.value.event) as Said).message
        }

    fun follows(view: String): List<FollowState> = of(view).filterIsInstance<ViewChanged.Change.FollowWrapper>().map { it.value }

    /** Why the view ended, or null while it is open. */
    fun denied(view: String): Boolean = of(view).any { it is ViewChanged.Change.DeniedWrapper }

    fun ended(view: String): String? =
        of(view)
            .filterIsInstance<ViewChanged.Change.EndedWrapper>()
            .singleOrNull()
            ?.value
            ?.code

    suspend fun watchesLeft(): Int {
        settle()
        return observations.open
    }

    /** The changes of [view] in order, none of them lost. */
    private fun of(view: String): List<ViewChanged.Change> {
        val own = changes.filter { it.view == view }
        own.map { it.sequence } shouldBe own.indices.map { it + 1L }
        return own.map { it.change }
    }

    fun typeOf(event: Event): TypeDefinitionId = (DeliveryEngine.CODEC.encode(event) as DataValue.NamedWrapper).value.actualType.definition

    fun opens(
        view: String,
        events: List<TypeDefinitionId>,
        values: List<WatchedValues> = emptyList(),
    ) = about(view, WatchViewRequest.Action.createOpen(values = values, events = events, evidence = emptyList()))

    fun follows(
        view: String,
        gateway: String,
    ) = about(view, WatchViewRequest.Action.createFollow(gateway = gateway, player = player.toWire()))

    private fun about(
        view: String,
        action: WatchViewRequest.Action,
    ) = WatchViewRequest(tab = WireSessionId(value = tab.id.value), view = view, action = action)

    suspend fun request(
        user: String,
        request: WatchViewRequest,
    ): WatchViewResponse {
        val messaging = sessions.messaging(inbox = "_INBOX.$user.0123456789abcdef0123456789abcdef.")
        val actor = RealmActorRouteScope(messaging.organizationId, sessions.realm, user)
        return messaging.communicator
            .request(actor.viewWatch.initial, actor, request)
            .shouldBeInstanceOf<CommunicationResult.Success<WatchViewResponse>>()
            .value
            .also { settle() }
    }

    /** Hears every change for the user's tabs, as the panel does before it opens a view. */
    private suspend fun listen() {
        val messaging = sessions.messaging(inbox = "_INBOX.user.fedcba9876543210fedcba9876543210.")
        val actor = RealmActorRouteScope(messaging.organizationId, sessions.realm, "user")
        val first = about("listener", WatchViewRequest.Action.createClose(gateway = gateway))
        sessions.store.scope.launch {
            messaging.communicator.watch(actor.viewWatch, actor, first).collect { result ->
                val message = result.shouldBeInstanceOf<CommunicationResult.Success<WatchMessage<WatchViewResponse, ViewChanged>>>().value
                if (message is WatchMessage.Update) changes += message.value
            }
        }
        settle()
    }

    companion object {
        /** With [onServer], the panel engine observes the player's server for real, and that server has these parts. */
        suspend fun start(
            scope: TestScope,
            onServer: List<EnginePart>? = null,
        ): ViewHarness {
            val sessions = SessionHarness(KeyValueStore.Memory(scope)).apply { createBucket() }
            val panel = DeliveryEngine.start(sessions, "panel")
            val game = DeliveryEngine.start(sessions, "engine-a", parts = onServer.orEmpty())
            val player = sessions.player()
            val activation = EngineActivation(panel.engine.activation)
            val observations = FakeObservations()
            val observed = if (onServer == null) observations else panel.observation
            val harness = ViewHarness(sessions, panel, game, player, activation.id, observations)
            sessions.joined(panel.engine, harness.tab)
            sessions.joined(game.engine, player)
            val exposed =
                object : ExposedPick<Said> {
                    override val event = Said::class

                    override suspend fun permits(viewer: Origin): Boolean = harness.permission()
                }
            val own =
                object : ExposedLive<RememberedTarget> {
                    override val live = RememberedTarget::class

                    override suspend fun permits(
                        viewer: Origin,
                        bound: Map<String, Identity>,
                    ): Boolean = OwnRememberedTarget().permits(viewer, bound).also { harness.keyChecks += bound }
                }
            val views =
                EditorViews(
                    activation,
                    panel.engine.keeper,
                    ViewExposures(
                        DeliveryEngine.CODEC,
                        live = listOf(own),
                        picks = listOf(exposed),
                        shapes = listOf(RememberedTargetLiveShape()),
                    ),
                    observed,
                    DeliveryEngine.CODEC,
                    EvidenceGateway(panel.holding, panel.evidence, panel.runtime.graph, panel.messaging, sessions.realm, "host"),
                    panel.runtime.graph,
                    panel.messaging,
                    sessions.realm,
                    sessions.store.scope,
                    time = sessions.store.time,
                )
            sessions.store.scope.launch { views.serve() }
            sessions.store.settle()
            harness.listen()
            return harness
        }
    }
}

private val FollowState.reason: String? get() = (this as? FollowState.EndedWrapper)?.value?.code

private fun refused(refusal: ViewRefusal): WatchViewResponse = WatchViewResponse.RefusedErrorWrapper(refusal)

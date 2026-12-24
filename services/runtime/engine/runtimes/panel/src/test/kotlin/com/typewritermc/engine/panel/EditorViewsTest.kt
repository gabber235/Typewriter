package com.typewritermc.engine.panel

import com.typewritermc.engine.audiences.InAudience
import com.typewritermc.engine.audiences.InAudienceDefinition
import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.delivery.serveEach
import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.shared
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Announced
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.views.FollowAccepted
import com.typewritermc.engine.views.FollowInvited
import com.typewritermc.engine.views.FollowInvitedEventShape
import com.typewritermc.engine.views.FollowRevoked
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
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.ServiceRouteScope
import com.typewritermc.protocol.transport.generated.memberNameQuery
import com.typewritermc.protocol.transport.generated.viewWatch
import com.typewritermc.services.libs.communicator.contract.WatchMessage
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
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
import skirout.kernel.v1.record_id.RecordIdKey
import skirout.service.v1.topology.GetMemberNameResponse
import kotlin.time.Duration.Companion.seconds
import skirout.kernel.v1.session_id.SessionId as WireSessionId

/** Which pane hears what a player picks, on virtual time: a tab of the user on the panel engine and a player in the game. */
val EditorViewsTest by testSuite {
    test("VIEW-1 a pick reaches only the pane that follows the player, after the player accepted in the game") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.open("other pane")

        panel.follow("inspector")
        panel.pick("before accepting", "1")
        panel.accept()
        panel.pick("here", "2")

        panel.picks("inspector") shouldBe listOf("2" to "here")
        panel.picks("other pane") shouldBe emptyList()
        panel.follows("inspector").map { it.kind } shouldBe
            listOf(FollowState.Kind.INVITED_WRAPPER, FollowState.Kind.FOLLOWING_WRAPPER)
    }

    test("VIEW-2 choosing a player shares nothing: no answer, another code or another connection starts no follow") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")

        panel.accept(code = "WRONG")
        panel.accept(origin = Session(panel.player.protagonist, SessionId("another connection")))
        panel.accept(origin = null)
        panel.pick("here", "1")
        repeat(7) {
            panel.sessions.store.advance(10.seconds)
            panel.renew("inspector").shouldBeInstanceOf<WatchViewResponse.RenewedWrapper>()
        }
        panel.accept()
        panel.pick("here", "2")

        panel.picks("inspector") shouldBe emptyList()
        panel.follows("inspector").last().reason shouldBe "no_answer"
    }

    test("VIEW-3 a pane opened after a reload hears no earlier pick, and the player is not asked again") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")
        panel.accept()
        panel.pick("first", "1")
        panel.close("inspector")
        panel.pick("while closed", "2")

        panel.open("inspector again").sharing shouldBe panel.player.toWire()
        panel.follow("inspector again")
        panel.pick("second", "3")

        panel.picks("inspector again") shouldBe listOf("3" to "second")
        panel.invitations.size shouldBe 1
    }

    test("VIEW-4 a pane that takes over the follow hears the next pick, and the one before it hears none") {
        val panel = ViewHarness.start(testScope)
        panel.open("first")
        panel.open("second")
        panel.follow("first")
        panel.accept()

        panel.follow("second")
        panel.pick("here", "1")

        panel.picks("first") shouldBe emptyList()
        panel.picks("second") shouldBe listOf("1" to "here")
        panel.follows("first").last() shouldBe FollowState.NONE
    }

    test("VIEW-5 a pick whose check outlasts its pane opens nothing in the pane that replaced it") {
        val panel = ViewHarness.start(testScope)
        panel.open("first")
        panel.follow("first")
        panel.accept()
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
        panel.accept()

        panel.pick("here", "1")
        panel.pick("here", "2")

        panel.picks("inspector") shouldBe listOf("1" to "here", "2" to "here")
    }

    test("VIEW-7 a user who may not have the picks anymore loses the view before the next one") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")
        panel.accept()
        panel.permission = { false }

        panel.pick("here", "1")

        panel.picks("inspector") shouldBe emptyList()
        panel.denied("inspector") shouldBe true
        panel.renew("inspector") shouldBe refused(ViewRefusal.UNKNOWN_VIEW)
        panel.watchesLeft() shouldBe SHARING_ONLY
    }

    test("VIEW-8 a player who stops sharing or leaves ends the follow, and must accept again") {
        listOf<(ViewHarness) -> Unit>(
            { it.observations.raise(FollowRevoked(it.player.protagonist), it.player.protagonist, it.player, "revoked") },
            { it.observations.leave(it.player.protagonist) },
        ).map { stop ->
            val panel = ViewHarness.start(testScope)
            panel.open("inspector")
            panel.follow("inspector")
            panel.accept()
            stop(panel)
            panel.settle()
            panel.pick("after", "1")

            panel.picks("inspector") shouldBe emptyList()
            panel.watchesLeft() shouldBe 0
            panel.open("next").sharing shouldBe null
            panel.follows("inspector").last().reason
        } shouldBe listOf("sharing_stopped", "player_left")
    }

    test("VIEW-9 another user, a closed tab and an earlier run of the engine are refused and open nothing") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")

        panel.request("intruder", panel.follows("inspector", panel.gateway)) shouldBe refused(ViewRefusal.UNKNOWN_TAB)
        panel.request("user", panel.follows("inspector", "earlier")) shouldBe refused(ViewRefusal.GATEWAY_CHANGED)
        panel.closeTab()
        panel.request("user", panel.follows("inspector", panel.gateway)) shouldBe refused(ViewRefusal.UNKNOWN_TAB)

        panel.invitations shouldBe emptyList()
        panel.watchesLeft() shouldBe 0
    }

    test("VIEW-10 what a player shared with a tab ends with its session") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")
        panel.accept()

        panel.closeTab()
        panel.watchesLeft() shouldBe 0
        panel.sessions.joined(panel.panel.engine, panel.tab)

        panel.open("again").sharing shouldBe null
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

    test("VIEW-22 a rejoin with the same Minecraft session id needs new consent even when no watch saw the gap") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")
        panel.accept()
        panel.game.engine.online
            .quit(panel.player)
        panel.sessions.joined(panel.game.engine, panel.player)
        panel.sessions.store.advance(1.seconds)
        panel.pick("after rejoin", "1")

        panel.picks("inspector") shouldBe emptyList()
        panel.open("other").sharing shouldBe null
    }

    test("VIEW-21 renewal tells a quiet pane the last number even when the last pick went missing") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.follow("inspector")
        panel.accept()
        panel.pick("last", "1")
        panel.renew("inspector") shouldBe WatchViewResponse.RenewedWrapper(3L)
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

    test("VIEW-20 waiting for delivery does not extend an invitation beyond its advertised expiry") {
        val panel = ViewHarness.start(testScope, inviteDelay = 1500L)
        panel.open("inspector")
        panel.follow("inspector")
        repeat(3) {
            panel.sessions.store.advance(20.seconds)
            panel.renew("inspector").shouldBeInstanceOf<WatchViewResponse.RenewedWrapper>()
        }
        panel.accept()
        panel.follows("inspector").last().reason shouldBe "no_answer"
        panel.open("next").sharing shouldBe null
    }

    test("VIEW-13 the id of a closed pane opens nothing again, also when the request to open arrives after the close") {
        val panel = ViewHarness.start(testScope)
        panel.open("inspector")
        panel.close("inspector")
        panel.close("overtaken")

        listOf("inspector", "overtaken").map { panel.request("user", panel.opens(it, panel.picked)) } shouldBe
            List(2) { refused(ViewRefusal.UNKNOWN_VIEW) }
    }

    test("VIEW-15 a player whose server has no tool that picks is not asked, and the pane says why") {
        val panel = ViewHarness.start(testScope, onServer = ANSWERS)
        panel.open("inspector")

        panel.follow("inspector")

        panel.follows("inspector").map { it.reason } shouldBe listOf("nothing_to_follow")
        panel.invitations shouldBe emptyList()
    }

    test("VIEW-16 a player whose server has such a tool is asked") {
        val panel = ViewHarness.start(testScope, onServer = ANSWERS + shared(Said::class) + plainSource(Said::class))
        panel.open("inspector")

        panel.follow("inspector")

        panel.follows("inspector").map { it.kind } shouldBe listOf(FollowState.Kind.INVITED_WRAPPER)
        panel.invitations.size shouldBe 1
    }

    test("VIEW-17 a player who left is not said to lack a tool") {
        val panel = ViewHarness.start(testScope, onServer = ANSWERS)
        panel.open("inspector")
        panel.leaveServer()

        panel.follow("inspector")

        panel.follows("inspector").map { it.reason } shouldBe listOf("player_unreachable")
    }

    test("VIEW-18 the player is told who asks: the name of the user's login on one line, else their user id") {
        listOf(
            mapOf("user" to "Ada Lovelace"),
            mapOf("user" to "Ada\n\u00A7c[Server]"),
            mapOf("user" to " \n "),
            mapOf("someone else" to "Grace"),
            null,
        ).map { names ->
            val panel = ViewHarness.start(testScope, names = names)
            panel.open("inspector")
            panel.follow("inspector")
            // A backend that does not answer delays the question for a moment only.
            panel.sessions.store.advance(3.seconds)
            panel.invitations.map { it.asker }
        } shouldBe listOf("Ada Lovelace", "Ada  c[Server]", "user", "user", "user").map(::listOf)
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

/** What a server needs to hear a player's answers, without a tool that lets them pick. */
private val ANSWERS: List<EnginePart>
    get() =
        listOf(
            shared(FollowAccepted::class),
            plainSource(FollowAccepted::class),
            shared(FollowRevoked::class),
            plainSource(FollowRevoked::class),
        )

/** The watch for a player who stops sharing, which stays while a tab has their consent. */
private const val SHARING_ONLY = 1

private class ViewHarness(
    val sessions: SessionHarness,
    val panel: DeliveryEngine,
    val game: DeliveryEngine,
    val player: Session,
    val gateway: String,
    val observations: FakeObservations,
    val invitations: List<FollowInvited>,
) {
    val tab: Session = Session(Protagonist(PrincipalId(PrincipalId.USER, "user")), SessionId("tab"))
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

    /** The player answers the last invitation in the game. */
    suspend fun accept(
        code: String = invitations.last().code,
        origin: Session? = player,
    ) {
        observations.raise(FollowAccepted(player.protagonist, code), player.protagonist, origin, "accepted")
        settle()
    }

    suspend fun pick(
        what: String,
        occurrence: String,
    ) {
        observations.raise(Said(player.protagonist, what), player.protagonist, player, occurrence)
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
        /**
         * With [onServer], the panel engine observes the player's server for real, and that server has these parts. The
         * backend gives the panel engine's service the [names] of users by their id, and does not answer when they are null.
         */
        suspend fun start(
            scope: TestScope,
            onServer: List<EnginePart>? = null,
            inviteDelay: Long = 0,
            names: Map<String, String>? = emptyMap(),
        ): ViewHarness {
            val sessions = SessionHarness(KeyValueStore.Memory(scope)).apply { createBucket() }
            val invitations = mutableListOf<FollowInvited>()
            val panel = DeliveryEngine.start(sessions, "panel")
            val game =
                DeliveryEngine.start(
                    sessions,
                    "engine-a",
                    parts =
                        listOf(
                            after(FollowInvited::class) { invited, _ ->
                                invitations += invited
                                delay(inviteDelay)
                            },
                            FollowInvitedEventShape(),
                        ) +
                            onServer.orEmpty(),
                )
            val player = sessions.player()
            val activation = EngineActivation(panel.engine.activation)
            val observations = FakeObservations()
            val observed = if (onServer == null) observations else panel.observation
            val harness = ViewHarness(sessions, panel, game, player, activation.id, observations, invitations)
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
            val service = DeliveryEngine.serviceOf("panel")
            if (names != null) sessions.store.scope.launch { MutableStateFlow(sessions.messaging()).serveNames(service, names) }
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
                    PlayerSharing(
                        panel.delivery,
                        observed,
                        MemberNames(panel.messaging, service),
                        panel.runtime.graph,
                        sessions.store.clock(),
                    ),
                    EvidenceGateway(panel.holding, panel.evidence, panel.runtime.graph, panel.messaging, sessions.realm, "host"),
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

/** Answers [service] with [names], as the backend does for the members of its organization. */
private suspend fun StateFlow<HostedMessagingSession?>.serveNames(
    service: String,
    names: Map<String, String>,
): Nothing =
    serveEach(1) {
        communicatorRoutes {
            unary(ServiceRouteScope(service).memberNameQuery) { call ->
                when (val name = names[(call.request.userId.key as RecordIdKey.StringWrapper).value]) {
                    null -> GetMemberNameResponse.createNotFoundError()
                    else -> GetMemberNameResponse.createFound(name = name)
                }
            }
        }
    }

private val FollowState.reason: String? get() = (this as? FollowState.EndedWrapper)?.value?.code

private fun refused(refusal: ViewRefusal): WatchViewResponse = WatchViewResponse.RefusedErrorWrapper(refusal)

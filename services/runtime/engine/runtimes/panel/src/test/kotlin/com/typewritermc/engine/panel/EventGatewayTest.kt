package com.typewritermc.engine.panel

import com.typewritermc.engine.authoring.FieldEdits
import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.delivery.OccurrenceLimits
import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.exposed
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.events.held
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Announced
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Delivered
import com.typewritermc.events.EnginePart
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.evidence.EvidenceLane
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.evidence.InspectionAccess
import com.typewritermc.evidence.InspectionAnswer
import com.typewritermc.evidence.InspectionRequest
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.identity.Engine
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.generated.eventEmit
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.stored.StoredCodec
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.longs.shouldBeLessThan
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import skirout.editor.v1.event.DestinationOutcome
import skirout.editor.v1.event.EmitEventRequest
import skirout.editor.v1.event.EmitEventResponse
import skirout.editor.v1.event.EmitRefusal
import skirout.editor.v1.event.EventAvailability
import skirout.editor.v1.event.EventTarget
import kotlin.reflect.KClass
import kotlin.time.Duration.Companion.milliseconds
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

    test("a retried click has one host occurrence from dispatch to the player's rule without exposing the click id") {
        val access =
            object : InspectionAccess {
                override suspend fun permits(request: InspectionRequest) = true
            }
        val panel = GatewayHarness.start(testScope, parts = listOf(exposed(Said::class), access))
        val lane = EvidenceLane.Player(panel.player.protagonist)

        suspend fun DeliveryEngine.records() =
            evidence
                .read(panel.tab, lane)
                .shouldBeInstanceOf<InspectionAnswer.Page>()
                .page.records
        panel.panel.records()
        panel.game.records()

        val click = panel.click("hello", occurrence = "private-click")
        repeat(2) { panel.request("user", click) shouldBe panel.delivered(Delivered.Done) }

        val records = panel.panel.records()
        val sent = records.single { it.step == EvidenceStep.Sent }.occurrence
        sent.source shouldBe OccurrenceSource.RealmHost
        (sent.id == "private-click") shouldBe false
        records.single { it.step == EvidenceStep.Answered }.occurrence shouldBe sent
        panel.game
            .records()
            .single { it.step == EvidenceStep.Finished }
            .occurrence shouldBe sent
    }

    test("an oversized publication cannot be retained or sent in a click") {
        val panel = GatewayHarness.start(testScope)
        val click = panel.click("hello", publication = "x".repeat(200_000))
        panel.request("user", click) shouldBe panel.failed("invalid_request", "The request names no valid publication.")
        panel.game.heard shouldBe emptyList()
    }

    test("GATEWAY-2 another user cannot send as the tab of this one") {
        val panel = GatewayHarness.start(testScope)

        panel.request("intruder", panel.click("hello")) shouldBe EmitEventResponse.RefusedErrorWrapper(EmitRefusal.UNKNOWN_TAB)

        panel.game.heard shouldBe emptyList()
    }

    test("GATEWAY-3 an event no part exposes is refused") {
        val panel = GatewayHarness.start(testScope, parts = emptyList())

        panel.request("user", panel.click("hello")) shouldBe EmitEventResponse.RefusedErrorWrapper(EmitRefusal.NOT_EXPOSED)

        panel.game.heard shouldBe emptyList()
    }

    test("GATEWAY-4 a click bound to an earlier run of the gateway is refused") {
        val panel = GatewayHarness.start(testScope)

        panel.request("user", panel.click("hello", gateway = "earlier")) shouldBe
            EmitEventResponse.RefusedErrorWrapper(EmitRefusal.GATEWAY_CHANGED)

        panel.game.heard shouldBe emptyList()
    }

    test("GATEWAY-5 clicks that are refused use up no room and leave a valid click its turn") {
        val panel = GatewayHarness.start(testScope, limits = EngineDelivery.INBOX.copy(capacity = 1))
        val unknown = panel.click("hello", occurrence = "unknown", tab = "elsewhere")
        val blank = panel.click("hello", occurrence = "blank", tab = " ")
        val broken =
            panel.click(
                "hello",
                occurrence = "broken",
                target = EventTarget.SessionWrapper(panel.player.toWire().copy(id = WireSessionId(value = ""))),
            )

        List(2) { panel.request("user", unknown) } shouldBe List(2) { refused(EmitRefusal.UNKNOWN_TAB) }
        List(2) { panel.request("user", blank) } shouldBe List(2) { refused(EmitRefusal.UNKNOWN_TAB) }
        List(2) { panel.request("user", broken) } shouldBe List(2) { panel.failed("invalid_request", "The request names no valid target.") }
        panel.request("user", panel.click("hello")) shouldBe panel.delivered(Delivered.Done)

        panel.game.heard shouldBe listOf("hello")
    }

    test("GATEWAY-6 an exposed event still needs permission for this user and subject") {
        val asked = mutableListOf<ActionRequest>()
        val panel =
            GatewayHarness.start(
                testScope,
                parts = listOf(exposed(Said::class) { _, request -> asked.add(request) && false }, exposed(Said::class)),
            )

        panel.request("user", panel.click("hello")) shouldBe refused(EmitRefusal.NOT_PERMITTED)

        asked shouldBe listOf(ActionRequest(Origin(panel.tab, panel.tab.protagonist.principal), panel.player.protagonist))
        panel.game.heard shouldBe emptyList()
    }

    test("GATEWAY-7 permission that is gone, or unknown, by the time the player's engine runs the event stops it there") {
        val problem = EventReason("not_permitted", "The user may not send the event.")
        val answers =
            listOf<suspend () -> Boolean>({ false }, { error("no answer") }).map { atEngine ->
                val panel =
                    GatewayHarness.start(
                        testScope,
                        parts = listOf(exposed(Said::class)),
                        gameParts = listOf(exposed(Said::class) { _, _ -> atEngine() }),
                    )
                panel.request("user", panel.click("hello")) to panel.game.heard
            }

        answers.map { it.second } shouldBe List(2) { emptyList() }
        answers.map { (it.first as EmitEventResponse.DeliveredWrapper).value.map { sent -> sent.outcome } } shouldBe
            List(2) { listOf(Delivered.Failed(problem).toWire()) }
    }

    test("GATEWAY-8 an event the player's engine does not expose does not run there as an action") {
        val panel = GatewayHarness.start(testScope, parts = listOf(exposed(Said::class)), gameParts = emptyList())

        panel.request("user", panel.click("hello")) shouldBe
            panel.delivered(Delivered.Failed(EventReason("not_permitted", "The user may not send the event.")))

        panel.game.heard shouldBe emptyList()
    }

    test("GATEWAY-9 a click whose check takes long still runs before the next one of the same user") {
        val go = CompletableDeferred<Unit>()
        val panel =
            GatewayHarness.start(
                testScope,
                parts =
                    listOf(
                        exposed(Said::class) { said, _ ->
                            if (said.message == "slow") go.await()
                            true
                        },
                    ),
                gameParts = listOf(exposed(Said::class)),
            )
        val slow = testScope.async { panel.request("user", panel.click("slow", occurrence = "1")) }
        panel.sessions.store.settle()
        val next = testScope.async { panel.request("user", panel.click("next", occurrence = "2")) }
        panel.sessions.store.settle()

        go.complete(Unit)

        listOf(slow.await(), next.await()) shouldBe List(2) { panel.delivered(Delivered.Done) }
        panel.game.heard shouldBe listOf("slow", "next")
    }

    test("GATEWAY-10 many slow clicks of one user do not hold up another user") {
        val panel = GatewayHarness.start(testScope)
        val other = panel.sessions.player()
        panel.sessions.joined(panel.panel.engine, tabOf("other", "other tab"))
        panel.sessions.joined(panel.game.engine, other)
        val stuck = CompletableDeferred<Unit>()
        panel.game.onSaid = { if (it.message == "slow") stuck.await() }
        val slow = List(20) { testScope.async { panel.request("user", panel.click("slow", occurrence = "$it")) } }
        panel.sessions.store.advance(100.milliseconds)
        val before = testScope.testScheduler.currentTime

        val answer = panel.request("other", panel.click("hello", tab = "other tab", player = other))

        answer shouldBe panel.delivered(Delivered.Done, other)
        testScope.testScheduler.currentTime - before shouldBeLessThan 1_000
        stuck.complete(Unit)
        slow.awaitAll()
    }

    test("GATEWAY-11 a click that names a session for an event about an engine is refused and runs nothing") {
        val panel = GatewayHarness.start(testScope, parts = listOf(exposed(Announced::class)))
        val click =
            panel.click(
                Announced(Engine(panel.game.engine.id), "hello"),
                target = EventTarget.SessionWrapper(panel.player.toWire()),
            )

        panel.request("user", click) shouldBe panel.failed("wrong_target", "The named session is not one of the event's subject.")

        panel.game.heard shouldBe emptyList()
    }

    test("GATEWAY-13 a click uses the chosen connection only for events about that player") {
        val panel = GatewayHarness.start(testScope)
        val chosen = Session(panel.player.protagonist, SessionId("second"))
        val unrelated = panel.sessions.player()
        panel.sessions.joined(panel.game.engine, chosen)
        panel.sessions.joined(panel.game.engine, unrelated)
        val target = EventTarget.SelectedWrapper(chosen.toWire())
        val first = panel.click("chosen", target = target)
        val second = panel.click("other", occurrence = "other", player = unrelated, target = target)

        panel.check("user", target = target) shouldBe EventAvailability.AVAILABLE
        panel.check("user", player = unrelated, target = target) shouldBe EventAvailability.AVAILABLE
        panel.request("user", first) shouldBe panel.delivered(Delivered.Done, chosen)
        panel.request("user", second) shouldBe panel.delivered(Delivered.Done, unrelated)
        panel.game.heard shouldBe listOf("chosen", "other")
    }

    test("GATEWAY-12 a click about a player nobody holds is not handled") {
        val panel = GatewayHarness.start(testScope)

        panel.request("user", panel.click("hello", player = panel.sessions.player())) shouldBe EmitEventResponse.NOT_HANDLED
    }

    test("GATEWAY-14 a check tells that a click would run and runs nothing") {
        val panel = GatewayHarness.start(testScope)

        List(2) { panel.check("user") } shouldBe List(2) { EventAvailability.AVAILABLE }

        panel.game.heard shouldBe emptyList()
        panel.request("user", panel.click("hello")) shouldBe panel.delivered(Delivered.Done)
        panel.game.heard shouldBe listOf("hello")
    }

    test("GATEWAY-15 a check asks everything a click must pass on both engines, and names what is missing") {
        val open = exposed(Said::class)
        val closed = exposed(Said::class) { _, _ -> false }

        GatewayHarness.start(testScope).check("intruder") shouldBe unavailable(EmitRefusal.UNKNOWN_TAB)
        GatewayHarness.start(testScope, parts = emptyList()).check("user") shouldBe unavailable(EmitRefusal.NOT_EXPOSED)
        GatewayHarness.start(testScope, listOf(open), emptyList()).check("user") shouldBe unavailable(EmitRefusal.NOT_EXPOSED)
        GatewayHarness.start(testScope, listOf(closed)).check("user") shouldBe unavailable(EmitRefusal.NOT_PERMITTED)
        GatewayHarness.start(testScope, listOf(open), listOf(closed)).check("user") shouldBe unavailable(EmitRefusal.NOT_PERMITTED)
        GatewayHarness.start(testScope, hears = emptySet()).check("user") shouldBe
            unavailable("no_rule", "Nothing on the server reacts to this now.")
    }

    test("GATEWAY-16 a check chooses the player's connection as a click does") {
        val panel = GatewayHarness.start(testScope)
        val second = Session(panel.player.protagonist, SessionId("second"))

        panel.check("user", player = panel.sessions.player()) shouldBe EventAvailability.NO_RECIPIENT
        panel.sessions.joined(panel.game.engine, second)
        panel.check("user") shouldBe unavailable(EmitRefusal.AmbiguousWrapper(listOf(panel.player.toWire(), second.toWire())))
        panel.check("user", target = EventTarget.SessionWrapper(second.toWire())) shouldBe EventAvailability.AVAILABLE
    }

    test("GATEWAY-17 only a check for a publication asks which one the player's engine runs") {
        val panel = GatewayHarness.start(testScope)
        panel.game.publish("current")

        panel.check("user") shouldBe EventAvailability.AVAILABLE
        panel.check("user", publication = "current") shouldBe EventAvailability.AVAILABLE
        panel.check("user", publication = "earlier") shouldBe
            unavailable("publication_changed", "The engine does not run the requested publication.")
    }

    test("GATEWAY-18 a check follows permission that is taken away and given back, and a click asks it again") {
        var permitted = true
        val panel = GatewayHarness.start(testScope, gameParts = listOf(exposed(Said::class) { _, _ -> permitted }))

        panel.check("user") shouldBe EventAvailability.AVAILABLE
        permitted = false
        panel.request("user", panel.click("hello")) shouldBe
            panel.delivered(Delivered.Failed(EventReason("not_permitted", "The user may not send the event.")))
        panel.check("user") shouldBe unavailable(EmitRefusal.NOT_PERMITTED)
        permitted = true
        panel.check("user") shouldBe EventAvailability.AVAILABLE

        panel.game.heard shouldBe emptyList()
    }

    test("GATEWAY-19 a slow check gives up with a reason and holds up no click of the same user") {
        val stuck = CompletableDeferred<Unit>()
        val panel =
            GatewayHarness.start(
                testScope,
                parts =
                    listOf(
                        exposed(Said::class) { said, _ ->
                            if (said.message == "checked") stuck.await()
                            true
                        },
                    ),
                gameParts = listOf(exposed(Said::class)),
            )
        val slow = testScope.async { panel.check("user") }
        panel.sessions.store.settle()

        panel.request("user", panel.click("hello")) shouldBe panel.delivered(Delivered.Done)
        slow.isCompleted shouldBe false

        slow.await() shouldBe unavailable("check_timeout", "The server did not answer in time.")
        panel.game.heard shouldBe listOf("hello")
    }

    test("GATEWAY-20 a player whose engine stopped answering cannot be acted on") {
        val panel = GatewayHarness.start(testScope)
        panel.game.quiesce()

        panel.check("user") shouldBe unavailable("engine_unreachable", "The player's server does not answer.")
    }
}

internal class GatewayHarness(
    val sessions: SessionHarness,
    val panel: DeliveryEngine,
    val game: DeliveryEngine,
    val player: Session,
    val gateway: String,
    private val restart: suspend () -> GatewayHarness,
) {
    val tab: Session = tabOf("user", "tab")

    /** The next run of the panel engine, with the same tab. This run ends, and the game engine goes on. */
    suspend fun restarted(): GatewayHarness = restart()

    fun click(
        message: String,
        gateway: String = this.gateway,
        occurrence: String = "click",
        tab: String = "tab",
        player: Session = this.player,
        target: EventTarget = EventTarget.SINGLE,
        publication: String? = null,
    ): EmitEventRequest = click(Said(player.protagonist, message), gateway, occurrence, tab, target, publication)

    fun click(
        event: Event,
        gateway: String = this.gateway,
        occurrence: String = "click",
        tab: String = "tab",
        target: EventTarget = EventTarget.SINGLE,
        publication: String? = null,
    ): EmitEventRequest =
        EmitEventRequest.createEmit(
            gateway = gateway,
            occurrence = occurrence,
            tab = WireSessionId(value = tab),
            event = DeliveryEngine.CODEC.encode(event),
            target = target,
            publication = publication,
            deadline =
                sessions.store
                    .clock()
                    .instant()
                    .plus(10.seconds.toJavaDuration()),
        )

    /** What [user] is told when they ask whether they could say something to [player] now. */
    suspend fun check(
        user: String,
        player: Session = this.player,
        target: EventTarget = EventTarget.SINGLE,
        publication: String? = null,
    ): EventAvailability {
        val check =
            EmitEventRequest.createCheck(
                tab = WireSessionId(value = "tab"),
                event = DeliveryEngine.CODEC.encode(Said(player.protagonist, "checked")),
                target = target,
                publication = publication,
            )
        return request(user, check).shouldBeInstanceOf<EmitEventResponse.CheckedWrapper>().value
    }

    /** What the panel is told when only the game engine got the event, for [session]. */
    fun delivered(
        outcome: Delivered,
        session: Session = player,
    ): EmitEventResponse =
        EmitEventResponse.DeliveredWrapper(
            listOf(
                DestinationOutcome(
                    engine = WireEngineId(value = "engine-a"),
                    sessions = listOf(session.toWire()),
                    outcome = outcome.toWire(),
                ),
            ),
        )

    fun failed(
        code: String,
        message: String,
    ): EmitEventResponse = refused(EmitRefusal.FailedWrapper(EventReason(code, message).toWire()))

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
        /**
         * A panel engine with [parts] and its gateway, and a game engine with [gameParts] and rules on what it [hears], as
         * each loads its extensions. Filled fields are saved over [saving], or else over the connection of the panel engine.
         */
        suspend fun start(
            scope: TestScope,
            parts: List<EnginePart> = listOf(exposed(Said::class)),
            gameParts: List<EnginePart> = parts,
            limits: OccurrenceLimits = EngineDelivery.INBOX,
            hears: Set<KClass<out Event>> = DeliveryEngine.HEARS,
            codec: StoredCodec = DeliveryEngine.CODEC,
            saving: StateFlow<HostedMessagingSession?>? = null,
        ): GatewayHarness {
            val sessions = SessionHarness(KeyValueStore.Memory(scope)).apply { createBucket() }
            val game = DeliveryEngine.start(sessions, "engine-a", parts = gameParts, hears = hears, codec = codec)
            val player = sessions.player()
            sessions.joined(game.engine, player)
            return open(sessions, game, player, parts, limits, codec, saving)
        }

        @Suppress("LongParameterList") // What a restart keeps.
        private suspend fun open(
            sessions: SessionHarness,
            game: DeliveryEngine,
            player: Session,
            parts: List<EnginePart>,
            limits: OccurrenceLimits,
            codec: StoredCodec,
            saving: StateFlow<HostedMessagingSession?>?,
        ): GatewayHarness {
            val tab = tabOf("user", "tab")
            val panel = DeliveryEngine.start(sessions, "panel", parts = parts, codec = codec)
            sessions.joined(panel.engine, tab)
            // After a restart the entry already names this engine before the new run holds it.
            sessions.store.eventually { tab in panel.engine.keeper.held }
            val activation = EngineActivation(panel.engine.activation)
            val gateway =
                EventGateway(
                    activation,
                    panel.engine.keeper,
                    panel.delivery,
                    panel.messaging,
                    sessions.realm,
                    FieldEdits(
                        saving ?: panel.messaging,
                        sessions.realm,
                        DeliveryEngine.serviceOf("panel"),
                        sessions.store.scope,
                        panel.work,
                    ),
                    sessions.store.clock(),
                    limits,
                )
            val serving = sessions.store.scope.launch { gateway.serve() }
            sessions.store.settle()
            return GatewayHarness(sessions, panel, game, player, activation.id) {
                serving.cancelAndJoin()
                panel.close()
                open(sessions, game, player, parts, limits, codec, saving)
            }
        }
    }
}

private fun tabOf(
    user: String,
    tab: String,
): Session = Session(Protagonist(PrincipalId(PrincipalId.USER, user)), SessionId(tab))

private fun refused(refusal: EmitRefusal): EmitEventResponse = EmitEventResponse.RefusedErrorWrapper(refusal)

private fun unavailable(refusal: EmitRefusal): EventAvailability = EventAvailability.RefusedWrapper(refusal)

private fun unavailable(
    code: String,
    message: String,
): EventAvailability = unavailable(EmitRefusal.FailedWrapper(EventReason(code, message).toWire()))

package com.typewritermc.engine.panel

import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.evidence.EvidenceAdvancedLiveShape
import com.typewritermc.engine.evidence.EvidenceInbox
import com.typewritermc.engine.evidence.NewestEvidence
import com.typewritermc.engine.evidence.RealmEditorsMayInspect
import com.typewritermc.engine.evidence.toWire
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.events.EnginePart
import com.typewritermc.evidence.EvidenceLane
import com.typewritermc.evidence.InspectionAccess
import com.typewritermc.evidence.InspectionRequest
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.EngineEvidenceAddress
import com.typewritermc.protocol.transport.generated.engineEvidence
import com.typewritermc.protocol.transport.generated.evidenceRead
import com.typewritermc.protocol.transport.generated.viewWatch
import com.typewritermc.services.libs.communicator.contract.WatchMessage
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import skirout.editor.v1.evidence.EvidenceCursor
import skirout.editor.v1.evidence.EvidenceGap
import skirout.editor.v1.evidence.EvidenceRefusal
import skirout.editor.v1.evidence.EvidenceStep
import skirout.editor.v1.evidence.ReadEngineEvidenceRequest
import skirout.editor.v1.evidence.ReadEngineEvidenceResponse
import skirout.editor.v1.evidence.ReadEvidenceRequest
import skirout.editor.v1.evidence.ReadEvidenceResponse
import skirout.editor.v1.view.ViewChanged
import skirout.editor.v1.view.WatchViewRequest
import skirout.editor.v1.view.WatchViewResponse
import skirout.editor.v1.view.WatchedEvidence
import kotlin.time.Duration.Companion.seconds
import skirout.kernel.v1.session_id.EngineId as WireEngineId
import skirout.kernel.v1.session_id.SessionId as WireSessionId

/** Who reads the evidence of a game engine through the panel engine, on virtual time and through the real routes. */
val EvidenceGatewayTest by testSuite {
    test("EVIDENCE-1 a permitted tab reads what the player's engine did, and can follow it") {
        val realm = EvidenceRealm.start(testScope)
        val start = realm.read().page().next

        realm.game.runtime.emit(Said(realm.player.protagonist, "hello"))
        realm.sessions.store.settle()

        val answer = realm.read(after = start)
        answer.engine() shouldBe "engine-a"
        answer.page().records.map { it.step } shouldContain EvidenceStep.FINISHED
        answer.page().gap shouldBe EvidenceGap.NONE
        realm.following().shouldNotBeNull()
    }

    test("EVIDENCE-9 a mounted pane follows a replaced grant and loses its key on refusal or expiry") {
        var permitted = true
        val realm = EvidenceRealm.start(testScope, atPanel = { permitted })
        val active = mutableListOf<Boolean>()
        val listening =
            realm.sessions.store.scope.launch(start = CoroutineStart.UNDISPATCHED) {
                realm.keys().collect { active += it != null }
            }
        realm.sessions.store.settle()
        active shouldBe listOf(false)
        realm.read().page()
        realm.sessions.store.settle()
        val first = realm.following().shouldNotBeNull()
        active shouldBe listOf(false, true)

        permitted = false
        realm.read() shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
        realm.sessions.store.settle()
        active shouldBe listOf(false, true, false)
        permitted = true
        realm.read().page()
        realm.sessions.store.settle()
        (realm.following().shouldNotBeNull() == first) shouldBe false
        realm.sessions.store.advance(20.seconds)
        realm.read().page()
        realm.sessions.store.advance(15.seconds)
        active shouldBe listOf(false, true, false, true)
        realm.sessions.store.advance(16.seconds)
        active shouldBe listOf(false, true, false, true, false)
        listening.cancel()
    }

    test("EVIDENCE-10 an open pane sees the newest number only while its own tab may inspect") {
        var permitted = true
        val realm = EvidenceRealm.start(testScope, atPanel = { permitted })
        val endings = mutableListOf<ViewChanged.Change.EndedWrapper>()
        val numbers = realm.openView { endings += it }
        numbers shouldBe listOf(null)
        val engine = realm.panel.engine.id.value
        realm.read(player = realm.tab, engine = engine).page()
        realm.sessions.store.advance(1.seconds)
        numbers.last() shouldBe 0L
        realm.panel.runtime.emit(Said(realm.tab.protagonist, "hello"))
        realm.sessions.store.advance(1.seconds)
        val page = realm.read(player = realm.tab, engine = engine).page()
        numbers.last() shouldBe page.records.last().sequence

        permitted = false
        realm.read(player = realm.tab, engine = engine) shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
        realm.sessions.store.settle()
        numbers.last().shouldBeNull()
        val count = numbers.size
        permitted = true
        realm.sessions.store.advance(31.seconds)
        endings.single().value shouldBe OpenView.NOT_RENEWED.toWire()
        realm.read(player = realm.tab, engine = engine).page()
        realm.sessions.store.advance(1.seconds)
        numbers.size shouldBe count
    }

    test("EVIDENCE-2 nobody reads through the tab of another user or a tab that is not open") {
        val realm = EvidenceRealm.start(testScope)

        realm.read(user = "intruder") shouldBe refused(EvidenceRefusal.UNKNOWN_TAB)
        realm.read(tab = "closed") shouldBe refused(EvidenceRefusal.UNKNOWN_TAB)
        realm.read(tab = " ") shouldBe refused(EvidenceRefusal.UNKNOWN_TAB)
    }

    test("EVIDENCE-3 a user who may not read does not learn whether an engine holds the player") {
        val realm = EvidenceRealm.start(testScope, atPanel = { false })

        realm.read() shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
        realm.read(player = realm.sessions.player()) shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
    }

    test("EVIDENCE-11 who may edit the realm reads what happened to a player, and a tab nobody verified hears nothing of it") {
        val realm = EvidenceRealm.start(testScope, listOf(RealmEditorsMayInspect), listOf(RealmEditorsMayInspect))
        val start = realm.read().page().next
        realm.game.runtime.emit(Said(realm.player.protagonist, "hello"))
        realm.sessions.store.settle()

        realm
            .read(after = start)
            .page()
            .records
            .map { it.step } shouldContain EvidenceStep.FINISHED
        // The answer is the reason and nothing else, also about a player no engine holds.
        listOf(realm.player, realm.sessions.player()).forEach { player ->
            realm.read(tab = "closed", player = player) shouldBe refused(EvidenceRefusal.UNKNOWN_TAB)
            realm.read(user = "intruder", player = player) shouldBe refused(EvidenceRefusal.UNKNOWN_TAB)
        }
    }

    test("EVIDENCE-12 without a part that says who may read, at the panel or at the player's engine, nobody does") {
        listOf(
            EvidenceRealm.start(testScope, atPanel = emptyList(), atEngine = listOf(RealmEditorsMayInspect)),
            EvidenceRealm.start(testScope, atPanel = listOf(RealmEditorsMayInspect), atEngine = emptyList()),
        ).forEach { realm ->
            realm.read() shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
            realm.following().shouldBeNull()
        }
    }

    test("EVIDENCE-4 the player's engine asks for permission itself on every read, and a refusal ends the following") {
        var permitted = true
        val asked = mutableListOf<InspectionRequest>()
        val realm =
            EvidenceRealm.start(
                testScope,
                atEngine = {
                    asked += it
                    permitted
                },
            )
        val cursor = realm.read().page().next
        realm.game.runtime.emit(Said(realm.player.protagonist, "hello"))
        realm.sessions.store.settle()

        permitted = false
        realm.read(after = cursor) shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
        realm.following().shouldBeNull()

        permitted = true
        realm.read(after = cursor).page().let { page ->
            page.records shouldBe emptyList()
            page.gap shouldBe EvidenceGap.RESTARTED
        }
        asked.toSet() shouldBe setOf(InspectionRequest(realm.tab, EvidenceLane.Player(realm.player.protagonist)))
    }

    test("revoking at the panel ends the player's recording even when its engine still grants access") {
        var permitted = true
        val realm = EvidenceRealm.start(testScope, atPanel = { permitted })
        val cursor = realm.read().page().next

        permitted = false
        realm.read(after = cursor) shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
        realm.following().shouldBeNull()
        realm.game.runtime.emit(Said(realm.player.protagonist, "private"))
        realm.sessions.store.settle()

        permitted = true
        realm.read(after = cursor).page().let { page ->
            page.gap shouldBe EvidenceGap.RESTARTED
            page.records shouldBe emptyList()
        }
    }

    test("a slow read may not return a page or install a watch after a later refusal") {
        val checking = CompletableDeferred<Unit>()
        val resume = CompletableDeferred<Unit>()
        var allowed = true
        val realm =
            EvidenceRealm.start(
                testScope,
                atPanel = { allowed },
                atEngine = {
                    checking.complete(Unit)
                    resume.await()
                    true
                },
            )
        val slow = testScope.async { realm.read() }
        checking.await()
        allowed = false
        realm.read() shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
        resume.complete(Unit)
        slow.await() shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
        realm.following().shouldBeNull()
    }

    test("a permission restored while the first read waits does not revive that request or lose the new watch") {
        val checking = CompletableDeferred<Unit>()
        val resume = CompletableDeferred<Unit>()
        var allowed = true
        val realm =
            EvidenceRealm.start(
                testScope,
                atPanel = { allowed },
                atEngine = {
                    if (checking.complete(Unit)) resume.await()
                    true
                },
            )
        val slow = testScope.async { realm.read() }
        checking.await()
        allowed = false
        realm.read() shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
        allowed = true
        val cursor = realm.read().page().next
        val renewed = realm.following().shouldNotBeNull()
        resume.complete(Unit)
        slow.await() shouldBe refused(EvidenceRefusal.NOT_PERMITTED)
        realm.following() shouldBe renewed
        realm.read(after = cursor).page().gap shouldBe EvidenceGap.NONE
    }

    test("an old close arriving after a new gateway opens the same pane leaves it recording") {
        val realm = EvidenceRealm.start(testScope)
        val earlier =
            realm
                .askEngine(realm.tab)
                .shouldBeInstanceOf<CommunicationResult.Success<ReadEngineEvidenceResponse>>()
                .value
                .shouldBeInstanceOf<ReadEngineEvidenceResponse.PageWrapper>()
        val cursor = realm.read().page().next
        realm.game.evidence.close(com.typewritermc.evidence.Inspection(earlier.value.inspection))
        realm.game.runtime.emit(Said(realm.player.protagonist, "hello"))
        realm.sessions.store.settle()

        val after = realm.read(after = cursor).page()
        after.gap shouldBe EvidenceGap.NONE
        after.records.map { it.step } shouldContain EvidenceStep.FINISHED
    }

    test("unknown presence never says the player is offline") {
        val realm = EvidenceRealm.start(testScope)
        realm.panel.engine.buckets.unreachable = true
        realm.read(player = realm.sessions.player()) shouldBe refused(EvidenceRefusal.UNREACHABLE)
        realm.following().shouldBeNull()
    }

    test("EVIDENCE-5 the engine believes no viewer whose tab the panel engine does not hold, whoever asks") {
        val realm = EvidenceRealm.start(testScope)
        val invented = tabOf("inspector", "invented")
        val elsewhere = tabOf("inspector", "elsewhere")
        val other = DeliveryEngine.start(realm.sessions, "engine-b")
        realm.sessions.joined(other.engine, elsewhere)

        listOf(invented, elsewhere, realm.player).forEach { viewer ->
            realm.askEngine(viewer) shouldBe
                CommunicationResult.Success(ReadEngineEvidenceResponse.RefusedErrorWrapper(EvidenceRefusal.UNKNOWN_TAB))
        }
        realm
            .askEngine(realm.tab)
            .shouldBeInstanceOf<CommunicationResult.Success<ReadEngineEvidenceResponse>>()
            .value
            .shouldBeInstanceOf<ReadEngineEvidenceResponse.PageWrapper>()
    }

    test("EVIDENCE-6 the engine answers on no inbox but that of the service that asks") {
        val realm = EvidenceRealm.start(testScope)

        realm.askEngine(realm.tab, inbox = "_INBOX.another.").shouldBeInstanceOf<CommunicationResult.Failure>()
    }

    test("EVIDENCE-7 after a restart the engine says that what happened before is not known") {
        val realm = EvidenceRealm.start(testScope)
        val cursor = realm.read().page().next
        realm.game.close()
        realm.sessions.store.advance(30.seconds)

        realm.startGame()

        realm.read(after = cursor, engine = "engine-a").page().let { page ->
            page.records shouldBe emptyList()
            page.gap shouldBe EvidenceGap.RESTARTED
        }
    }

    test("EVIDENCE-8 a player no engine holds, or an engine that does not answer, is said as such") {
        val realm = EvidenceRealm.start(testScope)

        realm.read(player = realm.sessions.player()) shouldBe refused(EvidenceRefusal.NOT_HELD)
        realm.read(engine = "gone") shouldBe refused(EvidenceRefusal.UNREACHABLE)
    }
}

private class EvidenceRealm(
    val sessions: SessionHarness,
    val panel: DeliveryEngine,
    private val gateway: EvidenceGateway,
    private val gameParts: List<EnginePart>,
    val player: Session,
) {
    val tab: Session = tabOf("inspector", "tab")
    lateinit var game: DeliveryEngine
        private set

    /** Starts a run of the game engine that holds [player]. */
    suspend fun startGame() {
        game = DeliveryEngine.start(sessions, "engine-a", parts = gameParts)
        sessions.joined(game.engine, player)
        val inbox = EvidenceInbox(game.holding, game.evidence, game.runtime.graph, game.messaging, sessions.realm)
        sessions.store.scope.launch { inbox.serve() }
        sessions.store.settle()
    }

    fun keys() = gateway.keys(tab, EvidenceLane.Player(player.protagonist), EngineId("engine-a"))

    fun following() = gateway.following(tab, EvidenceLane.Player(player.protagonist), EngineId("engine-a"))

    /** Opens the pane before its first read, using the very gateway that answers it. */
    suspend fun openView(ended: (ViewChanged.Change.EndedWrapper) -> Unit): List<Long?> {
        val views =
            EditorViews(
                EngineActivation(panel.engine.activation),
                panel.holding,
                ViewExposures(DeliveryEngine.CODEC, emptyList(), emptyList(), emptyList()),
                panel.observation,
                DeliveryEngine.CODEC,
                gateway,
                panel.runtime.graph,
                panel.messaging,
                sessions.realm,
                sessions.store.scope,
                time = sessions.store.time,
            )
        sessions.store.scope.launch { views.serve() }
        sessions.store.settle()
        val messaging = sessions.messaging(inbox = "_INBOX.inspector.0123456789abcdef0123456789abcdef.")
        val actor = RealmActorRouteScope(messaging.organizationId, sessions.realm, "inspector")
        val watch =
            WatchedEvidence(
                id = "why",
                lane = EvidenceLane.Player(tab.protagonist).toWire(),
                engine = WireEngineId(value = panel.engine.id.value),
            )
        val open =
            WatchViewRequest(
                tab = WireSessionId(value = tab.id.value),
                view = "inspector",
                action = WatchViewRequest.Action.createOpen(values = emptyList(), events = emptyList(), evidence = listOf(watch)),
            )
        val numbers = mutableListOf<Long?>()
        sessions.store.scope.launch {
            messaging.communicator.watch(actor.viewWatch, actor, open).collect { result ->
                val message = result.shouldBeInstanceOf<CommunicationResult.Success<WatchMessage<WatchViewResponse, ViewChanged>>>().value
                if (message is WatchMessage.Update) {
                    when (val change = message.value.change) {
                        is ViewChanged.Change.EndedWrapper -> {
                            ended(change)
                        }

                        is ViewChanged.Change.EvidenceWrapper -> {
                            change.value.watch shouldBe "why"
                            numbers += change.value.sequence
                        }

                        else -> {
                            error("Unexpected update for the evidence pane")
                        }
                    }
                }
            }
        }
        sessions.store.settle()
        return numbers
    }

    suspend fun read(
        user: String = "inspector",
        tab: String = "tab",
        player: Session = this.player,
        engine: String? = null,
        after: EvidenceCursor? = null,
    ): ReadEvidenceResponse {
        val messaging = sessions.messaging(inbox = "_INBOX.$user.0123456789abcdef0123456789abcdef.")
        val actor = RealmActorRouteScope(messaging.organizationId, sessions.realm, user)
        val request =
            ReadEvidenceRequest(
                tab = WireSessionId(value = tab),
                lane = EvidenceLane.Player(player.protagonist).toWire(),
                engine = engine?.let { WireEngineId(value = it) },
                after = after,
                limit = 100,
            )
        return messaging.communicator
            .request(actor.evidenceRead, actor, request, timeout = 20.seconds)
            .shouldBeInstanceOf<CommunicationResult.Success<ReadEvidenceResponse>>()
            .value
    }

    /** Asks the game engine as the service that owns the realm, which the broker lets nobody else do. */
    suspend fun askEngine(
        viewer: Session,
        inbox: String = "_INBOX.$HOST.",
    ): CommunicationResult<ReadEngineEvidenceResponse> {
        val messaging = sessions.messaging(inbox)
        val scope = RealmServiceRouteScope(messaging.organizationId, sessions.realm, HOST)
        val request =
            ReadEngineEvidenceRequest.createRead(
                viewer = viewer.toWire(),
                grant = "earlier",
                lane = EvidenceLane.Player(player.protagonist).toWire(),
                after = null,
                limit = 100,
            )
        return messaging.communicator.request(
            scope.engineEvidence("engine-a"),
            EngineEvidenceAddress(scope, "engine-a"),
            request,
            timeout = 10.seconds,
        )
    }

    companion object {
        const val HOST = "host"

        suspend fun start(
            scope: TestScope,
            atPanel: (InspectionRequest) -> Boolean = { true },
            atEngine: suspend (InspectionRequest) -> Boolean = { true },
        ): EvidenceRealm = start(scope, listOf(access(atPanel)), listOf(access(atEngine)))

        suspend fun start(
            scope: TestScope,
            atPanel: List<InspectionAccess>,
            atEngine: List<InspectionAccess>,
        ): EvidenceRealm {
            val sessions = SessionHarness(KeyValueStore.Memory(scope)).apply { createBucket() }
            val panel =
                DeliveryEngine.start(
                    sessions,
                    "panel.${sessions.realm}",
                    parts = atPanel + listOf(NewestEvidence(), EvidenceAdvancedLiveShape()),
                )
            sessions.joined(panel.engine, tabOf("inspector", "tab"))
            val gateway =
                EvidenceGateway(
                    panel.holding,
                    panel.evidence,
                    panel.runtime.graph,
                    MutableStateFlow(sessions.messaging("_INBOX.$HOST.")),
                    sessions.realm,
                    HOST,
                    sessions.store.clock(),
                )
            sessions.store.scope.launch { gateway.serve() }
            return EvidenceRealm(sessions, panel, gateway, atEngine, sessions.player()).apply { startGame() }
        }
    }
}

private fun access(allows: suspend (InspectionRequest) -> Boolean) =
    object : InspectionAccess {
        override suspend fun permits(request: InspectionRequest) = allows(request)
    }

private fun tabOf(
    user: String,
    tab: String,
): Session = Session(Protagonist(PrincipalId(PrincipalId.USER, user)), SessionId(tab))

private fun refused(refusal: EvidenceRefusal): ReadEvidenceResponse = ReadEvidenceResponse.RefusedErrorWrapper(refusal)

private fun ReadEvidenceResponse.page() = shouldBeInstanceOf<ReadEvidenceResponse.PageWrapper>().value.page

private fun ReadEvidenceResponse.engine() = shouldBeInstanceOf<ReadEvidenceResponse.PageWrapper>().value.engine.value

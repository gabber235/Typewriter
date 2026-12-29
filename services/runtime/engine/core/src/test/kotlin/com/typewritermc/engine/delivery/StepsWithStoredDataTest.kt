package com.typewritermc.engine.delivery

import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.stored.probe
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.engine.values.StoredRows
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.fillingIn
import com.typewritermc.engine.values.testing.fixtureFormulas
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.engine.values.testing.variable
import com.typewritermc.events.EventContext
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.emit
import com.typewritermc.evidence.EvidenceLane
import com.typewritermc.evidence.EvidenceReasons
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.evidence.InspectionAccess
import com.typewritermc.evidence.InspectionAnswer
import com.typewritermc.evidence.InspectionRequest
import com.typewritermc.formula.Var
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.live.liveReader
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.EngineChangedAddress
import com.typewritermc.protocol.transport.generated.engineChanged
import com.typewritermc.protocol.transport.generated.storedCommit
import com.typewritermc.protocol.transport.generated.storedFollow
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import skirout.editor.v1.stored.CommitStoredResponse
import skirout.editor.v1.stored.FollowStoredRequest
import skirout.editor.v1.stored.FollowStoredResponse
import skirout.editor.v1.stored.StoredBatch
import skirout.editor.v1.stored.StoredDecision
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.stored.StoredRow
import skirout.editor.v1.stored.StoredSubmission
import skirout.editor.v1.stored.SubmittedCall
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import java.time.Instant
import java.util.UUID
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

/**
 * What a step finds stored on the server it goes on to, through a real nats-server. `first` gives five coins on engine-a,
 * and an entry on another server runs only when there are five, or only when there are none.
 */
val StepsWithStoredDataTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a step to another server leaves once the realm decided what its chain stored, and holds up nothing until then") {
        ConnectedServers.use { servers ->
            servers.says(KILLER, "hello")
            servers.eventually { ran("engine-a") == listOf("first", "own") }
            servers.says(VICTIM, "meanwhile")
            servers.eventually { ran("engine-b") == listOf("beside") }

            servers.realm.decides.complete(Unit)

            servers.eventually { ran("engine-b") == listOf("beside", "theirs") }
        }
    }

    test("a step goes on when the realm refused what its chain stored") {
        ConnectedServers.use { servers ->
            servers.realm.refuses = true
            servers.realm.decides.complete(Unit)

            servers.says(KILLER, "hello")

            servers.eventually { ran("engine-b") == listOf("poor") }
        }
    }

    test("a server that is behind asks nothing about a step before it has what the chain stored, and holds up nothing until then") {
        ConnectedServers.use { servers ->
            servers.realm.untold += "engine-b"
            servers.realm.decides.complete(Unit)
            servers.says(KILLER, "hello")
            servers.eventually { runs("engine-b", "theirs") }
            servers.says(VICTIM, "meanwhile")
            servers.eventually { ran("engine-b") == listOf("beside") }

            servers.realm.tells("engine-b")

            servers.eventually { ran("engine-b") == listOf("beside", "theirs") }
        }
    }

    test("a third server waits for what the first one stored, also when the one between them follows nothing") {
        ConnectedServers.use(onward = true) { servers ->
            servers.realm.untold += "engine-c"
            servers.realm.decides.complete(Unit)
            servers.says(KILLER, "hello")
            servers.eventually { runs("engine-c", "last") }

            servers.realm.tells("engine-c")

            servers.eventually { ran("engine-c") == listOf("last") }
        }
    }

    test("a step whose data does not come in time never runs, and the trace says so on the server that waited for it") {
        val late = EvidenceStep.Dropped to EvidenceReasons.DATA_BEHIND

        ConnectedServers.use(within = 1.seconds) { servers ->
            servers.says(KILLER, "hello")
            servers.eventually { nothingRuns() }
            servers.told(KILLER, about = VICTIM) shouldContain late
            servers.realm.decides.complete(Unit)
            servers.says(VICTIM, "meanwhile")

            servers.eventually { ran("engine-b").isNotEmpty() }
            servers.ran("engine-a") shouldBe listOf("first", "own")
            servers.ran("engine-b") shouldBe listOf("beside")
        }
        ConnectedServers.use(within = 1.seconds) { servers ->
            servers.realm.untold += "engine-b"
            servers.realm.decides.complete(Unit)
            // The step also travels in that second. One that spent it on the way never waited on engine-b, so another goes.
            servers.eventually {
                says(KILLER, "hello")
                eventually { nothingRuns() }
                late in told("engine-b")
            }
            servers.realm.tells("engine-b")
            servers.says(VICTIM, "meanwhile")

            servers.eventually { ran("engine-b").isNotEmpty() }
            servers.ran("engine-b") shouldBe listOf("beside")
        }
    }
}

private const val KILLER = "engine-a"
private const val VICTIM = "engine-b"
private val player = ProtagonistDefinition.id.use()
private val coins = variableValue(ResourceIdentity<Variable<Unit, Any>>(ResourceId("coins")), Unit).place

private object Permits : InspectionAccess {
    override suspend fun permits(request: InspectionRequest) = true
}

/** A server with the player it holds and the entries that ran on it. */
private class ConnectedServer(
    val engine: DeliveryEngine,
    val held: Session,
    val steps: StepsReached,
)

/** The servers of one [realm] by the id of their engine. Each holds one player, and reads the coins all the time. */
private class ConnectedServers private constructor(
    private val sessions: SessionHarness,
    val realm: HeldRealm,
    private val servers: Map<String, ConnectedServer>,
) {
    /** The player on [engine] says [message], which the server of the killer hears. */
    fun says(
        engine: String,
        message: String,
    ) = servers
        .getValue(KILLER)
        .engine.runtime
        .emit(Said(servers.getValue(engine).held.protagonist, message))

    fun ran(engine: String): List<String> =
        servers
            .getValue(engine)
            .steps.names
            .toList()

    /** Whether the chain of [step] is on [engine] now, also while it waits for something. */
    fun runs(
        engine: String,
        step: String,
    ) = servers
        .getValue(engine)
        .engine.work.items
        .any { it.name == "running chain $step" }

    fun nothingRuns() = servers.values.all { it.engine.work.count == 0 }

    /**
     * What [engine] tells in the trace of the player on [about]. A trace leaves out what happens while somebody reads it, so
     * a test asks only once [nothingRuns].
     */
    suspend fun told(
        engine: String,
        about: String = engine,
    ): List<Pair<EvidenceStep, String?>> {
        val lane = EvidenceLane.Player(servers.getValue(about).held.protagonist)
        val server = servers.getValue(engine)
        val answer = server.engine.evidence.read(server.held, lane)
        return answer
            .shouldBeInstanceOf<InspectionAnswer.Page>()
            .page.records
            .map { it.step to it.reason }
    }

    suspend fun eventually(holds: suspend ConnectedServers.() -> Boolean) = sessions.store.eventually { holds() }

    companion object {
        /**
         * Runs [test] with the killer on one server and the victim on another, which each step gets [within] to reach. When
         * the chain goes [onward], that server follows no stored data, and what asks for the coins runs on a third one.
         */
        suspend fun use(
            within: Duration = DeliveryEngine.TIMINGS.within,
            onward: Boolean = false,
            test: suspend (ConnectedServers) -> Unit,
        ) = SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val held = listOf(KILLER, VICTIM, "engine-c").take(if (onward) 3 else 2).associateWith { sessions.player() }
            val content = content(victim = held.getValue(VICTIM), last = held["engine-c"])
            val values = checkNotNull(content.values)
            val address = RealmRouteScope(SessionHarness.ORGANIZATION, sessions.realm)
            val realm = HeldRealm(address, sessions.messaging().communicator, values)
            realm.serve(sessions)
            val rows = StoredRows(StoredCodec(values.catalog, values.bindings).wire(coins))
            val servers =
                held.mapValues { (id, session) ->
                    val steps = StepsReached { it.complete() }
                    val stores = !onward || id != VICTIM
                    val engine =
                        DeliveryEngine.start(
                            sessions,
                            id,
                            parts = listOf(Event_startHandler(), steps.handler, Permits),
                            timings = DeliveryEngine.TIMINGS.copy(within = within),
                            stores = stores,
                        )
                    sessions.joined(engine.engine, session)
                    engine.runtime.publish(content)
                    if (stores) {
                        engine.runtime.graph.observe(rows)
                        sessions.store.eventually { runCatching { engine.runtime.graph.read(rows) }.isSuccess }
                    }
                    ConnectedServer(engine, session, steps)
                }
            val connected = ConnectedServers(sessions, realm, servers)
            // A trace is kept from the first time somebody reads it.
            for (engine in servers.keys) servers.keys.forEach { connected.told(engine, about = it) }
            test(connected)
        }

        /** What starts on `hello` goes from the killer to [victim], and on to [last] when there is one. */
        private fun content(
            victim: Session,
            last: Session?,
        ): EngineContent {
            val signature = FunctionTypeTemplate(context = emptyList(), parameters = emptyList(), result = player.toTemplate())
            val partners =
                listOfNotNull("partner" to victim, last?.let { "other" to it }).associate { (name, session) ->
                    name to listOf(liveReader(name, signature) { fromKotlin(session.protagonist, signature.result) })
                }

            fun on(message: String) = Var.Computed<Boolean, EventContext<Said>>(formula("event.message == \"$message\""))

            fun having(amount: Int) = Var.Computed<Boolean, InteractionContext>(formula("coins == $amount", "coins"))
            val asks = mapOf("protagonist" to player)
            val behind =
                if (last == null) {
                    listOf(
                        stepEntry("theirs", inputs = asks, condition = having(5)),
                        stepEntry("poor", inputs = asks, condition = having(0)),
                    )
                } else {
                    listOf(
                        stepEntry("theirs", inputs = asks, next = listOf("last")).fillingIn(0, player, "other()"),
                        stepEntry("last", inputs = asks, condition = having(5)),
                    )
                }
            val gives = Var.Computed<Changes, InteractionContext>(formula("coins += 5", "coins"))
            val first =
                if (last == null) {
                    stepEntry("first", next = listOf("theirs", "own", "poor"), changes = gives).fillingIn(2, player, "partner()")
                } else {
                    stepEntry("first", next = listOf("theirs", "own"), changes = gives)
                }
            return FormulaPublication(
                variable("coins", int, 0),
                saidEntry("start", on("hello"), next = listOf("first")),
                saidEntry("start other", on("meanwhile"), next = listOf("beside")),
                first.fillingIn(0, player, "partner()"),
                stepEntry("own"),
                stepEntry("beside"),
                *behind.toTypedArray(),
            ).content(EngineFormulas(fixtureFormulas.functions + partners, fixtureFormulas.typeNames))
        }
    }
}

/** A realm that decides nothing before a test lets it, and tells nothing to an engine that is [untold]. */
private class HeldRealm(
    private val address: RealmRouteScope,
    private val communicator: Communicator,
    private val published: PublishedValues,
) {
    val decides = CompletableDeferred<Unit>()
    val untold = mutableSetOf<String>()

    @Volatile
    var refuses = false

    private class Follower(
        val request: FollowStoredRequest,
    ) {
        val stream = UUID.randomUUID().toString()
        var sequence = 0L
    }

    private val codec = StoredCodec(published.catalog, published.bindings)
    private val lock = Mutex()
    private val rows = linkedMapOf<StoredPlace, DataValue>()
    private val decided = hashMapOf<String, Long>()
    private val followers = linkedMapOf<String, Follower>()
    private var changes = 0L

    suspend fun serve(sessions: SessionHarness) {
        val routes =
            communicatorRoutes {
                unary(address.storedFollow) { call ->
                    lock.withLock {
                        FollowStoredResponse.SnapshotWrapper(batch(Follower(call.request).also { followers[call.request.engine] = it }))
                    }
                }
                unary(address.storedCommit) { call ->
                    decides.await()
                    lock.withLock { decide(call.request) }
                    CommitStoredResponse.DecidedWrapper(
                        if (refuses) StoredDecision.RefusedWrapper("Not today") else StoredDecision.COMMITTED,
                    )
                }
            }
        communicator.createRouter(routes, sessions.store.scope).start()
    }

    suspend fun tells(engine: String) =
        lock.withLock {
            untold -= engine
            tell(engine)
        }

    /** A write that comes again after a lost answer was decided already. */
    private suspend fun decide(write: StoredSubmission) {
        if (write.sequence <= (decided[write.engine] ?: 0)) return
        if (!refuses) store(write)
        decided[write.engine] = write.sequence
        (followers.keys - untold).forEach { tell(it) }
    }

    private fun store(write: StoredSubmission) {
        val call = (write.call as SubmittedCall.SentWrapper).value
        val now = StoredView(rows.toMap(), emptyMap(), 0, ready = true)
        for ((place, row) in codec.probe(call, now, WriteRun(write.run, Instant.now()), published).changes) {
            rows[codec.wire(place)] = published.execution.encode(place.declaration as Declaration.Content, checkNotNull(row))
        }
        changes++
    }

    private suspend fun tell(engine: String) {
        val follower = followers.getValue(engine)
        follower.sequence++
        communicator.publish(address.engineChanged(engine), EngineChangedAddress(address, engine), batch(follower))
    }

    private fun batch(follower: Follower): StoredBatch {
        val wanted = follower.request
        return StoredBatch(
            stream = follower.stream,
            sequence = follower.sequence,
            engineEpoch = wanted.epoch,
            decidedThrough = decided[wanted.engine] ?: 0,
            changes =
                rows.filterKeys { it in wanted.demand }.map { (place, value) ->
                    StoredRow(place = place, value = value, pending = false)
                },
            lifetimes = emptyList(),
            outcomes = emptyList(),
            seen = changes,
        )
    }
}

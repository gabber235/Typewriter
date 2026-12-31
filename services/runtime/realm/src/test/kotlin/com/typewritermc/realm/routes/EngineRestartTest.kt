package com.typewritermc.realm.routes

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.elements.Entry
import com.typewritermc.engine.authoring.AuthoringConnection
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.PublishedChains
import com.typewritermc.engine.events.VariableEventEntry
import com.typewritermc.engine.runtime.AdmittedPublication
import com.typewritermc.engine.runtime.CompiledResourceGraph
import com.typewritermc.engine.runtime.ManagedRuntimeScope
import com.typewritermc.engine.session.PresenceChange
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.engine.stored.EngineStoredData
import com.typewritermc.engine.stored.testing.running
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.events.WhenServerOff
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.session.EngineOwners
import com.typewritermc.realm.storage.StoredCommit
import com.typewritermc.realm.storage.StoredSubmission
import com.typewritermc.realm.storage.address
import com.typewritermc.realm.storage.execute
import com.typewritermc.realm.storage.ownerKey
import com.typewritermc.realm.storage.storedDatabase
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.communicator.testing.BrokerClients
import com.typewritermc.services.libs.communicator.testing.NatsTestServer
import com.typewritermc.services.libs.communicator.testing.onBroker
import com.typewritermc.services.libs.filetransfer.blob.InMemoryBlobEndpoint
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.stored.BeginEngineRun
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.EndStarts
import com.typewritermc.stored.EngineRun
import com.typewritermc.stored.Local
import com.typewritermc.stored.Place
import com.typewritermc.stored.Refused
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.TakeStarts
import com.typewritermc.stored.WaitingStart
import com.typewritermc.stored.WaitingStarts
import com.typewritermc.stored.engineRun
import com.typewritermc.stored.waitingStarts
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.PublicationId
import java.nio.file.Files
import java.nio.file.Path
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

private const val SERVICE = "engine_host"

/** The engine that [engineDeployment] stages. */
private val server = Engine(EngineId("engine"))

val EngineRestartTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    val broker = testFixture { NatsTestServer.start() }

    test("before anything is published, a run takes over from the one that stopped while its own begin still waited") {
        val waiting = BeginEngineRun(server, "stopped", after = "previous")
        val reached = CompletableDeferred<Unit>()
        val answer = CompletableDeferred<Unit>()
        onBroker(broker().url) {
            unpublishedRealm(hold = { encode(waiting) }, reached, answer) { codec, connection, state, _ ->
                val first = Activation.start(this, connection, state, codec)
                first.begin("previous", after = null) shouldBe Committed
                // Its activation ends before the decision, so this has no result.
                first.scope.coroutineScope.launch { runCatching { first.stored.submit(waiting) } }
                withTimeout(15.seconds) { reached.await() }
                first.scope.close()

                val next = Activation.start(this, connection, state, codec)
                // The realm has not decided the begin of the stopped run, and it decides that one first.
                val found = next.currentRun()
                answer.complete(Unit)

                found shouldBe "stopped"
                next.begin("next", after = found) shouldBe Committed
                next.currentRun() shouldBe "next"
                next.scope.close()
            }
        }
    }

    test("links that started just before their server stopped never start again, also while the realm does not know they did") {
        val start = WaitingStart("moment", ResourceId("restock"), Instant.fromEpochSeconds(0))
        val over = EndStarts(listOf(start.id))
        val take = TakeStarts(listOf(start.id), server)
        val reached = CompletableDeferred<Unit>()
        val answer = CompletableDeferred<Unit>()
        onBroker(broker().url) {
            unpublishedRealm(
                hold = { encode(over) },
                reached,
                answer,
                waiting = WaitingStarts(listOf(start)),
            ) { codec, connection, state, empty ->
                val first = Activation.start(this, connection, state, codec)
                first.stored.publish(empty)
                withTimeout(15.seconds) {
                    first.stored.submit(take) shouldBe Committed
                    // This is on its disk, so from here on it starts the links.
                    first.stored.submit(over).shouldBeInstanceOf<Local>()
                    reached.await()
                }
                first.scope.close()

                val next = Activation.start(this, connection, state, codec)
                next.held(waitingStarts().place) shouldBe WaitingStarts.NONE
                val again = async { next.stored.submit(take) }
                answer.complete(Unit)

                withTimeout(15.seconds) { again.await() } shouldBe Refused("Another server has this")
                next.held(waitingStarts().place) shouldBe WaitingStarts.NONE
                next.scope.close()
            }
        }
    }

    test("a server that reloads while it takes a start keeps running, and starts the links once it is back") {
        val event = VariableEventEntry<Unit, Int>(Ref(ResourceId("page")), "restock", GraphPlacement(), Ref(ResourceId("stock")))
        val start = WaitingStart("moment", ResourceId("restock"), Instant.fromEpochSeconds(0))
        val reached = CompletableDeferred<Unit>()
        val answer = CompletableDeferred<Unit>()
        onBroker(broker().url) {
            unpublishedRealm(
                hold = { encode(TakeStarts(listOf(start.id), server)) },
                reached,
                answer,
                waiting = WaitingStarts(listOf(start)),
            ) { codec, connection, state, empty ->
                val deployment = CoroutineScope(coroutineContext + Job())
                val started = CompletableDeferred<Unit>()
                val stored = EngineStoredData(engineDeployment(connection, SERVICE, state), deployment, NobodyHeld, codec)
                stored.running(
                    ResourceIdentity<Entry>(start.event),
                    event.copy(whenOff = WhenServerOff.RunOnce),
                    deployment,
                ) { started.complete(Unit) }
                stored.publish(empty)

                val first = Activation.start(deployment, stored, codec)
                withTimeout(15.seconds) { reached.await() }
                first.scope.close()

                val again = Activation.start(deployment, stored, codec)
                answer.complete(Unit)
                withTimeout(15.seconds) { started.await() }
                again.scope.close()
                deployment.cancel()
            }
        }
    }

    test("a server that stops goes on storing until all its work ended, so no work of it fails on the stop") {
        val reached = CompletableDeferred<Unit>()
        val answer = CompletableDeferred<Unit>()
        onBroker(broker().url) {
            unpublishedRealm(hold = { encode(BeginEngineRun(server, "first", null)) }, reached, answer) { codec, connection, state, _ ->
                val deployment = CoroutineScope(coroutineContext + Job())
                val engine = Activation.start(deployment, connection, state, codec)
                val decision = CompletableDeferred<Decision>()
                // It ends after the stop reached everything else, which work that can be cancelled does only now and then.
                engine.scope.coroutineScope.launch {
                    withContext(NonCancellable) { decision.complete(engine.begin("first", after = null)) }
                }
                withTimeout(15.seconds) { reached.await() }

                val stopping = launch(start = CoroutineStart.UNDISPATCHED) { engine.scope.close() }
                answer.complete(Unit)
                withTimeout(15.seconds) { stopping.join() }

                deployment.isActive shouldBe true
                decision.await() shouldBe Committed
                deployment.cancel()
            }
        }
    }
}

/** A publication without content, which is enough for an engine to see what its own writes make of the stored data. */
private fun AuthoringCatalogLease.emptyPublication(): PublishedValues {
    val graph = CompiledResourceGraph.assemble(emptyList(), emptyList(), checked, nativeBindings)
    val publication = AdmittedPublication(PublicationId(value = "empty"), graph, checked, nativeBindings, emptyList())
    val chains = PublishedChains(graph, extensions.chains, checked, nativeBindings)
    return PublishedValues(publication, EngineFormulas(emptyMap(), emptyMap()), emptyList(), chains.available)
}

/** One activation of the engine over the state directory it shares with the ones before it. */
private class Activation(
    val stored: EngineStoredData,
    val scope: ManagedRuntimeScope,
    private val codec: StoredCodec,
) {
    suspend fun begin(
        run: String,
        after: String?,
    ) = withTimeout(15.seconds) { stored.submit(BeginEngineRun(server, run, after)) }

    suspend fun currentRun(): String? = (held(engineRun(server).place) as EngineRun?)?.run

    /** What is stored at [at], with what this engine still has to send. */
    suspend fun held(at: Place): Any? {
        val place = codec.wire(at)
        return withTimeout(15.seconds) { stored.rows(place) }[place]?.let(codec::record)
    }

    companion object {
        suspend fun start(
            parent: CoroutineScope,
            connection: AuthoringConnection,
            state: Path,
            codec: StoredCodec,
        ) = start(parent, EngineStoredData(engineDeployment(connection, SERVICE, state), parent, NobodyHeld, codec), codec)

        suspend fun start(
            parent: CoroutineScope,
            stored: EngineStoredData,
            codec: StoredCodec,
        ): Activation {
            val scope = ManagedRuntimeScope(parent, DeploymentFacts())
            with(scope) { stored.register() }
            return Activation(stored, scope, codec)
        }
    }
}

/**
 * Runs [use] beside a realm that admitted [server], published nothing and has [waiting]. It completes [reached] once the write [hold]
 * arrives, and decides that write only after [answer].
 */
private suspend fun BrokerClients.unpublishedRealm(
    hold: StoredCodec.() -> DataValue,
    reached: CompletableDeferred<Unit>,
    answer: CompletableDeferred<Unit>,
    waiting: WaitingStarts = WaitingStarts.NONE,
    use: suspend (StoredCodec, AuthoringConnection, Path, PublishedValues) -> Unit,
) {
    val telemetry = TelemetryTestHarness.create()
    val state = Files.createTempDirectory("engine-restart")
    val catalog = routeFixtureCatalog.activate("restart")
    try {
        suspend fun client(service: String) = Communicator(transport("_INBOX.$service."), telemetry.telemetry, ContextPropagators.noop())
        val codec = StoredCodec(catalog.lease.checked, catalog.lease.nativeBindings)
        val held = codec.hold()
        val address = RealmRouteScope("organization", "realm")
        val realm = client("realm_host")
        storedDatabase(publication = null) { store ->
            store.admitEngines(setOf(codec.encode(server).ownerKey()))
            val rows = store.view(null, emptyMap())
            rows.set(codec.wire(waitingStarts().place).address(), DataValue.serializer.toJson(codec.encode(waiting)))
            store.commit(StoredSubmission("seed", 1), rows.result()) shouldBe StoredCommit.Decided(Committed)
            val owners = EngineOwners({ mapOf(server.id.value to SERVICE) }) { codec.encode(it).ownerKey() }
            val routes =
                StoredRoutes(
                    store,
                    address,
                    realm,
                    this,
                    owners,
                    InMemoryBlobEndpoint(),
                    { read -> read(codec, null) },
                ) { call, run, reporter ->
                    if (call == held) {
                        reached.complete(Unit)
                        answer.await()
                    }
                    execute(codec, call, run, reporter = reporter)
                }
            val router = realm.createRouter(communicatorRoutes { routes.register(this) }, this)
            try {
                router.start() shouldBe RouterResult.Success
                use(codec, AuthoringConnection(address.organizationId, client(SERVICE)), state, catalog.lease.emptyPublication())
            } finally {
                // A failed test leaves no request waiting for its answer.
                answer.complete(Unit)
                router.stop()
                routes.close()
            }
        }
    } finally {
        catalog.lease.close()
        catalog.owner?.close()
        state.toFile().deleteRecursively()
        telemetry.close()
    }
}

/** An engine nobody plays on. */
private object NobodyHeld : Holding {
    override val engine = server
    override val claims: Map<Session, SessionClaim> = emptyMap()

    override fun observeClaims(changed: () -> Unit) = AutoCloseable {}

    override fun follow(protagonists: StateFlow<Set<Protagonist>>): Flow<PresenceChange> = emptyFlow()
}

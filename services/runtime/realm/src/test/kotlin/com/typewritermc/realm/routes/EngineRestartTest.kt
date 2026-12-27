package com.typewritermc.realm.routes

import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.engine.authoring.AuthoringConnection
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.runtime.ManagedRuntimeScope
import com.typewritermc.engine.session.PresenceChange
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.engine.stored.EngineStoredData
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.session.EngineOwners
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
import com.typewritermc.stored.EngineRun
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.engineRun
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import java.nio.file.Files
import java.nio.file.Path
import kotlin.time.Duration.Companion.seconds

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
            unpublishedRealm(hold = waiting, reached, answer) { codec, connection, state ->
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

    suspend fun currentRun(): String? {
        val place = codec.wire(engineRun(server).place)
        return withTimeout(15.seconds) { stored.rows(place) }[place]?.let { codec.record(it) as EngineRun }?.run
    }

    companion object {
        suspend fun start(
            parent: CoroutineScope,
            connection: AuthoringConnection,
            state: Path,
            codec: StoredCodec,
        ): Activation {
            val stored = EngineStoredData(engineDeployment(connection, SERVICE, state), NobodyHeld, codec)
            val scope = ManagedRuntimeScope(parent, DeploymentFacts())
            with(scope) { stored.register() }
            return Activation(stored, scope, codec)
        }
    }
}

/**
 * Runs [use] beside a realm that admitted [server] and published nothing. It completes [reached] once the write [hold]
 * arrives, and decides that write only after [answer].
 */
private suspend fun BrokerClients.unpublishedRealm(
    hold: BeginEngineRun,
    reached: CompletableDeferred<Unit>,
    answer: CompletableDeferred<Unit>,
    use: suspend (StoredCodec, AuthoringConnection, Path) -> Unit,
) {
    val telemetry = TelemetryTestHarness.create()
    val state = Files.createTempDirectory("engine-restart")
    val catalog = routeFixtureCatalog.activate("restart")
    try {
        suspend fun client(service: String) = Communicator(transport("_INBOX.$service."), telemetry.telemetry, ContextPropagators.noop())
        val codec = StoredCodec(catalog.lease.checked, catalog.lease.nativeBindings)
        val held = codec.encode(hold)
        val address = RealmRouteScope("organization", "realm")
        val realm = client("realm_host")
        storedDatabase(publication = null) { store ->
            store.admitEngines(setOf(codec.encode(server).ownerKey()))
            val owners = EngineOwners({ mapOf(server.id.value to SERVICE) }) { codec.encode(it).ownerKey() }
            val routes =
                StoredRoutes(store, address, realm, this, owners, InMemoryBlobEndpoint()) { call, run, reporter ->
                    if (call == held) {
                        reached.complete(Unit)
                        answer.await()
                    }
                    execute(codec, call, run, reporter = reporter)
                }
            val router = realm.createRouter(communicatorRoutes { routes.register(this) }, this)
            try {
                router.start() shouldBe RouterResult.Success
                use(codec, AuthoringConnection(address.organizationId, client(SERVICE)), state)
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

package com.typewritermc.engine.stored

import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.runtime.ManagedRuntimeScope
import com.typewritermc.engine.runtime.testing.RefusingSharedArtifacts
import com.typewritermc.engine.runtime.testing.connectedDeploymentContext
import com.typewritermc.engine.runtime.testing.wiredDeploymentContext
import com.typewritermc.engine.session.PresenceChange
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.TRANSPORT_LIMITS
import com.typewritermc.protocol.transport.generated.storedCommit
import com.typewritermc.protocol.transport.generated.storedFollow
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.services.libs.communicator.transfer.TransportLimits
import com.typewritermc.services.libs.communicator.transport.MessageTransport
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
import com.typewritermc.services.libs.filetransfer.blob.BlobMetadata
import com.typewritermc.services.libs.filetransfer.blob.InMemoryBlobEndpoint
import com.typewritermc.stored.BeginEngineRun
import com.typewritermc.stored.Committed
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.stored.CommitStoredResponse
import skirout.editor.v1.stored.FollowStoredRequest
import skirout.editor.v1.stored.FollowStoredResponse
import skirout.editor.v1.stored.StoredBatch
import skirout.editor.v1.stored.StoredDecision
import skirout.editor.v1.stored.StoredLifetime
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

private val server = Engine(EngineId("server"))

val EngineStoredDataTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("content published while the stored data starts is not replaced by what was there before") {
        val holding = SlowHolding()
        val scope = CoroutineScope(Dispatchers.Default + Job())
        val stored = EngineStoredData(wiredDeploymentContext(), scope, holding, DeliveryEngine.CODEC)
        val content = checkNotNull(FormulaPublication(saidEntry("start")).content().values)
        stored.attach(EngineGraph(server, emptyMap(), DemandGrace(1.seconds)))
        val activation = ManagedRuntimeScope(scope, DeploymentFacts())
        try {
            // The first look at the claims keeps the lock that the start needs once it knows there is no content yet.
            val starting =
                thread {
                    val once =
                        object : RuntimeScope by activation {
                            override fun own(cleanup: suspend () -> Unit) {
                                holding.asked.await()
                                activation.own(cleanup)
                            }
                        }
                    runBlocking { with(once) { stored.register() } }
                }
            starting.awaitBlockedOrEnded()
            val publishing = thread { stored.publish(content) }
            publishing.awaitBlockedOrEnded()
            holding.answers.countDown()
            starting.join()
            publishing.join()

            withTimeout(5.seconds) { stored.usedContent(scope) } shouldBe content
        } finally {
            holding.answers.countDown()
            activation.close()
            scope.cancel()
        }
    }

    test("a report the realm is still storing holds up no player") {
        SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val realm = SlowRealm()
            realm.serve(sessions)
            val id = "server"
            val service = DeliveryEngine.serviceOf(id)
            val messaging = MutableStateFlow<HostedMessagingSession?>(null)
            val context = connectedDeploymentContext(id, service, messaging).let { it.copy(host = KeepingHost(it.host)) }
            val work = context.host.work
            messaging.value =
                sessions.messaging(DeliveryEngine.inboxOf(service)).let {
                    it.copy(communicator = it.communicator.over { transport -> CountedRequests(transport, work) })
                }
            val scope = CoroutineScope(Dispatchers.Default + Job())
            val holding = SlowHolding().also { it.answers.countDown() }
            val stored = EngineStoredData(context, scope, holding, DeliveryEngine.CODEC)
            val activation = ManagedRuntimeScope(scope, DeploymentFacts())
            try {
                with(activation) { stored.register() }
                val large = BeginEngineRun(server, "x".repeat(TRANSPORT_LIMITS.requestMaxBytes.toInt()), after = null)
                val reporting = scope.async(WorkSubjects(emptySet())) { stored.submit(large) }
                withTimeout(10.seconds) { realm.asked.await() }

                work.awaitIdle(setOf(WorkSubject("minecraft", "player")), 1.seconds)
                reporting.isCompleted shouldBe false

                realm.stores.complete(Unit)
                withTimeout(10.seconds) { reporting.await() } shouldBe Committed
            } finally {
                realm.stores.complete(Unit)
                activation.close()
                scope.cancel()
            }
        }
    }
}

private suspend fun EngineStoredData.usedContent(scope: CoroutineScope): PublishedValues {
    val used = CompletableDeferred<PublishedValues>()
    val looking =
        scope.launch {
            confirmed {
                used.complete(it)
                emptySet()
            }.collect()
        }
    return try {
        used.await()
    } finally {
        looking.cancel()
    }
}

/** Waits until this thread waits for a lock somebody else has, or is done. */
private suspend fun Thread.awaitBlockedOrEnded() =
    withTimeout(10.seconds) { while (state != Thread.State.BLOCKED && isAlive) delay(1.milliseconds) }

/** An engine with nobody on it, that tells so only once [answers] is open. */
private class SlowHolding : Holding {
    val asked = CountDownLatch(1)
    val answers = CountDownLatch(1)
    override val engine = server
    override val claims: Map<Session, SessionClaim>
        get() {
            asked.countDown()
            check(answers.await(20, TimeUnit.SECONDS)) { "The test never let the claims go on." }
            return emptyMap()
        }

    override fun observeClaims(changed: () -> Unit) = AutoCloseable {}

    override fun follow(protagonists: StateFlow<Set<Protagonist>>): Flow<PresenceChange> = emptyFlow()
}

/** Counts each request as work until its answer, as a host does. */
private class CountedRequests(
    private val transport: MessageTransport,
    private val work: WorkSource,
) : MessageTransport by transport {
    override suspend fun request(
        message: OutboundMessage,
        timeout: Duration,
        limits: TransportLimits?,
    ) = work.begin("request", currentCoroutineContext()[WorkSubjects]?.subjects).let { item ->
        try {
            transport.request(message, timeout, limits)
        } finally {
            item.end()
        }
    }
}

/** This host, with a place for what is too large for one message. */
private class KeepingHost(
    host: HostedRuntimeHost,
) : HostedRuntimeHost by host {
    private val kept = InMemoryBlobEndpoint()
    override val sharedArtifacts =
        object : SharedArtifactAccess by RefusingSharedArtifacts {
            override suspend fun store(
                expected: BlobMetadata,
                content: ByteArray,
            ) = kept.store(expected, content)
        }
}

/** A realm that knows every owner, and commits a write once [stores] is complete. */
private class SlowRealm {
    val asked = CompletableDeferred<Unit>()
    val stores = CompletableDeferred<Unit>()

    @Volatile
    private var decided = 0L

    suspend fun serve(sessions: SessionHarness) {
        val address = RealmRouteScope(SessionHarness.ORGANIZATION, sessions.realm)
        val routes =
            communicatorRoutes {
                unary(address.storedFollow) { call -> FollowStoredResponse.SnapshotWrapper(everything(call.request)) }
                unary(address.storedCommit) { call ->
                    asked.complete(Unit)
                    stores.await()
                    decided = call.request.sequence
                    CommitStoredResponse.DecidedWrapper(StoredDecision.COMMITTED)
                }
            }
        sessions
            .messaging()
            .communicator
            .createRouter(routes, sessions.store.scope)
            .start()
    }

    private fun everything(wanted: FollowStoredRequest) =
        StoredBatch(
            stream = UUID.randomUUID().toString(),
            sequence = 0,
            engineEpoch = wanted.epoch,
            decidedThrough = decided,
            changes = emptyList(),
            lifetimes = wanted.owners.map { StoredLifetime(owner = it, token = "known") },
            outcomes = emptyList(),
            seen = 0,
        )
}

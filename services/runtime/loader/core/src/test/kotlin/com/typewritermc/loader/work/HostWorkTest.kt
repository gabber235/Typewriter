package com.typewritermc.loader.work

import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.loader.api.work.testing.minecraftSubject
import com.typewritermc.loader.api.work.testing.running
import com.typewritermc.loader.artifact.BACK_OFF_DELAYS
import com.typewritermc.loader.artifact.ReconnectingSharedArtifactAccess
import com.typewritermc.loader.artifact.testing.BLOB
import com.typewritermc.loader.artifact.testing.REALM
import com.typewritermc.loader.artifact.testing.answerMetadata
import com.typewritermc.loader.testing.hostedConnection
import com.typewritermc.services.libs.communicator.kv.KeyValueBucketDeclaration
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import com.typewritermc.services.libs.communicator.kv.KeyValueWrite
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.communicator.testing.NatsTestServer
import com.typewritermc.services.libs.communicator.testing.RequestKind
import com.typewritermc.services.libs.communicator.testing.ScriptedBuckets
import com.typewritermc.services.libs.communicator.testing.onBroker
import com.typewritermc.services.libs.communicator.transfer.TransferBusy
import com.typewritermc.services.libs.communicator.transport.TransportError
import com.typewritermc.services.libs.filetransfer.blob.BlobResult
import com.typewritermc.services.libs.http.core.HttpError
import com.typewritermc.services.libs.http.core.HttpHeaders
import com.typewritermc.services.libs.http.core.HttpMethod
import com.typewritermc.services.libs.http.core.HttpOperation
import com.typewritermc.services.libs.http.core.HttpRequest
import com.typewritermc.services.libs.http.core.HttpResponse
import com.typewritermc.services.libs.http.core.HttpResult
import com.typewritermc.services.libs.http.core.HttpTransport
import com.typewritermc.services.libs.telemetry.ErrorSlug
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.net.URI
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds

/**
 * What a runtime does through its host's messaging and shared artifacts counts as in flight work of the host: the loader
 * hands out its messaging only as sessions counted in the work they are taken for.
 */
val HostWorkTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test(
        "each key value operation through a session of the loader's connection counts for the subjects of its coroutine until it returns",
    ) {
        NatsTestServer.startWithJetStream().use { server ->
            onBroker(server.url) {
                val work = InFlightWork()
                val scripted = ScriptedBuckets(buckets())
                val session = hostedConnection(FakeMessageTransport(), scripted).session(work.of(WorkRuntime("engine")))
                val player = minecraftSubject("8d6c")
                session.buckets.ensure(KeyValueBucketDeclaration("sessions", 1.seconds))
                val held = scripted.holdNext(RequestKind.WRITE)

                coroutineScope {
                    val written =
                        async {
                            withContext(WorkSubjects(setOf(player))) {
                                val bucket =
                                    session.buckets
                                        .open("sessions")
                                        .shouldBeInstanceOf<KeyValueOpen.Opened>()
                                        .bucket
                                bucket.create("minecraft.8d6c.8d6c", byteArrayOf(1), 60.seconds)
                            }
                        }
                    held.reached.await()
                    work.running shouldBe setOf("kv create sessions minecraft.8d6c.8d6c" to setOf(player))
                    held.land()
                    written.await().shouldBeInstanceOf<KeyValueWrite.Written>()
                }
                work.count shouldBe 0
            }
        }
    }

    test("a key value operation that fails, or a write that conflicts, stops counting, so a drain never waits on it") {
        NatsTestServer.startWithJetStream().use { server ->
            onBroker(server.url) {
                val work = InFlightWork()
                val reachable = hostedConnection(FakeMessageTransport(), buckets()).session(work.of(WorkRuntime("engine")))
                val unreachable = hostedConnection(FakeMessageTransport()).session(work.of(WorkRuntime("engine")))

                val bucket = (reachable.buckets.ensure(KeyValueBucketDeclaration("sessions", 1.seconds)) as KeyValueOpen.Opened).bucket
                bucket.create("taken", byteArrayOf(1), 60.seconds)
                bucket.create("taken", byteArrayOf(2), 60.seconds) shouldBe KeyValueWrite.Conflict
                unreachable.buckets.open("sessions").shouldBeInstanceOf<KeyValueOpen.Failed>()

                work.count shouldBe 0
            }
        }
    }

    test("a request through a session of the loader's connection counts until its reply is back, and stops when it fails") {
        val work = InFlightWork()
        val transport = FakeMessageTransport()
        val access =
            ReconnectingSharedArtifactAccess(REALM, MutableStateFlow(hostedConnection(transport).session(work.of(WorkRuntime("engine")))))
        var whileAsked = setOf<Pair<String, Set<WorkSubject>?>>()
        transport.answerMetadata { whileAsked = work.running }

        access.metadata(BLOB.digest) shouldBe BlobResult.Success(BLOB)
        transport.failNextRequest(TransportError.Timeout())
        shouldThrow<IllegalStateException> { access.metadata(BLOB.digest) }

        whileAsked.map { (name, subjects) -> name.substringBefore(' ') to subjects } shouldBe listOf("request" to null)
        work.count shouldBe 0
    }

    test("a registrar HTTP request counts from its start until its response arrives, and stops when the exchange fails") {
        val work = InFlightWork()
        val response = CompletableDeferred<HttpResult>()
        val request =
            HttpRequest(
                HttpOperation("registrar.identity", ErrorSlug.of("registrar-http-failed")),
                HttpMethod.POST,
                URI("https://api.example.test/service/identity/issue"),
            )

        coroutineScope {
            val exchange = async(start = CoroutineStart.UNDISPATCHED) { HttpTransport { response.await() }.counted(work).execute(request) }
            work.running shouldBe setOf("http POST registrar.identity" to null)
            response.complete(HttpResult.Success(HttpResponse(200, HttpHeaders.Empty, byteArrayOf())))
            exchange.await()
        }
        HttpTransport { HttpResult.Failure(HttpError.Timeout) }.counted(work).execute(request)

        work.count shouldBe 0
    }

    test(
        "a shared artifact read over the loader's connection whose busy try then succeeds is one item through the pause",
    ) {
        runTest {
            val work = InFlightWork()
            val transport = FakeMessageTransport()
            transport.failNextRequest(TransportError.Failure(TransferBusy()))
            transport.answerMetadata()
            val shared = HostedConnection.sharedArtifacts(MutableStateFlow(hostedConnection(transport)), REALM, work)

            val read = async { shared.metadata(BLOB.digest) }
            runCurrent()
            transport.requests.size shouldBe 1
            work.running shouldBe setOf("blob metadata ${BLOB.digest.value}" to null)

            read.await() shouldBe BlobResult.Success(BLOB)
            work.count shouldBe 0
        }
    }

    test("a shared artifact read that retries across a connection replacement is one item of the work that made it") {
        runTest {
            val work = InFlightWork()
            val lost = FakeMessageTransport()
            lost.failNextRequest(TransportError.Unavailable())
            val connections = MutableStateFlow<HostedConnection?>(hostedConnection(lost, id = 1))
            val shared = HostedConnection.sharedArtifacts(connections, REALM, work)

            val read = async { withTimeout(1.minutes) { shared.metadata(BLOB.digest) } }
            runCurrent()
            work.running shouldBe setOf("blob metadata ${BLOB.digest.value}" to null)
            val replacement = FakeMessageTransport()
            replacement.answerMetadata()
            connections.value = hostedConnection(replacement, id = 2)

            read.await() shouldBe BlobResult.Success(BLOB)
            replacement.requests.size shouldBe 1
            work.count shouldBe 0
        }
    }

    test("a shared artifact read over the loader's connection that gives up stops counting its one item") {
        runTest {
            val work = InFlightWork()
            val transport = FakeMessageTransport()
            repeat(BACK_OFF_DELAYS.size + 1) { transport.failNextRequest(TransportError.Failure(TransferBusy())) }
            val shared = HostedConnection.sharedArtifacts(MutableStateFlow(hostedConnection(transport)), REALM, work)

            val read = async { runCatching { shared.fetch(BLOB.digest) } }
            runCurrent()
            work.running shouldBe setOf("blob fetch ${BLOB.digest.value}" to null)

            read.await().exceptionOrNull().shouldBeInstanceOf<IllegalStateException>()
            work.count shouldBe 0
        }
    }
}

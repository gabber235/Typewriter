package com.typewritermc.loader.work

import com.typewritermc.loader.api.work.DeliversStimulus
import com.typewritermc.loader.api.work.WorkKind
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.loader.api.work.testing.RecordedWork
import com.typewritermc.loader.api.work.testing.WorkEvent
import com.typewritermc.loader.api.work.testing.minecraftSubject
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
import io.kotest.matchers.collections.shouldContainExactly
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
                val recorded = RecordedWork()
                val session = hostedConnection(FakeMessageTransport(), buckets()).session(recorded.runtime)
                val player = minecraftSubject("8d6c")

                val written =
                    withContext(WorkSubjects(setOf(player))) {
                        val opened = session.buckets.ensure(KeyValueBucketDeclaration("sessions", 1.seconds))
                        val bucket = opened.shouldBeInstanceOf<KeyValueOpen.Opened>().bucket
                        bucket.create("minecraft.8d6c.8d6c", byteArrayOf(1), 60.seconds)
                    }

                written.shouldBeInstanceOf<KeyValueWrite.Written>()
                recorded.events shouldContainExactly
                    listOf(
                        WorkEvent.Began("kv ensure sessions", setOf(player)),
                        WorkEvent.Ended("kv ensure sessions"),
                        WorkEvent.Began("kv create sessions minecraft.8d6c.8d6c", setOf(player)),
                        WorkEvent.Ended("kv create sessions minecraft.8d6c.8d6c"),
                    )
                recorded.work.count shouldBe 0
            }
        }
    }

    test("a key value operation that fails ends its item with the cause, and a lost checked write ends it plainly") {
        NatsTestServer.startWithJetStream().use { server ->
            onBroker(server.url) {
                val recorded = RecordedWork()
                val reachable = hostedConnection(FakeMessageTransport(), buckets()).session(recorded.runtime)
                val unreachable = hostedConnection(FakeMessageTransport()).session(recorded.runtime)

                val bucket = (reachable.buckets.ensure(KeyValueBucketDeclaration("sessions", 1.seconds)) as KeyValueOpen.Opened).bucket
                bucket.create("taken", byteArrayOf(1), 60.seconds)
                bucket.create("taken", byteArrayOf(2), 60.seconds) shouldBe KeyValueWrite.Conflict
                unreachable.buckets.open("sessions").shouldBeInstanceOf<KeyValueOpen.Failed>()

                recorded.eventsOf("kv create").last() shouldBe WorkEvent.Ended("kv create sessions taken")
                recorded.eventsOf("kv open").last() shouldBe
                    WorkEvent.Failed("kv open sessions", "This test messaging reaches no bucket: sessions")
            }
        }
    }

    test("a request through a session of the loader's connection counts until its reply is back, and fails its item when it fails") {
        val recorded = RecordedWork()
        val transport = FakeMessageTransport()
        val access = ReconnectingSharedArtifactAccess(REALM, MutableStateFlow(hostedConnection(transport).session(recorded.runtime)))
        transport.answerMetadata()

        access.metadata(BLOB.digest) shouldBe BlobResult.Success(BLOB)
        transport.failNextRequest(TransportError.Timeout())
        shouldThrow<IllegalStateException> { access.metadata(BLOB.digest) }

        val requests = recorded.eventsOf("request")
        requests.map { it::class } shouldContainExactly
            listOf(WorkEvent.Began::class, WorkEvent.Ended::class, WorkEvent.Began::class, WorkEvent.Failed::class)
        (requests.first() as WorkEvent.Began).subjects shouldBe null
        recorded.work.count shouldBe 0
    }

    test("an outbound operation of a coroutine that delivers a stimulus counts as that stimulus") {
        val recorded = RecordedWork()
        val transport = FakeMessageTransport()
        val access = ReconnectingSharedArtifactAccess(REALM, MutableStateFlow(hostedConnection(transport).session(recorded.runtime)))
        transport.answerMetadata()

        withContext(DeliversStimulus) { access.metadata(BLOB.digest) } shouldBe BlobResult.Success(BLOB)

        recorded.eventsOf("request").filterIsInstance<WorkEvent.Began>().map { it.kind } shouldContainExactly listOf(WorkKind.Stimulus)
        recorded.work.count shouldBe 0
    }

    test("a registrar HTTP request counts from its start until its response arrives, and fails its item when the exchange fails") {
        val recorded = RecordedWork()
        val response = CompletableDeferred<HttpResult>()
        val request =
            HttpRequest(
                HttpOperation("registrar.identity", ErrorSlug.of("registrar-http-failed")),
                HttpMethod.POST,
                URI("https://api.example.test/service/identity/issue"),
            )

        coroutineScope {
            val exchange =
                async(start = CoroutineStart.UNDISPATCHED) { HttpTransport { response.await() }.counted(recorded.work).execute(request) }
            recorded.work.count shouldBe 1
            response.complete(HttpResult.Success(HttpResponse(200, HttpHeaders.Empty, byteArrayOf())))
            exchange.await()
        }
        HttpTransport { HttpResult.Failure(HttpError.Timeout) }.counted(recorded.work).execute(request)

        recorded.eventsOf("http").map { it::class } shouldContainExactly
            listOf(WorkEvent.Began::class, WorkEvent.Ended::class, WorkEvent.Began::class, WorkEvent.Failed::class)
        recorded.work.count shouldBe 0
    }

    test(
        "a shared artifact read over the loader's connection whose busy try then succeeds fails nothing and holds the tick through the pause",
    ) {
        runTest {
            val recorded = RecordedWork()
            val transport = FakeMessageTransport()
            transport.failNextRequest(TransportError.Failure(TransferBusy()))
            transport.answerMetadata()
            val shared = HostedConnection.sharedArtifacts(MutableStateFlow(hostedConnection(transport)), REALM, recorded.runtime)

            val read = async { shared.metadata(BLOB.digest) }
            runCurrent()
            transport.requests.size shouldBe 1
            recorded.work.count shouldBe 1

            read.await() shouldBe BlobResult.Success(BLOB)
            recorded.events shouldContainExactly
                listOf(WorkEvent.Began("blob metadata ${BLOB.digest.value}", null), WorkEvent.Ended("blob metadata ${BLOB.digest.value}"))
            recorded.work.count shouldBe 0
        }
    }

    test("a shared artifact read that retries across a connection replacement is one item of the work that made it") {
        runTest {
            val recorded = RecordedWork()
            val lost = FakeMessageTransport()
            lost.failNextRequest(TransportError.Unavailable())
            val connections = MutableStateFlow<HostedConnection?>(hostedConnection(lost, id = 1))
            val shared = HostedConnection.sharedArtifacts(connections, REALM, recorded.runtime)

            val read = async { withTimeout(1.minutes) { shared.metadata(BLOB.digest) } }
            runCurrent()
            recorded.work.count shouldBe 1
            val replacement = FakeMessageTransport()
            replacement.answerMetadata()
            connections.value = hostedConnection(replacement, id = 2)

            read.await() shouldBe BlobResult.Success(BLOB)
            recorded.events shouldContainExactly
                listOf(WorkEvent.Began("blob metadata ${BLOB.digest.value}", null), WorkEvent.Ended("blob metadata ${BLOB.digest.value}"))
            replacement.requests.size shouldBe 1
        }
    }

    test("a shared artifact read over the loader's connection that gives up fails its one item with the cause") {
        runTest {
            val recorded = RecordedWork()
            val transport = FakeMessageTransport()
            repeat(BACK_OFF_DELAYS.size + 1) { transport.failNextRequest(TransportError.Failure(TransferBusy())) }
            val shared = HostedConnection.sharedArtifacts(MutableStateFlow(hostedConnection(transport)), REALM, recorded.runtime)

            shouldThrow<IllegalStateException> { shared.fetch(BLOB.digest) }

            recorded.events.map { it::class } shouldContainExactly listOf(WorkEvent.Began::class, WorkEvent.Failed::class)
            recorded.work.count shouldBe 0
        }
    }
}

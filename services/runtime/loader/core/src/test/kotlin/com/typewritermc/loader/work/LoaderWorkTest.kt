package com.typewritermc.loader.work

import com.typewritermc.loader.HostServiceIo
import com.typewritermc.loader.REGISTRAR
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.loader.api.work.testing.RecordedWork
import com.typewritermc.loader.api.work.testing.WorkEvent
import com.typewritermc.loader.api.work.testing.minecraftSubject
import com.typewritermc.loader.artifact.FileDigestBlobStore
import com.typewritermc.loader.artifact.testing.BLOB
import com.typewritermc.loader.rollout.testing.Backend
import com.typewritermc.loader.serviceScope
import com.typewritermc.loader.testing.ClosableHttpTransport
import com.typewritermc.loader.testing.IDENTITY_REQUEST
import com.typewritermc.loader.testing.withIdleHost
import com.typewritermc.services.libs.communicator.address.MessageAddress
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
import com.typewritermc.services.libs.filetransfer.blob.BlobResult
import com.typewritermc.services.libs.http.core.HttpError
import com.typewritermc.services.libs.http.core.HttpResult
import com.typewritermc.services.libs.http.core.HttpTransport
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import java.nio.file.Files
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** What the loader does for itself counts as its host's own work, as what a runtime does counts as that runtime's. */
val LoaderWorkTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a task the host runs for itself counts as its own work, in no runtime, from its dispatch until it ran") {
        val recorded = RecordedWork()
        val scope = HostWork(recorded.work, 1.seconds).scope(CoroutineScope(Dispatchers.Default), "host")
        var runtimeWhileRunning: WorkRuntime? = WorkRuntime("not read")

        scope
            .launch(CoroutineName("inbox")) {
                runtimeWhileRunning =
                    recorded.work.items
                        .single()
                        .runtime
            }.join()
        while (recorded.work.count > 0) delay(1.milliseconds)
        scope.cancel()

        runtimeWhileRunning shouldBe null
        recorded.events shouldContainExactly listOf(WorkEvent.Began("loader task inbox", null), WorkEvent.Ended("loader task inbox"))
    }

    test("a host task with no name of its own is named after its scope, so a hung report says which part of the host ran it") {
        val recorded = RecordedWork()
        val scope = HostWork(recorded.work, 1.seconds).scope(CoroutineScope(Dispatchers.Default), "registrar")

        scope.launch {}.join()
        while (recorded.work.count > 0) delay(1.milliseconds)
        scope.cancel()

        recorded.events shouldContainExactly
            listOf(WorkEvent.Began("loader task registrar", null), WorkEvent.Ended("loader task registrar"))
    }

    test("a file the host's blob store reads counts as the host's own work until it was read") {
        val recorded = RecordedWork()
        val root = Files.createTempDirectory("typewriter-loader-work")
        try {
            val blobs = FileDigestBlobStore(root, io = HostWork(recorded.work, 1.seconds).io)

            blobs.fetch(BLOB.digest) shouldBe BlobResult.NotFound

            recorded.events shouldContainExactly listOf(WorkEvent.Began("loader io", null), WorkEvent.Ended("loader io"))
        } finally {
            root.toFile().deleteRecursively()
        }
    }

    test("the host's registration and the request opening its assignment watch count as its own work until their replies are back") {
        runTest {
            Backend().use { backend ->
                val recorded = RecordedWork()

                backend.source(ready = true, work = recorded.work).assignments().first()

                val requests = recorded.eventsOf("request")
                requests.filterIsInstance<WorkEvent.Began>().map { it.subjects } shouldBe listOf(null, null)
                requests.filterIsInstance<WorkEvent.Ended>().size shouldBe 2
            }
        }
    }

    test("a started host runs each of its background jobs as its own work, named after the job") {
        runTest {
            val recorded = RecordedWork()
            withIdleHost(recorded.work, 1.seconds, OpenTelemetry.noop()) { host ->
                runCurrent()
                recorded.eventsOf("loader task").map { it.name }.toSet() shouldContainAll
                    setOf("loader task inbox", "loader task session", "loader task assignments", "loader task reconciliation")
                host.stop()
            }
        }
    }

    test("everything the host's service does outside its process counts as the host's own work: HTTP, its messages and its files") {
        val recorded = RecordedWork()

        HostServiceIo(HostWork(recorded.work, 1.seconds), ClosableHttpTransport()).use { host ->
            host.service.http.execute(IDENTITY_REQUEST)
            host.service.messaging(FakeMessageTransport()).publish(OutboundMessage(MessageAddress.of("registrar.binding"), byteArrayOf()))
            withContext(host.service.files) {}
        }

        recorded.events.filterIsInstance<WorkEvent.Began>().map { it.name.substringBefore(' ') } shouldContainExactly
            listOf("http", "publish", "loader")
        recorded.events.filterIsInstance<WorkEvent.Ended>().size shouldBe 3
        recorded.runtimes shouldContainExactly listOf(null, null, null)
    }

    test("closing the host's service io closes its HTTP transport") {
        val http = ClosableHttpTransport()

        HostServiceIo(HostWork(InFlightWork(), 1.seconds), http).close()

        http.closed shouldBe true
    }

    test(
        "the host's service counts its HTTP and its own messages for its own subject, whatever coroutine runs them, so no player waits on them",
    ) {
        val recorded = RecordedWork()
        val player = WorkSubjects(setOf(minecraftSubject("8d6c")))

        HostServiceIo(HostWork(recorded.work, 1.seconds), ClosableHttpTransport()).use { host ->
            // As the NATS client runs an authentication's HTTP on a coroutine of its own, outside the registrar's scope.
            CoroutineScope(Dispatchers.Default).async { host.service.http.execute(IDENTITY_REQUEST) }.await()
            withContext(player) {
                host.service.http.execute(IDENTITY_REQUEST)
                host.service
                    .messaging(
                        FakeMessageTransport(),
                    ).publish(OutboundMessage(MessageAddress.of("registrar.binding"), byteArrayOf()))
            }
        }

        recorded.events.filterIsInstance<WorkEvent.Began>().map { it.subjects } shouldContainExactly
            List(3) { setOf(REGISTRAR) }
    }

    test("a slow or failed exchange of the host's service fails no player's work, and a drain still waits for it") {
        runTest {
            val recorded = RecordedWork()
            val work = HostWork(recorded.work, 10.seconds)
            val response = CompletableDeferred<HttpResult>()
            val host = HostServiceIo(work, HttpTransport { response.await() })

            val exchange = async { host.service.http.execute(IDENTITY_REQUEST) }
            val drained = async { work.drain("shutdown", null) }
            advanceTimeBy(5.seconds)
            runCurrent()
            drained.isCompleted shouldBe false
            response.complete(HttpResult.Failure(HttpError.Timeout))
            exchange.await()

            drained.await().shouldBeEmpty()
            recorded.events shouldContainExactly
                listOf(
                    WorkEvent.Began("http POST registrar.identity", setOf(REGISTRAR)),
                    WorkEvent.Failed("http POST registrar.identity", "HTTP registrar.identity failed: Timeout"),
                )
        }
    }

    test("every task the host's service runs counts as the host's own work for the service's own subject") {
        val recorded = RecordedWork()
        val scope = HostWork(recorded.work, 1.seconds).serviceScope(CoroutineScope(Dispatchers.Default))

        scope.launch {}.join()
        while (recorded.work.count > 0) delay(1.milliseconds)
        scope.cancel()

        recorded.events shouldContainExactly
            listOf(WorkEvent.Began("loader task registrar", setOf(REGISTRAR)), WorkEvent.Ended("loader task registrar"))
    }
}

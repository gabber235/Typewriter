package com.typewritermc.loader.work

import com.typewritermc.loader.HostServiceIo
import com.typewritermc.loader.REGISTRAR
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.loader.api.work.testing.minecraftSubject
import com.typewritermc.loader.api.work.testing.running
import com.typewritermc.loader.rollout.testing.Backend
import com.typewritermc.loader.serviceScope
import com.typewritermc.loader.testing.ClosableHttpTransport
import com.typewritermc.loader.testing.IDENTITY_REQUEST
import com.typewritermc.loader.testing.withIdleHost
import com.typewritermc.services.libs.communicator.address.MessageAddress
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.communicator.transport.MessageTransport
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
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
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** What the loader does for itself counts as its host's own work, as what a runtime does counts as that runtime's. */
val LoaderWorkTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a task the host runs for itself counts as its own work, in no runtime, from its dispatch until it ran") {
        val work = InFlightWork()
        val scope = HostWork(work, 1.seconds).scope(CoroutineScope(Dispatchers.Default), "host")
        var whileRunning = listOf<Pair<String, WorkRuntime?>>()

        scope.launch(CoroutineName("inbox")) { whileRunning = work.items.map { it.name to it.runtime } }.join()
        while (work.count > 0) delay(1.milliseconds)
        scope.cancel()

        whileRunning shouldBe listOf("loader task inbox" to null)
    }

    test("a host task with no name of its own is named after its scope, so a hung report says which part of the host ran it") {
        val work = InFlightWork()
        val scope = HostWork(work, 1.seconds).scope(CoroutineScope(Dispatchers.Default), "registrar")
        var whileRunning = setOf<Pair<String, Set<WorkSubject>?>>()

        scope.launch { whileRunning = work.running }.join()
        scope.cancel()

        whileRunning shouldBe setOf("loader task registrar" to null)
    }

    test("a task on the host's io counts as its own work until it ran") {
        val work = InFlightWork()

        val whileRunning = withContext(HostWork(work, 1.seconds).io) { work.running }
        while (work.count > 0) delay(1.milliseconds)

        whileRunning shouldBe setOf("loader io" to null)
    }

    test("the host's registration and the request opening its assignment watch count as its own work until their replies are back") {
        runTest {
            Backend().use { backend ->
                val work = InFlightWork()

                backend.source(ready = true, work = work).assignments().first()

                backend.inFlightAtRequests.map { running -> running.filter { it.first.startsWith("request ") }.map { it.second } } shouldBe
                    listOf(listOf(null), listOf(null))
                work.running.filter { it.first.startsWith("request ") }.shouldBeEmpty()
            }
        }
    }

    test("a started host runs each of its background jobs as its own work, named after the job") {
        runTest {
            val work = InFlightWork()
            withIdleHost(work, 1.seconds, OpenTelemetry.noop()) { host ->
                work.running.map { it.first }.toSet() shouldContainAll
                    setOf("loader task inbox", "loader task session", "loader task assignments", "loader task reconciliation")
                host.stop()
            }
        }
    }

    test("closing the host's service io closes its HTTP transport") {
        val http = ClosableHttpTransport()

        HostServiceIo(HostWork(InFlightWork(), 1.seconds), http).close()

        http.closed shouldBe true
    }

    test(
        "everything the host's service does outside its process, its HTTP, its own messages and its files, counts as the host's own work " +
            "for the service's own subject, whatever coroutine runs it, so no player waits on it",
    ) {
        val work = InFlightWork()
        val player = WorkSubjects(setOf(minecraftSubject("8d6c")))
        val seen = mutableListOf<Set<Pair<String, Set<WorkSubject>?>>>()
        val transport = FakeMessageTransport()
        val messages =
            object : MessageTransport by transport {
                override suspend fun publish(message: OutboundMessage) = transport.publish(message).also { seen += work.running }
            }

        HostServiceIo(
            HostWork(work, 1.seconds),
            HttpTransport {
                seen += work.running
                HttpResult.Failure(HttpError.Timeout)
            },
        ).use { host ->
            // As the NATS client runs an authentication's HTTP on a coroutine of its own, outside the registrar's scope.
            CoroutineScope(Dispatchers.Default).async { host.service.http.execute(IDENTITY_REQUEST) }.await()
            withContext(player) {
                host.service.http.execute(IDENTITY_REQUEST)
                host.service.messaging(messages).publish(OutboundMessage(MessageAddress.of("registrar.binding"), byteArrayOf()))
                withContext(host.service.files) { seen += work.running }
            }
        }
        while (work.count > 0) delay(1.milliseconds)

        seen.map { running -> running.map { (name, subjects) -> name.substringBefore(' ') to subjects } } shouldContainExactly
            listOf(
                listOf("http" to setOf(REGISTRAR)),
                listOf("http" to setOf(REGISTRAR)),
                listOf("publish" to setOf(REGISTRAR)),
                listOf("loader" to setOf(REGISTRAR)),
            )
    }

    test("a slow or failed exchange of the host's service holds no player's work, and a drain still waits for it") {
        runTest {
            val work = InFlightWork()
            val hostWork = HostWork(work, 10.seconds)
            val response = CompletableDeferred<HttpResult>()
            val host = HostServiceIo(hostWork, HttpTransport { response.await() })

            val exchange = async { host.service.http.execute(IDENTITY_REQUEST) }
            val drained = async { hostWork.drain("shutdown", null) }
            advanceTimeBy(5.seconds)
            runCurrent()
            drained.isCompleted shouldBe false
            work.running shouldBe setOf("http POST registrar.identity" to setOf(REGISTRAR))
            response.complete(HttpResult.Failure(HttpError.Timeout))
            exchange.await()

            drained.await().shouldBeEmpty()
            work.count shouldBe 0
        }
    }

    test("every task the host's service runs counts as the host's own work for the service's own subject") {
        val work = InFlightWork()
        val scope = HostWork(work, 1.seconds).serviceScope(CoroutineScope(Dispatchers.Default))
        var whileRunning = setOf<Pair<String, Set<WorkSubject>?>>()

        scope.launch { whileRunning = work.running }.join()
        scope.cancel()

        whileRunning shouldBe setOf("loader task registrar" to setOf(REGISTRAR))
    }
}

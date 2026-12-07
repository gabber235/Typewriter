@file:OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)

package com.typewritermc.engine.runtime

import com.typewritermc.engine.runtime.EngineContentDeliveryHealth
import com.typewritermc.engine.runtime.testing.absentContentReply
import com.typewritermc.engine.runtime.testing.compiledChangedNotice
import com.typewritermc.engine.runtime.testing.delivery
import com.typewritermc.engine.runtime.testing.deliveryHost
import com.typewritermc.engine.runtime.testing.emptyContentReply
import com.typewritermc.engine.runtime.testing.queryDeadline
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkKind
import com.typewritermc.loader.api.work.testing.RecordedWork
import com.typewritermc.loader.api.work.testing.WorkEvent
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.communicator.transport.TransportError
import com.typewritermc.services.libs.communicator.transport.TransportResult
import com.typewritermc.services.libs.telemetry.serviceTelemetry
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.shouldBe
import io.opentelemetry.api.OpenTelemetry
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.CountDownLatch
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

val CompiledContentDeliveryTest by testSuite {
    val subscriptionCloseTime = 500.milliseconds

    test("a query that misses its deadline is retried in the same session and the answer keeps delivery watching") {
        runTest {
            TelemetryTestHarness.create().use { telemetry ->
                val transport = FakeMessageTransport()
                transport.respondWith { _, timeout ->
                    delay(timeout)
                    TransportResult.Failure(TransportError.Timeout())
                }
                transport.respondWith { request, _ -> absentContentReply(request) }
                val session =
                    HostedMessagingSession(
                        1,
                        "organization",
                        Communicator(transport, telemetry.telemetry, ContextPropagators.noop()),
                        com.typewritermc.services.libs.communicator.testing.UnreachableKeyValueBuckets,
                    )
                val host = deliveryHost(session, telemetry)
                val delivery = MessagingEngineContentDelivery(host, REALM, backgroundScope)
                delivery.start { error("No content was returned") }
                runCurrent()

                advanceTimeBy(queryDeadline)
                runCurrent()
                (delivery.health.value is EngineContentDeliveryHealth.Failed) shouldBe true

                advanceTimeBy(CONTENT_DELIVERY_RETRY_DELAY)
                runCurrent()
                // The answered retry waits for a change hint; an unanswered one would fail again after its deadline.
                advanceTimeBy(queryDeadline)
                runCurrent()
                delivery.health.value shouldBe EngineContentDeliveryHealth.Watching
                host.messaging.value shouldBe session

                delivery.stop()
                transport.close()
            }
        }
    }

    test("a change notice is a stimulus of every subject from its arrival until the fetch it led to is done") {
        runTest {
            TelemetryTestHarness.create().use { telemetry ->
                val transport = FakeMessageTransport()
                val answer = CompletableDeferred<Unit>()
                transport.respondWith { request, _ -> absentContentReply(request) }
                transport.respondWith { request, _ ->
                    answer.await()
                    absentContentReply(request)
                }
                val session =
                    HostedMessagingSession(
                        1,
                        "organization",
                        Communicator(transport, telemetry.telemetry, ContextPropagators.noop()),
                        com.typewritermc.services.libs.communicator.testing.UnreachableKeyValueBuckets,
                    )
                val inFlight = InFlightWork()
                val delivery = MessagingEngineContentDelivery(deliveryHost(session, telemetry, inFlight), REALM, backgroundScope)
                delivery.start { error("No content was returned") }
                runCurrent()

                transport.deliver(compiledChangedNotice(telemetry))
                runCurrent()
                val noticed = inFlight.items.map { Triple(it.name, it.subjects, it.kind) }
                answer.complete(Unit)
                runCurrent()

                noticed shouldBe listOf(Triple("content notice", null, WorkKind.Stimulus))
                inFlight.items shouldBe listOf()
                delivery.stop()
                transport.close()
            }
        }
    }

    test(
        "the tasks of a content apply count as its stimulus while it blocks, and tasks it launches or that run after it as running",
        testConfig = TestConfig.testScope(isEnabled = false),
    ) {
        TelemetryTestHarness.create().use { telemetry ->
            val recorded = RecordedWork()
            val scope = engineScope(recorded.runtime, OpenTelemetry.noop().serviceTelemetry("engine test"))
            val transport = FakeMessageTransport()
            transport.respondWith { request, _ -> absentContentReply(request) }
            transport.respondWith { request, _ -> emptyContentReply(request) }
            val session =
                HostedMessagingSession(
                    1,
                    "organization",
                    Communicator(transport, telemetry.telemetry, ContextPropagators.noop()),
                    com.typewritermc.services.libs.communicator.testing.UnreachableKeyValueBuckets,
                )
            val delivery = MessagingEngineContentDelivery(deliveryHost(session, telemetry, recorded.work), REALM, scope)
            val blocking = CompletableDeferred<Unit>()
            val release = CountDownLatch(1)
            delivery.start {
                scope.launch(CoroutineName("reaction")) {}
                blocking.complete(Unit)
                // Blocks the apply's own task, as a slow install does.
                release.await()
            }
            withTimeout(10.seconds) { while (delivery.health.value != EngineContentDeliveryHealth.Watching) delay(1.milliseconds) }

            transport.deliver(compiledChangedNotice(telemetry))
            withTimeout(10.seconds) { blocking.await() }
            // Work that is not the apply's, such as the reaction or the notice's receipt, ends soon after; the apply's stays.
            withTimeoutOrNull(2.seconds) { while (recorded.work.items.any { it.kind != WorkKind.Stimulus }) delay(1.milliseconds) }
            val whileBlocked = recorded.work.items.map { it.name to it.kind }
            release.countDown()
            withTimeout(10.seconds) { while (delivery.health.value !is EngineContentDeliveryHealth.Active) delay(1.milliseconds) }
            val applied = recorded.events.size
            delivery.stop()
            transport.close()
            scope.cancel()

            whileBlocked.map { it.first } shouldContain "content notice"
            whileBlocked.map { it.second }.distinct() shouldBe listOf(WorkKind.Stimulus)
            recorded.events
                .filterIsInstance<WorkEvent.Began>()
                .filter { it.name == "engine task reaction" }
                .map { it.kind } shouldBe listOf(WorkKind.Running)
            val afterwards =
                recorded.events
                    .drop(applied)
                    .filterIsInstance<WorkEvent.Began>()
                    .map { it.kind }
            afterwards.shouldNotBeEmpty()
            afterwards.distinct() shouldBe listOf(WorkKind.Running)
        }
    }

    test("a failed change subscription is retried after the retry delay") {
        runTest {
            TelemetryTestHarness.create().use { telemetry ->
                val transport = FakeMessageTransport()
                transport.failNextSubscribe(TransportError.Unavailable())
                transport.respondWith { _, _ -> awaitCancellation() }
                val delivery = delivery(transport, telemetry)
                delivery.start { error("No content was returned") }
                runCurrent()
                (delivery.health.value is EngineContentDeliveryHealth.Failed) shouldBe true

                advanceTimeBy(CONTENT_DELIVERY_RETRY_DELAY)
                runCurrent()

                delivery.health.value shouldBe EngineContentDeliveryHealth.Watching
                transport.activeSubscriptionCount shouldBe 1
                delivery.stop()
                transport.close()
            }
        }
    }

    test("stopping waits until the change subscription has closed") {
        runTest {
            TelemetryTestHarness.create().use { telemetry ->
                val transport = FakeMessageTransport()
                transport.closeSubscriptionWith(1) { delay(subscriptionCloseTime) }
                transport.respondWith { _, _ -> awaitCancellation() }
                val delivery = delivery(transport, telemetry)
                delivery.start { error("No content was returned") }
                runCurrent()

                val stopped = async { delivery.stop() }
                runCurrent()
                stopped.isCompleted shouldBe false
                advanceTimeBy(subscriptionCloseTime)
                runCurrent()

                stopped.isCompleted shouldBe true
                transport.activeSubscriptionCount shouldBe 0
                delivery.health.value shouldBe EngineContentDeliveryHealth.Idle
                transport.close()
            }
        }
    }

    test("stopping cancels the pending query without retrying it") {
        runTest {
            TelemetryTestHarness.create().use { telemetry ->
                val transport = FakeMessageTransport()
                transport.respondWith { _, _ -> awaitCancellation() }
                val delivery = delivery(transport, telemetry)
                delivery.start { error("No content was returned") }
                runCurrent()

                delivery.stop()
                advanceTimeBy(queryDeadline + CONTENT_DELIVERY_RETRY_DELAY)
                runCurrent()

                // The count is the requirement: a stopped delivery never queries again.
                transport.requests.size shouldBe 1
                delivery.health.value shouldBe EngineContentDeliveryHealth.Idle
                transport.close()
            }
        }
    }
}

private const val REALM = "realm"

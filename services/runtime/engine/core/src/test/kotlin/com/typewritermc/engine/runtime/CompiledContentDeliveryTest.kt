@file:OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)

package com.typewritermc.engine.runtime

import com.typewritermc.engine.runtime.EngineContentDeliveryHealth
import com.typewritermc.engine.runtime.testing.absentContentReply
import com.typewritermc.engine.runtime.testing.blockedApply
import com.typewritermc.engine.runtime.testing.compiledChangedNotice
import com.typewritermc.engine.runtime.testing.delivery
import com.typewritermc.engine.runtime.testing.deliveryHost
import com.typewritermc.engine.runtime.testing.emptyContentReply
import com.typewritermc.engine.runtime.testing.queryDeadline
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkKind
import com.typewritermc.loader.api.work.WorkSubject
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
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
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

                noticed shouldContainExactlyInAnyOrder
                    listOf(Triple("content notice", null, WorkKind.Stimulus), Triple("content apply", null, WorkKind.Stimulus))
                inFlight.items shouldBe listOf()
                delivery.stop()
                transport.close()
            }
        }
    }

    test(
        "the tasks of a noticed content apply count as its stimulus while it blocks, and tasks it launches or that run after it as running",
        testConfig = TestConfig.testScope(isEnabled = false),
    ) {
        val apply = blockedApply(noticed = true)

        apply.whileBlocked.map { it.second }.distinct() shouldBe listOf(WorkKind.Stimulus)
        apply.whileBlocked.map { it.first } shouldContain "content notice"
        apply.reaction shouldBe listOf(WorkKind.Running)
        apply.afterwards.shouldNotBeEmpty()
        apply.afterwards.distinct() shouldBe listOf(WorkKind.Running)
    }

    test(
        "a content apply no notice woke is a stimulus of every subject while it blocks, and tasks it launches or that run after it as running",
        testConfig = TestConfig.testScope(isEnabled = false),
    ) {
        val apply = blockedApply(noticed = false)

        apply.whileBlocked.map { it.second }.distinct() shouldBe listOf(WorkKind.Stimulus)
        apply.whileBlocked.map { it.first } shouldContain "content apply"
        apply.applySubjects shouldBe listOf(null)
        apply.reaction shouldBe listOf(WorkKind.Running)
        apply.afterwards.shouldNotBeEmpty()
        apply.afterwards.distinct() shouldBe listOf(WorkKind.Running)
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

@file:OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)

package com.typewritermc.services.libs.communicator

import com.typewritermc.services.libs.communicator.address.MessageAddress
import com.typewritermc.services.libs.communicator.address.addressTemplate
import com.typewritermc.services.libs.communicator.address.addressValuesOf
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.contract.EventContract
import com.typewritermc.services.libs.communicator.contract.Messages
import com.typewritermc.services.libs.communicator.contract.OperationName
import com.typewritermc.services.libs.communicator.contract.Replies
import com.typewritermc.services.libs.communicator.contract.ReplyAddressRule
import com.typewritermc.services.libs.communicator.contract.ResponseClassification
import com.typewritermc.services.libs.communicator.contract.ResponseOutcome
import com.typewritermc.services.libs.communicator.contract.ResponsePolicy
import com.typewritermc.services.libs.communicator.contract.ResponseVariant
import com.typewritermc.services.libs.communicator.contract.ScatterContract
import com.typewritermc.services.libs.communicator.contract.UnaryContract
import com.typewritermc.services.libs.communicator.router.CommunicatorRouter
import com.typewritermc.services.libs.communicator.router.IncomingUnaryCall
import com.typewritermc.services.libs.communicator.router.RouterError
import com.typewritermc.services.libs.communicator.router.RouterOptions
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.RouterState
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.communicator.testing.TestTarget
import com.typewritermc.services.libs.communicator.testing.deliveryOf
import com.typewritermc.services.libs.communicator.testing.routerAddress
import com.typewritermc.services.libs.communicator.testing.routerEvent
import com.typewritermc.services.libs.communicator.testing.routerFixture
import com.typewritermc.services.libs.communicator.testing.routerOtherEvent
import com.typewritermc.services.libs.communicator.testing.stringPayloadCodec
import com.typewritermc.services.libs.communicator.testing.twoEventRoutes
import com.typewritermc.services.libs.communicator.transport.InboundMessage
import com.typewritermc.services.libs.communicator.transport.MessageHeaders
import com.typewritermc.services.libs.communicator.transport.TransportDelivery
import com.typewritermc.services.libs.communicator.transport.TransportError
import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import io.opentelemetry.api.trace.propagation.W3CTraceContextPropagator
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

val CommunicatorRouterTest by testSuite {
    val routerPolicy =
        ResponsePolicy("internal") {
            ResponseClassification(
                if (it == "internal") ResponseOutcome.INTERNAL_ERROR else ResponseOutcome.SUCCESS,
                ResponseVariant.of(if (it == "internal") "internal" else "success"),
            )
        }

    /** The router routes answer `reply.*` inboxes, and `reply.{id}.*` ones only for the target they name. */
    val routerReplies =
        ReplyAddressRule<TestTarget> { target, reply ->
            val tokens = reply.value.split('.')
            tokens[0] == "reply" && (tokens.size == 2 || (tokens.size == 3 && tokens[1] == target.id))
        }

    val routerUnary =
        UnaryContract(
            OperationName.of("router.get"),
            Messages(routerAddress, stringPayloadCodec),
            Replies(stringPayloadCodec, routerPolicy),
            replyAddresses = routerReplies,
        )

    test("concrete route subscriptions avoid wildcard permissions") {
        runTest {
            val fixture =
                routerFixture(
                    communicatorRoutes {
                        unaryAt(routerUnary, TestTarget("alpha")) { "ok" }
                    },
                    this,
                )
            fixture.use { fixture ->
                fixture.router.start() shouldBe RouterResult.Success
                fixture.fake.actions
                    .filterIsInstance<FakeMessageTransport.Action.Subscribe>()
                    .single()
                    .pattern.value shouldBe "router.alpha.get"
                fixture.router.stop() shouldBe RouterResult.Success
            }
        }
    }

    test("DSL validates parallelism and duplicate patterns before subscribing") {
        runTest {
            shouldThrow<IllegalArgumentException> { communicatorRoutes { unary(routerUnary, parallelism = 0) { "x" } } }
            val routes =
                communicatorRoutes {
                    unary(routerUnary) { "a" }
                    unary(routerUnary) { "b" }
                }
            val fake = FakeMessageTransport()
            val harness = TelemetryTestHarness.create()
            val propagators = ContextPropagators.create(W3CTraceContextPropagator.getInstance())
            shouldThrow<IllegalArgumentException> {
                CommunicatorRouter(routes, Communicator(fake, harness.telemetry, propagators), this)
            }
            fake.actions shouldBe emptyList()
            fake.close()
            harness.close()
        }
    }

    test("overlapping route patterns are rejected before subscribing") {
        runTest {
            val wildcardMiddle =
                EventContract(
                    OperationName.of("service.middle.get"),
                    "service.{id}.get".addressTemplate(
                        { addressValuesOf("id" to it.id) },
                        { TestTarget(it.require("id")) },
                    ),
                    stringPayloadCodec,
                )
            val wildcardEnd =
                EventContract(
                    OperationName.of("service.alpha.any"),
                    "service.alpha.{id}".addressTemplate(
                        { addressValuesOf("id" to it.id) },
                        { TestTarget(it.require("id")) },
                    ),
                    stringPayloadCodec,
                )
            val routes =
                communicatorRoutes {
                    event(wildcardMiddle) { }
                    event(wildcardEnd) { }
                }
            val fake = FakeMessageTransport()
            val harness = TelemetryTestHarness.create()
            val propagators = ContextPropagators.create(W3CTraceContextPropagator.getInstance())
            try {
                shouldThrow<IllegalArgumentException> {
                    CommunicatorRouter(routes, Communicator(fake, harness.telemetry, propagators), this)
                }
                fake.actions shouldBe emptyList()
            } finally {
                fake.close()
                harness.close()
            }
        }
    }

    test("a call is answered on its reply address") {
        runTest {
            var observed: IncomingUnaryCall<TestTarget, String, String>? = null
            val routes =
                communicatorRoutes {
                    unary(routerUnary, parallelism = 1) { call ->
                        observed = call
                        "ok"
                    }
                }
            routerFixture(routes, this).use { fixture ->
                fixture.router.start() shouldBe RouterResult.Success
                fixture.fake.deliver(
                    TransportDelivery.Message(
                        InboundMessage(
                            MessageAddress.of("router.alpha.get"),
                            "request".encodeToByteArray(),
                            MessageAddress.of("reply.alpha"),
                        ),
                    ),
                )
                runCurrent()

                observed?.address shouldBe TestTarget("alpha")
                observed?.request shouldBe "request"
                val reply =
                    fixture.fake.publications.single()
                reply.address shouldBe MessageAddress.of("reply.alpha")
                routerUnary.replies.codec.decode(reply.payload) shouldBe "ok"
                fixture.router.stop() shouldBe RouterResult.Success
                fixture.harness.assertNoActiveSpans()
            }
        }
    }

    test("stopping a stopped router succeeds again") {
        runTest {
            routerFixture(communicatorRoutes { unary(routerUnary) { "ok" } }, this).use { fixture ->
                fixture.router.start() shouldBe RouterResult.Success

                fixture.router.stop() shouldBe RouterResult.Success
                fixture.router.stop() shouldBe RouterResult.Success
            }
        }
    }

    test("double start and restart after stop fail fast") {
        runTest {
            val fixture =
                routerFixture(
                    communicatorRoutes {
                        event(
                            EventContract(
                                OperationName.of("router.event"),
                                routerAddress,
                                stringPayloadCodec,
                            ),
                        ) { }
                    },
                    this,
                )
            fixture.router.start()
            shouldThrow<IllegalStateException> { fixture.router.start() }
            fixture.router.stop()
            shouldThrow<IllegalStateException> { fixture.router.start() }
            fixture.close()
        }
    }

    test("partial startup failure closes every acquired subscription and ends stopped") {
        runTest {
            val routes = twoEventRoutes()
            val fixture = routerFixture(routes, this)
            fixture.use { fixture ->
                fixture.fake.failSubscribeAt(2, TransportError.Unavailable())
                (fixture.router.start() is RouterResult.Failure) shouldBe true
                fixture.router.state shouldBe RouterState.STOPPED
                fixture.fake.activeSubscriptionCount shouldBe 0
            }
        }
    }

    test("a route answers a request as soon as it is subscribed, while later routes still subscribe") {
        runTest {
            val routes =
                communicatorRoutes {
                    unary(routerUnary) { call -> "answered ${call.request}" }
                    event(routerOtherEvent) { }
                }
            routerFixture(routes, this).use { fixture ->
                val laterRoute = CompletableDeferred<Unit>()
                fixture.fake.openSubscriptionWith(2) { laterRoute.await() }
                val started = async { fixture.router.start() }
                runCurrent()

                fixture.fake.deliver(deliveryOf("router.alpha.get", payload = "request", replyTo = "reply.alpha"))
                runCurrent()

                started.isCompleted shouldBe false
                val reply = fixture.fake.publications.single()
                reply.address shouldBe MessageAddress.of("reply.alpha")
                routerUnary.replies.codec.decode(reply.payload) shouldBe "answered request"
                laterRoute.complete(Unit)
                started.await() shouldBe RouterResult.Success
                fixture.router.stop() shouldBe RouterResult.Success
            }
        }
    }

    test("requests a route received before startup failed are still answered") {
        runTest {
            val handler = CompletableDeferred<Unit>()
            val routes =
                communicatorRoutes {
                    unary(routerUnary, parallelism = 1) { call ->
                        handler.await()
                        "answered ${call.request}"
                    }
                    event(routerOtherEvent) { }
                }
            routerFixture(routes, this).use { fixture ->
                val laterRoute = CompletableDeferred<Unit>()
                fixture.fake.openSubscriptionWith(2) { laterRoute.await() }
                fixture.fake.failSubscribeAt(2, TransportError.Unavailable())
                val started = async { fixture.router.start() }
                runCurrent()
                fixture.fake.deliver(deliveryOf("router.alpha.get", payload = "first", replyTo = "reply.alpha"))
                fixture.fake.deliver(deliveryOf("router.beta.get", payload = "second", replyTo = "reply.beta"))
                runCurrent()

                laterRoute.complete(Unit)
                runCurrent()
                handler.complete(Unit)

                started
                    .await()
                    .shouldBeInstanceOf<RouterResult.Failure>()
                    .error
                    .shouldBeInstanceOf<RouterError.Startup>()
                fixture.fake.publications.associate { it.address.value to routerUnary.replies.codec.decode(it.payload) } shouldBe
                    mapOf("reply.alpha" to "answered first", "reply.beta" to "answered second")
                fixture.router.state shouldBe RouterState.STOPPED
                fixture.fake.activeSubscriptionCount shouldBe 0
            }
        }
    }

    test("global and route limits bound accepted and executing messages") {
        runTest {
            val gate = kotlinx.coroutines.CompletableDeferred<Unit>()
            val active =
                java.util.concurrent.atomic
                    .AtomicInteger()
            val entered =
                java.util.concurrent.atomic
                    .AtomicInteger()
            val processed =
                java.util.concurrent.atomic
                    .AtomicInteger()
            val maximum =
                java.util.concurrent.atomic
                    .AtomicInteger()
            val routes =
                communicatorRoutes {
                    event(routerEvent, parallelism = 2) {
                        entered.incrementAndGet()
                        val now = active.incrementAndGet()
                        maximum.updateAndGet { maxOf(it, now) }
                        gate.await()
                        active.decrementAndGet()
                        processed.incrementAndGet()
                    }
                }
            val fixture = routerFixture(routes, this, RouterOptions(maxInFlight = 2, defaultRouteParallelism = 2))
            fixture.use { fixture ->
                fixture.router.start()
                repeat(4) { fixture.fake.deliver(deliveryOf("router.$it.get")) }
                runCurrent()
                active.get() shouldBe 2
                entered.get() shouldBe 2
                maximum.get() shouldBe 2
                gate.complete(Unit)
                runCurrent()
                processed.get() shouldBe 4
                fixture.router.stop() shouldBe RouterResult.Success
            }
        }
    }

    test("parallelism one preserves message order and ordinary handler failure does not stop later messages") {
        runTest {
            val observed = mutableListOf<String>()
            val routes =
                communicatorRoutes {
                    event(routerEvent, parallelism = 1) { call ->
                        observed += call.event
                        if (call.event == "first") error("ordinary")
                    }
                }
            val fixture = routerFixture(routes, this)
            fixture.use { fixture ->
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.a.get", "first"))
                fixture.fake.deliver(deliveryOf("router.b.get", "second"))
                runCurrent()
                observed shouldBe listOf("first", "second")
                fixture.router.state shouldBe RouterState.RUNNING
                fixture.router.stop()
            }
        }
    }

    test("a route in arrival order gives each parallel call its place, also closing that of a call no handler ran for") {
        runTest {
            val events = mutableListOf<String>()
            var arrivals = 0
            val slow = CompletableDeferred<Unit>()
            val routes =
                communicatorRoutes {
                    unaryInOrder(
                        routerUnary,
                        parallelism = 2,
                        arrived = {
                            val place = ++arrivals
                            AutoCloseable { events += "closed $place" }
                        },
                    ) { _, call ->
                        if (call.request == "slow") slow.await()
                        events += call.request
                        call.request
                    }
                }
            routerFixture(routes, this).use { fixture ->
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.a.get", "slow", replyTo = "reply.slow"))
                fixture.fake.deliver(deliveryOf("router.a.get", "fast", replyTo = "reply.fast"))
                runCurrent()
                arrivals shouldBe 2
                events shouldBe listOf("fast", "closed 2")
                slow.complete(Unit)
                runCurrent()
                events shouldBe listOf("fast", "closed 2", "slow", "closed 1")
                fixture.fake.deliver(deliveryOf("router.a.get", "no reply address"))
                runCurrent()
                events.last() shouldBe "closed 3"
                fixture.router.stop()
            }
        }
    }

    test("missing reply creates error consumer span and publishes nothing") {
        runTest {
            val fixture = routerFixture(communicatorRoutes { unary(routerUnary) { "ok" } }, this)
            fixture.use { fixture ->
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.a.get"))
                runCurrent()
                fixture.fake.actions.filterIsInstance<FakeMessageTransport.Action.Publish>() shouldBe emptyList()
                fixture.harness
                    .finishedSpans()
                    .single { it.name == "router.get receive" }
                    .status.statusCode.name shouldBe "ERROR"
                fixture.router.stop()
            }
        }
    }

    test("domain and handler-returned internal responses annotate consumer correctly and internal publishes once") {
        runTest {
            val policy =
                ResponsePolicy(
                    "internal",
                ) {
                    ResponseClassification(
                        if (it == "internal") ResponseOutcome.INTERNAL_ERROR else ResponseOutcome.DOMAIN_ERROR,
                        ResponseVariant.of(it),
                    )
                }
            val contract =
                UnaryContract(
                    OperationName.of("router.classified"),
                    Messages(routerAddress, stringPayloadCodec),
                    Replies(stringPayloadCodec, policy),
                    replyAddresses = routerReplies,
                )
            val fixture = routerFixture(communicatorRoutes { unary(contract) { it.request } }, this)
            fixture.use { fixture ->
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.a.get", "domain", "reply.one"))
                fixture.fake.deliver(deliveryOf("router.b.get", "internal", "reply.two"))
                runCurrent()
                fixture.fake.actions
                    .filterIsInstance<FakeMessageTransport.Action.Publish>()
                    .size shouldBe 2
                val spans = fixture.harness.finishedSpans().filter { it.name == "router.classified receive" }
                spans.map {
                    it.attributes.get(
                        io.opentelemetry.api.common.AttributeKey
                            .stringKey("domain.outcome"),
                    )
                } shouldBe
                    listOf(
                        "domain",
                        "internal",
                    )
                spans.map { it.status.statusCode.name } shouldBe listOf("UNSET", "UNSET")
                fixture.router.stop()
            }
        }
    }

    test("a scatter listener whose reply cannot be classified answers with its internal failure response") {
        runTest {
            val policy =
                ResponsePolicy("internal") {
                    check(it != "unclassifiable") { "No variant classifies $it" }
                    ResponseClassification(ResponseOutcome.INTERNAL_ERROR, ResponseVariant.of("internal"))
                }
            val contract =
                ScatterContract(
                    OperationName.of("router.probe"),
                    Messages(routerAddress, stringPayloadCodec),
                    Replies(stringPayloadCodec, policy),
                    routerReplies,
                )
            val fixture = routerFixture(communicatorRoutes { scatter(contract) { "unclassifiable" } }, this)
            fixture.use { fixture ->
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.a.get", "probe", "reply.one"))
                runCurrent()
                fixture.fake.actions
                    .filterIsInstance<FakeMessageTransport.Action.Publish>()
                    .map {
                        it.message.address.value to
                            it.message.payload
                                .toByteArray()
                                .decodeToString()
                    } shouldBe
                    listOf("reply.one" to "internal")
                fixture.router.stop()
            }
        }
    }

    test("a request whose reply address its route does not answer is dropped with a warning before its handler runs") {
        runTest {
            var handled = 0
            val fixture = routerFixture(communicatorRoutes { unary(routerUnary) { handled++.let { "ok" } } }, this)
            fixture.use { fixture ->
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.a.get", "request", "service.to.victim.get"))
                fixture.fake.deliver(deliveryOf("router.a.get", "request", "reply.b.inbox"))
                runCurrent()
                handled shouldBe 0
                fixture.fake.actions.filterIsInstance<FakeMessageTransport.Action.Publish>() shouldBe emptyList()
                val refusals =
                    fixture.harness.finishedLogs().filter { it.eventName == "messaging.reply.refused" }
                refusals.map { it.severity.name } shouldBe listOf("WARN", "WARN")
                refusals.map {
                    it.attributes.get(
                        io.opentelemetry.api.common.AttributeKey
                            .stringKey("messaging.reply.address"),
                    )
                } shouldBe listOf("service.to.victim.get", "reply.b.inbox")
                refusals.map {
                    it.attributes.get(
                        io.opentelemetry.api.common.AttributeKey
                            .stringKey("messaging.destination.name"),
                    )
                } shouldBe listOf("router.a.get", "router.a.get")
                refusals.map {
                    it.attributes.get(
                        io.opentelemetry.api.common.AttributeKey
                            .stringKey("messaging.operation.name"),
                    )
                } shouldBe listOf("router.get", "router.get")
                fixture.router.stop()
            }
        }
    }

    test("a request is answered on a reply address its route admits, including the inbox of the target it names") {
        runTest {
            val fixture = routerFixture(communicatorRoutes { unary(routerUnary) { "ok" } }, this)
            fixture.use { fixture ->
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.a.get", "request", "reply.one"))
                fixture.fake.deliver(deliveryOf("router.a.get", "request", "reply.a.inbox"))
                runCurrent()
                fixture.fake.actions
                    .filterIsInstance<FakeMessageTransport.Action.Publish>()
                    .map { it.message.address.value } shouldBe listOf("reply.one", "reply.a.inbox")
                fixture.router.stop()
            }
        }
    }

    test("terminal transport failure records error and stops router with subscriptions closed") {
        runTest {
            val fixture = routerFixture(twoEventRoutes(), this)
            fixture.use { fixture ->
                fixture.router.start()
                fixture.fake.deliver(TransportDelivery.Failure(TransportError.Unavailable()))
                runCurrent()
                fixture.router.state shouldBe RouterState.STOPPED
                fixture.fake.activeSubscriptionCount shouldBe 0
                fixture.harness
                    .finishedSpans()
                    .any { it.name == "route receive" && it.status.statusCode.name == "ERROR" } shouldBe true
            }
        }
    }

    test("graceful stop waits for accepted work") {
        runTest {
            var drained = false
            val drainGate = kotlinx.coroutines.CompletableDeferred<Unit>()
            val routes =
                communicatorRoutes {
                    event(routerEvent, parallelism = 1) {
                        drainGate.await()
                        drained = true
                    }
                }
            routerFixture(routes, this).use { fixture ->
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.drain.get"))
                runCurrent()

                val graceful = async { fixture.router.stop() }
                runCurrent()
                graceful.isCompleted shouldBe false
                drainGate.complete(Unit)

                graceful.await() shouldBe RouterResult.Success
                drained shouldBe true
            }
        }
    }

    test("stop gives up after the shutdown timeout and cancels blocked work") {
        runTest {
            var cancelled = false
            val routes =
                communicatorRoutes {
                    event(routerEvent, parallelism = 1) {
                        try {
                            awaitCancellation()
                        } finally {
                            cancelled = true
                        }
                    }
                }
            routerFixture(routes, this, RouterOptions(shutdownTimeout = 1.seconds)).use { fixture ->
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.a.get"))
                runCurrent()

                val stopped = async { fixture.router.stop() }
                advanceTimeBy(999.milliseconds)
                runCurrent()
                stopped.isCompleted shouldBe false
                advanceTimeBy(2.milliseconds)
                runCurrent()

                stopped
                    .await()
                    .shouldBeInstanceOf<RouterResult.Failure>()
                    .error
                    .shouldBeInstanceOf<RouterError.Shutdown>()
                cancelled shouldBe true
            }
        }
    }

    test("stop waits only for the cleanup of work whose owner was cancelled") {
        runTest {
            var cleaned = false
            val routes =
                communicatorRoutes {
                    event(routerEvent, parallelism = 1) {
                        try {
                            awaitCancellation()
                        } finally {
                            withContext(NonCancellable) { delay(100.milliseconds) }
                            cleaned = true
                        }
                    }
                }
            val owner = Job()
            routerFixture(routes, CoroutineScope(coroutineContext + owner)).use { fixture ->
                fixture.router.start()
                repeat(2) { fixture.fake.deliver(deliveryOf("router.a.get")) }
                runCurrent()
                owner.cancel()
                val startedAt = testScheduler.currentTime

                fixture.router.stop() shouldBe RouterResult.Success

                testScheduler.currentTime - startedAt shouldBe 100
                cleaned shouldBe true
                fixture.router.state shouldBe RouterState.STOPPED
            }
        }
    }

    test("stop ends at once when its owner was cancelled before a route began to listen") {
        runTest {
            val owner = Job()
            val fixture = routerFixture(twoEventRoutes(), CoroutineScope(coroutineContext + owner))
            fixture.use { fixture ->
                fixture.router.start() shouldBe RouterResult.Success
                owner.cancel()

                fixture.router.stop() shouldBe RouterResult.Success

                testScheduler.currentTime shouldBe 0
            }
        }
    }

    test("stop waits only for accepted work when a subscription fails while closing") {
        runTest {
            var handled = false
            val routes =
                communicatorRoutes {
                    event(routerEvent, parallelism = 1) {
                        delay(100.milliseconds)
                        handled = true
                    }
                }
            routerFixture(routes, this).use { fixture ->
                fixture.fake.closeSubscriptionWith(1) {
                    fixture.fake.deliver(TransportDelivery.Failure(TransportError.Unavailable()))
                }
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.a.get"))
                runCurrent()
                val startedAt = testScheduler.currentTime

                fixture.router.stop() shouldBe RouterResult.Success

                testScheduler.currentTime - startedAt shouldBe 100
                handled shouldBe true
                fixture.router.state shouldBe RouterState.STOPPED
            }
        }
    }

    for (waiting in 1..2) {
        test("stop fails at once when a handler cancels itself with $waiting waiting behind its only worker") {
            runTest {
                val gate = CompletableDeferred<Unit>()
                val handled = mutableListOf<String>()
                var open = 0
                val routes =
                    communicatorRoutes {
                        unaryInOrder(
                            routerUnary,
                            parallelism = 1,
                            arrived = {
                                open++
                                AutoCloseable { open-- }
                            },
                        ) { _, call ->
                            handled += call.request
                            gate.await()
                            throw CancellationException("The handler cancelled itself")
                        }
                    }
                routerFixture(routes, this).use { fixture ->
                    fixture.router.start()
                    fixture.fake.deliver(deliveryOf("router.a.get", "first", replyTo = "reply.first"))
                    repeat(waiting) { fixture.fake.deliver(deliveryOf("router.a.get", "waiting", replyTo = "reply.waiting")) }
                    val stopped = async { fixture.router.stop() }
                    runCurrent()
                    val startedAt = testScheduler.currentTime
                    gate.complete(Unit)

                    stopped
                        .await()
                        .shouldBeInstanceOf<RouterResult.Failure>()
                        .error
                        .shouldBeInstanceOf<RouterError.Shutdown>()

                    testScheduler.currentTime - startedAt shouldBe 0
                    handled shouldBe listOf("first")
                    open shouldBe 0
                    fixture.fake.activeSubscriptionCount shouldBe 0
                    fixture.router.state shouldBe RouterState.STOPPED
                    fixture.router.stop() shouldBe RouterResult.Success
                }
            }
        }
    }

    test("stop succeeds when a healthy worker handles what waits behind a handler that cancels itself") {
        runTest {
            val gate = CompletableDeferred<Unit>()
            val handled = mutableListOf<String>()
            val routes =
                communicatorRoutes {
                    event(routerEvent, parallelism = 2) { call ->
                        gate.await()
                        if (call.event == "cancels") throw CancellationException("The handler cancelled itself")
                        delay(100.milliseconds)
                        handled += call.event
                    }
                }
            routerFixture(routes, this).use { fixture ->
                fixture.router.start()
                listOf("cancels", "1", "2", "3").forEach { fixture.fake.deliver(deliveryOf("router.a.get", it)) }
                val stopped = async { fixture.router.stop() }
                runCurrent()
                gate.complete(Unit)

                stopped.await() shouldBe RouterResult.Success

                handled shouldBe listOf("1", "2", "3")
            }
        }
    }

    test("stop fails when a fatal handler failure leaves work waiting, and the owner receives that failure") {
        runTest {
            val gate = CompletableDeferred<Unit>()
            val fatal = LinkageError("fatal handler")
            var received: Throwable? = null
            val owner = Job() + CoroutineExceptionHandler { _, failure -> received = failure }
            val routes =
                communicatorRoutes {
                    event(routerEvent, parallelism = 1) {
                        gate.await()
                        throw fatal
                    }
                }
            routerFixture(routes, CoroutineScope(coroutineContext + owner)).use { fixture ->
                fixture.router.start()
                repeat(2) { fixture.fake.deliver(deliveryOf("router.a.get")) }
                val stopped = async { fixture.router.stop() }
                runCurrent()
                val startedAt = testScheduler.currentTime
                gate.complete(Unit)

                stopped
                    .await()
                    .shouldBeInstanceOf<RouterResult.Failure>()
                    .error
                    .shouldBeInstanceOf<RouterError.Shutdown>()

                testScheduler.currentTime - startedAt shouldBe 0
                received shouldBe fatal
                fixture.router.stop() shouldBe RouterResult.Success
            }
        }
    }

    test("stop fails at once when a fatal handler failure cancels a handler still at work") {
        runTest {
            val gate = CompletableDeferred<Unit>()
            val fatal = LinkageError("fatal handler")
            var received: Throwable? = null
            var handled = false
            var cleaned = false
            val owner = Job() + CoroutineExceptionHandler { _, failure -> received = failure }
            val routes =
                communicatorRoutes {
                    event(routerEvent, parallelism = 2) { call ->
                        if (call.event == "fatal") {
                            gate.await()
                            throw fatal
                        }
                        try {
                            delay(100.milliseconds)
                            handled = true
                        } finally {
                            cleaned = true
                        }
                    }
                }
            routerFixture(routes, CoroutineScope(coroutineContext + owner)).use { fixture ->
                fixture.router.start()
                listOf("fatal", "slow").forEach { fixture.fake.deliver(deliveryOf("router.a.get", it)) }
                runCurrent()
                val stops = List(2) { async { fixture.router.stop() } }
                runCurrent()
                val startedAt = testScheduler.currentTime
                gate.complete(Unit)

                stops.awaitAll().forEach {
                    it
                        .shouldBeInstanceOf<RouterResult.Failure>()
                        .error
                        .shouldBeInstanceOf<RouterError.Shutdown>()
                }

                testScheduler.currentTime - startedAt shouldBe 0
                handled shouldBe false
                cleaned shouldBe true
                received shouldBe fatal
                fixture.fake.activeSubscriptionCount shouldBe 0
                fixture.router.state shouldBe RouterState.STOPPED
                fixture.router.stop() shouldBe RouterResult.Success
            }
        }
    }

    test("graceful stop accepts clean subscription completion") {
        runTest {
            val fixture = routerFixture(communicatorRoutes { event(routerEvent) { } }, this)
            fixture.use { fixture ->
                fixture.fake.closeSubscriptionWith(1) {
                    fixture.fake.deliver(TransportDelivery.Completed)
                }
                fixture.router.start()

                fixture.router.stop() shouldBe RouterResult.Success
                fixture.router.state shouldBe RouterState.STOPPED
            }
        }
    }

    test("ordinary subscription cleanup failure can be retried without reclosing successful subscriptions") {
        runTest {
            val fixture = routerFixture(twoEventRoutes(), this)
            fixture.use { fixture ->
                var firstCloses = 0
                var secondCloses = 0
                fixture.fake.closeSubscriptionWith(1) {
                    firstCloses++
                    if (firstCloses == 1) error("Temporary close failure")
                }
                fixture.fake.closeSubscriptionWith(2) { secondCloses++ }
                fixture.router.start()
                (fixture.router.stop() is RouterResult.Failure) shouldBe true
                fixture.router.stop() shouldBe RouterResult.Success
                fixture.router.stop() shouldBe RouterResult.Success
                firstCloses shouldBe 2
                secondCloses shouldBe 1
            }
        }
    }

    test("cancelled stop owner finalizes shared shutdown") {
        runTest {
            val fixture = routerFixture(communicatorRoutes { event(routerEvent) { } }, this)
            fixture.use { fixture ->
                fixture.fake.closeSubscriptionWith(1) { delay(1_000.milliseconds) }
                fixture.router.start()
                val owner = async { fixture.router.stop() }
                runCurrent()
                owner.cancel()
                advanceTimeBy(1_000.milliseconds)
                runCurrent()
                owner.join()
                fixture.router.state shouldBe RouterState.STOPPED
                fixture.router.stop() shouldBe RouterResult.Success
            }
        }
    }

    @Suppress("DEPRECATION")
    test("exceptional subscription close still attempts every close and stops") {
        runTest {
            listOf(
                CancellationException("close cancelled"),
                LinkageError("fatal close"),
                ThreadDeath(),
            ).forEach { failure ->
                val fixture = routerFixture(twoEventRoutes(), this)
                var secondCloseAttempted = false
                fixture.use { fixture ->
                    fixture.fake.closeSubscriptionWith(1) { throw failure }
                    fixture.fake.closeSubscriptionWith(2) { secondCloseAttempted = true }
                    fixture.router.start()
                    shouldThrow<Throwable> { fixture.router.stop() } shouldBe failure
                    secondCloseAttempted shouldBe true
                    fixture.router.state shouldBe RouterState.STOPPED
                    shouldThrow<Throwable> { fixture.router.stop() } shouldBe failure
                }
            }
        }
    }

    test("suppressed exceptional subscription close escapes exactly") {
        runTest {
            val cancellation = CancellationException("suppressed cancellation")
            val closeFailure = IllegalStateException("close").apply { addSuppressed(cancellation) }
            val fixture = routerFixture(communicatorRoutes { event(routerEvent) { } }, this)
            fixture.use { fixture ->
                fixture.fake.closeSubscriptionWith(1) { throw closeFailure }
                fixture.router.start()
                shouldThrow<Throwable> { fixture.router.stop() } shouldBe cancellation
                fixture.router.state shouldBe RouterState.STOPPED
            }
        }
    }

    test("shutdown timeout uses one absolute deadline") {
        runTest {
            val fixture =
                routerFixture(
                    communicatorRoutes { event(routerEvent, parallelism = 1) { delay(Long.MAX_VALUE.milliseconds) } },
                    this,
                    RouterOptions(shutdownTimeout = kotlin.time.Duration.parse("1s")),
                )
            fixture.use { fixture ->
                fixture.fake.closeSubscriptionWith(1) { delay(Long.MAX_VALUE.milliseconds) }
                fixture.router.start()
                fixture.fake.deliver(deliveryOf("router.a.get"))
                runCurrent()
                val startedAt = testScheduler.currentTime
                val stopped = async { fixture.router.stop() }
                advanceTimeBy(1_000.milliseconds)
                runCurrent()
                (stopped.await() is RouterResult.Failure) shouldBe true
                testScheduler.currentTime - startedAt shouldBe 1_000
            }
        }
    }

    test("reply traceparent is child of extracted remote context") {
        runTest {
            val fixture = routerFixture(communicatorRoutes { unary(routerUnary) { "ok" } }, this)
            fixture.use { fixture ->
                fixture.router.start()
                val headers =
                    MessageHeaders.of("traceparent" to "00-11111111111111111111111111111111-2222222222222222-01")
                fixture.fake.deliver(
                    TransportDelivery.Message(
                        InboundMessage(
                            MessageAddress.of("router.a.get"),
                            byteArrayOf(),
                            MessageAddress.of("reply.a"),
                            headers,
                        ),
                    ),
                )
                runCurrent()
                val consumer = fixture.harness.finishedSpans().single { it.name == "router.get receive" }
                val producer = fixture.harness.finishedSpans().single { it.name == "router.get publish" }
                consumer.parentSpanId shouldBe "2222222222222222"
                producer.parentSpanId shouldBe consumer.spanId
                producer.attributes.get(
                    io.opentelemetry.api.common.AttributeKey
                        .stringKey("messaging.destination.template"),
                ) shouldBe null
                fixture.router.stop()
            }
        }
    }
}

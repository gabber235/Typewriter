package com.typewritermc.services.libs.communicator.nats

import com.typewritermc.services.libs.communicator.address.AddressPattern
import com.typewritermc.services.libs.communicator.address.MessageAddress
import com.typewritermc.services.libs.communicator.kv.KeyValueBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueBucketDeclaration
import com.typewritermc.services.libs.communicator.kv.KeyValueBuckets
import com.typewritermc.services.libs.communicator.kv.KeyValueChange
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import com.typewritermc.services.libs.communicator.kv.KeyValueRead
import com.typewritermc.services.libs.communicator.kv.KeyValueWatch
import com.typewritermc.services.libs.communicator.kv.KeyValueWrite
import com.typewritermc.services.libs.communicator.kv.NatsKeyValueBuckets
import com.typewritermc.services.libs.communicator.testing.BrokerClients
import com.typewritermc.services.libs.communicator.testing.NatsTestServer
import com.typewritermc.services.libs.communicator.testing.brokerLimits
import com.typewritermc.services.libs.communicator.testing.onBroker
import com.typewritermc.services.libs.communicator.testing.requireSubscription
import com.typewritermc.services.libs.communicator.testing.success
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
import com.typewritermc.services.libs.communicator.transport.TransportDelivery
import com.typewritermc.services.libs.communicator.transport.TransportError
import com.typewritermc.services.libs.communicator.transport.TransportResult
import com.typewritermc.services.libs.communicator.transport.TransportSubscription
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.yield
import kotlin.time.Duration
import kotlin.time.Duration.Companion.microseconds
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

/**
 * A server refuses every new subscription of a connection that reached its limit, so whatever a client asks, and
 * however the asking ends, the server holds as many subscriptions for it as before.
 */
val NatsSubscriptionReleaseTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("key value requests that open their bucket each time share one reply subscription") {
        onOwnBroker { server ->
            val connection = connection()
            val buckets = NatsKeyValueBuckets(connection)
            buckets.declare("answered")
            val before = server.subscriptionsAfter(connection)

            coroutineScope {
                repeat(REQUESTS) { number ->
                    launch {
                        buckets
                            .bucket(
                                "answered",
                            ).create("key.$number", byteArrayOf(1), 5.minutes)
                            .shouldBeInstanceOf<KeyValueWrite.Written>()
                        buckets.bucket("answered").get("key.$number").shouldBeInstanceOf<KeyValueRead.Found>()
                    }
                }
            }

            server.settlesAt(before + 1)
        }
    }

    test("key value requests that fail leave no subscription behind") {
        onOwnBroker { server ->
            val connection = connection()
            val buckets = NatsKeyValueBuckets(connection)
            buckets.declare("failed")
            buckets.bucket("failed").create("key", byteArrayOf(1), 5.minutes)
            val before = server.subscriptionsAfter(connection)

            repeat(REQUESTS) {
                buckets.open("nobody-made-this") shouldBe KeyValueOpen.Missing
                buckets.bucket("failed").create("key", byteArrayOf(2), 5.minutes) shouldBe KeyValueWrite.Conflict
                buckets.bucket("failed").get("absent") shouldBe KeyValueRead.Absent
            }

            server.settlesAt(before)
        }
    }

    test("key value requests their caller gives up on leave no subscription behind") {
        onOwnBroker { server ->
            val connection = connection()
            val buckets = NatsKeyValueBuckets(connection)
            buckets.declare("abandoned")
            val before = server.subscriptionsAfter(connection)

            repeat(REQUESTS) { number ->
                // Each waits a little longer, so the callers stop at every step of a request.
                withTimeoutOrNull((number * 100).microseconds) { buckets.bucket("abandoned").get("key") }
                val cancelled = launch { buckets.bucket("abandoned").create("key.$number", byteArrayOf(1), 5.minutes) }
                delay((number * 100).microseconds)
                cancelled.cancelAndJoin()
            }

            buckets.bucket("abandoned").get("absent") shouldBe KeyValueRead.Absent
            server.settlesAt(before + 1)
        }
    }

    test("key value requests given up on all at once leave no subscription behind") {
        onOwnBroker { server ->
            val connection = connection()
            val buckets = NatsKeyValueBuckets(connection)
            buckets.declare("crowded")
            val bucket = buckets.bucket("crowded")
            bucket.get("absent") shouldBe KeyValueRead.Absent
            val before = server.subscriptionsAfter(connection)

            repeat(CROWDS) { crowd ->
                val writes =
                    List(CROWD) { number -> launch(Dispatchers.Default) { bucket.update("key.$number", byteArrayOf(1), 5.minutes, 0) } }
                delay((crowd * 200).microseconds)
                writes.forEach { it.cancel() }
                writes.joinAll()
            }

            server.settlesAt(before)
        }
    }

    test("a watch that stopped leaves no subscription behind") {
        onOwnBroker { server ->
            val connection = connection()
            val buckets = NatsKeyValueBuckets(connection)
            buckets.declare("watched")
            val before = server.subscriptionsAfter(connection)

            repeat(WATCHES) {
                val watch = buckets.bucket("watched").watch(">").shouldBeInstanceOf<KeyValueWatch.Watching>()
                watch.changes.first() shouldBe KeyValueChange.Caught
            }

            server.settlesAt(before)
        }
    }

    test("requests leave no subscription behind when they are answered, refused or timed out") {
        onOwnBroker { server ->
            val client = transport()
            val silent = transport().subscribe(AddressPattern.of("silent")).requireSubscription()
            val answering = transport().answer("answered", this)
            val before = server.subscriptions()

            repeat(REQUESTS) {
                client.request(OutboundMessage(MessageAddress.of("answered"), byteArrayOf()), 5.seconds).success()
                client.failureOf("nobody", 5.seconds).shouldBeInstanceOf<TransportError.NoResponders>()
                client.failureOf("silent", 5.milliseconds).shouldBeInstanceOf<TransportError.Timeout>()
            }

            server.settlesAt(before)
            answering.close()
            silent.close()
        }
    }

    test("a request cancelled at any step leaves no subscription behind") {
        onOwnBroker { server ->
            val client = transport()
            val silent = transport().subscribe(AddressPattern.of("unanswered")).requireSubscription()
            val before = server.subscriptions()

            repeat(CANCELLATIONS) {
                val cancelled = launch { client.request(OutboundMessage(MessageAddress.of("unanswered"), byteArrayOf()), 1.minutes) }
                // Busy waiting reaches steps shorter than the finest delay.
                val stop = TimeSource.Monotonic.markNow() + (it % 200 * 5).microseconds
                while (stop.hasNotPassedNow()) yield()
                cancelled.cancelAndJoin()
            }

            server.settlesAt(before)
            silent.close()
        }
    }

    test("requests whose connection was lost leave no subscription behind, and the bucket answers on the next connection") {
        NatsTestServer.startWithJetStream().use { server ->
            val connection =
                NatsConnection(
                    { NatsConnectionConfiguration(server.url, reconnectDelay = 50.milliseconds) },
                    { NatsAuthentication() },
                )
            connection.connect() shouldBe NatsLifecycleResult.Success
            try {
                val buckets = NatsKeyValueBuckets(connection)
                val client = NatsMessageTransport(connection, brokerLimits)
                buckets.declare("lost")
                buckets.bucket("lost").create("key", byteArrayOf(1), 5.minutes).shouldBeInstanceOf<KeyValueWrite.Written>()
                val silent = client.subscribe(AddressPattern.of("silent")).requireSubscription()
                val before = server.subscriptionsAfter(connection)

                coroutineScope {
                    repeat(WATCHES) { launch { client.request(OutboundMessage(MessageAddress.of("silent"), byteArrayOf()), 1.seconds) } }
                    repeat(WATCHES) { silent.deliveries.first() }
                    server.restart()
                }

                eventually { (buckets.open("lost") as? KeyValueOpen.Opened)?.bucket?.get("key") is KeyValueRead.Found }
                server.settlesAt(before)
            } finally {
                connection.shutdown()
            }
        }
    }
}

private const val REQUESTS = 40
private const val CANCELLATIONS = 1_000
private const val CROWDS = 20
private const val CROWD = 200
private const val WATCHES = 10

/** Runs [block] on a server of its own, so the server counts no client of another test that is still leaving. */
private suspend fun onOwnBroker(block: suspend BrokerClients.(NatsTestServer) -> Unit) =
    NatsTestServer.startWithJetStream().use { server -> onBroker(server.url) { block(server) } }

private suspend fun KeyValueBuckets.declare(name: String) {
    ensure(KeyValueBucketDeclaration(name, markerTtl = 1.seconds)).shouldBeInstanceOf<KeyValueOpen.Opened>()
}

private suspend fun KeyValueBuckets.bucket(name: String): KeyValueBucket = open(name).shouldBeInstanceOf<KeyValueOpen.Opened>().bucket

private suspend fun NatsMessageTransport.failureOf(
    address: String,
    timeout: Duration,
): TransportError =
    request(OutboundMessage(MessageAddress.of(address), byteArrayOf()), timeout).shouldBeInstanceOf<TransportResult.Failure>().error

/** Answers every request to [address] until the returned subscription closes. */
private suspend fun NatsMessageTransport.answer(
    address: String,
    scope: CoroutineScope,
): TransportSubscription {
    val requests = subscribe(AddressPattern.of(address)).requireSubscription()
    scope.launch {
        requests.deliveries.collect { delivery ->
            if (delivery is TransportDelivery.Message) {
                publish(OutboundMessage(requireNotNull(delivery.message.replyTo), byteArrayOf()))
            }
        }
    }
    return requests
}

/** What the server holds once it handled everything [connection] sent so far. */
private suspend fun NatsTestServer.subscriptionsAfter(connection: NatsConnection): Int {
    checkNotNull(connection.connectedClient()) { "The connection is not connected" }.flush()
    return subscriptions()
}

/** An unsubscribe has no answer, so the server may still be working through the last ones. */
private suspend fun NatsTestServer.settlesAt(expected: Int) {
    withTimeoutOrNull(5.seconds) { while (subscriptions() != expected) delay(20.milliseconds) }
    subscriptions() shouldBe expected
}

private suspend fun eventually(condition: suspend () -> Boolean) {
    withTimeoutOrNull(10.seconds) {
        while (!condition()) delay(50.milliseconds)
        true
    } shouldBe true
}

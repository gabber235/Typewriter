package com.typewritermc.services.libs.communicator.nats

import com.typewritermc.services.libs.communicator.testing.HeldReplyNatsClient
import com.typewritermc.services.libs.communicator.testing.LaggingNatsClient
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest

/** The adapter over natskt clients whose connection state and round trip replies the test controls. */
@OptIn(ExperimentalCoroutinesApi::class)
val NatsClientAdapterTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a client that connected reports itself connected when connect returns") {
        val adapter = RealNatsClientAdapter(LaggingNatsClient())
        try {
            val connected = adapter.connect()
            val connectivity = adapter.connectivity.value

            connected.isSuccess shouldBe true
            connectivity shouldBe NatsClientConnectivity.Connected
        } finally {
            adapter.disconnect()
        }
    }

    test("a flush waits for its reply and returns on it, also when the connection state stays the same") {
        runTest {
            val client = HeldReplyNatsClient()
            val adapter = RealNatsClientAdapter(client)
            try {
                val flushing = launch { adapter.flush() }
                runCurrent()
                flushing.isCompleted shouldBe false

                client.reply.complete(Unit)
                runCurrent()

                flushing.isCompleted shouldBe true
            } finally {
                adapter.disconnect()
            }
        }
    }

    test("a flush the server never answers fails instead of waiting forever") {
        runTest {
            val adapter = RealNatsClientAdapter(HeldReplyNatsClient())
            try {
                val failure = shouldThrow<IllegalStateException> { adapter.flush() }

                failure.message shouldBe "The NATS server did not answer a PING within 5s"
            } finally {
                adapter.disconnect()
            }
        }
    }
}
